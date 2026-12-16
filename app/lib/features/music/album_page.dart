// Album or playlist (Figma 10b) and Now Playing (Figma 11) share one
// layout (PRD MU-2): the art fills the left half, the info and songs are on
// the right, and the pod sits bottom-right. Album / Queue tabs (bumpers
// switch them) show what's playing from any album; while this album plays
// the page is Now Playing and the pod becomes the player. X on a song opens
// its menu (play next, add to queue, favourite).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../core/playback/remote_music.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/focusable.dart';
import '../../ui/glass.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/message.dart';
import '../../ui/plastic.dart';
import '../../ui/pod.dart';
import '../../ui/pod_menu.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../library/edit_item.dart';
import '../onboarding/services.dart';
import 'cover_tint.dart';
import 'jam_faces.dart';
import 'artist_page.dart';
import 'playing_on.dart';
import 'song_menu.dart';

class AlbumPage extends StatefulWidget {
  const AlbumPage({
    super.key,
    required this.jellyfin,
    required this.album,
    this.queueOnly = false,
  });

  final Jellyfin jellyfin;

  /// An album or a playlist (with [queueOnly]: what the queue plays from).
  final MediaItem album;

  /// The mini player's page: only the queue, with the playing song's art on
  /// the left, fading to the next song's as the queue moves on.
  final bool queueOnly;

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

enum _Tab { album, queue, lyrics }

const _rowHeight = 64.0, _tallRow = 76.0; // tall: with a second line

class _AlbumPageState extends State<AlbumPage> with LibraryMenu<AlbumPage> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _album = widget.album;
  List<MediaItem> _tracks = const [];
  late _Tab _tab = widget.queueOnly ? _Tab.queue : _Tab.album;

  /// Now Playing follows the music (MU-7): this device's while it plays
  /// here, else another device's, as it moves between them.
  MusicPlayer? get _music {
    final here = HonuServices.maybeOf(context)?.music;
    if (widget.queueOnly &&
        !(here?.active ?? false) &&
        devices.elsewhere != null) {
      return _remote ??= RemoteMusic();
    }
    return here;
  }

  RemoteMusic? _remote;

