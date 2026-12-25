// An artist on a phone, laid out as an album is (Figma M08): their colour
// behind the clock, their picture square below, then their name, album and
// song counts, your top songs by them, and their albums and the albums they appear on, in rows of
// covers. The pod (as the desktop's, Figma 10c): play all their songs in
// the circle; shuffle, favourite and the song count (centred) in the pill,
// then Settings for admins: the album's tray, Edit details and Images.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../features/playback/play.dart';

import '../ui/reload_on_save.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../features/library/edit_item.dart' show canEditLibrary, libraryRows;
import '../features/music/top_songs.dart';
import '../features/onboarding/services.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/nav.dart' show ProfileTone;
import '../ui/pod.dart';
import '../ui/sheet.dart' show PanelHost;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_album.dart';
import 'phone_downloads.dart' show OfflineDim;
import 'phone_menu.dart';
import 'phone_music.dart' show PhoneMusicTile;
import 'phone_now_playing.dart';
import 'phone_settings_panel.dart';
import 'phone_song_menu.dart';
import 'phone_ui.dart';

void openPhoneArtist(BuildContext context, Jellyfin jf, MediaItem artist) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhoneArtist(jellyfin: jf, artist: artist),
      ),
    );

/// A song's or album's artist ([MediaItem.artistRef]): their page, once
/// their item is in.
Future<void> openPhoneArtistOf(
  BuildContext context,
  Jellyfin jf,
  MediaItem item,
) async {
  final ref = item.artistRef;
  if (ref == null) return;
  try {
    final artist = await jf.item(ref.id);
    if (context.mounted) openPhoneArtist(context, jf, artist);
  } on JellyfinException {
    // Offline: stay where we are.
  }
}

class PhoneArtist extends StatefulWidget {
  const PhoneArtist({super.key, required this.jellyfin, required this.artist});
  final Jellyfin jellyfin;
  final MediaItem artist;

  @override
  State<PhoneArtist> createState() => _PhoneArtistState();
}

class _PhoneArtistState extends State<PhoneArtist> with ReloadOnSave {
  @override
  void reloadSaved() => _load();

  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _artist = widget.artist;
  List<MediaItem> _albums = const [], _songs = const [], _others = const [];
  List<MediaItem> get _appearsOn {
    final own = {for (final a in _albums) a.id};
    return [
      for (final a in _others)
        if (!own.contains(a.id)) a,
    ];
  }

  List<MediaItem> _top = const []; // your most played, up to 20

  /// An admin: Settings opens the desktop's Library rows (Images, …).
  bool _library = false, _menu = false;
  final _scroll = ScrollController();

  /// Inside the page's [PanelHost]: sheets opened from here are panels.
  final _body = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
    canEditLibrary(_jf).then((ok) {
      if (ok && mounted) setState(() => _library = true);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Settings up, with the page back at its top: the picture shows above.
  void _openMenu() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _menu = true);
  }

  void _closeMenu() => setState(() => _menu = false);

  Future<void> _load() async {
    final id = widget.artist.id;
    // Each part by itself: one that fails leaves the others.
    Future<void> part<T>(Future<T> asked, void Function(T) show) async {
      try {
        final got = await asked;
        if (mounted) setState(() => show(got));
      } on Object {
        // Keep what we have; the page still shows the artist.
      }
    }

    await Future.wait([
      part(_jf.item(id), (a) => _artist = a),
      part(_jf.artistAlbums(id), (a) => _albums = a),
      part(_jf.artistSongs(id), (s) => _songs = s),
      part(_jf.appearsOn(id), (a) => _others = a),
      part(_jf.artistTopSongs(id, limit: 20), (t) => _top = t),
    ]);
  }

