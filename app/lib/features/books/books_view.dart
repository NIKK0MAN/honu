// The Books tab (Figma 12): books as spines on a shelf, drawn by
// Honu from the title and the cover's colour; the focused book slides out
// and turns to show its cover, with its title, author and series below.
// All books on one shelf, or a shelf per author or per series; Sort and
// filter in the sheet, like the other libraries.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../open_page.dart';
import '../playback/open_item.dart';
import '../../ui/blurhash.dart';
import '../../ui/layout.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart';
import '../../ui/message.dart';
import '../../ui/controls.dart';
import '../../ui/focus_section.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/placeholders.dart';
import '../../ui/plastic.dart';
import '../../ui/pod_lane.dart';
import '../../ui/sheet.dart';
import '../../ui/sort_sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../library/explore_page.dart';
import '../music/cover_tint.dart';
import '../onboarding/services.dart';

class BooksView extends StatefulWidget {
  const BooksView({
    super.key,
    required this.jellyfin,
    required this.library,
    this.entry,
    this.scroll,
  });

  final Jellyfin jellyfin;
  final Library library;

  /// Where Down from the nav bar lands: the first view segment.
  final FocusNode? entry;

  /// The page's scrolling, from Home (Back goes to the top first).
  final ScrollController? scroll;

  @override
  State<BooksView> createState() => _BooksViewState();
}

enum _View {
  all('All'),
  author('By author'),
  series('By series');

  const _View(this.label);
  final String label;
}

class _BooksViewState extends State<BooksView> {
  Jellyfin get _jf => widget.jellyfin;
  late final _scroll = widget.scroll ?? ScrollController();
  HonuSettings? get _settings => HonuServices.maybeOf(context)?.settings;
  String get _sortKey => '${widget.library.id}/books';

  _View _view = _View.all;
  late SortChoice<BookSort> _choice = (
    sort:
        BookSort.values
            .where((s) => s.name == _settings?.sortFor(_sortKey))
            .firstOrNull ??
        BookSort.title,
    only: const <String>{},
    genre: null,
    decade: null,
  );
  List<MediaItem>? _books;
  int _generation = 0;

  // The view pill acts like a nav bar (as on Music): Up from the shelves
  // lands on the chosen view, bumpers walk the views then Sort. (Down lands
  // on a shelf's first book, or the one you were last on: FocusSection.)
  late final _ownNodes = [
    for (var i = widget.entry == null ? 0 : 1; i < _View.values.length; i++)
      FocusNode(),
  ];
  late final _viewNodes = [?widget.entry, ..._ownNodes];
  final _sortNode = FocusNode();
  final _exploreNode = FocusNode();

  bool _inPill(FocusNode? n) =>
      _viewNodes.contains(n) || n == _sortNode || n == _exploreNode;

  // One group node per shelf, to move between shelves whatever book you're
  // on (the nearest book straight above may not exist on a shorter shelf).
  final _shelfNodes = <FocusNode>[];
  int _shelfCount = 0;

  /// The books didn't load, which isn't the same as there being none.
  bool _failed = false;

  FocusNode _shelfNode(int i) {
    while (_shelfNodes.length <= i) {
      _shelfNodes.add(FocusNode(canRequestFocus: false, skipTraversal: true));
    }
    return _shelfNodes[i];
  }

  void _move(TraversalDirection d) {
    final from = FocusManager.instance.primaryFocus;
    final vertical = d == TraversalDirection.up || d == TraversalDirection.down;
    final shelf = _shelfNodes.indexWhere((n) => n.hasFocus);
    if (vertical && shelf >= 0 && shelf < _shelfCount) {
      final to = shelf + (d == TraversalDirection.down ? 1 : -1);
      if (to < 0) {
        _toPill(); // up from the first shelf
      } else if (to < _shelfCount) {
        // Its book you were last on (FocusSection), or its first.
        _shelfNodes[to].traversalDescendants.firstOrNull?.requestFocus();
      }
      return;
    }
    from?.focusInDirection(d);
    if (d != TraversalDirection.up || _inPill(from)) return;
    scheduleMicrotask(() {
      if (mounted && _inPill(FocusManager.instance.primaryFocus)) _toPill();
    });
  }

