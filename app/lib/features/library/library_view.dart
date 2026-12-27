// A Movies or TV library (Figma 05, 05b, 06): title and count, sort and
// filter chips, then a 6-column poster grid that loads as you scroll.
// Shown under Home's nav bar when its tab is chosen.
import 'package:material_ui/material_ui.dart';

import '../playback/open_item.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/placeholders.dart';
import '../../ui/reload_on_save.dart';
import '../../ui/media.dart';
import '../../ui/message.dart';
import '../../ui/pod_lane.dart';
import '../../ui/sheet.dart';
import '../../ui/sort_sheet.dart';
import '../../ui/theme.dart';
import '../onboarding/services.dart';
import '../playback/item_menu.dart';
import 'explore_page.dart';
import '../../ui/tokens.dart';

class LibraryView extends StatefulWidget {
  const LibraryView({
    super.key,
    required this.jellyfin,
    required this.library,
    required this.onOpen,
    required this.onHome,
    required this.serverName,
    this.entry,
    this.scroll,
  });

  /// The page's scrolling, from Home (Back goes to the top first).
  final ScrollController? scroll;

  /// Where Down from the nav bar lands: the Sort chip.
  final FocusNode? entry;

  final Jellyfin jellyfin;
  final Library library;
  final ValueChanged<MediaItem> onOpen;

  /// "Go to Home" on an empty library.
  final VoidCallback onHome;
  final String serverName;

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

// TV: 6 posters 240 wide across the 1728 px between the margins; desktop
// (Figma D02): 7 at 213 (160 px in a 1440 window).
// A small desktop window has fewer.
double get _poster => desktopLayout ? 213 : 240;

class _LibraryViewState extends State<LibraryView> with ReloadOnSave {
  static const _none = (
    sort: LibrarySort.dateAdded,
    unwatched: false,
    favourites: false,
    genre: null,
    decade: null,
  );

  Jellyfin get _jf => widget.jellyfin;
  bool get _tv => widget.library.collectionType == 'tvshows';

  // Starts from the sort last used here; filters start clear.
  late LibraryQuery _query = (
    sort:
        LibrarySort.values
            .where((s) => s.name == _settings?.sortFor(widget.library.id))
            .firstOrNull ??
        _none.sort,
    unwatched: false,
    favourites: false,
    genre: null,
    decade: null,
  );

  HonuSettings? get _settings => HonuServices.maybeOf(context)?.settings;
  List<MediaItem> _items = [];
  int? _total;
  bool _loading = false;
  bool _end = false; // everything is loaded
  bool _failed = false; // no answer: not the same as nothing here
  int _generation = 0; // ignores pages of an older query
  late final _scroll = widget.scroll ?? ScrollController();

  @override
  void dispose() {
    if (widget.scroll == null) _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _more();
  }

  /// Saved or Cmd+R: the posters already here again, in place (the
  /// scroll stays).
  @override
  void reloadSaved() {
    final gen = _generation;
    freshCopies(_jf, _items).then((fresh) {
      if (mounted && gen == _generation) setState(() => _items = fresh);
    }, onError: (Object _) {});
  }