  Future<void> _play({bool shuffle = false}) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null || _songs.isEmpty) return;
    await music.play(
      _jf,
      shuffle ? (List.of(_songs)..shuffle(math.Random())) : _songs,
      wait: false,
    );
    if (mounted) openPhoneNowPlaying(context, music);
  }

  /// A top song: your top songs from it on, the rest of the 20 queued.
  Future<void> _playTop(int i) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    await music.play(_jf, _top, start: i, wait: false);
    if (mounted) openPhoneNowPlaying(context, music);
  }

  Future<void> _favourite() => toggleFavourite(_jf, _artist, () {
    if (mounted) setState(() {});
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final artist = _artist;
    final top = MediaQuery.paddingOf(context).top;
    final tint = blurHashColour(artist.artBlurHash);
    final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
    final cover = artist.cover;
    String count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
    final screen = MediaQuery.sizeOf(context).height;
    // The picture's bottom edge: Settings rises to it (as an album's).
    final pictureBottom =
        math.max(0.0, top - 11) + MediaQuery.sizeOf(context).width;
    // Back closes Settings first.
    return PopScope(
      canPop: !_menu,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closeMenu();
      },
      // Its panels (Images, Edit details) rise from the picture's edge.
      child: PanelHost(
        covered: _menu,
        top: pictureBottom,
        ground: base,
        child: Scaffold(
          key: _body,
          backgroundColor: base,
          body: Stack(
            children: [
              ListView(
                controller: _scroll,
                // Settings open: the page behind stays put.
                physics: _menu ? const NeverScrollableScrollPhysics() : null,
                padding: EdgeInsets.only(bottom: phoneBottomRoom(context)),
                children: [
                  // The page's colour behind the clock and camera; the picture
                  // in from the sides and under the camera as an album's cover.
                  SizedBox(height: math.max(0.0, top - 11) + 2 * phoneArtSide),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: phoneArtSide,
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) => SizedBox.square(
                        dimension: box.maxWidth,
                        child: cover == null
                            ? ProfileTone(name: artist.name)
                            : HonuImage(
                                url: _jf.imageUrl(cover, maxWidth: 1200),
                                headers: _jf.headers,
                                width: 1200,
                                blurHash: artist.artBlurHash,
                              ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          artist.name,
                          style: HonuPhoneText.title.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          HonuText.label(
                            [
                              'Artist',
                              if (_albums.isNotEmpty)
                                count(_albums.length, 'album'),
                              if (_songs.isNotEmpty)
                                count(_songs.length, 'song'),
                            ].join(' · '),
                          ),
                          style: HonuPhoneText.meta.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Your most played songs by them, in the queue's rows.
                  if (_top.isNotEmpty) ...[
                    PhoneHeading('Top songs'),
                    ListenableBuilder(
                      // Rebuilt as songs play (the playing one's bars).
                      listenable: Listenable.merge([
                        devices,
                        HonuServices.maybeOf(context)?.music,
                      ]),
                      builder: (context, _) {
                        final music = HonuServices.maybeOf(context)?.music;
                        final now = topSongPlaying(music);
                        return TopSongsPager(
                          count: _top.length,
                          rowHeight: 60,
                          dotsInset: 24,
                          row: (i) {
                            final song = _top[i];
                            void menu() => showPhoneSongMenu(
                              context,
                              _jf,
                              song,
                              onPlayNow: () => _playTop(i),
                            );
                            return OfflineDim(
                              jellyfin: _jf,
                              item: song,
                              // No swipe to queue here: the songs' pages
                              // swipe sideways.
                              child: PhoneRowLine(
                                child: PhoneQueueRow(
                                  track: song,
                                  jf: _jf,
                                  number: i + 1,
                                  playing: now.song?.id == song.id,
                                  accent: artAccent(
                                    context,
                                    blurHashColour(now.song?.artBlurHash),
                                  ),
                                  paused: now.paused,
                                  subtitle:
                                      song.album, // the artist is the page's
                                  onTap: () => _playTop(i),
                                  onHold: menu,
                                  onMore: menu,
                                  actions: addToQueueAction(context, _jf, song),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                  for (final (title, row) in [
                    ('Albums', _albums),
                    // Other artists' albums they're on (Play covers these
                    // songs too).
                    ('Appears on', _appearsOn),
                  ])
                    if (row.isNotEmpty) ...[
                      PhoneHeading(title),
                      SizedBox(
                        height: 120 + textRoom(context, 42 + phoneTitleLine),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          itemCount: row.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, i) => PhoneMusicTile(
                            jellyfin: _jf,
                            item: row[i],
                            width: 112,
                            onTap: () => openPhoneAlbum(context, _jf, row[i]),
                            onHold: () =>
                                showPhoneAlbumMenu(context, _jf, row[i]),
                          ),
                        ),
                      ),
                    ],
                ],
              ),
              PhoneClockShade(ground: base),
              Positioned(
                left: 24,
                right: 24,
                bottom: phoneFloor(context),
                child: LayoutBuilder(
                  builder: (context, box) => PhonePod(
                    width: box.maxWidth,
                    nest: true,
                    pod: HonuPod(
                      tint: tint,
                      circle: PodCircleButton(
                        icon: HonuIcons.play,
                        semanticLabel: 'Play',
                        // Your top songs and Now Playing; all their songs if
                        // you haven't played any.
                        onPressed: () => _top.isEmpty ? _play() : _playTop(0),
                      ),
                      // The count centred in the pill, whatever buttons
                      // are either side of it.
                      content: Stack(
                        alignment: Alignment.center,
                        children: [
                          Row(
                            spacing: 8,
                            children: [
                              PodButton(
                                icon: HonuIcons.shuffle,
                                semanticLabel: 'Shuffle',
                                onPressed: () => _play(shuffle: true),
                              ),
                              PodButton(
                                icon: HonuIcons.heart,
                                semanticLabel: artist.isFavorite
                                    ? 'Remove from favourites'
                                    : 'Add to favourites',
                                selected: artist.isFavorite,
                                onPressed: _favourite,
                              ),
                              const Spacer(),
                              if (_library)
                                PodButton(
                                  icon: HonuIcons.settings,
                                  semanticLabel: 'Options',
                                  selected: _menu,
                                  onPressed: _menu ? _closeMenu : _openMenu,
                                ),
                            ],
                          ),
                          IgnorePointer(
                            child: Text(
                              HonuText.label(
                                _songs.isEmpty
                                    ? ''
                                    : count(_songs.length, 'song'),
                              ),
                              maxLines: 1,
                              style: podLabel(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Settings: up from the bottom to the picture's edge, as an
              // album's, in the page's colour.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: _menu ? pictureBottom : screen,
                height: screen - pictureBottom,
                child: !_library
                    ? const SizedBox()
                    : ColoredBox(
                        color: base,
                        child: PhoneSettingsPanel(
                          eyebrow: artist.name,
                          title: 'Options',
                          rows: libraryRows(
                            _body.currentContext ?? context,
                            _jf,
                            artist,
                            changed: _load,
                          ),
                          onBack: _closeMenu,
                          onClose: _closeMenu,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