  void _openAlbum(MediaItem album) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AlbumPage(jellyfin: _jf, album: album),
    ),
  );

  /// Opens [item]'s artist (an album's, or a song's), if it has one.
  VoidCallback? _artistOpener(MediaItem item) {
    final a = item.artistRef;
    if (a == null) return null;
    return () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistPage(
          jellyfin: _jf,
          artist: MediaItem({
            'Id': a.id,
            'Type': 'MusicArtist',
            'Name': a.name,
          }),
        ),
      ),
    );
  }

  final _list = ScrollController();

  /// Where the pointer is while a queue song is dragged.
  final _dragAt = ValueNotifier(Offset.zero);

  // Now Playing's pod menu (Figma 11): shuffle, repeat, instant mix. It
  // grows out of the pod; B or the settings button closes it.
  bool _menuOpen = false;

  // Or the Playing on menu (MU-7), from its own button.
  bool _playingOn = false;
  final _playingOnNode = FocusNode();

  // Or the Volume menu (desktop, PL-14), from its own button.
  bool _volume = false;
  final _volumeNode = FocusNode();

  void _setVolume(bool open) {
    setState(() {
      _menuOpen = open;
      _volume = open;
      _playingOn = false;
    });
    if (!open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _volumeNode.requestFocus();
      });
    }
  }

  void _setPlayingOn(bool open) {
    setState(() {
      _menuOpen = open;
      _playingOn = open;
      _volume = false;
    });
    if (!open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playingOnNode.requestFocus();
      });
    }
  }

  void _devicesChanged() {
    if ((_playingOn || widget.queueOnly) && mounted) setState(() {});
  }

  final _playNode = FocusNode(); // the pod's Play (Y jumps there)
  // The seek bar on the art. TV: reached only by Left from Play, never by
  // passing (Left from a song landed on it).
  late final _seekNode = FocusNode(skipTraversal: !desktopLayout);

  /// Around the pod: on TV the seek bar shows while anything in it is lit.
  final _podArea = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// TV: focus went to a song when the page opened.
  bool _landed = false;

  /// The pointer is over the art (desktop): the seek bar shows.
  bool _overArt = false;

  /// Desktop: the mouse has been still a few seconds. Over the art, the
  /// pointer hides and the back button and seek bar fade until it moves.
  bool _idle = false;
  Timer? _idleTimer;

  void _wake() {
    if (_idle) setState(() => _idle = false);
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _idle = true);
    });
  }

  /// TV: Select on the seek bar starts moving along it (Left, Right);
  /// Select or Back stops.
  bool _scrubbing = false;

  /// The back button: on TV reached only on purpose (Left from the first
  /// tab, Up from the tabs), not by passing it.
  late final _backNode = FocusNode(skipTraversal: !desktopLayout);

  /// The tabs' segments (Album, Queue, Lyrics), to move between them.
  final _tabNodes = {for (final t in _Tab.values) t: FocusNode()};
  final _lyricsNode = FocusNode(); // the lyrics, to scroll them

  void _setMenu(bool open) {
    if (!open && _playingOn) return _setPlayingOn(false);
    if (!open && _volume) return _setVolume(false);
    setState(() => _menuOpen = open);
    if (!open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) libraryButton.requestFocus();
      });
    }
  }

  // This device's player, even when the page shows another device's.
  MusicPlayer get _here => HonuServices.of(context).music!;
  // Shuffle and the rest for the music the page shows (here or on another
  // of your devices).
  List<PodMenuRow> _playingOnRows() => musicMenuRows(
    context,
    music: _here,
    playing: _music,
    onClose: () => _setPlayingOn(false),
  );

  // The playing song's lyrics (Figma 11d), fetched when the song changes.
  String? _lyricsFor;
  List<({Duration? at, String text})> _lyrics = const [];

  void _followLyrics(MediaItem? track) {
    if (track?.id == _lyricsFor) return;
    _lyricsFor = track?.id;
    _lyrics = const [];
    if (track == null) return;
    _jf.lyrics(track.id).then((lines) {
      if (mounted && _lyricsFor == track.id) setState(() => _lyrics = lines);
    });
  }

  String? _followed; // the song the list last moved to

  /// The playing song sits at the top of the list (the album's list stops
  /// when its last songs fill the view; the queue starts with it). Not
  /// while you're moving through the songs.
  bool _inPod = false;

  /// TV: down through the list onto the pod, the list slides back to show
  /// the playing song again (the queue's top; on an album, its song or the
  /// top) instead of resting at its end.
  void _toPod() {
    final now = _podArea.hasFocus;
    if (now == _inPod) return;
    _inPod = now;
    if (now && !desktopLayout) _slideToPlaying();
  }

  /// The playing song (the queue's first) to the top of the list, softly.
  void _slideToPlaying() {
    if (!_list.hasClients) return;
    final current = _music?.current;
    final i = _tab == _Tab.queue || current == null
        ? 0
        : math.max(0, _tracks.indexWhere((t) => t.id == current.id));
    final p = _list.position;
    _list.animateTo(
      (i * (_album.isPlaylist ? _tallRow : _rowHeight)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeInOutCubic,
    );
  }

  void _toCurrent() {
    final current = _music?.current;
    if (!_list.hasClients || current == null) return;
    if (_rowNodes.any((n) => n.hasFocus)) return;
    final i = _tab == _Tab.queue
        ? 0
        : _tracks.indexWhere((t) => t.id == current.id);
    if (i < 0) return;
    final p = _list.position;
    _list.animateTo(
      (i * (_album.isPlaylist ? _tallRow : _rowHeight)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  /// One focus node per song row, so Up from the pod lands on a song. Each
  /// list (Album, Queue) has its own: a node handed from one list's row to
  /// the other's left a stale highlight behind.
  final _nodesFor = {for (final t in _Tab.values) t: <FocusNode>[]};
  Iterable<FocusNode> get _rowNodes => _nodesFor.values.expand((n) => n);
  int? _lastRow;

  FocusNode _rowNode(int i) {
    final nodes = _nodesFor[_tab]!;
    while (nodes.length <= i) {
      nodes.add(FocusNode());
    }
    return nodes[i];
  }

  void _rememberRow() {
    final i = _nodesFor[_tab]!.indexOf(FocusManager.instance.primaryFocus!);
    if (i >= 0) _lastRow = i;
  }

  @override
  void initState() {
    super.initState();
    initLibrary(_jf);
    FocusManager.instance.addListener(_rememberRow);
    devices.addListener(_devicesChanged);
    _podArea.addListener(_toPod);
    if (!widget.queueOnly) {
      _load();
      refreshPages.addListener(_load);
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberRow);
    refreshPages.removeListener(_load);
    for (final n in _rowNodes) {
      n.dispose();
    }
    _list.dispose();
    _dragAt.dispose();
    _idleTimer?.cancel();
    _playingOnNode.dispose();
    _volumeNode.dispose();
    devices.removeListener(_devicesChanged);
    _remote?.dispose();
    _playNode.dispose();
    _lyricsNode.dispose();
    _seekNode.dispose();
    _podArea.dispose();
    _backNode.dispose();
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Into the songs (up from the pod, down from the tabs): the playing
  /// song, else the song last focused, else the first.
  void _upToSongs(int count) {
    if (_tab == _Tab.lyrics) {
      _lyricsNode.requestFocus();
      return;
    }
    if (count == 0) return;
    // The playing song, when it's in this list (the queue starts with it).
    final current = _music?.current;
    final playing = _tab == _Tab.queue
        ? 0
        : current == null
        ? -1
        : _tracks.indexWhere((t) => t.id == current.id);
    final i = playing >= 0 ? playing : _lastRow ?? 0;
    _rowNode(i.clamp(0, count - 1)).requestFocus();
    // It stays at the top, where reaching the pod slid it: after the
    // frame the lit song scrolls itself into view (a row's room above it).
    if (playing >= 0 && !desktopLayout) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => WidgetsBinding.instance.addPostFrameCallback(
          (_) => _slideToPlaying(),
        ),
      );
    }
  }

  /// On the tabs: Left and Right move along them (Left from the first to
  /// the back button), Up goes to the back button, Down into the list.
  void _fromTabs(TraversalDirection d, List<_Tab> shown, int rows) {
    final at = shown.indexWhere((t) => _tabNodes[t]!.hasFocus);
    switch (d) {
      case TraversalDirection.down:
        _upToSongs(rows);
      case TraversalDirection.up:
        _backNode.requestFocus();
      case TraversalDirection.left when at <= 0:
        _backNode.requestFocus();
      case TraversalDirection.left:
        _tabNodes[shown[at - 1]]!.requestFocus();
      case TraversalDirection.right when at >= 0 && at + 1 < shown.length:
        _tabNodes[shown[at + 1]]!.requestFocus();
      case TraversalDirection.right:
        break;
    }
  }

  void _setTab(_Tab t) {
    if (t == _tab) return;
    // Rows are rebuilt for the other list (keyed by list), so no row keeps a
    // stale highlight; if focus was on a song, it moves to the new list's.
    final onSong = _rowNodes.any((n) => n.hasFocus);
    setState(() {
      _tab = t;
      _lastRow = null; // a different list: start from its top
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (onSong) {
        final music = _music;
        _upToSongs(
          t == _Tab.queue && music != null
              ? music.queue.length - music.index
              : _tracks.length,
        );
      }
      _toCurrent();
    });
  }

  /// A song's menu (X).
  void _songMenu(MediaItem track, int i, {required bool inQueue}) {
    final music = _music;
    if (music == null) return;
    showSongMenu(
      context,
      _jf,
      music,
      track,
      onPlayNow: () => inQueue ? music.jumpTo(i) : _play(start: i),
      queueIndex: inQueue ? i : null,
      // On an album's own page, "Go to album" would lead back here.
      hereAlbumId: widget.queueOnly ? null : _album.id,
      onChanged: _load,
    );
  }

  /// A cover changed here: its own colour (see [repainted]).
  Color? _repaint;
  Color? get _tint => _repaint ?? blurHashColour(_album.artBlurHash);

  Future<void> _load() async {
    try {
      final (album, tracks) = await (
        _jf.item(widget.album.id),
        _jf.tracks(widget.album),
      ).wait;
      if (mounted) {
        setState(() {
          _album = album;
          _tracks = tracks;
        });
        repaintedTint(_jf, album).then((tint) {
          if (tint != null && mounted) setState(() => _repaint = tint);
        });
      }
    } on Object {
      // Keep what we have; the page still shows the album.
    }
  }

  Widget? _cover(MediaItem track) {
    final cover = track.cover;
    if (cover == null) return null;
    return Image.network(
      _jf.imageUrl(cover, maxWidth: 96),
      headers: _jf.headers,
      fit: BoxFit.cover,
      cacheWidth: 96,
      errorBuilder: (_, _, _) => const SizedBox(),
    );
  }

  /// True while this album (or playlist) is what's playing.
  bool _isPlaying(MusicPlayer? m) => m?.playingFrom?.id == _album.id;

  void _play({int start = 0, bool shuffle = false}) {
    final music = _music;
    if (music == null || _tracks.isEmpty) return;
    final list = shuffle ? (List.of(_tracks)..shuffle(math.Random())) : _tracks;
    music.play(_jf, list, start: shuffle ? 0 : start, from: _album);
  }

  @override
  Widget build(BuildContext context) {
    final music = _music;
    return music == null
        ? _build(context, null)
        : ListenableBuilder(
            listenable: music,
            builder: (context, _) => _build(context, music),
          );
  }

  /// The pod's colour, which the back button, the seek bar and the page's
  /// ground share: the playing song's art on Now Playing, else the album's.
  Color? _podTint(MusicPlayer? music, bool nowPlaying) => nowPlaying
      ? (music?.current?.albumId == _album.id && _repaint != null
            ? _repaint
            : blurHashColour(music?.current?.artBlurHash))
      : _tint;

  bool _nowPlaying(MusicPlayer? music) =>
      widget.queueOnly ? music?.active ?? false : _isPlaying(music);

  Widget _build(BuildContext context, MusicPlayer? music) => ArtGround(
    tint: _podTint(music, _nowPlaying(music)),
    builder: (context) => _page(context, music),
  );

  Widget _page(BuildContext context, MusicPlayer? music) {
    final c = context.colors;
    final album = _album;
    final queueOnly = widget.queueOnly;
    final nowPlaying = _nowPlaying(music);
    final podTint = _podTint(music, nowPlaying);
    final total = _tracks.fold(Duration.zero, (t, s) => t + s.runtime);
    final count = '${_tracks.length} song${_tracks.length == 1 ? '' : 's'}';
    if (nowPlaying) {
      _followLyrics(music?.current);
    }
    // Album (not on the queue page), Queue, and Lyrics when the playing
    // song has them.
    final tabs = {
      if (!queueOnly) _Tab.album: 'Album',
      if (music != null) _Tab.queue: 'Queue',
      if (nowPlaying && _lyrics.isNotEmpty) _Tab.lyrics: 'Lyrics',
    };
    final tab = tabs.containsKey(_tab) ? _tab : tabs.keys.firstOrNull ?? _tab;
    final inQueue = music != null && tab == _Tab.queue;
    // The queue from the playing song on (Figma 11c).
    final rows = inQueue
        ? music.queue.sublist(math.min(music.index, music.queue.length))
        : _tracks;
    final current = music?.current;
    // Queue songs can be dragged to a new place on desktop; not another
    // device's queue, which can't be reordered from here.
    final drag = inQueue && desktopLayout && music is! RemoteMusic;
    final upNext = Padding(
      key: const ValueKey('up next'),
      padding: const EdgeInsets.fromLTRB(16, 20, 0, 8),
      child: Text(
        HonuText.label(
          'Up next · ${rows.length - 1} '
          'song${rows.length == 2 ? '' : 's'}',
        ),
        style: HonuText.labelStyle.copyWith(color: c.textTertiary),
      ),
    );
    Widget row(int i, MediaItem track) => TrackRow(
      key: ValueKey((_tab, track.id, i)),
      focusNode: _rowNode(i),
      number: track.indexNumber ?? i + 1,
      title: track.name,
      length: track.runtime,
      playing: inQueue ? i == 0 : current?.id == track.id,
      paused: !(music?.playing ?? false),
      accent: artAccent(context, blurHashColour(current?.artBlurHash)),
      // Queue songs come from anywhere: art
      // and artist instead of a number. A
      // playlist's songs show their artist.
      showArt: inQueue,
      cover: inQueue ? _cover(track) : null,
      // The playing song has its
      // bars; no words beside them.
      subtitle: inQueue
          ? [
              ?track.artist,
              // In a jam: who added it (MU-8).
              if (jams.addedBy(music, music.index + i) case final who?)
                'Added by $who',
            ].join('  ·  ')
          : _album.isPlaylist
          ? track.artist
          : null,
      onSelect: () => inQueue ? music.jumpTo(music.index + i) : _play(start: i),
      onMenu: () =>
          _songMenu(track, inQueue ? music.index + i : i, inQueue: inQueue),
    );
    final followed = '${current?.id}/${_tracks.length}';
    if (followed != _followed) {
      _followed = followed;
      WidgetsBinding.instance.addPostFrameCallback((_) => _toCurrent());
    }
    // TV opens on a song: the playing one (Now Playing, an album that's
    // playing), else the first.
    if (!desktopLayout && !_landed && rows.isNotEmpty && tab != _Tab.lyrics) {
      _landed = true;
      final n = rows.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_rowNodes.any((r) => r.hasFocus)) _upToSongs(n);
      });
    }
    // TV: with tabs, the back button is reached from them only.
    _backNode.skipTraversal = !desktopLayout && tabs.length > 1;
    // Now Playing's pod is the player; on any other album the music disc
    // sits on this page's pod.
    return libraryHost(
      _jf,
      _album,
      _load,
      page: PodPage(
        lane: HonuServices.maybeOf(context)?.lane,
        mode: nowPlaying || libraryOpen ? LaneMode.hidden : LaneMode.nested,
        // B with the pod menu open closes the menu, not the page.
        child: PopScope(
          canPop: !_menuOpen && !_scrubbing,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            // Back while moving along the seek bar: stop, still on it.
            if (_scrubbing) return setState(() => _scrubbing = false);
            _setMenu(false);
          },
          // On Now Playing, Space plays and pauses (PRD IN-5).
          child: CallbackShortcuts(
            bindings: {
              if (nowPlaying)
                const SingleActivator(LogicalKeyboardKey.space): music!.toggle,
            },
            child: PodJump(
              play: _playNode,
              child: Scaffold(
                body: TabSwitcher(
                  onStep: (step) {
                    final keys = tabs.keys.toList();
                    final i = keys.indexOf(tab) + step;
                    if (i >= 0 && i < keys.length) _setTab(keys[i]);
                  },
                  child: Listener(
                    onPointerHover: (_) => _wake(),
                    onPointerMove: (_) => _wake(),
                    onPointerDown: (_) => _wake(),
                    child: Stack(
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
                            child: ColoredBox(
                              color: c.surfaceGlass,
                              child: _FadeArt(
                                jellyfin: _jf,
                                cover: queueOnly
                                    ? current?.cover ?? album.cover
                                    : album.cover,
                              ),
                            ),
                          ),
                        ),
                        // The song's timeline over the art, level with the
                        // pod's middle: on hover (desktop), or Left from Play.
                        if (nowPlaying)
                          Positioned(
                            // In line with the back button, the same in from
                            // the right.
                            left: backLeft,
                            width: artSide(context) - 2 * backLeft,
                            bottom:
                                50 +
                                (podSize.height - _SeekBar.height * podScale) /
                                    2,
                            height: _SeekBar.height * podScale,
                            child: ExcludeFocus(
                              excluding: _menuOpen,
                              child: _SeekBar(
                                podArea: _podArea,
                                scrubbing: _scrubbing,
                                onScrub: (on) =>
                                    setState(() => _scrubbing = on),
                                tint: podTint,
                                music: music!,
                                focusNode: _seekNode,
                                playNode: _playNode,
                                hovered: _overArt,
                                onHover: (on) => setState(() => _overArt = on),
                              ),
                            ),
                          ),
                        Positioned(
                          left: backLeft,
                          top: 60,
                          child: Actions(
                            actions: {
                              // Right or Down: back to the tabs (TV).
                              if (tabs.length > 1 && !desktopLayout)
                                DirectionalFocusIntent:
                                    CallbackAction<DirectionalFocusIntent>(
                                      onInvoke: (i) => switch (i.direction) {
                                        TraversalDirection.right ||
                                        TraversalDirection.down =>
                                          _tabNodes[tab]!.requestFocus(),
                                        _ => null,
                                      },
                                    ),
                            },
                            child: HoverReveal(
                              shown: _overArt,
                              child: HonuIconButton(
                                icon: HonuIcons.back,
                                // Takes the art's colour, as the pod does.
                                tint: podTint,
                                semanticLabel: 'Back',
                                focusNode: _backNode,
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                            ),
                          ),
                        ),
                        // Still mouse over the art: a cover with no pointer.
                        // The art and its controls lose the hover under it,
                        // so the back button and seek bar fade out too.
                        if (desktopLayout && _idle)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: artSide(context),
                            child: const MouseRegion(
                              cursor: SystemMouseCursors.none,
                              child: SizedBox.expand(),
                            ),
                          ),
                        Positioned(
                          left: besideArt(context),
                          right: podRight(context),
                          top: HonuSpace.besideBack,
                          // Lyrics carry on behind the glass pod and fade out under
                          // it (the lists stop a little above it).
                          bottom: tab == _Tab.lyrics
                              ? 0
                              : podTopFromBottom + 30,
                          // Out of reach while the pod menu is open, so moving in the
                          // menu stays in the pod.
                          child: ExcludeFocus(
                            excluding: _menuOpen,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Desktop: the album (Now Playing) or the
                                // artist (an album) opens with a click.
                                _Line(
                                  queueOnly
                                      ? [
                                          ('Now playing', null),
                                          if (music?.playingFrom
                                              case final from?)
                                            (from.name, () => _openAlbum(from)),
                                        ]
                                      : [
                                          if (album.artist case final a?)
                                            (a, _artistOpener(album)),
                                          if (album.year != null)
                                            ('${album.year}', null),
                                        ],
                                  separator: '   /   ',
                                  colour: c.textSecondary,
                                ),
                                const SizedBox(height: 20),
                                FittedTitle(
                                  queueOnly ? current?.name ?? '' : album.name,
                                  color: c.textPrimary,
                                ),
                                const SizedBox(height: 20),
                                _Line(
                                  queueOnly
                                      ? [
                                          if (current?.artist case final a?)
                                            (a, _artistOpener(current!)),
                                        ]
                                      : [
                                          (
                                            album.isPlaylist
                                                ? 'Playlist'
                                                : 'Album',
                                            null,
                                          ),
                                          if (_tracks.isNotEmpty) (count, null),
                                          if (total > Duration.zero)
                                            ('${total.inMinutes} min', null),
                                        ],
                                  separator: ' · ',
                                  colour: c.textTertiary,
                                ),
                                const SizedBox(height: 32),
                                // Always there (not only once playing), so starting a song
                                // never shifts the list under you.
                                if (tabs.length > 1) ...[
                                  Actions(
                                    actions: {
                                      DirectionalFocusIntent:
                                          CallbackAction<
                                            DirectionalFocusIntent
                                          >(
                                            onInvoke: (i) => _fromTabs(
                                              i.direction,
                                              tabs.keys.toList(),
                                              rows.length,
                                            ),
                                          ),
                                    },
                                    child: HonuSegmented<_Tab>(
                                      options: tabs,
                                      selected: tab,
                                      onChanged: _setTab,
                                      tint: podTint,
                                      focusNodes: [
                                        for (final t in tabs.keys)
                                          _tabNodes[t]!,
                                      ],
                                    ),
                                  ),
                                  // Lyrics fade in right under the tabs.
                                  SizedBox(height: tab == _Tab.lyrics ? 4 : 24),
                                ],
                                Expanded(
                                  child: tab == _Tab.lyrics
                                      ? _LyricsView(
                                          // Left: the tab before Lyrics.
                                          onSide: (d) => _fromTabs(
                                            d,
                                            tabs.keys.toList(),
                                            0,
                                          ),
                                          tabNode: _tabNodes[_Tab.lyrics]!,
                                          focusNode: _lyricsNode,
                                          lines: _lyrics,
                                          position:
                                              music?.value.position ??
                                              Duration.zero,
                                        )
                                      : inQueue && rows.isEmpty
                                      ? const HonuMessage(
                                          icon: HonuIcons.layers,
                                          compact: true,
                                          title: 'Nothing playing',
                                          body: 'Play a song, or press X on one to add it.',
                                        )
                                      : SingleChildScrollView(
                                          controller: _list,
                                          // The scrollbar gets its own lane on the right.
                                          padding: const EdgeInsets.only(
                                            right: 24,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              for (final (i, track)
                                                  in rows.indexed.take(
                                                    drag ? 1 : rows.length,
                                                  )) ...[
                                                if (inQueue && i == 1) upNext,
                                                row(i, track),
                                              ],
                                              // Desktop: click and drag an
                                              // up-next song to move it.
                                              if (drag && rows.length > 1) ...[
                                                upNext,
                                                Listener(
                                                  onPointerDown: (e) =>
                                                      _dragAt.value =
                                                          e.position,
                                                  onPointerMove: (e) =>
                                                      _dragAt.value =
                                                          e.position,
                                                  child: ReorderableListView.builder(
                                                    // shortcut: no auto-scroll
                                                    // past the visible rows (the
                                                    // page scrolls, not this
                                                    // list); scroll the wheel
                                                    // while dragging. Make the
                                                    // page a CustomScrollView if
                                                    // long queues need it.
                                                    shrinkWrap: true,
                                                    physics:
                                                        const NeverScrollableScrollPhysics(),
                                                    buildDefaultDragHandles:
                                                        false,
                                                    itemCount: rows.length - 1,
                                                    proxyDecorator:
                                                        (child, _, _) =>
                                                            _UnderPointer(
                                                              pointer: _dragAt,
                                                              child: HonuGlass(
                                                                radius: 0,
                                                                child: child,
                                                              ),
                                                            ),
                                                    onReorderItem: (from, to) =>
                                                        music.reorder(
                                                          music.index +
                                                              1 +
                                                              from,
                                                          music.index + 1 + to,
                                                        ),
                                                    itemBuilder: (_, i) =>
                                                        ReorderableDragStartListener(
                                                          key: ValueKey((
                                                            rows[i + 1].id,
                                                            i,
                                                          )),
                                                          index: i,
                                                          child: row(
                                                            i + 1,
                                                            rows[i + 1],
                                                          ),
                                                        ),
                                                  ),
                                                ),
                                              ],
                                              // The end of the queue: stop, and
                                              // back to where you came from.
                                              if (inQueue)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                        16,
                                                        28,
                                                        0,
                                                        8,
                                                      ),
                                                  child: HonuButton(
                                                    label:
                                                        'Stop and clear queue',
                                                    icon: HonuIcons.stop,
                                                    size: HonuButtonSize.small,
                                                    // Back to the tab you were
                                                    // browsing (Music): not to
                                                    // an album page under Now
                                                    // Playing, now with nothing
                                                    // playing.
                                                    onPressed: () {
                                                      Navigator.of(context)
                                                          .popUntil(
                                                            (r) => r.isFirst,
                                                          );
                                                      music.stop();
                                                    },
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          right: podRight(context),
                          bottom: 50,
                          child: Focus(
                            focusNode: _podArea,
                            child: Actions(
                              actions: {
                                // Up into the songs; Down stays on the pod
                                // (nothing is below it). Not while the pod
                                // menu is open: moving is in the menu.
                                if (!_menuOpen)
                                  DirectionalFocusIntent: _ToSongs(
                                    {TraversalDirection.up},
                                    () => _upToSongs(rows.length),
                                    // From Play (D-pad or keys alike).
                                    offLeft: () {
                                      if (nowPlaying && _playNode.hasFocus) {
                                        _seekNode.requestFocus();
                                      }
                                    },
                                  ),
                              },
                              child: nowPlaying
                                  ? _PlayerPod(
                                      tint: podTint,
                                      music: music!,
                                      // Admins: Settings pulls in the Library
                                      // panel from the side, as on other pages
                                      // (Shuffle and the rest are under the
                                      // speaker button).
                                      settingsNode: libraryButton,
                                      settingsOpen: libraryOpen,
                                      playNode: _playNode,
                                      onSettings:
                                          libraryShown && !widget.queueOnly
                                          ? () {
                                              if (_menuOpen) _setMenu(false);
                                              openLibrary();
                                            }
                                          : null,
                                      playingOnNode: _playingOnNode,
                                      playingOnOpen: _playingOn,
                                      onPlayingOn: () =>
                                          _setPlayingOn(!_playingOn),
                                      onVolume: () => _setVolume(!_volume),
                                      volumeNode: _volumeNode,
                                      volumeOpen: _volume,
                                      onDismiss: () => _setMenu(false),
                                      menu: !_menuOpen
                                          ? null
                                          : _volume
                                          ? PodVolumePanel(
                                              onDown: _volumeNode.requestFocus,
                                              // The device with the music's.
                                              level: switch (music) {
                                                final RemoteMusic r => r.volume,
                                                _ => null,
                                              },
                                            )
                                          : PodMenuPanel(
                                              title: musicMenuTitle(
                                                _music ?? _here,
                                              ),
                                              rows: _playingOnRows(),
                                              onDownFromLast:
                                                  _playingOnNode.requestFocus,
                                            ),
                                      menuHeight: _volume
                                          ? PodVolumePanel.height
                                          : PodMenuPanel.heightFor(
                                              _playingOnRows().length,
                                              headings: musicMenuHeadings(
                                                _music ?? _here,
                                              ),
                                            ),
                                    )
                                  : HonuPod(
                                      // Admins: Settings opens the Library panel (D12, C01).
                                      tint: _tint,
                                      circle: PodCircleButton(
                                        icon: HonuIcons.play,
                                        semanticLabel: 'Play',
                                        // TV opens on a song instead.
                                        autofocus: desktopLayout,
                                        focusNode: _playNode,
                                        onPressed: _play,
                                      ),
                                      content: Row(
                                        spacing: 8,
                                        children: [
                                          PodButton(
                                            icon: HonuIcons.shuffle,
                                            semanticLabel: 'Shuffle',
                                            onPressed: () =>
                                                _play(shuffle: true),
                                          ),
                                          PodButton(
                                            icon: HonuIcons.heart,
                                            semanticLabel: album.isFavorite
                                                ? 'Remove from favourites'
                                                : 'Add to favourites',
                                            selected: album.isFavorite,
                                            onPressed: () async {
                                              await _jf.setFavorite(
                                                album.id,
                                                !album.isFavorite,
                                              );
                                              _load();
                                            },
                                          ),
                                          Expanded(
                                            child: Center(
                                              child: Text(
                                                [
                                                  if (_tracks.isNotEmpty) count,
                                                  if (total > Duration.zero)
                                                    '${total.inMinutes} min',
                                                ].join(' · '),
                                                style: HonuText.labelStyle
                                                    .copyWith(
                                                      color: c.textSecondary,
                                                    ),
                                              ),
                                            ),
                                          ),
                                          librarySettingsButton(),
                                        ],
                                      ),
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
          ),
        ),
      ),
    );
  }
}

/// Moves focus as usual, except towards the songs ([directions]), which
/// lands on the song last focused there or the first one (not the nearest).
class _ToSongs extends Action<DirectionalFocusIntent> {
  _ToSongs(this.directions, this.go, {this.offLeft});
  final Set<TraversalDirection> directions;
  final VoidCallback go;

  /// Left past the pod's first button (Play): the seek bar on the art.
  final VoidCallback? offLeft;

  @override
  void invoke(DirectionalFocusIntent intent) {
    final d = intent.direction;
    if (directions.contains(d)) {
      go();
    } else if (d == TraversalDirection.left || d == TraversalDirection.right) {
      // Along the pod only (songs scrolled out of sight sit at its height).
      if (!moveAlongPod(d) && d == TraversalDirection.left) offLeft?.call();
    } else if (d != TraversalDirection.down) {
      primaryFocus?.focusInDirection(d);
    }
  }
}

/// Figma 11: the circle plays/pauses;
/// the pill has previous, next and the time.
/// A dragged queue song, kept under the pointer. Flutter places it in
/// window pixels, but the app is drawn on a scaled canvas (TvCanvas), so
/// it would drift off the pointer; this moves it back.
class _UnderPointer extends StatelessWidget {
  const _UnderPointer({required this.pointer, required this.child});
  final ValueNotifier<Offset> pointer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final scale = box.localToGlobal(const Offset(1, 0)).dx - origin.dx;
    return ValueListenableBuilder(
      valueListenable: pointer,
      builder: (_, at, child) => Transform.translate(
        offset: (at - origin) * (1 / scale - 1),
        child: child,
      ),
      child: child,
    );
  }
}

class _PlayerPod extends StatelessWidget {
  const _PlayerPod({
    required this.music,
    required this.settingsNode,
    required this.playNode,
    required this.onSettings,
    required this.settingsOpen,
    required this.playingOnNode,
    required this.playingOnOpen,
    required this.onPlayingOn,
    required this.menu,
    required this.menuHeight,
    this.onDismiss,
    required this.onVolume,
    this.volumeNode,
    this.volumeOpen = false,
    required this.tint,
  });
  final MusicPlayer music;

  /// The pod's colour (the playing song's art).
  final Color? tint;

  final VoidCallback? onDismiss;
  final VoidCallback onVolume;
  final FocusNode? volumeNode;
  final bool volumeOpen;
  final FocusNode settingsNode;
  final FocusNode playingOnNode;
  final bool playingOnOpen;
  final VoidCallback onPlayingOn;
  final FocusNode playNode;

  /// Opens the Library panel (admins); null: no Settings button.
  final VoidCallback? onSettings;
  final bool settingsOpen;
  final Widget? menu;
  final double menuHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = music.value;
    return HonuPod(
      tint: tint,
      // In a jam: its people on the pill (Figma 11m).
      nest: const JamFaces(),
      nestCount: () => JamFaces.count,
      nestChanges: jams,
      menu: menu,
      menuHeight: menuHeight,
      onDismiss: onDismiss,
      circle: PodCircleButton(
        icon: music.playing ? HonuIcons.pause : HonuIcons.play,
        semanticLabel: music.playing ? 'Pause' : 'Play',
        // TV opens on a song instead.
        autofocus: desktopLayout,
        focusNode: playNode,
        onPressed: music.toggle,
      ),
      content: Row(
        spacing: 8,
        children: [
          PodButton(
            icon: HonuIcons.prev,
            semanticLabel: 'Previous',
            onPressed: music.previous,
          ),
          PodButton(
            icon: HonuIcons.next,
            semanticLabel: 'Next',
            onPressed: music.next,
          ),
          Expanded(
            child: Center(
              child: Text(
                '${formatTime(v.position)} / ${formatTime(v.duration)}',
                style: HonuText.labelStyle.copyWith(color: c.textSecondary),
              ),
            ),
          ),
          PodButton(
            icon: HonuIcons.volume,
            semanticLabel: 'Volume',
            selected: volumeOpen,
            focusNode: volumeNode,
            onPressed: onVolume,
          ),
          PodButton(
            icon: HonuIcons.devices,
            semanticLabel: 'Playing on',
            selected: playingOnOpen,
            focusNode: playingOnNode,
            onPressed: onPlayingOn,
          ),
          if (onSettings case final open?)
            PodButton(
              icon: HonuIcons.settings,
              semanticLabel: 'Settings',
              selected: settingsOpen,
              focusNode: settingsNode,
              onPressed: open,
            ),
        ],
      ),
    );
  }
}

/// A song: number (or the equaliser while playing), name, length.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.focusNode,
    required this.number,
    required this.title,
    required this.length,
    required this.playing,
    required this.paused,
    required this.onSelect,
    required this.onMenu,
    this.cover,
    this.subtitle,
    this.showArt = false,
    this.numbered = false,
    this.accent,
  });

  /// A row's height with its second line.
  static const tallHeight = _tallRow;

  /// An artist's top songs: the number beside square art.
  final bool numbered;

  /// The equaliser's colour (the playing song's art).
  final Color? accent;
  final FocusNode focusNode;
  final Widget? cover;
  final bool showArt;
  final String? subtitle;
  final int number;
  final String title;
  final Duration length;
  final bool playing;
  final bool paused;
  final VoidCallback onSelect;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Actions(
      actions: {
        MenuIntent: CallbackAction<MenuIntent>(onInvoke: (_) => onMenu()),
      },
      child: HonuFocusable(
        focusNode: focusNode,
        onSelect: onSelect,
        semanticLabel: playing ? '$title, playing' : title,
        builder: (context, focused) {
          final ink = focused ? c.focusOn : c.textPrimary;
          final dim = focused ? c.focusOn : c.textTertiary;
          final bars = MusicEqualiser(
            moving: !paused,
            color: focused ? c.focusOn : accent ?? c.accentSage,
          );
          return Container(
            height: subtitle == null ? _rowHeight : _tallRow,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: focused ? c.focusFill : null),
            foregroundDecoration: focused
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.borderHairline)),
                  ),
            child: Row(
              spacing: 18,
              children: [
                SizedBox(
                  width: 30,
                  child: playing
                      ? bars
                      : showArt && !numbered
                      ? null
                      : Text(
                          number.toString().padLeft(2, '0'),
                          style: HonuText.labelStyle.copyWith(color: dim),
                        ),
                ),
                if (showArt || numbered)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(numbered ? 0 : 6),
                    child: SizedBox.square(
                      dimension: 48,
                      child: ColoredBox(color: c.surfaceGlass, child: cover),
                    ),
                  ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HonuText.bodySmall.copyWith(
                          color: playing && !focused ? c.textPrimary : ink,
                          fontWeight: playing ? FontWeight.w600 : null,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          HonuText.label(subtitle!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuText.labelStyle.copyWith(color: dim),
                        ),
                    ],
                  ),
                ),
                Text(
                  formatTime(length),
                  style: HonuText.labelStyle.copyWith(color: dim),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The "playing" mark on a song: a ring of short bars that pulse like a
/// level meter (round, to match the pod's circle); still while paused.
class MusicEqualiser extends StatefulWidget {
  const MusicEqualiser({super.key, required this.moving, required this.color});
  final bool moving;
  final Color color;

  @override
  State<MusicEqualiser> createState() => _MusicEqualiserState();
}

class _MusicEqualiserState extends State<MusicEqualiser>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MusicEqualiser old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() => widget.moving ? _beat.repeat() : _beat.stop();

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(30, 30),
    painter: _EqualiserPainter(_beat, widget.color),
  );
}

class _EqualiserPainter extends CustomPainter {
  _EqualiserPainter(this.beat, this.color) : super(repaint: beat);
  final Animation<double> beat;
  final Color color;

  static const _bars = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final inner = size.shortestSide * 0.22;
    final reach = size.shortestSide / 2 - inner - 1;
    final paint = Paint()
      ..color = color
      ..strokeWidth =
          2.2 *
          size.shortestSide /
          30 // thicker when bigger
      ..strokeCap = StrokeCap.round;
    final t = beat.value * 2 * math.pi;
    for (var i = 0; i < _bars; i++) {
      // Each bar beats at its own whole-number speed, so the loop is seamless.
      final level =
          0.3 + 0.7 * (0.5 + 0.5 * math.sin(t * (2 + i % 3) + i * 1.7));
      final a = i * 2 * math.pi / _bars - math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        centre + dir * inner,
        centre + dir * (inner + reach * level),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualiserPainter old) => old.color != color;
}

/// The playing song's timeline (Glass A, over the art): the time so far,
/// a track to click or drag, the length. Desktop shows it while the
/// pointer is over the art. TV shows it while the pod (or it) is lit:
/// Left from Play lights it, Select starts moving along it (Left and Right
/// seek 10 s), Select or Back stops, Right goes back to Play.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.music,
    required this.focusNode,
    required this.playNode,
    required this.hovered,
    required this.onHover,
    required this.tint,
    required this.scrubbing,
    required this.onScrub,
    required this.podArea,
  });

  /// TV: it shows while anything in the pod is lit.
  final FocusNode podArea;

  /// TV: moving along it (Select started it; Select or Back stops).
  final bool scrubbing;
  final ValueChanged<bool> onScrub;

  static const height = 56.0;

  /// The pod's colour: the glass takes it, as the pod does.
  final Color? tint;
  final MusicPlayer music;
  final FocusNode focusNode;
  final FocusNode playNode;
  final bool hovered;
  final ValueChanged<bool> onHover;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  /// Where a drag is (0–1), until it's let go.
  double? _drag;

  Duration get _length => widget.music.value.duration;

  void _seek(Duration to) {
    final len = _length;
    if (len <= Duration.zero) return;
    widget.music.seekTo(
      to < Duration.zero ? Duration.zero : (to > len ? len : to),
    );
  }

  void _step(int seconds) =>
      _seek(widget.music.value.position + Duration(seconds: seconds));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.music,
        widget.focusNode,
        widget.podArea,
      ]),
      builder: (context, _) {
        final focused = widget.focusNode.hasFocus;
        final tv = !desktopLayout;
        // Focus moved away while moving along it: stop.
        if (!focused && widget.scrubbing) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => widget.onScrub(false),
          );
        }
        final scrubbing = widget.scrubbing && focused;
        final v = widget.music.value;
        final total = v.duration.inMilliseconds;
        final at =
            _drag ??
            (total == 0
                ? 0.0
                : (v.position.inMilliseconds / total).clamp(0.0, 1.0));
        final thumb = (tv ? scrubbing : focused) || _drag != null ? 30.0 : 22.0;
        final shown =
            focused ||
            _drag != null ||
            (tv ? widget.podArea.hasFocus : widget.hovered);
        return MouseRegion(
          onEnter: (_) => widget.onHover(true),
          onExit: (_) => widget.onHover(false),
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !shown,
              child: Actions(
                actions: {
                  DirectionalFocusIntent:
                      CallbackAction<DirectionalFocusIntent>(
                        onInvoke: (i) => switch (i.direction) {
                          // TV, lit but not moving: Right back to Play.
                          TraversalDirection.right when tv && !scrubbing =>
                            widget.playNode.requestFocus(),
                          TraversalDirection.left when tv && !scrubbing => null,
                          TraversalDirection.left => _step(-10),
                          TraversalDirection.right => _step(10),
                          _ when scrubbing => null,
                          _ => widget.playNode.requestFocus(),
                        },
                      ),
                },
                child: HonuFocusable(
                  focusNode: widget.focusNode,
                  semanticLabel: 'Seek',
                  onSelect: tv
                      ? () => widget.onScrub(!scrubbing)
                      : widget.playNode.requestFocus,
                  builder: (context, _) => DecoratedBox(
                    // Lit (TV, not yet moving): a ring round the pill.
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(HonuRadius.pill),
                      border: tv && focused && !scrubbing
                          ? Border.all(color: c.focusFill, width: 3)
                          : null,
                    ),
                    // Plastic, as the pod (Figma "Soft · Seek bar"); drawn
                    // at full size and scaled like the pod, so its numbers
                    // match the pod's.
                    child: LayoutBuilder(
                      builder: (context, outer) => FittedBox(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: outer.maxWidth / podScale,
                          height: _SeekBar.height,
                          child: PlasticPill(
                            base: plasticBase(context, widget.tint),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: Row(
                                spacing: 20,
                                children: [
                                  _time(
                                    context,
                                    _drag == null
                                        ? v.position
                                        : v.duration * _drag!,
                                  ),
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, box) {
                                        double frac(Offset p) =>
                                            (p.dx / box.maxWidth).clamp(
                                              0.0,
                                              1.0,
                                            );
                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTapUp: (d) => _seek(
                                            v.duration * frac(d.localPosition),
                                          ),
                                          onHorizontalDragStart: (d) =>
                                              setState(
                                                () => _drag = frac(
                                                  d.localPosition,
                                                ),
                                              ),
                                          onHorizontalDragUpdate: (d) =>
                                              setState(
                                                () => _drag = frac(
                                                  d.localPosition,
                                                ),
                                              ),
                                          onHorizontalDragEnd: (_) {
                                            final to = _drag;
                                            setState(() => _drag = null);
                                            if (to != null) {
                                              _seek(v.duration * to);
                                            }
                                          },
                                          onHorizontalDragCancel: () =>
                                              setState(() => _drag = null),
                                          child: SizedBox(
                                            height: _SeekBar.height,
                                            child: Stack(
                                              alignment: Alignment.centerLeft,
                                              clipBehavior: Clip.none,
                                              children: [
                                                // A sunken groove; the part played
                                                // in the art's colour; a cream dome to drag,
                                                // bigger while moving.
                                                SizedBox(
                                                  width: box.maxWidth,
                                                  height: 8,
                                                  child: const PlasticGroove(),
                                                ),
                                                Positioned(
                                                  left: 2,
                                                  child: Container(
                                                    width:
                                                        (box.maxWidth - 4) * at,
                                                    height: 4,
                                                    decoration: BoxDecoration(
                                                      // The art's colour, as
                                                      // the mini player's.
                                                      color: artAccent(
                                                        context,
                                                        widget.tint,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            2,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                                Positioned(
                                                  left:
                                                      2 +
                                                      (box.maxWidth - 4) * at -
                                                      thumb / 2,
                                                  child: _Thumb(thumb),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  _time(context, v.duration),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _time(BuildContext context, Duration d) => Text(
    formatTime(d),
    style: HonuText.labelStyle.copyWith(color: context.colors.textSecondary),
  );
}

/// The seek bar's handle: a cream dome with its shade.
class _Thumb extends StatelessWidget {
  const _Thumb(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    width: size,
    height: size,
    // Solid under the dome, so the track doesn't show through.
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.colors.focusFill,
      boxShadow: const [
        BoxShadow(
          color: Color(0x4D000000),
          offset: Offset(0, 3),
          blurRadius: 4,
        ),
      ],
    ),
    child: PlasticFace(focused: true, child: SizedBox.square(dimension: size)),
  );
}

/// Big album art that fades the next picture in over the last one once it
/// has loaded (like Home's hero), so a new song never flashes empty.
class _FadeArt extends StatefulWidget {
  const _FadeArt({required this.jellyfin, required this.cover});
  final Jellyfin jellyfin;
  final (String, String, String)? cover;

  @override
  State<_FadeArt> createState() => _FadeArtState();
}

class _FadeArtState extends State<_FadeArt> {
  (String, String, String)? _previous;

  @override
  void didUpdateWidget(_FadeArt old) {
    super.didUpdateWidget(old);
    if (old.cover != widget.cover) _previous = old.cover;
  }

  Widget _image((String, String, String) cover, {bool fadeIn = false}) {
    final jf = widget.jellyfin;
    return Image.network(
      jf.fullImageUrl(cover), // full quality: half the screen
      key: ValueKey(cover),
      headers: jf.headers,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox(),
      // Fades in once it has a picture, even one already loaded before.
      frameBuilder: fadeIn
          ? (context, child, frame, sync) => frame == null
                ? const SizedBox()
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOut,
                    builder: (context, t, child) =>
                        Opacity(opacity: t, child: child),
                    child: child,
                  )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover = widget.cover, previous = _previous;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (previous != null && previous != cover) _image(previous),
        if (cover != null) _image(cover, fadeIn: previous != null),
      ],
    );
  }
}

/// The playing song's lyrics (Figma 11d). Synced lyrics follow the song:
/// the line being sung is large and bright, the page keeps it in view.
/// Unsynced ones are shown as they are.
class _LyricsView extends StatefulWidget {
  const _LyricsView({
    required this.focusNode,
    required this.lines,
    required this.position,
    required this.tabNode,
    required this.onSide,
  });
  final FocusNode focusNode;

  /// The Lyrics tab, and moving along the tabs from it (Left and Right
  /// here go along the tabs, as if from the Lyrics tab).
  final FocusNode tabNode;
  final void Function(TraversalDirection) onSide;
  final List<({Duration? at, String text})> lines;
  final Duration position;

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();
  int _shown = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Puts line [i]'s middle in the middle of the lyrics you can see (above
  /// the pod). Aims at where the lines will be once they've grown and
  /// shrunk, so it runs alongside that rather than after it.
  void _centre(int i) {
    final width = (context.findRenderObject() as RenderBox?)?.size.width;
    if (!mounted || width == null || !_scroll.hasClients) return;
    final scaler = MediaQuery.textScalerOf(context);
    double height(int j) =>
        _fit(
          _lyric(widget.lines[j].text),
          j == i ? HonuText.heading : HonuText.bodySmall,
          width,
          scaler,
        ).height +
        16;
    var top = _fadeTop;
    for (var j = 0; j < i; j++) {
      top += height(j);
    }
    final p = _scroll.position;
    _scroll.animateTo(
      math.max(
        p.minScrollExtent,
        top + height(i) / 2 - (p.viewportDimension - _underPod) / 2,
      ),
      duration: _lyricPace,
      curve: Curves.easeOutCubic,
    );
  }

  /// Up / Down scroll the lyrics a few lines; at the top, Up leaves them
  /// (to the tabs), and at the end Down goes on to the pod.
  void _move(TraversalDirection d) {
    final vertical = d == TraversalDirection.up || d == TraversalDirection.down;
    final p = _scroll.position;
    final up = d == TraversalDirection.up;
    final atEdge = up
        ? p.pixels <= p.minScrollExtent
        : p.pixels >= p.maxScrollExtent;
    if (!vertical) {
      // As from the Lyrics tab: Left to the tab before it.
      widget.tabNode.requestFocus();
      widget.onSide(d);
      return;
    }
    if (up && atEdge) {
      widget.tabNode.requestFocus(); // up to the tabs
      return;
    }
    if (atEdge) {
      widget.focusNode.focusInDirection(d);
      return;
    }
    _scroll.animateTo(
      (p.pixels + (up ? -180 : 180)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  int get _current {
    var at = -1;
    for (final (i, l) in widget.lines.indexed) {
      final start = l.at;
      if (start == null || start > widget.position) break;
      at = i;
    }
    return at;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final synced = widget.lines.any((l) => l.at != null);
    final now = synced ? _current : -1;
    if (now != _shown) {
      _shown = now;
      WidgetsBinding.instance.addPostFrameCallback((_) => _centre(now));
    }
    // Focusable, so the D-pad can scroll them (lyrics without timings
    // don't move by themselves). Full width and no scrollbar: it flashed up
    // at every new line.
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => _move(i.direction),
        ),
      },
      child: Focus(
        focusNode: widget.focusNode,
        // Reached only on purpose (Down from the tabs, Up from the pod):
        // the area runs down beside the pod, and moving across the pod
        // mustn't land here.
        skipTraversal: true,
        // Focused, the other lines brighten a little: you're scrolling them.
        onFocusChange: (_) => setState(() {}),
        child: Stack(
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scroll,
                // Room to scroll the first and last lines clear of the fades.
                padding: EdgeInsets.only(
                  top: _fadeTop,
                  bottom: _underPod + _fadeBottom / 2,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, l) in widget.lines.indexed)
                        Padding(
                          key: _keys.putIfAbsent(i, GlobalKey.new),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: AnimatedDefaultTextStyle(
                            duration: _lyricPace,
                            curve: Curves.easeOutCubic,
                            style: i == now
                                ? HonuText.heading.copyWith(
                                    color: c.textPrimary,
                                  )
                                : HonuText.bodySmall.copyWith(
                                    color: synced && !widget.focusNode.hasFocus
                                        ? c.textTertiary
                                        : c.textSecondary,
                                  ),
                            child: _LyricLine(_lyric(l.text)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Soft edges instead of a hard cut: the page colour fading in
            // at the top and bottom (two-stop gradients; longer ones
            // misdraw on the box).
            // From the pod's top edge down, plain page colour.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _underPod,
              child: IgnorePointer(child: ColoredBox(color: c.ground)),
            ),
            for (final top in [true, false])
              Positioned(
                left: 0,
                right: 0,
                top: top ? 0 : null,
                bottom: top ? null : _underPod,
                height: top ? _fadeTop : _fadeBottom,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: top
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: top ? Alignment.bottomCenter : Alignment.topCenter,
                        colors: [c.ground, c.ground.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A lyric line: up to two lines at its full size (lines stay much the
/// same size); only one too long even for two shrinks to fit them.
class _LyricLine extends StatelessWidget {
  const _LyricLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final (:scale, height: _) = _fit(
        text,
        DefaultTextStyle.of(context).style,
        box.maxWidth,
        MediaQuery.textScalerOf(context),
      );
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: box.maxWidth / scale,
          child: Text(text, maxLines: 2),
        ),
      );
    },
  );
}

String _lyric(String text) => text.isEmpty ? '♪' : text;

// How long a lyric line takes to grow (or shrink back), and the scroll
// that centres it runs as long.
const _lyricPace = Duration(milliseconds: 250);

/// A lyric line's shrink (1 if it fits two lines at full size) and the
/// height it then takes.
({double scale, double height}) _fit(
  String text,
  TextStyle style,
  double width,
  TextScaler scaler,
) {
  // Kept: the position ticks four times a second, and measuring every line
  // again each time made the lyrics stutter as they moved.
  final key = (text, style.fontSize, style.fontWeight, width, scaler);
  if (_fits[key] case final known?) return known;
  if (_fits.length > 2000) _fits.clear();
  return _fits[key] = _measure(text, style, width, scaler);
}

final _fits =
    <
      (String, double?, FontWeight?, double, TextScaler),
      ({double scale, double height})
    >{};

({double scale, double height}) _measure(
  String text,
  TextStyle style,
  double width,
  TextScaler scaler,
) {
  var scale = 1.0;
  while (true) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: width / scale);
    final over = painter.didExceedMaxLines, height = painter.height * scale;
    painter.dispose();
    if (!over || scale <= 0.5) return (scale: scale, height: height);
    scale -= 0.05;
  }
}

// The lyrics' soft edges. The bottom one is tall, so lines dim gradually
// over two or three; it reaches its end just under the top of the pod's
// pill, so lines are still faintly there right down to the pod (ending
// above it left an empty band; ending lower showed them behind it). The top
// one is short, leaving room for the line being sung.
const _fadeTop = 56.0, _fadeBottom = 170.0;

// From the screen's bottom edge to where the lyrics have faded out: 12 px
// under the top of the pod's pill (at y 903).
// From the bottom up to just under the pod's top edge (35 below it).
double get _underPod => podTopFromBottom - 35;

/// A label line of parts; on desktop the ones with an action open it with
/// a click (brighter and underlined under the pointer). TV: plain text.
class _Line extends StatelessWidget {
  const _Line(this.parts, {required this.separator, required this.colour});
  final List<(String, VoidCallback?)> parts;
  final String separator;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final style = HonuText.labelStyle.copyWith(color: colour);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (final (i, (text, open)) in parts.indexed) ...[
            if (i > 0) TextSpan(text: HonuText.label(separator)),
            if (open != null && desktopLayout)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: _Link(HonuText.label(text), style: style, onTap: open),
              )
            else
              TextSpan(text: HonuText.label(text)),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _Link extends StatefulWidget {
  const _Link(this.text, {required this.style, required this.onTap});
  final String text;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _over = true),
    onExit: (_) => setState(() => _over = false),
    child: GestureDetector(
      onTap: widget.onTap,
      child: Text(
        widget.text,
        style: _over
            ? widget.style.copyWith(
                color: context.colors.textPrimary,
                decoration: TextDecoration.underline,
                decorationColor: context.colors.textPrimary,
              )
            : widget.style,
      ),
    ),
  );
}
