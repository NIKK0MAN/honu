// An artist (Figma 10c): their picture fills the left half; on the right,
// their album and song counts, name, your top songs by them, albums and the albums they appear on;
// the pod plays all their
// songs, shuffles them, or adds the artist to favourites.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../open_page.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../ui/nav.dart';
import '../../ui/blurhash.dart';
import '../../ui/back_to_top.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/media.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../library/edit_item.dart';
import '../onboarding/services.dart';
import 'album_menu.dart';
import 'album_page.dart';
import 'song_menu.dart';
import 'top_songs.dart';

class ArtistPage extends StatefulWidget {
  const ArtistPage({super.key, required this.jellyfin, required this.artist});

  final Jellyfin jellyfin;
  final MediaItem artist;

  @override
  State<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<ArtistPage> with LibraryMenu<ArtistPage> {
  bool _overArt = false; // the back button shows (desktop)
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _artist = widget.artist;
  List<MediaItem> _albums = const [];
  List<MediaItem> _songs = const [];
  List<MediaItem> _appearsOn = const [];
  List<MediaItem> _top = const []; // your most played, up to 20
  final _topNodes = List.generate(20, (_) => FocusNode());
  final _scroll = ScrollController();
  final _playNode = FocusNode();
  final _firstAlbum = FocusNode(); // Up / Down from the pod lands here
  bool _landed = false;

  @override
  void dispose() {
    refreshPages.removeListener(_load);
    _scroll.dispose();
    _playNode.dispose();
    _firstAlbum.dispose();
    for (final n in _topNodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    initLibrary(_jf);
    _load();
    refreshPages.addListener(_load);
  }

  Future<void> _load() async {
    try {
      final (artist, albums, songs, appearsOn, top) = await (
        _jf.item(widget.artist.id),
        _jf.artistAlbums(widget.artist.id),
        _jf.artistSongs(widget.artist.id),
        _jf.appearsOn(widget.artist.id),
        _jf.artistTopSongs(widget.artist.id, limit: _topNodes.length),
      ).wait;
      if (mounted) {
        setState(() {
          _artist = artist;
          _albums = albums;
          _songs = songs;
          _top = top;
          final own = {for (final a in albums) a.id};
          _appearsOn = [
            for (final a in appearsOn)
              if (!own.contains(a.id)) a,
          ];
        });
        // Opening the page lands on the first album once it's there (Play
        // holds focus until then).
        if (!_landed && albums.isNotEmpty) {
          _landed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _playNode.hasFocus) _landing.requestFocus();
          });
        }
      }
    } on Object {
      // Keep what we have; the page still shows the artist.
    }
  }

  void _play({bool shuffle = false}) {
    if (_songs.isEmpty) return;
    HonuServices.maybeOf(context)?.music?.play(
      _jf,
      shuffle ? (List.of(_songs)..shuffle(math.Random())) : _songs,
    );
  }

  /// Where the page lands, and Up/Down from the pod: the first top song,
  /// or the first album without them.
  FocusNode get _landing => _top.isNotEmpty ? _topNodes.first : _firstAlbum;

  /// A top song: your top songs from it on, the rest of the 20 queued.
  /// Plays the top songs from [i] and opens Now Playing on it.
  void _playTop(int i) {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    music.play(_jf, _top, start: i);
    final song = _top[i];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => nowPlayingPage(music, jellyfin: _jf, song: song),
      ),
    );
  }

  /// Your most played songs by them, in the queue's rows.
  List<Widget> _topSongs(HonuColors c) {
    final music = HonuServices.maybeOf(context)?.music;
    final now = topSongPlaying(music);
    return [
      Text(
        HonuText.label('Top songs'),
        style: HonuText.labelStyle.copyWith(color: c.textTertiary),
      ),
      const SizedBox(height: 8),
      // The rows' highlight reaches 16 past each margin, so their art and
      // times stay on the margins; the dots stay on it too.
      LayoutBuilder(
        builder: (context, box) => OverflowBox(
          fit: OverflowBoxFit.deferToChild,
          maxWidth: box.maxWidth + 32,
          minWidth: box.maxWidth + 32,
          child: TopSongsPager(
            count: _top.length,
            rowHeight: TrackRow.tallHeight,
            focusNodes: _topNodes,
            dot: 8,
            dotsInset: 16,
            row: (i) {
              final song = _top[i];
              return TrackRow(
                focusNode: _topNodes[i],
                songId: song.id,
                number: i + 1,
                title: song.name,
                length: song.runtime,
                playing: now.song?.id == song.id,
                paused: now.paused,
                accent: artAccent(
                  context,
                  blurHashColour(now.song?.artBlurHash),
                ),
                numbered: true,
                cover: song.cover == null
                    ? null
                    : HonuImage(
                        url: _jf.imageUrl(song.cover!, maxWidth: 120),
                        headers: _jf.headers,
                        width: 120,
                        blurHash: song.artBlurHash,
                      ),
                // The artist is the page's; every row two lines tall.
                subtitle: song.album ?? '',
                onSelect: () => _playTop(i),
                onMenu: () {
                  if (music != null) {
                    showSongMenu(
                      context,
                      _jf,
                      music,
                      song,
                      onPlayNow: () => _playTop(i),
                    );
                  }
                },
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 40),
    ];
  }

  // Beside the art, the page takes its colour.
  @override
  Widget build(BuildContext context) =>
      ArtGround(tint: blurHashColour(_artist.artBlurHash), builder: _page);

  Widget _page(BuildContext context) {
    final c = context.colors;
    final artist = _artist;
    final cover = artist.cover;
    String count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
    return libraryHost(
      _jf,
      _artist,
      _load,
      page: PodPage(
        lane: HonuServices.maybeOf(context)?.lane,
        mode: libraryOpen ? LaneMode.hidden : LaneMode.nested,
        child: BackToTop(
          controller: _scroll,
          top: _playNode,
          child: PodJump(
            play: _playNode,
            child: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: artSide(context),
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _overArt = true),
                      onExit: (_) => setState(() => _overArt = false),
                      child: cover == null
                          ? ProfileTone(name: artist.name)
                          : HonuImage(
                              url: _jf.fullImageUrl(cover), // full quality
                              headers: _jf.headers,
                              width: null,
                              blurHash: artist.blurHash(cover),
                              missing: ProfileTone(name: artist.name),
                            ),
                    ),
                  ),
                  Positioned(
                    left: backLeft,
                    top: 60,
                    child: HoverReveal(
                      shown: _overArt,
                      child: HonuIconButton(
                        icon: HonuIcons.back,
                        // Takes the art's colour, as the pod does.
                        tint: blurHashColour(_artist.artBlurHash),
                        semanticLabel: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                  Positioned(
                    left: besideArt(context),
                    right: podRight(context),
                    top: HonuSpace.besideBack,
                    bottom: podTopFromBottom + 40,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                          style: HonuText.labelStyle.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FittedTitle(artist.name, color: c.textPrimary),
                        const SizedBox(height: 40),
                        Expanded(
                          // 22 wider on the left (and padded back), so the top
                          // songs' highlight isn't clipped at the margin.
                          child: LayoutBuilder(
                            builder: (context, box) => OverflowBox(
                              alignment: Alignment.centerRight,
                              minWidth: box.maxWidth + 22,
                              maxWidth: box.maxWidth + 22,
                              child: SingleChildScrollView(
                                controller: _scroll,
                                // Clipped, so albums scroll under the name, not over
                                // it; the padding leaves room for the focus ring, and
                                // on the right for the scrollbar's own lane.
                                padding: const EdgeInsets.fromLTRB(
                                  22,
                                  6,
                                  28,
                                  6,
                                ),
                                child: Column(
                                  // Full width even with one album, so the scrollbar sits at
                                  // the panel's edge, not against the album.
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    // Rebuilt as songs play (the playing one's
                                    // bars).
                                    if (_top.isNotEmpty)
                                      ListenableBuilder(
                                        listenable: Listenable.merge([
                                          devices,
                                          HonuServices.maybeOf(context)?.music,
                                        ]),
                                        builder: (context, _) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: _topSongs(c),
                                        ),
                                      ),
                                    for (final (title, albums) in [
                                      ('Albums', _albums),
                                      // Other artists' albums they're on (Play covers
                                      // these songs too).
                                      ('Appears on', _appearsOn),
                                    ])
                                      if (albums.isNotEmpty) ...[
                                        Text(
                                          HonuText.label(title),
                                          style: HonuText.labelStyle.copyWith(
                                            color: c.textTertiary,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        // As many as fit, filling the row, so
                                        // the last one ends under the times.
                                        LayoutBuilder(
                                          builder: (context, box) {
                                            final n =
                                                ((box.maxWidth + 16) ~/ 156)
                                                    .clamp(1, 99);
                                            final w =
                                                (box.maxWidth - 16 * (n - 1)) /
                                                n;
                                            return Wrap(
                                              spacing: 16,
                                              runSpacing: 24,
                                              children: [
                                                for (final a in albums)
                                                  _album(
                                                    a,
                                                    w.floorToDouble(),
                                                    c,
                                                    a ==
                                                            [
                                                              ..._albums,
                                                              ..._appearsOn,
                                                            ].first
                                                        ? _firstAlbum
                                                        : null,
                                                  ),
                                              ],
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 40),
                                      ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: podRight(context),
                    bottom: 50,
                    // Up or Down from the pod: the first top song (or album), not the nearest.
                    child: Actions(
                      actions: {
                        DirectionalFocusIntent:
                            CallbackAction<DirectionalFocusIntent>(
                              onInvoke: (i) {
                                final d = i.direction;
                                if (d == TraversalDirection.left ||
                                    d == TraversalDirection.right) {
                                  // Along the pod only (albums scrolled out of
                                  // sight sit at its height).
                                  moveAlongPod(d);
                                } else if (_landing.context?.mounted ?? false) {
                                  _landing.requestFocus();
                                } else {
                                  FocusManager.instance.primaryFocus
                                      ?.focusInDirection(d);
                                }
                                return null;
                              },
                            ),
                      },
                      child: HonuPod(
                        // Admins: Settings opens the Library panel (D12, C01).
                        tint: blurHashColour(_artist.artBlurHash),
                        circle: PodCircleButton(
                          icon: HonuIcons.play,
                          semanticLabel: 'Play',
                          autofocus: true,
                          focusNode: _playNode,
                          // Your top songs and Now Playing; all their songs
                          // if you haven't played any.
                          onPressed: () => _top.isEmpty ? _play() : _playTop(0),
                        ),
                        content: Row(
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
                              onPressed: () async {
                                try {
                                  await _jf.setFavorite(
                                    artist.id,
                                    !artist.isFavorite,
                                  );
                                } on Object {
                                  return;
                                }
                                _load();
                              },
                            ),
                            Expanded(
                              child: Center(
                                child: Text(
                                  HonuText.label(
                                    _songs.isEmpty
                                        ? ''
                                        : count(_songs.length, 'song'),
                                  ),
                                  style: HonuText.labelStyle.copyWith(
                                    color: c.textOnPlastic,
                                  ),
                                ),
                              ),
                            ),
                            librarySettingsButton() ??
                                const SizedBox(width: 52),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _album(MediaItem a, double width, HonuColors c, FocusNode? node) =>
      AlbumMenu(
        jellyfin: _jf,
        album: a,
        child: HonuAlbum(
          focusNode: node,
          width: width,
          slideDisc: false,
          title: a.name,
          subtitle: a.year?.toString(),
          art: a.cover == null
              ? ColoredBox(color: c.surfaceGlass)
              : HonuImage(
                  url: _jf.imageUrl(a.cover!, maxWidth: 300),
                  headers: _jf.headers,
                  width: 300,
                  blurHash: a.blurHash(a.cover),
                ),
          onSelect: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => itemPage(_jf, a))),
        ),
      );
}
