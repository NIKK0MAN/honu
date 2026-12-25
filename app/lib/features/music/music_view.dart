// The Music tab (Figma 10): title and album count, view chips (For you,
// Albums, Artists, Playlists, Songs, plus Sort for the long lists; genre is
// a filter in Sort),
// then the view. For you: rows of albums as CD cases (recently played,
// playlists, recently added, a few at random). The long lists load as you
// scroll; the row you're on holds the first row's spot, clear of the mini
// player.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ui/placeholders.dart';
import '../../ui/reload_on_save.dart';
import '../../ui/layout.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart';
import '../../ui/nav.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/edge_bounce.dart';
import '../../ui/focus_section.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/media.dart';
import '../../ui/plastic.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/sheet.dart';
import '../../ui/sort_sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../library/explore_page.dart';
import 'album_menu.dart';
import 'album_page.dart';
import 'new_playlist.dart';
import 'artist_page.dart';
import 'cover_tint.dart';
import 'playlist_makers.dart';
import 'song_menu.dart';

class MusicView extends StatefulWidget {
  const MusicView({
    super.key,
    required this.jellyfin,
    required this.library,
    this.entry,
    this.scroll,
  });

  /// The page's scrolling, from Home (Back goes to the top first).
  final ScrollController? scroll;

  final Jellyfin jellyfin;
  final Library library;

  /// Where Down from the nav bar lands: the chosen view's chip.
  final FocusNode? entry;

  @override
  State<MusicView> createState() => _MusicViewState();
}

enum _View {
  forYou('For you'),
  albums('Albums'),
  artists('Artists'),
  playlists('Playlists'),
  songs('Songs');

  const _View(this.label);
  final String label;

  MusicKind? get kind => switch (this) {
    artists => MusicKind.artists,
    albums => MusicKind.albums,
    songs => MusicKind.songs,
    _ => null,
  };
}

class _MusicViewState extends State<MusicView> with ReloadOnSave {
  @override
  void reloadSaved() => _refresh();

  Jellyfin get _jf => widget.jellyfin;
  late final _scroll = widget.scroll ?? ScrollController();
  final _rowScrolls = <int, ScrollController>{};

  ScrollController _rowScroll(int row) =>
      _rowScrolls.putIfAbsent(row, ScrollController.new);

  // For you rows: five albums across, like the Albums grid, each in a
  // fixed slot. Focus walks to the middle one; further right, the row
  // brings the next album into the middle and its disc then slides out.
  static const _slot = 240.0;
  double get _gap => tilesAcross(context, 5, _slot).gap;
  final _rowMoving = <int, ValueNotifier<bool>>{};
  final _rowAt = <int, int>{}; // the focused album in each row

  // One node per view segment; the first is Home's, for Down from the nav.
  late final _ownNodes = [
    for (var i = widget.entry == null ? 0 : 1; i < _View.values.length; i++)
      FocusNode(),
  ];
  late final _viewNodes = [?widget.entry, ..._ownNodes];
  final _sortNode = FocusNode();
  final _firstItem = FocusNode(); // the shown list's first item

  final _exploreNode = FocusNode();

  bool _inPill(FocusNode? n) =>
      _viewNodes.contains(n) || n == _sortNode || n == _exploreNode;

  /// Up, Down within the page, so the view pill acts like a nav bar: Down
  /// from it lands on the list's first item; Up from the list lands on the
  /// chosen view (not whichever segment is nearest).
  void _move(TraversalDirection d) {
    final from = FocusManager.instance.primaryFocus;
    if (d == TraversalDirection.down &&
        _inPill(from) &&
        _view != _View.forYou &&
        (_firstItem.context?.mounted ?? false)) {
      _firstItem.requestFocus();
      return;
    }
    from?.focusInDirection(d);
    if (d != TraversalDirection.up || _inPill(from)) return;
    // Focus moves at the end of this turn; then, if it reached the pill,
    // move it on to the chosen view.
    scheduleMicrotask(() {
      if (mounted && _inPill(FocusManager.instance.primaryFocus)) {
        _viewNodes[_view.index].requestFocus();
      }
    });
  }

