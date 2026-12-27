// Album or playlist (Figma 10b) and Now Playing (Figma 11) share one
// layout: the art fills the left half, the info and songs are on
// the right, and the pod sits bottom-right. Album / Queue tabs (bumpers
// switch them) show what's playing from any album; while this album plays
// the page is Now Playing and the pod becomes the player. X on a song opens
// its menu (play next, add to queue, favourite).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../open_page.dart';
import '../../core/image_store.dart' show serverImage;
import '../../core/downloads.dart';
import '../downloads/download_parts.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../core/playback/remote_music.dart';
import '../playback/play.dart' show toggleFavourite;
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/marquee.dart';
import '../../ui/message.dart';
import '../../ui/paced_ticker.dart';
import '../../ui/placeholders.dart';
import '../../ui/plastic.dart';
import '../../ui/pod.dart';
import '../../ui/pod_menu.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../library/edit_item.dart';
import '../onboarding/services.dart';
import 'add_to_playlist.dart';
import 'cover_tint.dart';
import 'jam_faces.dart';
import '../../phone/phone_playlist_settings.dart';
import 'playing_on.dart';
import 'playlist_makers.dart';
import 'song_menu.dart';

part 'album_lyrics.dart';
part 'album_seek_bar.dart';
part 'album_song_row.dart';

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

/// How far the songs' list reaches past the text on both sides: the rows'
/// highlight, and on the right the scrollbar's own lane.
const _aside = EdgeInsets.only(left: 16, right: 28);