  Future<void> _set(LibraryQuery q) async {
    _settings?.setSortFor(widget.library.id, q.sort.name);
    setState(() {
      _query = q;
      _items = [];
      _total = null;
      _loading = false;
      _end = false;
      _failed = false;
      _generation++;
    });
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    _loading = true;
    final gen = _generation;
    try {
      final page = await _jf.libraryItems(
        widget.library,
        _query,
        start: _items.length,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        // An empty page also ends it, even if the count said more (items
        // removed meanwhile), so it never keeps asking.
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

  /// Figma 05b: one sheet for sorting and every filter.
  Future<void> _openSort() async {
    List<String> genres;
    try {
      genres = await _jf.genres(widget.library.id);
    } on JellyfinException {
      genres = const [];
    }
    if (!mounted) return;
    final q = _query;
    await showHonuSheet<void>(
      context,
      SortSheet<LibrarySort>(
        eyebrow: '${widget.library.name} · ${_count()}',
        sorts: {for (final s in LibrarySort.values) s: s.label},
        choice: (
          sort: q.sort,
          only: {if (q.unwatched) 'Unwatched', if (q.favourites) 'Favourites'},
          genre: q.genre,
          decade: q.decade,
        ),
        reset: (sort: _none.sort, only: const {}, genre: null, decade: null),
        toggles: const ['Unwatched', 'Favourites'],
        genres: genres,
        decades: decades,
        onChanged: (c) => _set((
          sort: c.sort,
          unwatched: c.only.contains('Unwatched'),
          favourites: c.only.contains('Favourites'),
          genre: c.genre,
          decade: c.decade,
        )),
      ),
    );
  }

  static int _filters(LibraryQuery q) => [
    q.unwatched,
    q.favourites,
    q.genre != null,
    q.decade != null,
  ].where((on) => on).length;

  String _count() {
    final n = _total;
    if (n == null) return '';
    return '$n ${_tv ? 'show' : 'movie'}${n == 1 ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = _query;
    // Figma 18e: nothing in the library at all (not just filtered away).
    if (_total == 0 && q == _none) {
      final kind = _tv ? 'TV shows' : 'movies';
      return HonuMessage(
        icon: _tv ? HonuIcons.tv : HonuIcons.film,
        title: 'No $kind yet',
        body:
            '${_tv ? 'Shows' : 'Movies'} added to the ${widget.serverName} '
            'server show up here. If you run the server, add a '
            '${_tv ? 'Shows' : 'Movies'} library in the Jellyfin dashboard.',
        actions: [HonuButton(label: 'Go to Home', onPressed: widget.onHome)],
      );
    }
    final (:count, :gap) = tilesAcross(context, desktopLayout ? 7 : 6, _poster);
    final grid = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      crossAxisSpacing: gap,
      mainAxisSpacing: 40,
      // Poster (2:3) plus its two lines.
      mainAxisExtent: _poster * 1.5 + 80,
    );
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          // Heading as in Figma 05: well clear of the nav bar (which ends at 135).
          padding: const EdgeInsets.fromLTRB(96, 190, 96, 32),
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
                      _tv ? 'TV shows' : 'Movies',
                      style: HonuText.section.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      HonuText.label(_count()),
                      style: HonuText.labelStyle.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
                HonuChipGroup(
                  children: [
                    // Explore first, as in Music and Books.
                    HonuChip(
                      label: 'Explore',
                      icon: HonuIcons.grid,
                      selected: false,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => ExplorePage.library(
                            jellyfin: _jf,
                            library: widget.library,
                            query: q,
                            // (This page may be gone: a narrow window.)
                            onOpen: (i) => mounted
                                ? widget.onOpen(i)
                                : openItem(context, _jf, i),
                          ),
                        ),
                      ),
                    ),
                    HonuChip(
                      label: sortLabel(q.sort.label, _filters(q)),
                      icon: HonuIcons.filter,
                      selected: _filters(q) > 0,
                      focusNode: widget.entry,
                      onPressed: _openSort,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_total == 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(96, 40, 96, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: [
                  Text(
                    'Nothing matches these filters.',
                    style: HonuText.body.copyWith(color: c.textSecondary),
                  ),
                  HonuButton(
                    label: 'Clear filters',
                    onPressed: () => _set(_none),
                  ),
                ],
              ),
            ),
          ),
        if (_failed)
          SliverToBoxAdapter(child: HonuLoadFailed(onRetry: () => _set(q)))
        else if (_total == null)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 96),
            sliver: GhostGrid(
              gridDelegate: grid,
              size: Size(_poster, _poster * 1.5),
            ),
          ),
        SliverPadding(
          // Room below so the last row can still move up to the first row's
          // spot, clear of the mini player.
          padding: const EdgeInsets.fromLTRB(96, 0, 96, laneRoom),
          sliver: SliverGrid.builder(
            gridDelegate: grid,
            itemCount: _items.length,
            itemBuilder: (context, i) {
              // Load the next page a couple of rows before the end.
              if (i >= _items.length - 12) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _more());
              }
              final item = _items[i];
              final seasons = item.childCount;
              return ItemMenu(
                jellyfin: _jf,
                item: item,
                onOpen: widget.onOpen,
                // Redraw with the item's new state (it updates in place).
                onChanged: () => setState(() {}),
                child: HonuPoster(
                  width: _poster,
                  title: item.title,
                  subtitle: _tv
                      ? (seasons == null
                            ? null
                            : '$seasons season${seasons == 1 ? '' : 's'}')
                      : item.years,
                  badge: item.newEpisodes == null
                      ? null
                      : '${item.newEpisodes} new',
                  art: item.poster == null
                      ? ColoredBox(color: c.surfaceGlass)
                      : HonuImage(
                          url: _jf.imageUrl(item.poster!, maxWidth: 480),
                          headers: _jf.headers,
                          width: 480,
                          blurHash: item.blurHash(item.poster),
                        ),
                  onSelect: () => widget.onOpen(item),
                  onFocusChange: (on) => on ? liftToLane() : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