  /// Bumpers walk the pill like a nav bar: the views, then Sort (when the
  /// view has one). Landing on a view shows it.
  void _step(int step) {
    // After the views: Explore, then Sort (when the view has one).
    final extras = [_exploreNode, if (_view.kind != null) _sortNode];
    final focus = FocusManager.instance.primaryFocus;
    final at = extras.contains(focus)
        ? _View.values.length + extras.indexOf(focus!)
        : _view.index;
    final to = (at + step).clamp(0, _View.values.length + extras.length - 1);
    if (to == at) return;
    if (to >= _View.values.length) {
      extras[to - _View.values.length].requestFocus();
      return;
    }
    if (to != _view.index) _show(_View.values[to]);
    _viewNodes[to].requestFocus();
  }

  /// Explore (Figma 19b): every album as an endless wall, following the
  /// Albums sort and filters.
  void _explore() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ExplorePage.music(
        jellyfin: _jf,
        libraryId: widget.library.id,
        query: _query(MusicKind.albums),
        onOpen: _open,
      ),
    ),
  );

  ValueNotifier<bool> _moving(int row) =>
      _rowMoving.putIfAbsent(row, () => ValueNotifier(false));

  void _follow(int row, int i, int count) {
    final c = _rowScroll(row);
    if (!c.hasClients) return;
    final step = _slot + _gap;
    final end = 96 * 2 + count * step - _gap - c.position.viewportDimension;
    final to = ((i - 2) * step).clamp(0.0, math.max(0.0, end)).toDouble();
    _moving(row).value = (to - c.offset).abs() > 1;
    c.animateTo(
      to,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  int? _albums;
  List<(String, List<MediaItem>)> _rows = const [];
  List<MediaItem> _playlists = const [];
  List<String>? _genres;

  _View _view = _View.forYou;
  // Each list keeps its own sort and filters while you switch views.
  final _queries = <MusicKind, MusicQuery>{};
  List<MediaItem> _items = [];
  int? _total;
  bool _loading = false, _end = false;
  bool _failed = false; // the list; no answer isn't "nothing here"
  bool _rowsFailed = false; // For you and Playlists
  int _generation = 0;

  // A list starts from the sort last used for it; filters start clear.
  MusicQuery _query(MusicKind kind) =>
      _queries[kind] ??
      (
        sort:
            MusicSort.forKind(kind)
                .where((s) => s.name == _settings?.sortFor(_sortKey(kind)))
                .firstOrNull ??
            MusicSort.name,
        favourites: false,
        genre: null,
        decade: null,
      );

  HonuSettings? get _settings => HonuServices.maybeOf(context)?.settings;
  String _sortKey(MusicKind kind) => '${widget.library.id}/${kind.name}';

  void _show(_View view, {MusicQuery? query}) {
    final kind = view.kind;
    if (kind != null && query != null) {
      _queries[kind] = query;
      _settings?.setSortFor(_sortKey(kind), query.sort.name);
    }
    setState(() {
      _view = view;
      _items = [];
      _total = null;
      _loading = false;
      _failed = false;
      _end = kind == null;
      _generation++;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _more();
  }

  Future<void> _more() async {
    final kind = _view.kind;
    if (kind == null || _loading || _end) return;
    _loading = true;
    final gen = _generation;
    try {
      final page = await _jf.musicItems(
        widget.library.id,
        kind,
        _query(kind),
        start: _items.length,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        _end = page.items.isEmpty || _items.length >= page.total;
      });
    } on JellyfinException {
      if (mounted && gen == _generation) {
        // Further down: asked again on the next scroll.
        if (_items.isEmpty) setState(() => _failed = true);
      }
    } finally {
      if (gen == _generation) _loading = false;
    }
  }

  Future<List<String>> _loadGenres() async {
    final known = _genres;
    if (known != null) return known;
    try {
      final genres = await _jf.genres(widget.library.id);
      if (mounted) setState(() => _genres = genres);
      return genres;
    } on JellyfinException {
      return const [];
    }
  }

  Future<void> _openSort(MusicKind kind) async {
    final genres = kind == MusicKind.artists
        ? const <String>[]
        : await _loadGenres();
    if (!mounted) return;
    final q = _query(kind);
    await showHonuSheet<void>(
      context,
      SortSheet<MusicSort>(
        eyebrow: 'Music · ${_view.label}',
        sorts: {for (final s in MusicSort.forKind(kind)) s: s.label},
        choice: (
          sort: q.sort,
          only: {if (q.favourites) 'Favourites'},
          genre: q.genre,
          decade: q.decade,
        ),
        reset: (
          sort: MusicSort.name,
          only: const {},
          genre: null,
          decade: null,
        ),
        toggles: const ['Favourites'],
        genres: genres,
        decades: kind == MusicKind.albums ? decades : const [],
        onChanged: (c) => _show(
          _view,
          query: (
            sort: c.sort,
            favourites: c.only.contains('Favourites'),
            genre: c.genre,
            decade: c.decade,
          ),
        ),
      ),
    );
  }

  void _playSongs(int start) =>
      HonuServices.maybeOf(context)?.music?.play(_jf, _items, start: start);

  @override
  void initState() {
    super.initState();
    showMusicAlbums.addListener(_toAlbums);
    _load();
  }

  /// Saved, a playlist changed or Cmd+R: For you's rows and the list
  /// showing, again in place (the scroll stays).
  void _refresh() {
    _load();
    if (_view.kind == null) return;
    final gen = _generation;
    freshCopies(_jf, _items).then((fresh) {
      if (mounted && gen == _generation) setState(() => _items = fresh);
    }, onError: (Object _) {});
  }

  void _toAlbums() => _show(_View.albums);

  @override
  void dispose() {
    showMusicAlbums.removeListener(_toAlbums);
    if (widget.scroll == null) _scroll.dispose();
    for (final c in _rowScrolls.values) {
      c.dispose();
    }
    for (final n in _rowMoving.values) {
      n.dispose();
    }
    for (final n in _ownNodes) {
      n.dispose();
    }
    _sortNode.dispose();
    _exploreNode.dispose();
    _firstItem.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.library.id;
    try {
      final (count, played, playlists, latest, random) = await (
        _jf.albumCount(id),
        _jf.recentlyPlayedAlbums(),
        _jf.playlists(),
        _jf.latestAlbums(id),
        _jf.randomAlbums(id),
      ).wait;
      if (!mounted) return;
      setState(() {
        _rowsFailed = false;
        _albums = count;
        _playlists = playlists;
        _rows = [
          ('Recently played', played),
          ('Playlists', playlists),
          ('Recently added', latest),
          ('Something different', random),
        ].where((r) => r.$2.isNotEmpty).toList();
      });
    } on Object {
      // What's here stays.
      if (mounted && _albums == null) setState(() => _rowsFailed = true);
    }
  }

  void _open(MediaItem item) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => item.isArtist
          ? ArtistPage(jellyfin: _jf, artist: item)
          : AlbumPage(jellyfin: _jf, album: item),
    ),
  );

  Widget _art(MediaItem item, int width) {
    final c = context.colors;
    final cover = item.cover;
    return cover == null
        // No picture: an artist gets their own gradient (Figma 00E).
        ? item.isArtist
              ? ProfileTone(name: item.name)
              : ColoredBox(color: c.surfaceGlass)
        : HonuImage(
            url: _jf.imageUrl(cover, maxWidth: width),
            headers: _jf.headers,
            width: width,
            blurHash: item.blurHash(cover),
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kind = _view.kind;
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => _move(i.direction),
        ),
        // Bumpers anywhere on this tab step its own view pill (the top nav
        // bar's tabs only change from the nav bar itself).
        TabIntent: CallbackAction<TabIntent>(onInvoke: (i) => _step(i.step)),
      },
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(96, 190, 96, 40),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 28,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: 24,
                    children: [
                      Text(
                        'Music',
                        style: HonuText.section.copyWith(color: c.textPrimary),
                      ),
                      if (_albums != null)
                        Text(
                          HonuText.label(
                            kind != null && _total != null
                                ? '$_total ${_total == 1 ? _view.label.substring(0, _view.label.length - 1) : _view.label}'
                                : '$_albums album${_albums == 1 ? '' : 's'}',
                          ),
                          style: HonuText.labelStyle.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  Row(
                    spacing: 16,
                    children: [
                      // Views as segments, like a show's seasons: the chosen
                      // one is filled, and focus on it is a ring around it.
                      // Gives way (it scrolls inside) when there's
                      // no room beside Sort and Explore.
                      Flexible(
                        child: HonuSegmented<_View>(
                          options: {for (final v in _View.values) v: v.label},
                          selected: _view,
                          focusNodes: _viewNodes,
                          onChanged: (v) => v == _view ? null : _show(v),
                        ),
                      ),
                      HonuChipGroup(
                        children: [
                          // Explore stays put; Sort comes and goes after it.
                          HonuChip(
                            label: 'Explore',
                            icon: HonuIcons.grid,
                            selected: false,
                            focusNode: _exploreNode,
                            onPressed: _explore,
                          ),
                          if (kind != null)
                            HonuChip(
                              label: sortLabel(
                                _query(kind).sort.label,
                                _filters(kind),
                              ),
                              icon: HonuIcons.filter,
                              selected: _filters(kind) > 0,
                              focusNode: _sortNode,
                              onPressed: () => _openSort(kind),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ..._body(c),
        ],
      ),
    );
  }

  List<Widget> _body(HonuColors c) {
    // Room below so the last row can still move up to the first row's spot.
    const pad = EdgeInsets.fromLTRB(96, 0, 96, laneRoom);
    final kind = _view.kind;
    if (kind == null ? _rowsFailed : _failed) {
      return [
        SliverToBoxAdapter(
          child: HonuLoadFailed(
            onRetry: () {
              if (kind != null) return _show(_view);
              setState(() => _rowsFailed = false);
              _load();
            },
          ),
        ),
      ];
    }
    if (kind == null ? _albums == null : _total == null) return [_ghosts()];
    switch (_view) {
      case _View.forYou:
        return [
          SliverPadding(
            padding: const EdgeInsets.only(bottom: laneRoom),
            sliver: SliverToBoxAdapter(child: _forYou(c)),
          ),
        ];
      case _View.playlists:
        return [_albumGrid(_playlists, pad, newPlaylist: true)];
      case _View.albums:
        return [_albumGrid(_items, pad, paged: true)];
      case _View.artists:
        return [
          SliverPadding(
            padding: pad,
            sliver: SliverGrid.builder(
              gridDelegate: _artistGrid,
              itemCount: _items.length,
              itemBuilder: (context, i) {
                _maybeMore(i);
                final a = _items[i];
                return ArtistTile(
                  focusNode: i == 0 ? _firstItem : null,
                  name: a.name,
                  art: _art(a, 400),
                  onFocus: () => liftToLane(),
                  onSelect: () => _open(a),
                );
              },
            ),
          ),
        ];
      case _View.songs:
        return [
          SliverPadding(
            padding: pad,
            sliver: SliverList.builder(
              itemCount: _items.length,
              itemBuilder: (context, i) {
                _maybeMore(i);
                final s = _items[i];
                // X: the song's menu (play next, add to queue, artist...).
                return Actions(
                  actions: {
                    MenuIntent: CallbackAction<MenuIntent>(
                      onInvoke: (_) {
                        final music = HonuServices.maybeOf(context)?.music;
                        if (music == null) return null;
                        return showSongMenu(
                          context,
                          _jf,
                          music,
                          s,
                          onPlayNow: () => _playSongs(i),
                          onChanged: () => setState(() {}),
                        );
                      },
                    ),
                  },
                  child: _SongRow(
                    focusNode: i == 0 ? _firstItem : null,
                    title: s.name,
                    detail: [?s.artist, ?s.album].join(' · '),
                    length: s.runtime,
                    art: _art(s, 96),
                    onFocus: () => liftToLane(),
                    onSelect: () => _playSongs(i),
                  ),
                );
              },
            ),
          ),
        ];
    }
  }

  /// The view's shape while it loads.
  Widget _ghosts() => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 96),
    sliver: switch (_view) {
      _View.songs => const GhostGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 1,
          mainAxisExtent: 96,
        ),
        size: Size(1728, 80),
        count: 6,
      ),
      _View.artists => GhostGrid(
        gridDelegate: _artistGrid,
        size: const Size.square(240),
        round: true,
      ),
      _View.forYou => SliverToBoxAdapter(child: _ghostRows()),
      _ => GhostGrid(
        gridDelegate: _albumCases,
        size: const Size.square(240),
        count: 10,
      ),
    },
  );

  /// For you's first two rows: a label, covers and their captions.
  Widget _ghostRows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 44,
    children: [
      for (var i = 0; i < 2; i++)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 20,
          children: [
            // Empty lines of the real text: the same height as it.
            Stack(
              alignment: Alignment.centerLeft,
              children: [
                Text(' ', style: HonuText.labelStyle),
                const Ghost(size: Size(200, 14)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                spacing: 12,
                children: [
                  Row(
                    spacing: _gap,
                    children: [
                      for (
                        var j = 0;
                        j < tilesAcross(context, 5, _slot).count;
                        j++
                      )
                        const Ghost(size: Size.square(_slot)),
                    ],
                  ),
                  Text(' ', style: HonuText.tileTitle),
                  Text(' ', style: HonuText.labelStyle),
                ],
              ),
            ),
          ],
        ),
    ],
  );

  SliverGridDelegate get _artistGrid => _across(6, 300);

  // Five across leaves room for a focused case's disc.
  SliverGridDelegate get _albumCases => _across(5, 330);

  SliverGridDelegate _across(int full, double height) {
    final (:count, :gap) = tilesAcross(context, full, _slot);
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      crossAxisSpacing: gap,
      mainAxisSpacing: 40,
      mainAxisExtent: height,
    );
  }

  void _maybeMore(int i) {
    if (i >= _items.length - 12) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _more());
    }
  }

  Widget _albumGrid(
    List<MediaItem> items,
    EdgeInsets pad, {
    bool paged = false,
    bool newPlaylist = false,
  }) {
    final first = newPlaylist ? 1 : 0;
    return SliverPadding(
      padding: pad,
      sliver: SliverGrid.builder(
        gridDelegate: _albumCases,
        itemCount: items.length + first,
        itemBuilder: (context, i) {
          if (newPlaylist && i == 0) return _newPlaylistTile();
          i -= first;
          if (paged) _maybeMore(i);
          final a = items[i];
          return AlbumMenu(
            jellyfin: _jf,
            album: a,
            child: PlaylistMakersBuilder(
              jellyfin: _jf,
              item: a,
              builder: (context, makers) => HonuAlbum(
                discTint: () => coverTint(_jf, a),
                blurHash: a.blurHash(a.cover),
                focusNode: i + first == 0 ? _firstItem : null,
                title: a.name,
                subtitle: a.isPlaylist ? makers?.line : a.artist,
                art: _art(a, 480),
                widen: false,
                onFocusChange: (on) => on ? liftToLane() : null,
                onSelect: () => _open(a),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The Playlists view's first case: makes a new playlist (Figma 10f).
  Widget _newPlaylistTile() {
    final c = context.colors;
    return HonuAlbum(
      focusNode: _firstItem,
      title: 'New playlist',
      // Flat, like the phone's (M22a): no disc to slide out.
      art: ColoredBox(
        color: c.surfaceGlass,
        child: Center(
          child: HonuIcon(HonuIcons.plus, size: 64, color: c.textPrimary),
        ),
      ),
      slideDisc: false,
      widen: false,
      onFocusChange: (on) => on ? liftToLane() : null,
      onSelect: () async {
        final id = await showNewPlaylist(context, _jf);
        if (id == null || !mounted) return;
        _load();
        // Its new, empty page (Figma M22f).
        final MediaItem made;
        try {
          made = await _jf.item(id);
        } on JellyfinException {
          return; // made; it's in the list when that loads
        }
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AlbumPage(jellyfin: _jf, album: made),
          ),
        );
      },
    );
  }

  /// How many filters the view of [kind] has on.
  int _filters(MusicKind kind) => [
    _query(kind).favourites,
    _query(kind).genre != null,
    _query(kind).decade != null,
  ].where((on) => on).length;

  Widget _forYou(HonuColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, row) in _rows.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 44),
          child: FocusSection(
            controller: _scroll,
            toLane: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 96),
                  child: Text(
                    HonuText.label(row.$1),
                    style: HonuText.labelStyle.copyWith(color: c.textSecondary),
                  ),
                ),
                EdgeBounce(
                  atStart: () => _rowAt[i] == 0,
                  atEnd: () => _rowAt[i] == row.$2.length - 1,
                  child: SingleChildScrollView(
                    controller: _rowScroll(i),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 96,
                      vertical: 6,
                    ),
                    clipBehavior: Clip.none,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: _gap,
                      children: [
                        for (final (j, a) in row.$2.indexed)
                          AlbumMenu(
                            jellyfin: _jf,
                            album: a,
                            child: PlaylistMakersBuilder(
                              jellyfin: _jf,
                              item: a,
                              builder: (context, makers) => HonuAlbum(
                                discTint: () => coverTint(_jf, a),
                                blurHash: a.blurHash(a.cover),
                                widen: false,
                                discWait: _moving(i),
                                onFocusChange: (on) {
                                  if (!on) return;
                                  _rowAt[i] = j;
                                  _follow(i, j, row.$2.length);
                                },
                                title: a.name,
                                subtitle: a.isPlaylist
                                    ? makers?.line
                                    : a.artist,
                                art: _art(a, 480),
                                onSelect: () => _open(a),
                              ),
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
    ],
  );
}

/// An artist: round picture and name.
class ArtistTile extends StatelessWidget {
  const ArtistTile({
    super.key,
    this.focusNode,
    required this.name,
    required this.art,
    this.onFocus,
    required this.onSelect,
    this.size = 240,
  });

  final FocusNode? focusNode;
  final String name;
  final Widget art;
  final VoidCallback? onFocus;
  final VoidCallback onSelect;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      semanticLabel: name,
      reveal: onFocus == null,
      onFocusChange: (on) => on ? onFocus?.call() : null,
      builder: (context, focused) => SizedBox(
        width: size,
        child: Column(
          spacing: 14,
          children: [
            Container(
              width: size,
              height: size,
              foregroundDecoration: BoxDecoration(
                shape: BoxShape.circle,
                border: focused
                    ? Border.all(color: c.focusFill, width: 3)
                    : null,
              ),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.surfaceGlass,
                boxShadow: focused ? HonuEffects.lift(c) : null,
              ),
              child: ClipOval(child: art),
            ),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: HonuText.tileTitle.copyWith(color: c.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A song in the Songs list: art, title, artist and album, length.
class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.focusNode,
    required this.title,
    required this.detail,
    required this.length,
    required this.art,
    required this.onFocus,
    required this.onSelect,
  });

  static const height = 80.0;

  final FocusNode? focusNode;

  final String title;
  final String detail;
  final Duration length;
  final Widget art;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      semanticLabel: '$title, $detail, ${spokenTime(length)}',
      reveal: false,
      onFocusChange: (on) => on ? onFocus() : null,
      builder: (context, focused) {
        final dim = focused ? c.focusOn : c.textTertiary;
        return CustomPaint(
          painter: focused
              ? PlasticFace.painter(context, radius: HonuRadius.pill)
              : null,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 16),

            foregroundDecoration: focused
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.borderHairline)),
                  ),
            child: Row(
              spacing: 18,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox.square(
                    dimension: 52,
                    child: ColoredBox(color: c.surfaceGlass, child: art),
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
                        style: HonuText.bodyMedium.copyWith(
                          color: focused ? c.focusOn : c.textPrimary,
                        ),
                      ),
                      Text(
                        HonuText.label(detail),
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
          ),
        );
      },
    );
  }
}