class _AlbumPageState extends State<AlbumPage> with LibraryMenu<AlbumPage> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _album = widget.album;
  List<MediaItem> _tracks = const [];
  bool _loaded = false; // the server's songs are in

  /// A playlist you may change: its songs can be dragged, moved and taken
  /// out.
  PlaylistEdits? _edits;

  /// A playlist's: whether you may change it, and whether it's yours.
  ({bool edit, bool own}) _rights = (edit: false, own: false);
  late _Tab _tab = widget.queueOnly ? _Tab.queue : _Tab.album;

  /// Now Playing follows the music: this device's while it plays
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

  /// Now Playing: had music to show, and is closing now it's gone.
  bool _hadMusic = false, _closed = false;

  void _openAlbum(MediaItem album) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => itemPage(_jf, album)));

  /// Opens [item]'s artist (an album's, or a song's), if it has one.
  VoidCallback? _artistOpener(MediaItem item) {
    final a = item.artistRef;
    if (a == null) return null;
    return () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => itemPage(
          _jf,
          MediaItem({'Id': a.id, 'Type': 'MusicArtist', 'Name': a.name}),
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

  // Or the Playing on menu, from its own button.
  bool _playingOn = false;
  final _playingOnNode = FocusNode();

  // Or the Volume menu (desktop), from its own button.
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
    if (open) devices.lookNow();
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
    downloads.lyrics(_jf, track.id).then((lines) {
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
    _toRow(i, 700, Curves.easeInOutCubic);
  }

  void _toRow(int i, int ms, Curve curve) {
    final p = _list.position;
    _list.animateTo(
      (i * (_album.isPlaylist ? _tallRow : _rowHeight)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: Duration(milliseconds: ms),
      curve: curve,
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
    _toRow(i, 300, Curves.easeOutCubic);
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
      if (widget.album.isPlaylist) {
        _jf.playlistRights(widget.album.id).then((r) {
          if (!mounted) return;
          setState(() {
            _rights = r;
            if (r.edit) {
              _edits = PlaylistEdits(_jf, widget.album, reload: _load);
            }
          });
        }, onError: (_) {});
      }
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
      onRemoveFromPlaylist: _edit(inQueue, () => _edits!.remove(_tracks, i)),
      onMoveUp: i > 0
          ? _edit(inQueue, () => _edits!.move(_tracks, i, i - 1))
          : null,
      onMoveDown: i < _tracks.length - 1
          ? _edit(inQueue, () => _edits!.move(_tracks, i, i + 1))
          : null,
    );
  }

  /// A change to this playlist's songs, for the song menu: none for the
  /// queue's songs or a playlist you may not change.
  VoidCallback? _edit(bool inQueue, List<MediaItem> Function() change) =>
      inQueue || _edits == null
      ? null
      : () => setState(() => _tracks = change());

  /// A cover changed here: its own colour (see [repainted]).
  Color? _repaint;

  /// Its songs didn't load (none are here from before).
  bool _failed = false;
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
          _loaded = true;
          _failed = false;
        });
        repaintedTint(_jf, album).then((tint) {
          if (tint != null && mounted) setState(() => _repaint = tint);
        });
      }
    } on Object {
      // Keep what we have; the page still shows the album, with its songs
      // saved on this computer when there's no server.
      if (!mounted || _loaded) return;
      final saved = [
        if (canDownload)
          for (final d in downloads.songsOf(widget.album))
            if (d.done) d.item,
      ];
      setState(() {
        _tracks = saved;
        _failed = saved.isEmpty;
      });
    }
  }

  Widget? _cover(MediaItem track) {
    final cover = track.cover;
    if (cover == null) return null;
    return HonuImage(
      url: _jf.imageUrl(cover, maxWidth: 96),
      headers: _jf.headers,
      width: 96,
      blurHash: track.blurHash(cover),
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
            listenable: music.changes,
            builder: (context, _) => _build(context, music),
          );
  }

  /// The pod's colour, which the back button, the seek bar and the page's
  /// ground share: the playing song's art on Now Playing, else the album's
  /// (a playlist's own page keeps its cover's while its songs play).
  Color? _podTint(MusicPlayer? music, bool nowPlaying) =>
      nowPlaying && !(_album.isPlaylist && !widget.queueOnly)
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
    // Now Playing, the music gone (the queue ran out, or stopped): this
    // page goes, not one opened over it.
    if (queueOnly && nowPlaying) _hadMusic = true;
    if (queueOnly && !nowPlaying && _hadMusic && !_closed) {
      _closed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeOwnPage(context);
      });
    }
    // Album (not on the queue page), Queue, and Lyrics when the playing
    // song has them.
    final tabs = {
      if (!queueOnly) _Tab.album: _album.isPlaylist ? 'Playlist' : 'Album',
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
    // device's queue, which can't be reordered from here. So can a
    // playlist's you may change, all of them (the queue's from Up next).
    final skip = inQueue ? 1 : 0;
    final drag =
        desktopLayout &&
        (inQueue ? music is! RemoteMusic : _edits != null && tab == _Tab.album);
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
      songId: track.id,
      // A playlist's songs: their place in it, not on their album.
      number: _album.isPlaylist ? i + 1 : track.indexNumber ?? i + 1,
      title: track.name,
      length: track.runtime,
      playing: inQueue ? i == 0 : current?.id == track.id,
      paused: !(music?.playing ?? false),
      // The queue's: the playing song's art; else the page's.
      accent: artAccent(
        context,
        inQueue ? blurHashColour(current?.artBlurHash) : _tint,
      ),
      // Queue and playlist songs come from anywhere: art and artist
      // instead of a number (Figma M22e).
      showArt: inQueue || _album.isPlaylist,
      cover: inQueue || _album.isPlaylist ? _cover(track) : null,
      // The playing song has its
      // bars; no words beside them.
      subtitle: inQueue
          ? [
              ?track.artist,
              // In a jam: who added it.
              if (jams.addedBy(music, music.index + i) case final who?)
                'Added by $who',
            ].join(' · ')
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
      // A playlist's own Settings, as on the phone (Figma M22i).
      settings: _album.isPlaylist && !queueOnly
          ? (host) => playlistRows(
              host,
              _jf,
              _album,
              rights: _rights,
              songs: _tracks,
              close: closeLibrary,
              deleted: () {
                if (mounted) Navigator.of(context).maybePop();
              },
            )
          : null,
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
          // On Now Playing, Space plays and pauses.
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
                            // Keyed, as the songs: without, one coming or going
                            // rebuilt the list, which lost its place.
                            key: const ValueKey('seek'),
                            // In line with the back button, the same in from
                            // the right.
                            left: backLeft,
                            width: artSide(context) - 2 * backLeft,
                            bottom:
                                50 +
                                (podSize.height -
                                        MusicSeekBar.height * podScale) /
                                    2,
                            height: MusicSeekBar.height * podScale,
                            child: ExcludeFocus(
                              excluding: _menuOpen,
                              child: MusicSeekBar(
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
                            key: const ValueKey('still'),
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
                          key: const ValueKey('songs'),
                          // Wider than the text by [_aside], in reach of
                          // the mouse.
                          left: besideArt(context) - _aside.left,
                          right: podRight(context) - _aside.right,
                          top: HonuSpace.besideBack,
                          // Lyrics carry on behind the glass pod and fade out under
                          // it (the lists stop a little above it).
                          bottom: tab == _Tab.lyrics
                              ? 0
                              : podTopFromBottom + 40,
                          // Out of reach while the pod menu is open, so moving in the
                          // menu stays in the pod.
                          child: ExcludeFocus(
                            excluding: _menuOpen,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: _aside,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Desktop: the album (Now Playing) or the
                                      // artist (an album) opens with a click.
                                      // A playlist: who made it, in the
                                      // artist's place (a click lists everyone
                                      // who may edit it; on TV, Settings does).
                                      if (album.isPlaylist && !queueOnly)
                                        PlaylistMakersBuilder(
                                          jellyfin: _jf,
                                          item: album,
                                          builder: (context, makers) => _Line(
                                            [
                                              if (makers != null)
                                                (
                                                  makers.line,
                                                  () => showPlaylistMakers(
                                                    context,
                                                    album,
                                                    makers,
                                                  ),
                                                ),
                                            ],
                                            separator: '',
                                            colour: c.textSecondary,
                                          ),
                                        )
                                      else
                                        _Line(
                                          queueOnly
                                              ? [
                                                  ('Now playing', null),
                                                  if (music?.playingFrom
                                                      case final from?)
                                                    (
                                                      from.name,
                                                      () => _openAlbum(from),
                                                    ),
                                                ]
                                              : [
                                                  if (album.artist
                                                      case final a?)
                                                    (a, _artistOpener(album)),
                                                  if (album.year != null)
                                                    ('${album.year}', null),
                                                ],
                                          separator: '   /   ',
                                          colour: c.textSecondary,
                                        ),
                                      const SizedBox(height: 20),
                                      FittedTitle(
                                        queueOnly
                                            ? current?.name ?? ''
                                            : album.name,
                                        color: c.textPrimary,
                                      ),
                                      const SizedBox(height: 20),
                                      _Line(
                                        queueOnly
                                            ? [
                                                if (current?.artist
                                                    case final a?)
                                                  (a, _artistOpener(current!)),
                                              ]
                                            : [
                                                (
                                                  album.isPlaylist
                                                      ? 'Playlist'
                                                      : 'Album',
                                                  null,
                                                ),
                                                if (_tracks.isNotEmpty)
                                                  (count, null),
                                                if (total > Duration.zero)
                                                  (shortLength(total), null),
                                                if (!album.isPlaylist)
                                                  if (songFormats(_tracks)
                                                      case final f?)
                                                    (f, null),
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
                                        SizedBox(
                                          height: tab == _Tab.lyrics ? 4 : 24,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: tab == _Tab.lyrics
                                      ? Padding(
                                          padding: _aside,
                                          child: ListenableBuilder(
                                            listenable: music!, // the clock too
                                            builder: (context, _) => _LyricsView(
                                              // Left: the tab before Lyrics.
                                              onSide: (d) => _fromTabs(
                                                d,
                                                tabs.keys.toList(),
                                                0,
                                              ),
                                              tabNode: _tabNodes[_Tab.lyrics]!,
                                              focusNode: _lyricsNode,
                                              lines: _lyrics,
                                              position: music.value.position,
                                            ),
                                          ),
                                        )
                                      : inQueue && rows.isEmpty
                                      ? Padding(
                                          padding: _aside,
                                          child: HonuMessage(
                                            icon: HonuIcons.song,
                                            compact: true,
                                            title: 'Nothing playing',
                                            body: desktopLayout
                                                ? 'Play a song, or right-click one to add it.'
                                                : 'Play a song, or press X on one to add it.',
                                          ),
                                        )
                                      : !inQueue && rows.isEmpty && _failed
                                      ? Padding(
                                          padding: _aside,
                                          child: HonuLoadFailed(onRetry: _load),
                                        )
                                      : !inQueue &&
                                            rows.isEmpty &&
                                            _loaded &&
                                            _edits != null
                                      ? Padding(
                                          padding: _aside,
                                          child: Align(
                                            alignment: Alignment.topLeft,
                                            child: AddSongsPrompt(
                                              accent: artAccent(context, _tint),
                                            ),
                                          ),
                                        )
                                      // The rows' highlight reaches 16 past
                                      // both margins (as an artist's top songs),
                                      // so their numbers and times stay on
                                      // them, level with the pod's ends.
                                      : SingleChildScrollView(
                                          controller: _list,
                                          // The scrollbar gets its own lane on the right.
                                          padding: const EdgeInsets.only(
                                            right: 12,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              for (final (i, track)
                                                  in rows.indexed.take(
                                                    drag ? skip : rows.length,
                                                  )) ...[
                                                if (inQueue && i == 1) upNext,
                                                row(i, track),
                                              ],
                                              // Desktop: click and drag an
                                              // up-next song to move it.
                                              if (drag &&
                                                  rows.length > skip) ...[
                                                if (inQueue) upNext,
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
                                                    itemCount:
                                                        rows.length - skip,
                                                    proxyDecorator:
                                                        (
                                                          child,
                                                          _,
                                                          _,
                                                        ) => _UnderPointer(
                                                          pointer: _dragAt,
                                                          child: PlasticPill.soft(
                                                            base:
                                                                c.surfaceFloat,
                                                            radius: 0,
                                                            child: child,
                                                          ),
                                                        ),
                                                    onReorderItem: (from, to) =>
                                                        inQueue
                                                        ? music.reorder(
                                                            music.index +
                                                                1 +
                                                                from,
                                                            music.index +
                                                                1 +
                                                                to,
                                                          )
                                                        : setState(
                                                            () => _tracks =
                                                                _edits!.move(
                                                                  _tracks,
                                                                  from,
                                                                  to,
                                                                ),
                                                          ),
                                                    itemBuilder: (_, i) =>
                                                        ReorderableDragStartListener(
                                                          key: ValueKey((
                                                            rows[i + skip].id,
                                                            i,
                                                          )),
                                                          index: i,
                                                          child: row(
                                                            i + skip,
                                                            rows[i + skip],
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
                          key: const ValueKey('pod'),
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
                                          (libraryShown || album.isPlaylist) &&
                                              !widget.queueOnly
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
                                            onPressed: () =>
                                                toggleFavourite(_jf, album, () {
                                                  if (mounted) setState(() {});
                                                }),
                                          ),
                                          Expanded(
                                            child: Center(
                                              // An album's: its format
                                              // (its songs are numbered);
                                              // too long, it scrolls.
                                              child: HonuMarquee(
                                                [
                                                      if (_tracks.isNotEmpty &&
                                                          (album.isPlaylist ||
                                                              !canDownload))
                                                        count,
                                                      if (total > Duration.zero)
                                                        shortLength(total),
                                                      if (!album.isPlaylist)
                                                        ?songFormats(_tracks),
                                                    ]
                                                    .map(HonuText.label)
                                                    .join(' · '),
                                                active: true,
                                                align: TextAlign.center,
                                                style: podLabel(context),
                                              ),
                                            ),
                                          ),
                                          // On the right as on the phone,
                                          // Settings (if there) after it.
                                          if (canDownload)
                                            DownloadButton(
                                              jellyfin: _jf,
                                              items: _tracks,
                                              from: album,
                                            ),
                                          // A playlist's: for everyone.
                                          if (librarySettingsButton(
                                                always: album.isPlaylist,
                                              )
                                              case final settings?)
                                            settings
                                          else if (!canDownload)
                                            const SizedBox(width: 52),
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
        icon: music.going ? HonuIcons.pause : HonuIcons.play,
        semanticLabel: music.going ? 'Pause' : 'Play',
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
              child: ListenableBuilder(
                listenable: music, // the clock too
                builder: (context, _) => Text(
                  '${formatTime(music.value.position)} / '
                  '${formatTime(music.value.duration)}',
                  style: podLabel(context),
                ),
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
              semanticLabel: 'Options',
              selected: settingsOpen,
              focusNode: settingsNode,
              onPressed: open,
            ),
        ],
      ),
    );
  }
}

/// An album's songs' format for its pod: "FLAC" when they share one; two
/// as "FLAC/MP3"; more, "Mixed"; null when none is known.
String? songFormats(Iterable<MediaItem> songs) {
  final all = {for (final s in songs) ?s.audioFormat};
  return switch (all.length) {
    0 => null,
    1 || 2 => all.join('/'),
    _ => 'Mixed',
  };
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
    final url = jf.fullImageUrl(cover); // full quality: half the screen
    final image = serverImage(url, jf.headers);
    return Image(
      image: image,
      key: ValueKey(cover),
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
          : (context, child, frame, sync) => frame == null
                ? PictureMeanwhile(
                    url: url,
                    image: image,
                    otherwise: const SizedBox(),
                  )
                : child,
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
