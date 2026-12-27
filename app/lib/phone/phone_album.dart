// An album or playlist on a phone (Figma M08): laid out as Now Playing
// (M07 C) is, so opening one and playing it don't jump: the album's colour
// behind the clock, the square cover below, then its name, artist · year,
// and the songs in the queue's rows. The TV's pod in the album's colour:
// play in the circle; favourite, songs · minutes (scrolling when cut off)
// and download in the pill, then Settings (admins on albums; a playlist's own menu, Figma M22i).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/layout.dart' show phoneWindow;
import '../features/open_page.dart';
import '../features/playback/play.dart';

import '../ui/plastic.dart';
import '../ui/reload_on_save.dart';
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/music.dart';
import '../features/library/edit_item.dart' show canEditLibrary, libraryRows;
import '../features/music/playlist_makers.dart';
import '../features/music/add_to_playlist.dart';
import '../features/music/album_page.dart' show MusicEqualiser, songFormats;
import '../features/music/cover_tint.dart';
import '../features/onboarding/services.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/sheet.dart' show PanelHost;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_artist.dart';
import 'phone_downloads.dart';
import 'phone_now_playing.dart';
import 'phone_playlist_settings.dart';
import 'phone_settings_panel.dart';
import 'phone_song_menu.dart';
import 'phone_sort_sheet.dart';
import 'phone_ui.dart';

void openPhoneAlbum(BuildContext context, Jellyfin jf, MediaItem album) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => itemPage(jf, album)));

class PhoneAlbum extends StatefulWidget {
  const PhoneAlbum({super.key, required this.jellyfin, required this.album});
  final Jellyfin jellyfin;
  final MediaItem album;

  @override
  State<PhoneAlbum> createState() => _PhoneAlbumState();
}

class _PhoneAlbumState extends State<PhoneAlbum> with ReloadOnSave {
  @override
  void reloadSaved() => _edited();

  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _album = widget.album;
  List<MediaItem>? _tracks;

  /// A playlist you may change: hold a song to drag it, or for its menu
  /// with Remove from playlist.
  PlaylistEdits? _edits;
  ({bool edit, bool own}) _rights = (edit: false, own: false);

  /// Settings in the pod: admins on an album, anyone on a playlist.
  bool get _settings => _library || _album.isPlaylist;

  /// A cover changed in Honu: its new picture's colour (the blur's is old),
  /// as on the desktop's album page.
  Color? _repaint;

  /// An admin: Settings opens the desktop's Library rows (Images, …).
  bool _library = false, _menu = false;
  final _scroll = ScrollController();

  /// Settings up, with the page back at its top: the cover shows above it.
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

  /// Inside the page's [PanelHost]: sheets opened from here are panels.
  final _body = GlobalKey();

  /// Something was saved (a new cover): the album again, and its colour.
  Future<void> _reload() async {
    try {
      final a = await _jf.item(_album.id);
      if (mounted) setState(() => _album = a);
    } on JellyfinException {
      return;
    }
    final t = await repaintedTint(_jf, _album);
    if (mounted && t != null) setState(() => _repaint = t);
  }

