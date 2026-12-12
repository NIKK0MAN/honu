// A phone library (Figma M02, M10): title and search button (M02b narrows
// the grid in place), the Sort chip, then a
// 3-column poster grid that loads as you scroll. Movies and TV filter by
// genre, decade, Unwatched and Favourites; Books by genre and Favourites.
// Filters live in the sort sheet, never on the page.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/session/settings.dart';
import '../features/onboarding/services.dart';
import '../ui/icons.dart';
import '../ui/sort_sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_details.dart';
import 'phone_sort_sheet.dart';
import 'phone_ui.dart';

typedef _Page = ({List<MediaItem> items, int total});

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

class _PhoneLibraryPageState extends State<PhoneLibraryPage> {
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
  bool _loading = false;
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
    FocusScope.of(context).unfocus();
    final searched = _search?.trim().isNotEmpty ?? false;
    setState(() => _search = null);
    if (searched) _reload();
  }

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<_Page> _fetch(int start) {
    final c = _choice;
    if (c.sort case final BookSort sort) {
      return _jf.books(
        widget.library.id,
        sort: sort,
        favourites: c.only.contains('Favourites'),
        genre: c.genre,
        start: start,
        limit: 60,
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
      _generation++;
    });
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
    } on JellyfinException {
      if (mounted && gen == _generation) {
        setState(() {
          _total ??= 0;
          _end = true;
        });
      }
    } finally {
      if (gen == _generation) _loading = false;
    }
  }

  Future<void> _openSort() async {
    List<String> genres;
    try {
      genres = await _jf.genres(widget.library.id);
    } on JellyfinException {
      genres = const [];
    }
    if (!mounted) return;
    await showPhoneSortSheet<Enum>(
      context,
      eyebrow: widget.title,
      sorts: _sorts,
      choice: _choice,
      reset: _none,
      toggles: _books
          ? const ['Favourites']
          : const ['Unwatched', 'Favourites'],
      genres: genres,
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final filtered = _choice != _none;
    final n = filtersOn(_choice);
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  // The title and search button; the field and Cancel once
                  // it's open (the same height, so nothing below jumps).
                  SizedBox(
                    height: 48,
                    child: _search == null
                        ? Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.title,
                                  style: HonuPhoneText.title.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                              PhoneIconButton(
                                icon: HonuIcons.search,
                                semanticLabel: 'Search ${widget.title}',
                                onPressed: () => setState(() => _search = ''),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: PhoneField(
                                  controller: _field,
                                  semanticLabel: 'Search ${widget.title}',
                                  autofocus: true,
                                  textInputAction: TextInputAction.search,
                                  leading: HonuIcon(
                                    HonuIcons.search,
                                    size: 20,
                                    color: c.textSecondary,
                                  ),
                                  onChanged: _typed,
                                ),
                              ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _closeSearch,
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 12,
                                    top: 12,
                                    bottom: 12,
                                  ),
                                  child: Text(
                                    'Cancel',
                                    style: HonuPhoneText.body.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PhoneChip(
                      label: sortLabel(_sorts[_choice.sort]!, n),
                      lit: n > 0,
                      onPressed: _openSort,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_total == 0)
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
                        onPressed: () => _set(_none),
                      ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            // Room at the bottom for the tab bar.
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 200),
            sliver: SliverLayoutBuilder(
              builder: (context, box) {
                const gap = 12.0;
                final w = (box.crossAxisExtent - 2 * gap) / 3;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: gap,
                    mainAxisSpacing: 20,
                    // Poster (2:3) plus one or two lines under it.
                    mainAxisExtent: w * 1.5 + (_books || _tv ? 52 : 32),
                  ),
                  itemCount: _items.length,
                  itemBuilder: (context, i) {
                    // Load the next page a few rows before the end.
                    if (i >= _items.length - 9) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _more(),
                      );
                    }
                    final item = _items[i];
                    final sub = _subtitle(item);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => openPhoneItem(context, _jf, item),
                      child: Column(
                        spacing: 2,
                        children: [
                          SizedBox(
                            width: w,
                            height: w * 1.5,
                            child: PhoneArt(
                              jellyfin: _jf,
                              item: item,
                              image: item.poster,
                              width: w,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: HonuPhoneText.body.copyWith(
                              fontSize: 13,
                              color: c.textPrimary,
                            ),
                          ),
                          if (sub != null)
                            Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: HonuPhoneText.label.copyWith(
                                letterSpacing: 0,
                                color: c.textTertiary,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
