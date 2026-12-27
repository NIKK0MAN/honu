// A phone library (Figma M02, M10): title and search button (M02b narrows
// the grid in place), the Sort chip, then a
// 3-column poster grid that loads as you scroll. Movies and TV filter by
// genre, decade, Unwatched and Favourites; Books by genre and Favourites.
// Filters live in the sort sheet, never on the page.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';

import '../ui/reload_on_save.dart';
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/layout_mode.dart' show phoneWindow;
import '../core/session/settings.dart';
import '../features/onboarding/services.dart';
import '../features/library/explore_page.dart';
import '../ui/sort_sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_details.dart';
import 'phone_menu.dart';
import 'phone_sort_sheet.dart';
import 'phone_shell.dart'
    show PhoneExploreButton, PhoneFilterButton, PhoneSectionTop;
import 'phone_downloads.dart' show OfflineDim, PhoneOffline;
import 'phone_ui.dart';

typedef _Page = ({List<MediaItem> items, int total});

/// Books' views, as the desktop's pill: everything, or a shelf per author
/// or series.
enum _BookView {
  all('All'),
  author('By author'),
  series('By series');

  const _BookView(this.label);
  final String label;
}

class PhoneLibraryPage extends StatefulWidget {
  const PhoneLibraryPage({
    super.key,
    required this.jellyfin,
    required this.library,
    required this.title,
  });
  final Jellyfin jellyfin;
  final Library library;
  final String title;

  @override
  State<PhoneLibraryPage> createState() => _PhoneLibraryPageState();
}

class _PhoneLibraryPageState extends State<PhoneLibraryPage> with ReloadOnSave {
  // The posters already here again, in place: the scroll stays.
  @override
  void reloadSaved() {
    final gen = _generation;
    freshCopies(_jf, _items).then((fresh) {
      if (mounted && gen == _generation) setState(() => _items = fresh);
    }, onError: (Object _) {});
  }

  Jellyfin get _jf => widget.jellyfin;
  bool get _books => widget.library.collectionType == 'books';
  bool get _tv => widget.library.collectionType == 'tvshows';

  /// Sort keys: LibrarySort or BookSort, by name.
  Map<Enum, String> get _sorts => _books
      ? {for (final s in BookSort.values) s: s.label}
      : {for (final s in LibrarySort.values) s: s.label};

  SortChoice<Enum> get _none => (
    sort: _books ? BookSort.title : LibrarySort.dateAdded,
    only: const <String>{},
    genre: null,
    decade: null,
  );

  HonuSettings? get _settings => HonuServices.maybeOf(context)?.settings;

  // Starts from the sort last used here; filters start clear.
  late SortChoice<Enum> _choice = (
    sort:
        _sorts.keys
            .where((s) => s.name == _settings?.sortFor(widget.library.id))
            .firstOrNull ??
        _none.sort,
    only: const {},
    genre: null,
    decade: null,
  );

  List<MediaItem> _items = [];
  int? _total;

  _BookView _bookView = _BookView.all;

  /// By author or series: the whole shelf, then grouped (book libraries
  /// are small enough, as on the desktop).
  List<MediaItem>? _everything;

  void _showBooks(_BookView v) {
    setState(() => _bookView = v);
    if (v != _BookView.all) _loadEverything();
  }

  Future<void> _loadEverything() async {
    final gen = _generation;
    setState(() => _everything = null);
    final all = <MediaItem>[];
    try {
      while (true) {
        final page = await _fetch(all.length);
        if (!mounted || gen != _generation) return;
        all.addAll(page.items);
        if (page.items.isEmpty || all.length >= page.total) break;
      }
    } on JellyfinException {
      // Show what arrived.
    }
    if (mounted && gen == _generation) setState(() => _everything = all);
  }