  @override
  void initState() {
    super.initState();
    if (!_album.isPlaylist) {
      canEditLibrary(_jf).then((ok) {
        if (ok && mounted) setState(() => _library = true);
      });
    }
    // Saved songs show at once (the server's full list follows).
    if (_saved() case final saved when saved.isNotEmpty) _tracks = saved;
    repaintedTint(
      _jf,
      _album,
    ).then((t) => mounted && t != null ? setState(() => _repaint = t) : null);
    if (_album.isPlaylist) {
      _jf.playlistRights(_album.id).then((r) {
        if (!mounted) return;
        setState(() {
          _rights = r;
          if (r.edit) {
            _edits = PlaylistEdits(_jf, _album, reload: _loadTracks);
          }
        });
      }, onError: (_) {});
    }
    _loadTracks();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// A playlist edited or songs added: its name, cover and songs again.
  void _edited() {
    _loadTracks();
    _reload();
  }

  void _loadTracks() {
    _jf
        .tracks(_album)
        .then(
          (t) => mounted ? setState(() => _tracks = t) : null,
          // No server: its songs saved on this phone, in order.
          onError: (_) => mounted ? setState(() => _tracks = _saved()) : null,
        );
  }

  List<MediaItem> _saved() =>
      _album.isPlaylist
            // A playlist downloaded from its page: its songs, as they came.
            ? [
                for (final d in downloads.all.reversed)
                  if (d.done &&
                      Downloads.playlistsOf(d.item)
                          .any((p) => p['Id'] == _album.id))
                    d.item,
              ]
            : [
                for (final d in downloads.all)
                  if (d.done && d.item.albumId == _album.id) d.item,
              ]
        ..sort(
          (a, b) => ((a.parentIndexNumber ?? 0) * 1000 + (a.indexNumber ?? 0))
              .compareTo(
                (b.parentIndexNumber ?? 0) * 1000 + (b.indexNumber ?? 0),
              ),
        );

  MusicPlayer? get _music => HonuServices.maybeOf(context)?.music;

  void _songMenu(int i) {
    final tracks = _tracks;
    if (tracks == null || i >= tracks.length) return;
    final edits = _edits;
    showPhoneSongMenu(
      // From inside the page, so what it opens (Add to playlist) takes the
      // page's colour.
      _body.currentContext ?? context,
      _jf,
      tracks[i],
      onPlayNow: () => _play(i),
      hereAlbumId: _album.id,
      onRemoveFromPlaylist: edits == null
          ? null
          : () => setState(() => _tracks = edits.remove(_tracks!, i)),
    );
  }

  Future<void> _play([int start = 0, bool shuffle = false]) async {
    final music = _music, tracks = _tracks;
    if (music == null || tracks == null || tracks.isEmpty) return;
    await music.play(
      _jf,
      shuffle ? (List.of(tracks)..shuffle(math.Random())) : tracks,
      start: start,
      from: _album,
      wait: false,
    );
    if (mounted) openPhoneNowPlaying(context, music);
  }

  Future<void> _favourite() => toggleFavourite(_jf, _album, () {
    if (mounted) setState(() {});
  });

  Widget _cover(BuildContext context) => switch (_album.cover) {
    final cover? => HonuImage(
      url: _jf.imageUrl(cover, maxWidth: phoneArtPixels),
      headers: _jf.headers,
      width: phoneArtPixels,
      blurHash: _album.artBlurHash,
    ),
    null => ColoredBox(
      color:
          _repaint ??
          blurHashColour(_album.artBlurHash) ??
          context.colors.surfaceGlass,
    ),
  };

  @override
  Widget build(BuildContext context) =>
      PhoneArtPage(art: _cover(context), builder: _page);

  Widget _page(BuildContext context) {
    final c = context.colors;
    final album = _album;
    final tracks = _tracks ?? const <MediaItem>[];
    // The album's colour (as the desktop's): the pod, and the page's
    // ground, as Now Playing's.
    final tint = _repaint ?? blurHashColour(album.artBlurHash);
    final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
    final total = tracks.fold(Duration.zero, (t, s) => t + s.runtime);
    // The pod has the count; the minutes and an album's format (FLAC) are
    // under its name.
    final songs = tracks.isEmpty
        ? ''
        : '${tracks.length} ${tracks.length == 1 ? 'song' : 'songs'}';
    final about = [
      if (tracks.isNotEmpty) shortLength(total),
      if (tracks.isNotEmpty && !album.isPlaylist) ?songFormats(tracks),
    ];
    final music = _music;
    // The pod and the gap under it: centred things sit above it.
    final podSpace = phoneFloor(context) + phonePodHeight(context);
    final screen = MediaQuery.sizeOf(context).height;
    // Settings rises to the cover's bottom edge (as to a film's art).
    final coverBottom = PhoneCoverHead.bottom(context);
    // Back closes Settings first; sheets opened over it take its colour.
    return PhoneTint(
      tint: tint,
      child: PopScope(
        canPop: !_menu,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _menu = false);
        },
        // Its panels (Images, Edit details) rise from the cover's edge.
        child: PanelHost(
          covered: _menu,
          top: coverBottom,
          ground: base,
          child: Scaffold(
            key: _body,
            backgroundColor: base,
            body: Stack(
              children: [
                HoldOrDrag(
                  onHold: _songMenu,
                  builder: (start, end) => CustomScrollView(
                    controller: _scroll,
                    // Settings open: the page behind stays put.
                    physics: _menu
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    slivers: [
                      SliverList.list(
                        children: [
                          PhoneCoverHead(
                            cover: _cover(context),
                            below: 12,
                            about: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Text(
                                  album.name,
                                  style: HonuPhoneText.title.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                                // The artist's name opens their page (a
                                // playlist has none: no empty line).
                                // A playlist: who made it, in the
                                // artist's place; it lists everyone who
                                // may edit it.
                                if (album.isPlaylist)
                                  PlaylistMakersBuilder(
                                    jellyfin: _jf,
                                    item: album,
                                    builder: (context, makers) =>
                                        makers == null && about.isEmpty
                                        ? const SizedBox.shrink()
                                        : GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: makers == null
                                                ? null
                                                : () => showPlaylistMakers(
                                                    context,
                                                    album,
                                                    makers,
                                                  ),
                                            child: Text(
                                              HonuText.label(
                                                [
                                                  ?makers?.line,
                                                  ...about,
                                                ].join(' · '),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: HonuPhoneText.meta
                                                  .copyWith(
                                                    color: c.textSecondary,
                                                  ),
                                            ),
                                          ),
                                  )
                                else if (album.artist != null ||
                                    album.year != null ||
                                    about.isNotEmpty)
                                  PhoneTap(
                                    label: [
                                      ?album.artist,
                                      if (album.year != null) '${album.year}',
                                      ...about,
                                    ].join(', '),
                                    onTap: () =>
                                        openPhoneArtistOf(context, _jf, album),
                                    child: Text(
                                      HonuText.label(
                                        [
                                          ?album.artist,
                                          if (album.year != null)
                                            '${album.year}',
                                          ...about,
                                        ].join(' · '),
                                      ),
                                      style: HonuPhoneText.meta.copyWith(
                                        color: c.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_tracks == null)
                        // Songs on their way: the equaliser in the album's colour,
                        // centred between its name and the pod.
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: podSpace),
                            child: Center(
                              child: PhoneLoading(
                                color: artAccent(context, tint),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          // An empty playlist's prompt keeps clear of the pod.
                          padding: EdgeInsets.only(
                            bottom: tracks.isEmpty && _edits != null
                                ? 0
                                : phoneBottomRoom(context),
                          ),
                          // The song playing here, or on the device with the
                          // music (as the mini player shows it): its equaliser.
                          sliver: ListenableBuilder(
                            listenable: Listenable.merge([
                              ?music?.changes, // not its clock
                              devices,
                              downloads,
                            ]),
                            builder: (context, _) {
                              final here = music != null && music.active;
                              final other = here ? null : devices.elsewhere;
                              final playingId = here
                                  ? music.current?.id
                                  : other?.playing?.id;
                              final paused = here
                                  ? !music.playing
                                  : other?.paused ?? true;
                              final edits = _edits;
                              Widget song(int i) => PhoneSwipeToQueue(
                                jf: _jf,
                                track: tracks[i],
                                color: artAccent(context, tint),
                                line: i != tracks.length - 1,
                                child: _Song(
                                  track: tracks[i],
                                  index: i,
                                  playing: playingId == tracks[i].id,
                                  paused: paused,
                                  // The art's hue at sage's brightness: it shows
                                  // on the album's ground as sage does.
                                  accent: artAccent(context, tint),
                                  saved: downloads.of(tracks[i].id),
                                  onTap: () => _play(i),
                                  onMore: () => _songMenu(i),
                                  queueWith: _jf,
                                  playlist: _album.isPlaylist,
                                  // Editable: the drag's hold opens it.
                                  onHold: edits == null
                                      ? () => _songMenu(i)
                                      : null,
                                ),
                              );
                              if (tracks.isEmpty && edits != null) {
                                // Centred between the name and the pod; a tap
                                // anywhere there goes to Albums.
                                return SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => AddSongsPrompt.go(context),
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        bottom: podSpace,
                                      ),
                                      child: Center(
                                        child: AddSongsPrompt(
                                          accent: artAccent(context, tint),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }
                              if (edits == null) {
                                return SliverToBoxAdapter(
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < tracks.length; i++)
                                        song(i),
                                    ],
                                  ),
                                );
                              }
                              return SliverReorderableList(
                                itemCount: tracks.length,
                                onReorderStart: start,
                                onReorderEnd: end,
                                onReorderItem: (from, to) => setState(
                                  () => _tracks = edits.move(tracks, from, to),
                                ),
                                proxyDecorator: (child, _, _) =>
                                    PlasticPill.soft(
                                      base: c.surfaceFloat,
                                      radius: 14,
                                      child: child,
                                    ),
                                itemBuilder: (_, i) =>
                                    ReorderableDelayedDragStartListener(
                                      key: ValueKey((tracks[i].id, i)),
                                      index: i,
                                      child: song(i),
                                    ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                PhoneClockShade(ground: base),
                Positioned(
                  left: phonePodSide(context),
                  right: phonePodSide(context),
                  bottom: phoneFloor(context),
                  child: LayoutBuilder(
                    builder: (context, box) => PhonePod(
                      width: box.maxWidth,
                      nest: true,
                      pod: HonuPod(
                        tint: tint,
                        // Playing from this album or playlist: pause and
                        // play it, as Now Playing does; else play it.
                        circle: ListenableBuilder(
                          listenable: music ?? const AlwaysStoppedAnimation(0),
                          builder: (context, _) {
                            final here =
                                music != null &&
                                music.active &&
                                music.playingFrom?.id == album.id;
                            final pause = here && music.playing;
                            return PodCircleButton(
                              icon: pause ? HonuIcons.pause : HonuIcons.play,
                              semanticLabel: pause ? 'Pause' : 'Play',
                              onPressed: here ? music.toggle : _play,
                            );
                          },
                        ),
                        content: Row(
                          spacing: 8,
                          children: [
                            // As the desktop's: shuffle, then favourite.
                            PodButton(
                              icon: HonuIcons.shuffle,
                              semanticLabel: 'Shuffle',
                              onPressed: () => _play(0, true),
                            ),
                            PodButton(
                              icon: HonuIcons.heart,
                              semanticLabel: album.isFavorite
                                  ? 'Remove from favourites'
                                  : 'Add to favourites',
                              selected: album.isFavorite,
                              onPressed: _favourite,
                            ),
                            Expanded(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    HonuText.label(songs),
                                    maxLines: 1,
                                    style: podLabel(context),
                                  ),
                                ),
                              ),
                            ),
                            if (!phoneWindow)
                              PhoneDownloadButton(
                                jellyfin: _jf,
                                items: tracks,
                                from: _album,
                              ),
                            if (_settings)
                              PodButton(
                                icon: HonuIcons.settings,
                                semanticLabel: 'Options',
                                selected: _menu,
                                onPressed: () => _menu
                                    ? setState(() => _menu = false)
                                    : _openMenu(),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Settings: up from the bottom to the cover's edge, as a film's.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  left: 0,
                  right: 0,
                  top: _menu ? coverBottom : screen,
                  height: screen - coverBottom,
                  child: !_settings
                      ? const SizedBox()
                      : BlockSemantics(
                          blocking: _menu,
                          child: ColoredBox(
                            color: base,
                            child: PhoneSettingsPanel(
                              eyebrow: album.title,
                              title: 'Options',
                              rows: album.isPlaylist
                                  ? playlistRows(
                                      _body.currentContext ?? context,
                                      _jf,
                                      album,
                                      rights: _rights,
                                      songs: tracks,
                                      close: () =>
                                          setState(() => _menu = false),
                                      deleted: () {
                                        if (mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                    )
                                  : libraryRows(
                                      _body.currentContext ?? context,
                                      _jf,
                                      album,
                                      changed: _reload,
                                    ),
                              onBack: () => setState(() => _menu = false),
                              onClose: () => setState(() => _menu = false),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An album's song: its number, or the equaliser while it plays; the name;
/// the time. A playlist's (Figma M22e) is the queue's row: its art, with its
/// artist under the name.
class _Song extends StatelessWidget {
  const _Song({
    required this.track,
    required this.index,
    required this.onTap,
    required this.onMore,
    required this.queueWith,
    this.onHold,
    this.playlist = false,
    this.playing = false,
    this.paused = false,
    this.accent,
    this.saved,
  });
  final MediaItem track;
  final int index;
  final VoidCallback onTap;

  /// Its menu, from ⋯ (and from holding it, [onHold], where a hold doesn't
  /// lift the row to move it).
  final VoidCallback onMore;
  final Jellyfin queueWith;
  final VoidCallback? onHold;

  final bool playlist, playing, paused;
  final Color? accent;

  final Download? saved;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final actions = addToQueueAction(context, queueWith, track);
    if (playlist) {
      return PhoneQueueRow(
        track: track,
        jf: queueWith,
        onTap: onTap,
        onMore: onMore,
        onHold: onHold,
        actions: actions,
        playing: playing,
        paused: paused,
        accent: accent,
        quiet: c.textSecondary,
        saved: saved,
      );
    }
    final bars = MusicEqualiser(
      moving: !paused,
      color: accent ?? c.accentSage,
      fps: 30,
    );
    return PhoneTap(
      label: spokenSong(track, playing: playing, paused: paused),
      onTap: onTap,
      onHold: onHold,
      actions: {if (onHold == null) 'More options': onMore, ...actions},
      child: SizedBox(
        height: math.max(52, textRoom(context, 28)),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 20,
              child: playing
                  ? bars
                  : Text(
                      '${track.indexNumber ?? index + 1}',
                      textAlign: TextAlign.center,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
            ),
            Expanded(
              child: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (playing ? HonuPhoneText.bodyMedium : HonuPhoneText.body)
                    .copyWith(color: c.textPrimary),
              ),
            ),
            if (saved case final d?) PhoneSaved(d, accent: accent),
            PhoneSongEnd(
              length: track.runtime,
              color: c.textSecondary,
              onMore: onMore,
            ),
          ],
        ),
      ),
    );
  }
}

/// An album's or artist's top: the page's colour behind the clock and
/// camera, its cover in from the sides and under the camera as Now
/// Playing's, and its name under it where Now Playing has the song's. On an
/// iPad the cover runs to the edges; with the art beside the page
/// ([PhoneArtPage]) only the name is here.
class PhoneCoverHead extends StatelessWidget {
  const PhoneCoverHead({
    super.key,
    required this.cover,
    required this.about,
    this.below = 0,
  });
  final Widget cover;
  final Widget about;

  /// Room under the name.
  final double below;

  static double _above(BuildContext context) =>
      math.max(0.0, MediaQuery.paddingOf(context).top - 11) + 2 * phoneArtSide;

  /// The cover's bottom edge (beside it: under the clock).
  static double bottom(BuildContext context) =>
      PhoneArtPage.beside(context) != null
      ? MediaQuery.paddingOf(context).top + 8
      : phoneWide(context)
      // A cover shows whole: its lettering often runs to its edges.
      ? PhoneArtPage.topArt(context, under: 320)
      : phoneWindow // no camera to keep clear of: to the window's edges
      ? MediaQuery.sizeOf(context).width
      : _above(context) + MediaQuery.sizeOf(context).width - 2 * phoneArtSide;

  @override
  Widget build(BuildContext context) {
    final beside = PhoneArtPage.beside(context) != null;
    final wide = phoneWide(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (beside)
          SizedBox(height: bottom(context))
        else if (wide || phoneWindow)
          SizedBox(height: bottom(context), child: cover)
        else ...[
          SizedBox(height: _above(context)),
          Center(
            child: SizedBox.square(
              dimension: bottom(context) - _above(context),
              child: cover,
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            wide || beside ? 24 : 14,
            24,
            wide || beside ? below + 8 : below,
          ),
          child: about,
        ),
      ],
    );
  }
}
