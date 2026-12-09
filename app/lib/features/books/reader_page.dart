// The reader (Figma 13c, 13b; PRD BK-4, BK-6): two pages side by side, as
// in a printed book. Left and Right (the arrow keys, the D-pad, the pod's
// arrows, a click on either page) turn the page with a soft fade; the bumpers go to the
// previous or next chapter. An EPUB is laid out into pages here; a PDF shows
// its own pages. The reader's pod sits over the pages in the bottom-centre
// lane (Triangle goes to it) and fades away while you read: the circle opens
// the contents; the pill has the page arrows, your place, and Aa, whose
// text settings grow out of the pod. Your place is remembered.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/message.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/pod_menu.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import 'book_files.dart';
import '../social/social.dart';
import 'epub.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key, required this.jellyfin, required this.book});
  final Jellyfin jellyfin;
  final MediaItem book;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

/// One page is half the 1920-wide canvas; its text sits in this column
/// (the outer margin wider than the one at the spine), from under the
/// running head down to a little above the page number.
const _pageWidth = 960.0;
const _textWidth = 760.0, _textTop = 130.0;
const _outer = 120.0, _inner = _pageWidth - _outer - _textWidth;

/// The running head's middle: level with the back button's (60 + 64 / 2).
const _headMiddle = 92.0;

/// The page number's middle, from the bottom: level with the pod's.
double get _numberMiddle => 54 + podSize.height / 2;

/// How tall the text column is on a canvas [height] tall.
double _textHeightFor(double height) => height - _numberMiddle - 44 - _textTop;

/// A piece of one block (or, for -1, the chapter's heading) on a page: the
/// lines from [from] to [to] of the laid-out block, after [gap] of space.
typedef _Slice = ({int block, double from, double to, double gap});

/// A laid-out page of an EPUB: its chapter and what's on it.
typedef _Laid = ({int chapter, List<_Slice> slices});