  /// A shelf per author or series (books in none go last, together); a
  /// series in its order.
  List<(String, List<MediaItem>)> _shelves(List<MediaItem> books) {
    final byAuthor = _bookView == _BookView.author;
    final none = byAuthor ? 'Unknown author' : 'Not in a series';
    final groups = <String, List<MediaItem>>{};
    for (final b in books) {
      final key = (byAuthor ? b.author : b.bookSeries?.name) ?? none;
      (groups[key] ??= []).add(b);
    }
    if (!byAuthor) {
      for (final g in groups.values) {
        g.sort(
          (a, b) =>
              (a.bookSeries?.number ?? 0).compareTo(b.bookSeries?.number ?? 0),
        );
      }
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if ((a == none) != (b == none)) return a == none ? 1 : -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return [for (final k in keys) (k, groups[k]!)];
  }

  bool _loading = false;

  /// The first page didn't load; [_offline]: the server wasn't reached.
  bool _failed = false, _offline = false;
  bool _end = false;
  int _generation = 0; // ignores pages of an older choice

  /// Search (Figma M02b): null while the field is closed. Typing narrows
  /// the grid in place, after a pause.
  String? _search;
  final _field = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _typed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _search = q;
      _reload();
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _field.clear();
    final searched = _search?.trim().isNotEmpty ?? false;
    setState(() => _search = null);
    if (searched) _reload();
  }

  @override
  void initState() {
    super.initState();
    _more();
  }

  /// Downloaded: what's saved on this phone of this library's kind,
  /// newest first (TV: the series of saved episodes), all in one page.
  Future<_Page> _downloaded(int start) async {
    if (start > 0) return (items: const <MediaItem>[], total: 0);
    final ids = <String>{
      for (final d in downloads.all)
        if (d.done)
          if (_books
              ? d.item.isBook
              : _tv
              ? d.item.seriesId != null
              : (!d.item.isBook && !d.item.isTrack && d.item.seriesId == null))
            _tv ? d.item.seriesId! : d.item.id,
    };
    final q = _search?.trim().toLowerCase() ?? '';
    final items = [
      for (final i in await _jf.itemsById(ids.toList()))
        if (q.isEmpty || i.title.toLowerCase().contains(q)) i,
    ];
    return (items: items, total: items.length);
  }

  Future<_Page> _fetch(int start) {
    final c = _choice;
    if (c.only.contains('Downloaded')) return _downloaded(start);
    if (c.sort case final BookSort sort) {
      return _jf.books(
        widget.library.id,
        sort: sort,
        favourites: c.only.contains('Favourites'),
        genre: c.genre,
        start: start,
        // A computer's window: as the desktop's shelves ask, whose answer
        // does here.
        limit: phoneWindow ? 200 : 60,
        search: _search,
      );
    }
    return _jf.libraryItems(
      widget.library,
      (
        sort: c.sort as LibrarySort,
        unwatched: c.only.contains('Unwatched'),
        favourites: c.only.contains('Favourites'),
        genre: c.genre,
        decade: c.decade,
      ),
      start: start,
      search: _search,
    );
  }