  /// Back up on the view pill: the chosen view, with the page back at its
  /// top so the heading shows in full.
  void _toPill() {
    _viewNodes[_view.index].requestFocus();
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _step(int step) {
    // After the views: Explore, then Sort.
    final extras = [_exploreNode, _sortNode];
    final focus = FocusManager.instance.primaryFocus;
    final at = extras.contains(focus)
        ? _View.values.length + extras.indexOf(focus!)
        : _view.index;
    final to = (at + step).clamp(0, _View.values.length + extras.length - 1);
    if (to == at) return;
    // Back to the top of the page, with the pill and heading in view (as
    // on Music).
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (to >= _View.values.length) {
      extras[to - _View.values.length].requestFocus();
      return;
    }
    setState(() => _view = _View.values[to]);
    _viewNodes[to].requestFocus();
  }

  @override
  void initState() {
    super.initState();
    refreshPages.addListener(_load); // Cmd+R
    _load();
  }

  @override
  void dispose() {
    refreshPages.removeListener(_load);
    if (widget.scroll == null) _scroll.dispose();
    for (final n in [..._ownNodes, ..._shelfNodes, _sortNode, _exploreNode]) {
      n.dispose();
    }
    super.dispose();
  }

  /// The whole shelf, a page at a time (book libraries are small enough
  /// to group by author and series here).
  Future<void> _load() async {
    final gen = ++_generation;
    final all = <MediaItem>[];
    try {
      while (true) {
        final page = await _jf.books(
          widget.library.id,
          sort: _choice.sort,
          favourites: _choice.only.contains('Favourites'),
          genre: _choice.genre,
          start: all.length,
        );
        if (gen != _generation) return;
        all.addAll(page.items);
        if (page.items.isEmpty || all.length >= page.total) break;
      }
    } on JellyfinException {
      // Show what arrived; nothing: what was here, or say so.
      if (all.isEmpty) {
        if (mounted && gen == _generation && _books == null) {
          setState(() => _failed = true);
        }
        return;
      }
    }
    if (!mounted || gen != _generation) return;
    setState(() {
      _books = all;
      _failed = false;
    });
  }

  Future<void> _openSort() async {
    List<String> genres;
    try {
      genres = await _jf.genres(widget.library.id);
    } on JellyfinException {
      genres = const [];
    }
    if (!mounted) return;
    await showHonuSheet<void>(
      context,
      SortSheet<BookSort>(
        eyebrow: 'Books · ${_books?.length ?? 0}',
        sorts: {for (final s in BookSort.values) s: s.label},
        choice: _choice,
        reset: (
          sort: BookSort.title,
          only: const {},
          genre: null,
          decade: null,
        ),
        toggles: const ['Favourites'],
        genres: genres,
        onChanged: (c) {
          _settings?.setSortFor(_sortKey, c.sort.name);
          setState(() {
            _choice = c;
            _books = null;
            _failed = false;
          });
          _load();
        },
      ),
    );
  }

  void _open(MediaItem book) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => itemPage(_jf, book)));

  /// The shelves for the chosen view: one for everything, or one per
  /// author / series (books in no series go last, together).
  List<(String?, List<MediaItem>)> _shelves(List<MediaItem> books) {
    if (_view == _View.all) return [(null, books)];
    final groups = <String, List<MediaItem>>{};
    for (final b in books) {
      final key = _view == _View.author
          ? b.author ?? 'Unknown author'
          : b.bookSeries?.name ?? 'Not in a series';
      (groups[key] ??= []).add(b);
    }
    if (_view == _View.series) {
      for (final g in groups.values) {
        g.sort(
          (a, b) =>
              (a.bookSeries?.number ?? 0).compareTo(b.bookSeries?.number ?? 0),
        );
      }
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        final lastA = a == 'Not in a series' || a == 'Unknown author';
        final lastB = b == 'Not in a series' || b == 'Unknown author';
        if (lastA != lastB) return lastA ? 1 : -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return [for (final k in keys) (k, groups[k]!)];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final books = _books;
    final filters = filtersOn(_choice);
    final shelves = books == null || books.isEmpty
        ? const <(String?, List<MediaItem>)>[]
        : _shelves(books);
    _shelfCount = shelves.length;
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
            padding: EdgeInsets.fromLTRB(96, 190, 96, _shelfGap(context)),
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
                        'Books',
                        style: HonuText.section.copyWith(color: c.textPrimary),
                      ),
                      if (books != null)
                        Text(
                          HonuText.label(
                            '${books.length} book${books.length == 1 ? '' : 's'}',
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
                      Flexible(
                        child: HonuSegmented<_View>(
                          options: {for (final v in _View.values) v: v.label},
                          selected: _view,
                          focusNodes: _viewNodes,
                          onChanged: (v) => setState(() => _view = v),
                        ),
                      ),
                      HonuChipGroup(
                        children: [
                          // Explore (Figma 19c): every book as an endless wall.
                          HonuChip(
                            label: 'Explore',
                            icon: HonuIcons.grid,
                            selected: false,
                            focusNode: _exploreNode,
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => ExplorePage.books(
                                  jellyfin: _jf,
                                  libraryId: widget.library.id,
                                  choice: _choice,
                                  onOpen: (b) => openItem(context, _jf, b),
                                ),
                              ),
                            ),
                          ),
                          HonuChip(
                            label: sortLabel(_choice.sort.label, filters),
                            icon: HonuIcons.filter,
                            selected: filters > 0,
                            focusNode: _sortNode,
                            onPressed: _openSort,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (books == null && _failed)
            SliverToBoxAdapter(
              child: HonuLoadFailed(
                onRetry: () {
                  setState(() => _failed = false);
                  _load();
                },
              ),
            )
          else if (books == null)
            SliverToBoxAdapter(child: _GhostShelf(labelled: _view != _View.all))
          else if (books.isEmpty)
            SliverToBoxAdapter(
              child: filters > 0
                  ? HonuMessage(
                      icon: HonuIcons.book,
                      compact: true,
                      title: 'Nothing matches these filters',
                      body: 'Clear them to see every book.',
                      actions: [
                        HonuButton(
                          label: 'Clear filters',
                          onPressed: () => setState(
                            () => _choice = (
                              sort: _choice.sort,
                              only: const {},
                              genre: null,
                              decade: null,
                            ),
                          ),
                        ),
                      ],
                    )
                  : const HonuMessage(
                      icon: HonuIcons.book,
                      compact: true,
                      title: 'No books yet',
                      body:
                          'Books added to your server show up here. If you '
                          'run the server, add a Books library in the '
                          'Jellyfin dashboard.',
                    ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: laneRoom),
              sliver: SliverList.list(
                children: [
                  for (final (i, (label, shelf)) in shelves.indexed)
                    Padding(
                      key: ValueKey((_view, label)),
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 24),
                      child: FocusSection(
                        controller: _scroll,
                        toLane: true,
                        child: _Shelf(
                          group: _shelfNode(i),
                          // The shelf's label already says it.
                          showAuthor: _view != _View.author,
                          showSeries: _view != _View.series,
                          jellyfin: _jf,
                          label: label,
                          books: shelf,
                          onOpen: _open,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Spine sizes: a little different per book (from its id), so a shelf looks
// like a shelf; the focused book is a cover.
// Sized so the header, a shelf and its caption fit above the mini player
// without scrolling the page (the heading stays clear of the nav bar).
const _spineHeight = 276.0, _coverSize = Size(240, 360), _gap = 10.0;
double _spineWidth(MediaItem b) => 46 + (b.id.hashCode % 4).abs() * 7;
double _spineTall(MediaItem b) => _spineHeight + (b.id.hashCode % 5).abs() * 12;

/// The gap above the books (from the view pill to an open book's top),
/// the same as the one under the caption (to the mini player's top): the
/// shelf sits in the middle of the room it has.
double _shelfGap(BuildContext context) {
  // The view pill's bottom: the header's top, the title row, its gap.
  final pill = 190 + 81 + 28 + controlHeight;
  final pod = MediaQuery.sizeOf(context).height - podTopFromBottom;
  // Under an open book: the shelf line, then the caption's two lines.
  const below = 12 + 66;
  return ((pod - pill - _coverSize.height - below) / 2).clamp(24.0, 200.0);
}

/// A shelf while the books load: grey spines standing where they will.
class _GhostShelf extends StatelessWidget {
  const _GhostShelf({required this.labelled});
  final bool labelled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (labelled)
        Padding(
          padding: const EdgeInsets.only(left: 96, bottom: 16),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Text(' ', style: HonuText.labelStyle),
              const Ghost(size: Size(200, 14)),
            ],
          ),
        ),
      SizedBox(
        height: _coverSize.height + 12,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(96, 0, 96, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: context.colors.borderHairline,
                  width: 2,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: _gap,
              children: [
                for (var i = 0; i < 24; i++)
                  Ghost(
                    // Uneven, as the spines are.
                    size: Size(
                      46.0 + i * 3 % 4 * 7,
                      _spineHeight + i * 2 % 5 * 12,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// One shelf: an optional label, the books side by side on a line, and the
/// focused book's title, author and series under it.
class _Shelf extends StatefulWidget {
  const _Shelf({
    required this.group,
    required this.jellyfin,
    this.showAuthor = true,
    this.showSeries = true,
    required this.label,
    required this.books,
    required this.onOpen,
  });

  final FocusNode group;
  final Jellyfin jellyfin;
  final bool showAuthor, showSeries;
  final String? label;
  final List<MediaItem> books;
  final ValueChanged<MediaItem> onOpen;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final _row = ScrollController();
  int? _focused;
  bool _inside = false;
  int? _hovered; // the book under the pointer

  @override
  void dispose() {
    _row.dispose();
    super.dispose();
  }

  /// Book [i] took focus: the shelf glides so it sits in the middle, in
  /// step with it opening out (its final width is known up front).
  void _centre(int i) {
    setState(() => _focused = i);
    if (!_row.hasClients) return;
    final p = _row.position;
    final to = _middleOf(i) - p.viewportDimension / 2;
    _row.animateTo(
      to.clamp(0.0, math.max(0.0, p.maxScrollExtent + _coverSize.width)),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// The middle of book [i], open, along the whole shelf.
  double _middleOf(int i) {
    var left = 96.0;
    for (final b in widget.books.take(i)) {
      left += _spineWidth(b) + _gap;
    }
    return left + _coverSize.width / 2;
  }

  int? _captioned; // the last book under the pointer: its caption fades there

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = pointerInUse.value ? _hovered : _focused;
    final book = shown == null ? null : widget.books[shown];
    final series = book?.bookSeries;
    // Grouped (by author or series): the caption sits under its own shelf,
    // left-aligned with it; on the one shelf of All, centred.
    final grouped = widget.label != null;
    // The pointer doesn't move the shelf to centre its book, so there the
    // caption goes to the book.
    if (_hovered != null) _captioned = _hovered;
    final under = !grouped && pointerInUse.value && _row.hasClients
        ? _captioned
        : null;
    return Focus(
      focusNode: widget.group,
      // The caption shows only on the shelf you're in, so it can't be read
      // as belonging to the next one.
      onFocusChange: (inside) => setState(() => _inside = inside),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.label case final label?)
            Padding(
              padding: const EdgeInsets.only(left: 96, bottom: 16),
              child: Text(
                HonuText.label(label),
                style: HonuText.labelStyle.copyWith(color: c.textSecondary),
              ),
            ),
          SizedBox(
            height: _coverSize.height + 12,
            child: SingleChildScrollView(
              controller: _row,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(96, 0, 960, 6),
              clipBehavior: Clip.none,
              // The shelf the books stand on: a line only as long as
              // the books (a full-width one read as a divider).
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: c.borderHairline, width: 2),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: _gap,
                  children: [
                    for (final (i, b) in widget.books.indexed)
                      _Book(
                        jellyfin: widget.jellyfin,
                        book: b,
                        onFocus: () => _centre(i),
                        onSelect: () => widget.onOpen(b),
                        // The caption follows the pointer; the shelf stays
                        // still under it.
                        onHover: (on) => setState(
                          () => _hovered = on
                              ? i
                              : (_hovered == i ? null : _hovered),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Fixed height, so the page never shifts as captions change.
          SizedBox(
            height: 110,
            width: double.infinity,
            child: AnimatedOpacity(
              opacity: book == null || !(_inside || _hovered != null) ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: CustomSingleChildLayout(
                delegate: _CaptionPlace(
                  grouped
                      ? 0
                      : under == null
                      ? null
                      : _middleOf(under) - _row.offset,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: grouped
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  spacing: 8,
                  children: [
                    // A long title breaks onto a second line, not across the
                    // whole page.
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Text(
                        book?.name ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: grouped ? TextAlign.start : TextAlign.center,
                        style: HonuText.heading.copyWith(
                          color: c.textPrimary,
                          fontSize: 30,
                          height: 1.15,
                        ),
                      ),
                    ),
                    Text(
                      HonuText.label(
                        [
                          if (widget.showAuthor) ?book?.author,
                          if (series != null && widget.showSeries)
                            series.number == null
                                ? series.name
                                : '${series.name} #${series.number}',
                        ].join(' · '),
                      ),
                      style: HonuText.labelStyle.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A caption centred on [middle] (null: on the page), inside the margins.
class _CaptionPlace extends SingleChildLayoutDelegate {
  const _CaptionPlace(this.middle);
  final double? middle;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) =>
      box.loosen().deflate(const EdgeInsets.symmetric(horizontal: 96));

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    ((middle ?? size.width / 2) - child.width / 2).clamp(
      96,
      math.max(96, size.width - 96 - child.width),
    ),
    0,
  );

  @override
  bool shouldRelayout(_CaptionPlace old) => old.middle != middle;
}

/// A book on the shelf: a spine in the cover's colour with its title down
/// it; focused, it slides out and turns to show its cover.
class _Book extends StatefulWidget {
  const _Book({
    required this.jellyfin,
    required this.book,
    required this.onFocus,
    required this.onSelect,
    required this.onHover,
  });

  final Jellyfin jellyfin;
  final MediaItem book;
  final VoidCallback onFocus;

  /// The pointer came onto (true) or left (false) the book.
  final ValueChanged<bool> onHover;
  final VoidCallback onSelect;

  @override
  State<_Book> createState() => _BookState();
}

class _BookState extends State<_Book> {
  final _node = FocusNode();
  bool _opened = false;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  /// Focused, or was when the book's page opened over this one: it stays
  /// out while you're in the book, so coming back doesn't replay it.
  bool get _out {
    final scope = _node.enclosingScope;
    return _node.hasFocus ||
        (scope != null && !scope.hasFocus && scope.focusedChild == _node);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final _Book(:jellyfin, :book, :onFocus, :onSelect) = widget;
    final cover = book.cover;
    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: HonuFocusable(
        focusNode: _node,
        reveal: false,
        onFocusChange: (on) => on ? onFocus() : null,
        onSelect: onSelect,
        semanticLabel: book.name,
        builder: (context, active) {
          // With the mouse, the book under the pointer turns its cover.
          final focused = pointerInUse.value ? active : _out;
          // The cover's cream glow and rim when focused; the spine and
          // cover draw their own plastic.
          return PlasticCover(
            focused: focused,
            surface: false,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              width: focused ? _coverSize.width : _spineWidth(book),
              height: focused ? _coverSize.height : _spineTall(book),
              decoration: BoxDecoration(
                boxShadow: focused ? HonuEffects.lift(c) : null,
              ),
              clipBehavior: Clip.hardEdge,
              // The cover fades in over the spine. (A switcher between the
              // two broke when the pointer swept back and forth faster
              // than its fade: two spines at once.)
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FutureBuilder<Color?>(
                      future: coverTint(jellyfin, book),
                      builder: (context, tint) => _Spine(
                        book: book,
                        tint: tint.data ?? blurHashColour(book.blurHash(cover)),
                        open: focused,
                      ),
                    ),
                  ),
                  // Loaded once first opened, then kept.
                  if (cover != null && (_opened |= focused))
                    Positioned(
                      left: 0,
                      top: 0,
                      width: _coverSize.width,
                      height: _coverSize.height,
                      child: AnimatedOpacity(
                        opacity: focused ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: PlasticCover(
                          focused: false,
                          // Its blur as the book opens, the cover fading
                          // in over that.
                          child: HonuImage(
                            url: jellyfin.imageUrl(cover, maxWidth: 540),
                            headers: jellyfin.headers,
                            width: 540,
                            blurHash: book.blurHash(cover),
                            fade: const Duration(milliseconds: 350),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine({required this.book, required this.tint, this.open = false});
  final MediaItem book;
  final Color? tint;

  /// Opening into its cover: the title and dot go at once (fading, they
  /// showed through the cover as it came in), and come back as it closes.
  final bool open;

  @override
  Widget build(BuildContext context) {
    // The cover's colour, softened, so the shelf reads as one set; text in
    // whichever of dark or light stands out on it.
    final hsl = HSLColor.fromColor(tint ?? const Color(0xFF6B6F68));
    final colour = hsl
        .withSaturation(hsl.saturation.clamp(0.08, 0.45))
        .withLightness(hsl.lightness.clamp(0.22, 0.72))
        .toColor();
    final ink = colour.computeLuminance() > 0.35
        ? const Color(0xFF1B1D1A)
        : const Color(0xFFF2F0EA);
    // A stack, not a column: while a spine opens into a cover it passes
    // through sizes a column of text can't fit.
    // Its own layer: a neighbour opening out only moves it along.
    return RepaintBoundary(
      child: CustomPaint(
        painter: _SpinePainter(colour, open ? null : context.colors.focusFill),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 34,
              bottom: 58,
              // The title runs down the middle of the spine, above its dot.
              child: AnimatedOpacity(
                opacity: open ? 0 : 1,
                duration: open
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                child: RotatedBox(
                  quarterTurns: 1,
                  child: Center(
                    child: Text(
                      book.name,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: HonuText.bodySmall.copyWith(color: ink),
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

/// A spine in the plastic (Figma "Soft · Book spines", A as edited 7
/// Dec): its colour lit from the left and above, a small cream dot.
class _SpinePainter extends CustomPainter {
  _SpinePainter(this.colour, this.cream);
  final Color colour;

  /// The dot's colour; null: no dot (opening into its cover).
  final Color? cream;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = Path()..addRect(rect);
    canvas.drawRect(rect, Paint()..color = colour);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x1FFFFFFF), Color(0x38000000)],
        ).createShader(rect),
    );
    paintInnerShadow(
      canvas,
      shape,
      const Color(0x29FFFFFF),
      const Offset(0, 6),
      10,
    );
    paintInnerShadow(
      canvas,
      shape,
      const Color(0x4D000000),
      const Offset(0, -4),
      16,
    );
    if (cream case final cream?) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height - 42),
        4,
        Paint()..color = cream.withValues(alpha: 0.8),
      );
    }
  }

  @override
  bool shouldRepaint(_SpinePainter old) =>
      old.colour != colour || old.cream != cream;
}