class _ReaderPageState extends State<ReaderPage>
    with SingleTickerProviderStateMixin {
  List<Chapter>? _chapters;
  String? _problem;
  final _pageNode = FocusNode(debugLabel: 'page');
  final _textNode = FocusNode();
  final _contentsNode = FocusNode();

  /// The left page of the spread showing (always even).
  int _left = 0;

  /// The EPUB laid out into pages, for the text settings in [_laidFor].
  List<_Laid> _laid = const [];
  Object? _laidFor;

  /// The page turning: from the spread at [_turnFrom] to the one at [_left].
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  int? _turnFrom;

  // The text settings (Figma 13b), grown out of the pod: a short list of
  // settings, each opening its own choices.
  _TextMenu? _menu;
  _TextMenu? _menuFrom; // the level Back returned from (focus starts there)
  bool get _menuOpen => _menu != null;
  bool _podShown = true;
  Timer? _hide;

  // Kept from the start: the place is saved as the page closes, when it
  // can no longer look things up.
  HonuSettings? _settings;

  /// Where to open once the pages are laid out: a chapter and how far in.
  ({int chapter, double at})? _goTo;

  @override
  void initState() {
    super.initState();
    nowReading.value = widget.book.id; // friends see you reading it
    _settings = HonuServices.maybeOf(context)?.settings;
    _open();
    _wake();
    _turn.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _turnFrom = null);
      }
    });
  }

  @override
  void dispose() {
    if (nowReading.value == widget.book.id) nowReading.value = null;
    // After the frame: saving rebuilds the app, not allowed mid-teardown
    // (it left screens half-removed and froze the next page change).
    scheduleMicrotask(_savePlace);
    _hide?.cancel();
    _turn.dispose();
    _pageNode.dispose();
    _textNode.dispose();
    _contentsNode.dispose();
    _pdf?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final file = await bookFile(widget.jellyfin, widget.book);
      final List<Chapter> chapters;
      if (_isPdf) {
        // A PDF: its own pages; the contents are its bookmarks, else its
        // pages.
        await pdfrxFlutterInitialize();
        final doc = await PdfDocument.openFile(file.path);
        if (!mounted) {
          doc.dispose();
          return;
        }
        _pdf = doc;
        chapters = [
          for (var i = 1; i <= doc.pages.length; i++)
            (title: 'Page $i', blocks: const <Block>[]),
        ];
        _outline = [
          for (final node in await doc.loadOutline())
            if (node.dest case final dest?)
              (title: node.title, page: dest.pageNumber - 1),
        ];
      } else {
        chapters = await readEpub(file.path);
      }
      if (!mounted) return;
      if (chapters.isEmpty) {
        setState(() => _problem = 'This book has no text Honu can show.');
        return;
      }
      final place = _settings?.bookPlace(widget.book.id);
      setState(() {
        _chapters = chapters;
        _goTo = (
          chapter: (place?.chapter ?? 0).clamp(0, chapters.length - 1),
          at: place?.at ?? 0,
        );
      });
    } on JellyfinException {
      if (mounted) {
        setState(() => _problem = 'Couldn’t download the book. Try again.');
      }
    } on Object {
      if (mounted) setState(() => _problem = 'Honu can’t open this file.');
    }
  }

  bool get _isPdf => widget.book.bookFormat == 'PDF';
  PdfDocument? _pdf;
  List<({String title, int page})> _outline = const [];

  int get _pageCount => _isPdf ? (_chapters?.length ?? 0) : _laid.length;

  /// The chapter a page belongs to (a PDF's pages are its chapters).
  int _chapterOf(int page) =>
      _isPdf ? page : (page < _laid.length ? _laid[page].chapter : 0);

  /// The first page of [chapter].
  int _firstOf(int chapter) {
    if (_isPdf) return chapter;
    final i = _laid.indexWhere((p) => p.chapter >= chapter);
    return i < 0 ? math.max(0, _laid.length - 1) : i;
  }

  /// The page that says where you are: the left one, unless a new chapter
  /// starts on the right.
  int get _anchor =>
      _left + 1 < _pageCount && _chapterOf(_left + 1) != _chapterOf(_left)
      ? _left + 1
      : _left;

  /// Where the spread is: its chapter and how far into it.
  ({int chapter, double at}) get _place {
    final page = _anchor, chapter = _chapterOf(page);
    if (_isPdf) return (chapter: chapter, at: 0);
    final first = _firstOf(chapter);
    final count = _laid.where((p) => p.chapter == chapter).length;
    return (chapter: chapter, at: count == 0 ? 0 : (page - first) / count);
  }

  /// How much of the book is behind you, counting both pages showing.
  double get _done => _pageCount == 0
      ? 0
      : (math.min(_left + 2, _pageCount) / _pageCount).clamp(0.0, 1.0);

  void _savePlace() {
    if (_chapters == null || _pageCount == 0) return;
    final p = _place;
    _settings?.setBookPlace(widget.book.id, p.chapter, p.at, _done);
  }

  /// The spread holding [page].
  void _show(int page, {bool animate = true}) {
    final to = (page.clamp(0, math.max(0, _pageCount - 1)) ~/ 2) * 2;
    if (to == _left) return;
    if (animate) {
      setState(() {
        _turnFrom = _left;
        _left = to;
      });
      _turn.forward(from: 0);
    } else {
      setState(() => _left = to);
    }
    _savePlace();
  }

  /// The pod shows for a few seconds after any press, then fades away.
  void _wake() {
    _hide?.cancel();
    if (!_podShown) setState(() => _podShown = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && _pageNode.hasFocus && !_menuOpen) {
        setState(() => _podShown = false);
      }
    });
  }

  /// The previous or next spread.
  void _turnPage(int way) {
    _wake();
    _show(_left + way * 2);
  }

  /// The previous or next chapter (the bumpers): its first page. Back from
  /// partway through a chapter goes to its start first.
  void _stepChapter(int way) {
    _wake();
    final chapters = _chapters;
    if (chapters == null) return;
    final here = _chapterOf(_anchor);
    final start = _firstOf(here);
    final to = way < 0 && start < _anchor ? here : here + way;
    if (to >= 0 && to < chapters.length) _show(_firstOf(to));
  }

  void _contents() {
    final chapters = _chapters;
    if (chapters == null) return;
    showHonuSheet<void>(
      context,
      Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            HonuSheetHeader(eyebrow: widget.book.name, title: 'Contents'),
            const SizedBox(height: 16),
            // A PDF with bookmarks lists them; otherwise every chapter (or
            // page).
            for (final (i, entry)
                in (_outline.isNotEmpty
                        ? _outline
                        : [
                            for (final (i, c) in chapters.indexed)
                              (title: c.title, page: i),
                          ])
                    .indexed)
              HonuSheetRow(
                label: entry.title,
                icon: _here(i) ? HonuIcons.check : null,
                autofocus: _here(i),
                onSelect: () {
                  Navigator.of(sheet).pop();
                  _show(_firstOf(entry.page), animate: false);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Whether contents entry [i] is where you are (for a PDF's bookmarks:
  /// the last one starting at or before this page).
  bool _here(int i) {
    final chapter = _chapterOf(_anchor);
    if (_outline.isEmpty) return i == chapter;
    final at = _outline.lastIndexWhere((e) => e.page <= chapter);
    return i == (at < 0 ? 0 : at);
  }

  void _openMenu(_TextMenu? menu) {
    setState(() {
      _menuFrom = menu == _TextMenu.root ? _menu : null;
      _menu = menu;
    });
    if (menu == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _textNode.requestFocus();
      });
    }
    _wake();
  }

  // Five sizes across the same range: easy to pick, still a good spread.
  static const _sizes = [0.8, 1.0, 1.2, 1.4, 1.6];

  List<PodMenuRow> _menuRows(HonuSettings s) {
    String pct(double v) => '${(v * 100).round()}%';
    switch (_menu) {
      case null || _TextMenu.root:
        return [
          // A PDF's pages fill the screen: only the page colour to pick.
          if (!_isPdf) ...[
            PodMenuRow(
              label: 'Text size',
              value: pct(s.readerScale),
              more: true,
              start:
                  _menuFrom != _TextMenu.spacing &&
                  _menuFrom != _TextMenu.paper,
              onSelect: () => _openMenu(_TextMenu.size),
            ),
            PodMenuRow(
              label: 'Line spacing',
              value: s.readerSpacing.label,
              more: true,
              start: _menuFrom == _TextMenu.spacing,
              onSelect: () => _openMenu(_TextMenu.spacing),
            ),
          ],
          PodMenuRow(
            label: 'Page',
            value: s.readerPaper.label,
            more: true,
            start: _isPdf || _menuFrom == _TextMenu.paper,
            onSelect: () => _openMenu(_TextMenu.paper),
          ),
        ];
      case _TextMenu.size:
        // Focus starts on the size nearest yours (an older setting may sit
        // between two).
        final nearest = _sizes.reduce(
          (a, b) =>
              (a - s.readerScale).abs() <= (b - s.readerScale).abs() ? a : b,
        );
        return [
          for (final v in _sizes)
            PodMenuRow(
              label: pct(v),
              checked: (s.readerScale - v).abs() < 0.01,
              start: v == nearest,
              onSelect: () {
                s.readerScale = v;
                _openMenu(_TextMenu.root);
              },
            ),
        ];
      case _TextMenu.spacing:
        return [
          for (final v in ReaderSpacing.values)
            PodMenuRow(
              label: v.label,
              checked: s.readerSpacing == v,
              start: s.readerSpacing == v,
              onSelect: () {
                s.readerSpacing = v;
                _openMenu(_TextMenu.root);
              },
            ),
        ];
      case _TextMenu.paper:
        return [
          for (final v in ReaderPaper.values)
            PodMenuRow(
              label: v.label,
              checked: s.readerPaper == v,
              start: s.readerPaper == v,
              onSelect: () {
                s.readerPaper = v;
                _openMenu(_TextMenu.root);
              },
            ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return settings == null
        ? _build(context, null)
        : ListenableBuilder(
            listenable: settings,
            builder: (context, _) => _build(context, settings),
          );
  }

  /// The styles an EPUB's page uses, from the text settings.
  ({TextStyle body, TextStyle heading, TextStyle label}) _styles(
    HonuSettings? s,
    Color ink,
    Color soft,
  ) => (
    body: HonuText.body.copyWith(
      color: ink,
      fontSize: 26 * (s?.readerScale ?? 1),
      height: s?.readerSpacing.height ?? 1.6,
    ),
    heading: HonuText.heading.copyWith(color: ink),
    label: HonuText.labelStyle.copyWith(color: soft),
  );

  /// Lays the EPUB out into pages again when the text settings change,
  /// keeping your place.
  void _layOut(
    ({TextStyle body, TextStyle heading, TextStyle label}) styles,
    TextScaler scaler,
    double textHeight,
  ) {
    final chapters = _chapters;
    if (chapters == null || _isPdf) {
      if (_goTo case final go?) {
        _left = (go.chapter ~/ 2) * 2;
        _goTo = null;
      }
      return;
    }
    final key = (styles.body.fontSize, styles.body.height, scaler, textHeight);
    if (key == _laidFor) return;
    final keep = _goTo ?? (_laid.isEmpty ? null : _place);
    _laid = _paginate(chapters, styles, scaler, textHeight);
    _laidFor = key;
    _goTo = null;
    if (keep != null) {
      final first = _firstOf(keep.chapter);
      final count = _laid.where((p) => p.chapter == keep.chapter).length;
      final page = first + (keep.at * count).floor();
      _left = (page.clamp(0, math.max(0, _laid.length - 1)) ~/ 2) * 2;
    }
  }

  Widget _build(BuildContext context, HonuSettings? s) {
    final c = context.colors;
    // The page colour: the app's, paper, or dark (text settings).
    final (page, ink, soft) = switch (s?.readerPaper ?? ReaderPaper.app) {
      ReaderPaper.app => (c.ground, c.textPrimary, c.textTertiary),
      ReaderPaper.paper => (
        const Color(0xFFF1EBDD),
        const Color(0xFF2A2620),
        const Color(0xFF8A8172),
      ),
      ReaderPaper.dark => (
        const Color(0xFF0E0F0E),
        const Color(0xFFD8D4CA),
        const Color(0xFF7D7A72),
      ),
    };
    final chapters = _chapters;
    final styles = _styles(s, ink, soft);
    final scaler = MediaQuery.textScalerOf(context);
    // One line short of the numbers: the last line sat too near the pod.
    final textHeight =
        _textHeightFor(MediaQuery.sizeOf(context).height) -
        scaler.scale(styles.body.fontSize!) * styles.body.height!;
    _layOut(styles, scaler, textHeight);
    final rows = s == null ? const <PodMenuRow>[] : _menuRows(s);
    final podVisible = _podShown || _menuOpen || !_pageNode.hasFocus;

    /// One page: its colour, then (in range) the PDF's page or the laid-out
    /// text with its running head and number.
    Widget pageAt(int i) {
      final left = i.isEven;
      Widget? content;
      if (chapters != null && i >= 0 && i < _pageCount) {
        if (_pdf case final pdf?) {
          final p = pdf.pages[i];
          content = Padding(
            // Pages meet at the spine, with room around the outside.
            padding: EdgeInsets.fromLTRB(left ? 40 : 6, 40, left ? 6 : 40, 40),
            child: Align(
              alignment: left ? Alignment.centerRight : Alignment.centerLeft,
              child: AspectRatio(
                aspectRatio: p.width / p.height,
                child: PdfPageView(
                  document: pdf,
                  pageNumber: i + 1,
                  backgroundColor: const Color(0xFFFFFFFF),
                ),
              ),
            ),
          );
        } else {
          final laid = _laid[i];
          final chapter = chapters[laid.chapter];
          content = Stack(
            children: [
              // Running heads: the book on the left, the chapter on the right.
              Positioned(
                left: left ? _outer : _inner,
                width: _textWidth,
                top: _headMiddle,
                child: FractionalTranslation(
                  translation: const Offset(0, -0.5),
                  child: Text(
                    HonuText.label(left ? widget.book.name : chapter.title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: styles.label,
                  ),
                ),
              ),
              Positioned(
                left: left ? _outer : _inner,
                top: _textTop,
                width: _textWidth,
                height: textHeight,
                child: _PageText(
                  chapter: chapter,
                  number: laid.chapter + 1,
                  slices: laid.slices,
                  styles: styles,
                ),
              ),
              Positioned(
                left: left ? _outer : _inner,
                width: _textWidth,
                bottom: _numberMiddle,
                child: FractionalTranslation(
                  translation: const Offset(0, 0.5),
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.center,
                    style: styles.label,
                  ),
                ),
              ),
            ],
          );
        }
      }
      return SizedBox(
        width: _pageWidth,
        height: double.infinity,
        child: ColoredBox(color: page, child: content),
      );
    }

    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      mode: LaneMode.hidden,
      child: PopScope(
        // B: from a setting's choices back to the list, then closed.
        canPop: !_menuOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _openMenu(_menu == _TextMenu.root ? null : _TextMenu.root);
          }
        },
        child: PodJump(
          // Triangle: into the pod (on Contents); again, back to the page.
          play: _contentsNode,
          child: Scaffold(
            backgroundColor: page,
            // Moving the mouse brings the pod back, like any press.
            body: MouseRegion(
              onHover: (_) => _wake(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_problem case final problem?)
                    HonuMessage(
                      icon: HonuIcons.book,
                      title: 'Can’t open this book',
                      body: problem,
                    )
                  else if (chapters == null)
                    const Center(child: CircularProgressIndicator())
                  else
                    Actions(
                      actions: {
                        // Bumpers: the previous or next chapter.
                        TabIntent: CallbackAction<TabIntent>(
                          onInvoke: (i) => _stepChapter(i.step),
                        ),
                        DirectionalFocusIntent:
                            CallbackAction<DirectionalFocusIntent>(
                              onInvoke: (i) {
                                switch (i.direction) {
                                  case TraversalDirection.left:
                                    _turnPage(-1);
                                  case TraversalDirection.right:
                                    _turnPage(1);
                                  // Up / Down just bring the pod back; it's
                                  // for Triangle.
                                  case _:
                                    _wake();
                                }
                                return null;
                              },
                            ),
                      },
                      // Out of reach while the text settings are open, so
                      // moving up through them stays in the pod.
                      child: ExcludeFocus(
                        excluding: _menuOpen,
                        child: Focus(
                          focusNode: _pageNode,
                          autofocus: true,
                          // A click on either page turns back or on.
                          child: GestureDetector(
                            onTapUp: (d) =>
                                _turnPage(d.localPosition.dx < 960 ? -1 : 1),
                            child: AnimatedBuilder(
                              animation: _turn,
                              builder: (context, _) => _Spread(
                                left: _left,
                                from: _turnFrom,
                                t: Curves.easeOut.transform(_turn.value),
                                page: pageAt,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Back, and the pod, over the pages: both fade while you
                  // read.
                  Positioned(
                    left: backLeft,
                    top: 60,
                    child: AnimatedOpacity(
                      opacity: podVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 400),
                      child: HonuIconButton(
                        icon: HonuIcons.back,
                        // Takes the art's colour, as the pod does.
                        tint: blurHashColour(widget.book.artBlurHash),
                        semanticLabel: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (1920 - podSize.width) / 2,
                    bottom: 54,
                    child: AnimatedOpacity(
                      opacity: podVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 400),
                      // Up from the pod goes back to the page.
                      child: Actions(
                        actions: {
                          TabIntent: CallbackAction<TabIntent>(
                            onInvoke: (i) => _stepChapter(i.step),
                          ),
                          if (!_menuOpen)
                            DirectionalFocusIntent:
                                CallbackAction<DirectionalFocusIntent>(
                                  onInvoke: (i) {
                                    _wake();
                                    if (i.direction == TraversalDirection.up) {
                                      _pageNode.requestFocus();
                                    } else if (i.direction !=
                                        TraversalDirection.down) {
                                      moveAlongPod(i.direction);
                                    }
                                    return null;
                                  },
                                ),
                        },
                        child: HonuPod(
                          tint: blurHashColour(widget.book.artBlurHash),
                          onDismiss: () => _openMenu(null),
                          menu: _menuOpen
                              ? PodMenuPanel(
                                  // One panel per level: fresh rows and focus.
                                  key: ValueKey(_menu),
                                  title: switch (_menu) {
                                    _TextMenu.size => 'Text size',
                                    _TextMenu.spacing => 'Line spacing',
                                    _TextMenu.paper => 'Page',
                                    _ => 'Text',
                                  },
                                  rows: rows,
                                  onDownFromLast: _textNode.requestFocus,
                                )
                              : null,
                          menuHeight: PodMenuPanel.heightFor(rows.length),
                          circle: PodCircleButton(
                            icon: HonuIcons.book,
                            semanticLabel: 'Contents',
                            focusNode: _contentsNode,
                            onPressed: _contents,
                          ),
                          content: Row(
                            spacing: 8,
                            children: [
                              PodButton(
                                icon: HonuIcons.prev,
                                semanticLabel: 'Previous page',
                                onPressed: () => _turnPage(-1),
                              ),
                              PodButton(
                                icon: HonuIcons.next,
                                semanticLabel: 'Next page',
                                onPressed: () => _turnPage(1),
                              ),
                              Expanded(
                                child: Center(
                                  child: Text(
                                    chapters == null || _pageCount == 0
                                        ? ''
                                        // The page numbers are on the pages.
                                        : '${(_done * 100).round()}%',
                                    style: HonuText.labelStyle.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              PodButton(
                                icon: HonuIcons.type,
                                semanticLabel: 'Text settings',
                                selected: _menuOpen,
                                focusNode: _textNode,
                                onPressed: () => _openMenu(
                                  _menuOpen ? null : _TextMenu.root,
                                ),
                              ),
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
    );
  }
}

/// The EPUB's chapters laid out into pages [_textWidth] × [textHeight]:
/// each chapter starts a page with its heading; a paragraph that doesn't fit
/// carries on at the top of the next page, split between lines.
List<_Laid> _paginate(
  List<Chapter> chapters,
  ({TextStyle body, TextStyle heading, TextStyle label}) styles,
  TextScaler scaler,
  double textHeight,
) {
  final out = <_Laid>[];
  for (final (ci, chapter) in chapters.indexed) {
    var slices = <_Slice>[];
    var y = 0.0;
    void newPage() {
      out.add((chapter: ci, slices: slices));
      slices = [];
      y = 0;
    }

    final head = _headHeight(chapter, ci + 1, styles, scaler);
    slices.add((block: -1, from: 0, to: head, gap: 0));
    y = head;
    final body = styles.body;
    var after = 0.0; // the space the block before wants below it
    for (final (bi, b) in _blocks(chapter).indexed) {
      final style = _blockStyle(b, body);
      final painter = TextPainter(
        text: TextSpan(text: b.text, style: style),
        textAlign: TextAlign.justify,
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: _textWidth);
      final lines = painter.computeLineMetrics();
      painter.dispose();
      final before = b.heading > 0 ? body.fontSize! * 0.6 : 0.0;
      var gap = y == 0 ? 0.0 : after + before;
      var from = 0.0, top = 0.0;
      for (final line in lines) {
        final bottom = top + line.height;
        if (y + gap + (bottom - from) > textHeight &&
            (slices.isNotEmpty || top > from)) {
          if (top > from) {
            slices.add((block: bi, from: from, to: top, gap: gap));
          }
          newPage();
          from = top;
          gap = 0;
        }
        top = bottom;
      }
      slices.add((block: bi, from: from, to: top, gap: gap));
      y += gap + (top - from);
      after = body.fontSize! * 0.8;
    }
    if (slices.isNotEmpty) newPage();
  }
  return out;
}

/// A chapter's text, without a first heading that repeats its title (the
/// title is shown big at the top).
List<Block> _blocks(Chapter chapter) {
  final blocks = chapter.blocks;
  final skip =
      blocks.isNotEmpty &&
      blocks.first.heading > 0 &&
      blocks.first.text == chapter.title;
  return skip ? blocks.sublist(1) : blocks;
}

TextStyle _blockStyle(Block b, TextStyle body) => b.heading > 0
    ? body.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: body.fontSize! * 1.15,
      )
    : body;

/// The chapter's heading: its number, then its title, then a space.
double _headHeight(
  Chapter chapter,
  int number,
  ({TextStyle body, TextStyle heading, TextStyle label}) styles,
  TextScaler scaler,
) {
  double height(String text, TextStyle style) {
    final p = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: _textWidth);
    final h = p.height;
    p.dispose();
    return h;
  }

  return height(HonuText.label('Chapter $number'), styles.label) +
      16 +
      height(chapter.title, styles.heading) +
      40;
}

/// One page's text: its slices of the chapter, each block drawn whole and
/// clipped to its lines, so a paragraph split across pages keeps its
/// justified lines.
class _PageText extends StatelessWidget {
  const _PageText({
    required this.chapter,
    required this.number,
    required this.slices,
    required this.styles,
  });

  final Chapter chapter;
  final int number;
  final List<_Slice> slices;
  final ({TextStyle body, TextStyle heading, TextStyle label}) styles;

  @override
  Widget build(BuildContext context) {
    final blocks = _blocks(chapter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in slices)
          Padding(
            padding: EdgeInsets.only(top: s.gap),
            child: SizedBox(
              width: _textWidth,
              height: s.to - s.from,
              child: s.block < 0
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          HonuText.label('Chapter $number'),
                          style: styles.label,
                        ),
                        const SizedBox(height: 16),
                        Text(chapter.title, style: styles.heading),
                      ],
                    )
                  : ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minHeight: 0,
                        maxHeight: double.infinity,
                        child: Transform.translate(
                          offset: Offset(0, -s.from),
                          child: Text(
                            blocks[s.block].text,
                            textAlign: TextAlign.justify,
                            style: _blockStyle(blocks[s.block], styles.body),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

/// Two pages side by side; turning, the new spread fades in over the old.
/// Both fill the same box, so nothing moves while they cross.
class _Spread extends StatelessWidget {
  const _Spread({
    required this.left,
    required this.from,
    required this.t,
    required this.page,
  });

  /// The spread to show (its left page), the one being turned from (null:
  /// not turning), and how far the turn is (0–1).
  final int left;
  final int? from;
  final double t;
  final Widget Function(int) page;

  @override
  Widget build(BuildContext context) {
    Widget spread(int at) => Row(children: [page(at), page(at + 1)]);
    final from = this.from;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (from != null && t < 1) spread(from),
        Opacity(opacity: from == null ? 1 : t, child: spread(left)),
      ],
    );
  }
}

enum _TextMenu { root, size, spacing, paper }