  /// Explore (as the desktop's): the library as an endless wall of
  /// covers, following its sort and filters.
  void _explore() {
    final c = _choice;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: noSwipeBack,
        builder: (context) => switch (c.sort) {
          final BookSort sort => ExplorePage.books(
            jellyfin: _jf,
            libraryId: widget.library.id,
            choice: (
              sort: sort,
              only: c.only,
              genre: c.genre,
              decade: c.decade,
            ),
            onOpen: (item) => openPhoneItem(context, _jf, item),
          ),
          _ => ExplorePage.library(
            jellyfin: _jf,
            library: widget.library,
            query: (
              sort: c.sort as LibrarySort,
              unwatched: c.only.contains('Unwatched'),
              favourites: c.only.contains('Favourites'),
              genre: c.genre,
              decade: c.decade,
            ),
            onOpen: (item) => openPhoneItem(context, _jf, item),
          ),
        },
      ),
    );
  }

  Future<void> _set(SortChoice<Enum> c) async {
    _settings?.setSortFor(widget.library.id, c.sort.name);
    _choice = c;
    await _reload();
  }

  /// Starts the grid again from the top (a new choice or search).
  Future<void> _reload() async {
    setState(() {
      _items = [];
      _total = null;
      _loading = false;
      _end = false;
      _failed = _offline = false;
      _generation++;
    });
    if (_bookView != _BookView.all) unawaited(_loadEverything());
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    _loading = true;
    final gen = _generation;
    try {
      final page = await _fetch(_items.length);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        // An empty page ends it too, so it never keeps asking.
        _end = page.items.isEmpty || _items.length >= page.total;
      });
    } on JellyfinException catch (e) {
      if (mounted && gen == _generation) {
        // Further down: asked again on the next scroll.
        if (_items.isEmpty) {
          setState(() {
            _total ??= 0;
            _end = true;
            _failed = true;
            _offline = PhoneOffline.means(e);
          });
        }
      }
    } finally {
      if (gen == _generation) _loading = false;
    }
  }

  Future<void> _openSort() async {
    await showPhoneSortSheet<Enum>(
      context,
      eyebrow: widget.title,
      sorts: _sorts,
      choice: _choice,
      reset: _none,
      toggles: _books
          ? const ['Favourites', 'Downloaded']
          : const ['Unwatched', 'Favourites', 'Downloaded'],
      genres: _jf.genres(widget.library.id),
      decades: _books ? const [] : decades,
      onChanged: _set,
    );
  }

  String? _subtitle(MediaItem item) {
    if (_books) return item.author;
    if (_tv) {
      final n = item.childCount;
      return n == null ? null : '$n season${n == 1 ? '' : 's'}';
    }
    return null; // Figma M02: films show their title only
  }

  /// A poster (2:3), its title and a line under it; opens its page.
  Widget _tile(MediaItem item, double w) {
    final sub = _subtitle(item);
    return OfflineDim(
      jellyfin: _jf,
      item: item,
      child: _tileBody(item, w, sub),
    );
  }

  Widget _tileBody(
    MediaItem item,
    double w,
    String? sub, {
    VoidCallback? onTap,
  }) {
    return PhoneTap(
      look: PhoneLook.art,
      label: spokenItem(item, sub),
      onTap: onTap ?? () => openPhoneItem(context, _jf, item),
      onHold: () => showPhoneHoldMenu(
        context,
        _jf,
        item,
        onChanged: () => setState(() {}),
      ),
      child: PhonePoster(jellyfin: _jf, item: item, under: sub, width: w),
    );
  }

  /// A grid of posters, three across; [more]: loads the next page a few
  /// rows before its end.
  Widget _grid(
    List<MediaItem> items,
    Widget Function(MediaItem, double) tile, {
    bool more = false,
  }) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    sliver: SliverLayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        final n = phoneAcross(context);
        final w = (box.crossAxisExtent - (n - 1) * gap) / n;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: n,
            crossAxisSpacing: gap,
            mainAxisSpacing: 20,
            // Poster (2:3), two lines of title, and one more under it.
            mainAxisExtent:
                w * 1.5 +
                textRoom(context, (_books || _tv ? 52 : 32) + phoneTitleLine),
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            if (more && i >= items.length - 9) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _more());
            }
            return tile(items[i], w);
          },
        );
      },
    ),
  );

  /// Offline (Figma M25a): what's on this phone first, then the rest as
  /// last loaded, dimmed; the prompt if there's neither.
  List<Widget> _offlineSlivers(HonuColors c) {
    final saved = downloads.shelf(widget.library.collectionType);
    final ids = {for (final s in saved) s.item.id};
    final rest = [
      for (final i in _items)
        if (!ids.contains(i.id) && !downloads.has(i)) i,
    ];
    if (saved.isEmpty && rest.isEmpty) {
      return [SliverToBoxAdapter(child: PhoneOffline(jellyfin: _jf))];
    }
    return [
      if (saved.isNotEmpty) ...[
        const SliverToBoxAdapter(child: PhoneHeading('Downloaded')),
        _grid(
          [for (final s in saved) s.item],
          (item, w) => _tileBody(
            item,
            w,
            _subtitle(item),
            onTap: () => openSaved(
              context,
              _jf,
              saved.firstWhere((s) => s.item.id == item.id).saved,
              offline: true,
            ),
          ),
        ),
      ],
      if (rest.isNotEmpty) ...[
        const SliverToBoxAdapter(child: PhoneHeading('Not downloaded')),
        _grid(rest, _tile, more: true),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _jf.reachable,
    // Offline the page is the downloads; online each row marks its own.
    builder: (context, _) => ListenableBuilder(
      listenable: _jf.reachable.value ? Listenable.merge(const []) : downloads,
      builder: (context, _) => _page(context, online: _jf.reachable.value),
    ),
  );

  /// The top row, moved whole as it's pinned: its field keeps the keyboard.
  final _top = GlobalKey();

  Widget _page(BuildContext context, {required bool online}) {
    final c = context.colors;
    final everything = _everything;
    final filtered = _choice != _none;
    final n = filtersOn(_choice);
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          _TopSliver(
            pinned: _search != null,
            child: Padding(
              key: _top,
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  // ☰, the title, Sort and Explore, and the search button
                  // that grows into the search bar over them (Figma M02b).
                  PhoneSectionTop(
                    jellyfin: _jf,
                    title: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                    ),
                    child: PhoneSearchBar(
                      controller: _field,
                      open: _search != null,
                      onOpen: () => setState(() => _search = ''),
                      onClose: _closeSearch,
                      onChanged: _typed,
                      tools: [
                        PhoneFilterButton(on: n, onPressed: _openSort),
                        PhoneExploreButton(onPressed: _explore),
                      ],
                      // Clear of Sort, Explore and search; a long name
                      // shrinks to fit.
                      behind: Padding(
                        padding: const EdgeInsets.only(
                          right: 3 * phoneControl + 10,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            widget.title,
                            style: HonuPhoneText.title.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Books' views, as the desktop's pill (and Music's); not offline
          // (Figma M25b).
          if (_books && online)
            SliverPadding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              sliver: SliverToBoxAdapter(
                child: PhoneTabsPill(
                  fill: true,
                  tabs: [for (final v in _BookView.values) (v.name, v.label)],
                  chosen: _bookView.name,
                  onChoose: (id) => _showBooks(
                    _BookView.values.firstWhere((v) => v.name == id),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          if (!online)
            ..._offlineSlivers(c)
          else if (_total == 0 && _offline)
            SliverToBoxAdapter(child: PhoneOffline(jellyfin: _jf))
          else if (_total == 0 && _failed)
            SliverToBoxAdapter(
              child: PhoneOffline(
                jellyfin: _jf,
                text: 'The server answered, but not with this.',
                onRetry: _reload,
              ),
            )
          else if (_total == 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Text(
                      _search?.trim().isNotEmpty ?? false
                          ? 'Nothing for “${_search!.trim()}”.'
                          : filtered
                          ? 'Nothing matches these filters.'
                          : 'Nothing in ${widget.library.name} yet.',
                      style: HonuPhoneText.body.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    if (filtered)
                      PhoneChip(
                        label: 'Clear filters',
                        control: true,
                        onPressed: () => _set(_none),
                      ),
                  ],
                ),
              ),
            ),
          if (!online)
            ...[]
          else if (_books && _bookView != _BookView.all)
            // A shelf per author or series, as the desktop's.
            for (final (name, books)
                in everything == null
                    ? const <(String, List<MediaItem>)>[]
                    : _shelves(everything))
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhoneHeading(name),
                    SizedBox(
                      height:
                          phoneTile(context, 104) * 1.5 +
                          textRoom(context, 52 + phoneTitleLine),
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        itemCount: books.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, i) => SizedBox(
                          width: phoneTile(context, 104),
                          child: _tile(books[i], phoneTile(context, 104)),
                        ),
                      ),
                    ),
                  ],
                ),
              )
          else
            _grid(_items, _tile, more: true),
          const SliverToBoxAdapter(child: PhoneShellRoom()),
        ],
      ),
    );
  }
}

/// The page's top row: scrolls away with it, but stays put while searching.
class _TopSliver extends StatelessWidget {
  const _TopSliver({required this.pinned, required this.child});
  final bool pinned;
  final Widget child;

  @override
  Widget build(BuildContext context) => pinned
      ? PinnedHeaderSliver(
          child: ColoredBox(color: context.colors.ground, child: child),
        )
      : SliverToBoxAdapter(child: child);
}
