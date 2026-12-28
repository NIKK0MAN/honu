// Ratings and reviews (Figma "Soft · Reviews"): on
// a film's or show's details, a plastic pill per review, yours first: the
// avatar, name and stars (out of five, in halves). A button on its end opens
// it into a card: a friend's words to read, or yours to write (three lines
// that scroll, 280 characters at most, Post). On the TV the keyboard grows
// out of yours. One review each. The plastic takes the art's colour, as the
// page's pod does.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/controls.dart';
import '../../ui/field.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/motion.dart';
import '../../ui/nav.dart';
import '../../ui/plastic.dart';
import '../../ui/pod.dart';
import '../../ui/scroll_by_keys.dart';
import '../../ui/stars.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../note.dart';
import 'report.dart';
import 'social.dart';

/// The Friends section's heading: "Friends · ★ 4.5" (out of five).
String reviewsTitle(Reviews r) => r.average == null
    ? 'Friends'
    : 'Friends · ★ ${(r.average! / 2).toStringAsFixed(1)}';

/// An open review: three cast tiles wide (150 each, 20 apart).
const _width = 490.0;

/// A closed review: a pill, the pod's height.
const _pill = 92.0;

/// A pill's width with a button on its end (read / write), and without
/// (a friend who left only stars).
const _withButton = 348.0, _bare = 290.0;

const _star = 26.0;
const _maxChars = 280; // the plugin's limit

double get _lines => HonuText.body.fontSize! * HonuText.body.height!;

/// An open card: the tab, three lines, and room under them (desktop's
/// writing card has a row for Post; on the TV Post is on the keyboard).
double _openHeight({bool writing = false}) =>
    108 + _lines * 3 + (writing && desktopLayout ? 80 : 24);

/// A review's outline, from its pill ([t] 0: [tab] wide, the pod's
/// height, round ends) to its open card ([t] 1): the pill raised top left,
/// the top edge sloping down to the right. In between, every point moves
/// straight from one to the other, so it grows as the pod does. [bottom]:
/// the open card's bottom corners (0 on the keyboard, which it runs into).
class ReviewOutline extends PlasticOutline {
  const ReviewOutline({this.t = 1, this.tab = _withButton, this.bottom = 32});
  final double t;
  final double tab;
  final double bottom;

  @override
  Path path(Size size, [double inset = 0]) {
    const k = 0.5523; // a quarter circle as a cubic
    double at(double closed, double open) => closed + (open - closed) * t;
    final i = inset, r = size.width - i, btm = size.height - i;
    final a = 46 - i; // the pill's radius, and the tab's corner
    final end = tab - 46; // where the pill's round end starts
    // The pill's round end becomes the slope down to the card's top.
    final drop = at(i + a, 36 + i);
    final c1 = Offset(at(end + a * k, end + 35), i);
    final c2 = Offset(at(r, end + 35), at(i + a - a * k, drop));
    final e = Offset(at(r, end + 70), drop);
    final b = at(0, 32 - i); // the card's top right corner
    final bb = at(a, (bottom - i).clamp(0, bottom).toDouble());
    final path = Path()
      ..moveTo(i, i + a)
      ..arcToPoint(Offset(i + a, i), radius: Radius.circular(a))
      ..lineTo(end, i)
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy)
      ..lineTo(r - b, drop);
    if (b > 0) path.arcToPoint(Offset(r, drop + b), radius: Radius.circular(b));
    path.lineTo(r, btm - bb);
    if (bb > 0) {
      path.arcToPoint(Offset(r - bb, btm), radius: Radius.circular(bb));
    }
    path.lineTo(i + bb, btm);
    if (bb > 0) {
      path.arcToPoint(Offset(i, btm - bb), radius: Radius.circular(bb));
    }
    return path..close();
  }

  @override
  bool operator ==(Object other) =>
      other is ReviewOutline &&
      other.t == t &&
      other.tab == tab &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(t, tab, bottom);
}

/// The reviews, side by side, yours first: pills, one open at a time.
/// [onChanged] after yours is posted or deleted.
class ReviewCards extends StatefulWidget {
  const ReviewCards({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.reviews,
    required this.onChanged,
    this.onFriend,
    this.tint,
    this.inset = 96,
  });

  /// The row's side margin (the page's).
  final double inset;

  final Jellyfin jellyfin;
  final MediaItem item;
  final Reviews reviews;
  final VoidCallback onChanged;

  /// The art's colour, for the plastic (as the pod takes it).
  final Color? tint;

  /// A friend's review selected while open: their profile (user id).
  final ValueChanged<String>? onFriend;

  @override
  State<ReviewCards> createState() => _ReviewCardsState();
}

class _ReviewCardsState extends State<ReviewCards> {
  static const _mine = '';
  String? _open; // whose review is open: a user id, or [_mine]

  String get _kept => 'reviews ${widget.item.id}';

  // The window changed size: the one that was open.
  @override
  void initState() {
    super.initState();
    _open = carriedOver(_kept);
  }

  @override
  void deactivate() {
    carryOver(_kept, _open);
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.reviews.reviews.where((r) => r.mine).firstOrNull;
    final others = widget.reviews.reviews.where((r) => !r.mine);
    // The TV keyboard is up: friends' reviews dim.
    final dim = _open == _mine && !desktopLayout;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: widget.inset, vertical: 6),
      clipBehavior: Clip.none,
      child: PlasticScope(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 24,
          children: [
            _YourReview(
              jellyfin: widget.jellyfin,
              item: widget.item,
              mine: mine,
              onChanged: widget.onChanged,
              tint: widget.tint,
              open: _open == _mine,
              onOpen: () => setState(() => _open = _mine),
              onClose: () {
                if (_open == _mine) setState(() => _open = null);
              },
            ),
            for (final r in others)
              Opacity(
                key: ValueKey(r.userId),
                opacity: dim ? 0.5 : 1,
                child: _FriendReview(
                  jellyfin: widget.jellyfin,
                  item: widget.item,
                  review: r,
                  onChanged: widget.onChanged,
                  tint: widget.tint,
                  open: _open == r.userId,
                  onToggle: () => setState(
                    () => _open = _open == r.userId ? null : r.userId,
                  ),
                  onProfile: widget.onFriend == null
                      ? null
                      : () => widget.onFriend!(r.userId),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The pill's part, open or closed: the avatar, the name and [stars]
/// beside it, [button] on the end (at [tab]).
List<Widget> _head(
  BuildContext context, {
  required Jellyfin jellyfin,
  required String userId,
  required String name,
  required Widget stars,
  Widget? button,
  double tab = _withButton,
}) => [
  const Positioned(
    left: 0,
    top: 0,
    width: 92,
    height: 92,
    child: IgnorePointer(child: CustomPaint(painter: _Collar())),
  ),
  Positioned(
    left: 14,
    top: 14,
    // The name's beside it.
    child: ExcludeSemantics(
      child: HonuAvatar(
        name: name,
        diameter: 64,
        image: UserFace(
          url: jellyfin.userImageUrl(userId, maxWidth: 240),
          headers: jellyfin.headers,
          name: name,
        ),
      ),
    ),
  ),
  Positioned(
    left: 104,
    top: 12,
    width: 160,
    child: Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: HonuText.body.copyWith(
        color: context.colors.textPrimary,
        height: 30 / 26,
      ),
    ),
  ),
  Positioned(left: 104, top: 48, child: stars),
  // In the middle of the pill's round end, whatever its size (a phone's is
  // bigger).
  if (button != null)
    Positioned(
      left: tab - _pill,
      top: 0,
      width: _pill,
      height: _pill,
      child: Center(child: button),
    ),
];

/// The button on a pill's end. On the TV it only shows what Select does:
/// the pill itself takes focus.
Widget _button(HonuIcons icon, String label, VoidCallback onPressed) =>
    ExcludeFocus(
      excluding: !desktopLayout,
      child: PodButton(icon: icon, semanticLabel: label, onPressed: onPressed),
    );

/// An open review's contents under the pill's part: [body] (three
/// lines), [count] bottom left and [post] bottom right; [more] on the low
/// part of the top edge.
Widget _inside({
  required Widget body,
  Widget? count,
  Widget? post,
  Widget? more,
}) => Stack(
  clipBehavior: Clip.none,
  children: [
    Positioned(
      left: 28,
      right: 14, // the scroll bar's lane: the words stop 14 short
      top: 108,
      height: _lines * 3,
      child: body,
    ),
    if (more != null) Positioned(right: 14, top: 44, child: more),
    if (post != null)
      Positioned(
        left: 28,
        right: 28,
        bottom: 24,
        child: Row(children: [?count, const Spacer(), post]),
      ),
  ],
);

/// Back (Esc, or B / Circle on a controller) closes an [open] review
/// instead of leaving the page.
class _BackCloses extends StatelessWidget {
  const _BackCloses({
    required this.open,
    required this.close,
    required this.child,
  });
  final bool open;
  final VoidCallback close;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      if (open) const SingleActivator(LogicalKeyboardKey.escape): close,
    },
    child: Actions(
      actions: {
        if (open)
          LeavePodIntent: CallbackAction<LeavePodIntent>(
            onInvoke: (_) {
              close();
              return true;
            },
          ),
      },
      child: child,
    ),
  );
}

/// The ring of plastic round the avatar, as round a pod's bead.
class _Collar extends CustomPainter {
  const _Collar();

  @override
  void paint(Canvas canvas, Size size) => paintPlasticRidge(
    canvas,
    Path()..addOval(Rect.fromCircle(center: const Offset(46, 46), radius: 40)),
    scale: 0.5,
  );

  @override
  bool shouldRepaint(_Collar old) => false;
}

/// Plastic in [outline] at [size], [child] on it; [lit]: focused (a cream
/// outline).
class _Plastic extends StatelessWidget {
  const _Plastic({
    required this.outline,
    required this.size,
    required this.tint,
    required this.child,
    this.lit = false,
  });
  final PlasticOutline outline;
  final Size size;
  final Color? tint;
  final Widget child;
  final bool lit;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: PlasticShape(
            outline: outline,
            base: plasticBase(context, tint),
          ),
        ),
        if (lit)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _Lit(outline, context.colors.focusFill),
              ),
            ),
          ),
        Positioned.fill(child: child),
      ],
    ),
  );
}

/// A review growing from its pill to its card ([open]) and back, as the
/// pod grows a menu: the outline morphs, and [inside], laid out open, is
/// uncovered as it grows, fading in. [head]: the pill's part, which stays.
class _Grow extends StatelessWidget {
  const _Grow({
    required this.open,
    required this.tab,
    required this.height,
    required this.tint,
    required this.head,
    this.inside,
    this.lit = false,
    this.at,
    this.onGrown,
  });

  /// Where it is, from pill (0) to card (1), when something else drives
  /// it; otherwise it animates to [open] itself.
  final double? at;

  /// It has finished opening.
  final VoidCallback? onGrown;

  final bool open;
  final double tab;
  final double height;
  final Color? tint;
  final List<Widget> head;
  final Widget? inside;
  final bool lit;

  @override
  Widget build(BuildContext context) => switch (at) {
    final t? => _at(t),
    null => TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1.0 : 0.0),
      duration: HonuPod.growTime,
      curve: HonuPod.growCurve,
      onEnd: open ? onGrown : null,
      builder: (context, t, _) => _at(t),
    ),
  };

  Widget _at(double t) => _Plastic(
    outline: ReviewOutline(t: t, tab: tab),
    size: Size(tab + (_width - tab) * t, _pill + (height - _pill) * t),
    tint: tint,
    lit: lit,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        // Built as soon as it opens (the words can take focus at once).
        if (inside case final inside? when open || t > 0)
          Positioned.fill(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: _width,
                maxWidth: _width,
                minHeight: height,
                maxHeight: height,
                child: Opacity(
                  opacity: const Interval(0.4, 1).transform(t),
                  child: inside,
                ),
              ),
            ),
          ),
        ...head,
      ],
    ),
  );
}

class _Lit extends CustomPainter {
  const _Lit(this.outline, this.color);
  final PlasticOutline outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    outline.path(size, 1.5),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );

  @override
  bool shouldRepaint(_Lit old) => old.color != color || old.outline != outline;
}

/// A friend's: a pill with their stars; words, if any, open below it.
/// Selected while open: their profile.
class _FriendReview extends StatefulWidget {
  const _FriendReview({
    required this.jellyfin,
    required this.item,
    required this.review,
    required this.onChanged,
    required this.tint,
    required this.open,
    required this.onToggle,
    this.onProfile,
  });

  final Jellyfin jellyfin;
  final MediaItem item;
  final Review review;
  final VoidCallback onChanged;
  final Color? tint;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback? onProfile;

  @override
  State<_FriendReview> createState() => _FriendReviewState();
}

class _FriendReviewState extends State<_FriendReview> {
  final _scroll = ScrollController();
  final _node = FocusNode(); // kept as it opens and closes

  @override
  void didUpdateWidget(_FriendReview old) {
    super.didUpdateWidget(old);
    // Opened (a click, too): focus it, so back closes it again.
    if (widget.open && !old.open) _node.requestFocus();
  }

  /// Focusing it brought the pill into view; the card is wider, and Report
  /// or block is at its far end.
  void _showAll() {
    if (!mounted) return;
    Scrollable.maybeOf(context)?.position.ensureVisible(
      context.findRenderObject()!,
      alignment: 0.5,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    final words = r.text?.trim() ?? '';
    final has = words.isNotEmpty;
    final stars = '${r.stars / 2} stars';
    // On the TV, from their page.
    final social = Social.current;
    final report = desktopLayout && social?.blocked != null;
    final head = _head(
      context,
      jellyfin: widget.jellyfin,
      userId: r.userId,
      name: r.name,
      stars: HonuStars(r.stars, size: _star),
      tab: has ? _withButton : _bare,
      button: !has
          ? null
          : widget.open
          ? _button(HonuIcons.up, 'Close', widget.onToggle)
          : _button(
              HonuIcons.lines,
              'Read ${r.name}’s review',
              widget.onToggle,
            ),
    );
    // The same widgets open or closed, so focus stays put as it opens.
    // Open: up and down scroll the words; back closes.
    return _BackCloses(
      open: widget.open,
      close: widget.onToggle,
      child: ScrollByKeys(
        controller: _scroll,
        step: _lines,
        child: HonuFocusable(
          focusNode: _node,
          labelled: false, // its own buttons are inside
          semanticLabel: widget.open
              ? '${r.name}’s review, $stars: $words'
              : has
              ? '${r.name}, $stars, with a review'
              : '${r.name}, $stars',
          onSelect: widget.open
              ? (widget.onProfile ?? widget.onToggle)
              : has
              ? widget.onToggle
              : (widget.onProfile ?? () {}),
          builder: (context, lit) => _Grow(
            open: widget.open,
            onGrown: _showAll,
            tab: has ? _withButton : _bare,
            height: _openHeight(),
            tint: widget.tint,
            lit: lit,
            head: head,
            inside: !has
                ? null
                : _inside(
                    more: !report
                        ? null
                        : _button(HonuIcons.more, 'Report or block', () async {
                            if (await reportOrBlock(
                              context,
                              social!,
                              id: r.userId,
                              name: r.name,
                              item: widget.item,
                            )) {
                              widget.onChanged();
                            }
                          }),
                    body: _Scrolls(
                      controller: _scroll,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        child: Text(
                          words,
                          style: HonuText.body.copyWith(
                            color: context.colors.textSecondary,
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

/// A thin bar down the right of the words, when they run past three lines.
class _Scrolls extends StatelessWidget {
  const _Scrolls({required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawScrollbar(
    controller: controller,
    thumbVisibility: true,
    thickness: 3,
    radius: const Radius.circular(2),
    thumbColor: context.colors.textTertiary,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Padding(padding: const EdgeInsets.only(right: 14), child: child),
    ),
  );
}

/// Yours: a pill whose stars you set right there (desktop), the pencil
/// opening it to write. Open, stars and words wait for Post; closing puts
/// them back. Post with no stars deletes a review you had.
class _YourReview extends StatefulWidget {
  const _YourReview({
    required this.jellyfin,
    required this.item,
    required this.mine,
    required this.onChanged,
    required this.tint,
    required this.open,
    required this.onOpen,
    required this.onClose,
  });

  final Jellyfin jellyfin;
  final MediaItem item;
  final Review? mine;
  final VoidCallback onChanged;
  final Color? tint;
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  State<_YourReview> createState() => _YourReviewState();
}

class _YourReviewState extends State<_YourReview>
    with SingleTickerProviderStateMixin {
  /// TV: 0 the pill, ½ the card, 1 the keyboard grown out of it.
  late final _grow = AnimationController(
    vsync: this,
    duration: HonuPod.growTime * 2,
    value: widget.open ? 1 : 0,
  );
  String get _kept => 'review ${widget.item.id}';

  /// What was being written as the window changed size.
  late final _was = carriedOver<({double stars, String words})>(_kept);
  late double _stars = _was?.stars ?? widget.mine?.stars ?? 0;
  late final _words = TextEditingController(
    text: _was?.words ?? widget.mine?.text ?? '',
  );

  @override
  void deactivate() {
    carryOver(_kept, widget.open ? (stars: _stars, words: _words.text) : null);
    super.deactivate();
  }

  final _node = FocusNode();
  final _pillNode = FocusNode();
  final _keysScope = FocusScopeNode(); // TV: the open keyboard keeps focus
  final _firstKey = FocusNode();
  final _scroll = ScrollController();
  double? _hover; // the rating under the pointer
  bool _busy = false;
  bool _flash = false; // the stars, red: pick some first

  void _revert() {
    _stars = widget.mine?.stars ?? 0;
    _words.text = widget.mine?.text ?? '';
  }

  @override
  void didUpdateWidget(_YourReview old) {
    super.didUpdateWidget(old);
    // Closed (another review opened, or posted and reloaded): the
    // server's copy.
    if (!widget.open && (old.open || old.mine != widget.mine)) _revert();
    if (widget.open != old.open && !desktopLayout) {
      if (!widget.open) {
        _grow.reverse();
      } else {
        // Focus onto the keys once they're there (the pill, which holds
        // them, would otherwise keep it).
        _grow.forward().whenComplete(
          () => WidgetsBinding.instance.addPostFrameCallback((_) {
            final f = FocusManager.instance.primaryFocus;
            if (mounted &&
                widget.open &&
                (f == _keysScope || !_keysScope.hasFocus)) {
              _firstKey.requestFocus();
            }
          }),
        );
      }
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    _words.dispose();
    _node.dispose();
    _pillNode.dispose();
    _keysScope.dispose();
    _firstKey.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _stars != (widget.mine?.stars ?? 0) ||
      _words.text.trim() != (widget.mine?.text ?? '');

  /// Post needs stars (or, for a review you had, none: it deletes it).
  bool get _canPost => !_busy && _dirty && (_stars > 0 || widget.mine != null);

  Future<bool> _save(double rating, String? words) async {
    setState(() => _busy = true);
    try {
      if (rating <= 0) {
        await widget.jellyfin.deleteReview(widget.item.id);
      } else {
        await widget.jellyfin.saveReview(widget.item.id, rating, words);
      }
      widget.onChanged();
      return true;
    } on JellyfinException catch (e) {
      // Left as it was, to try again.
      if (mounted) {
        unawaited(
          showNote(
            context,
            eyebrow: 'Your review',
            title: 'Couldn’t save your review',
            body: e.badWords
                ? 'It has a word that isn’t allowed here. Change it, then post '
                      'again.'
                : 'The server didn’t answer. Try again in a moment.',
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post() async {
    if (!_canPost) {
      if (_stars > 0 || _busy) return _close();
      for (final on in [true, false, true, false]) {
        if (!mounted) return;
        setState(() => _flash = on);
        await Future<void>.delayed(const Duration(milliseconds: 160));
      }
      return;
    }
    if (_stars <= 0 &&
        !await askFirst(
          context,
          eyebrow: 'Your review',
          title: 'Delete your review?',
          body: 'Its stars and words go for everyone.',
          yes: 'Delete it',
        )) {
      return;
    }
    if (!mounted) return;
    final words = _words.text.trim();
    if (await _save(_stars, words.isEmpty ? null : words)) widget.onClose();
  }

  /// Stars picked on the closed pill: saved at once, the words kept. The
  /// same stars again clear them, unless there are words (clearing
  /// deletes the review: open it for that).
  Future<void> _rate(double at) async {
    if (_busy) return;
    final words = widget.mine?.text;
    final next = at == _stars ? 0.0 : at;
    if (next == 0 && (words?.isNotEmpty ?? false)) return;
    setState(() => _stars = next);
    if (next == 0 && widget.mine == null) return;
    if (!await _save(next, words) && mounted) setState(_revert);
  }

  void _open() {
    widget.onOpen();
    // TV: focus stays on the pill (inside Friends: letting go of it would
    // have Friends take it back, and scroll the page) until the keyboard
    // has grown out of it, then moves onto the keys.
    if (!desktopLayout) return;
    // Desktop: the words take it.
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _node.requestFocus());
  }

  void _close() {
    setState(_revert);
    widget.onClose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pillNode.requestFocus();
    });
  }

  void _type(String s) {
    final next = _words.text + s;
    if (next.length <= _maxChars) setState(() => _words.text = next);
  }

  void _nudge(double by) =>
      setState(() => _stars = (_stars + by).clamp(0, 10).toDouble());

  /// The rating under [p] across the stars: halves, out of 10.
  double _starAt(Offset p) {
    const step = _star * 1.2;
    final i = (p.dx / step).floor().clamp(0, 4);
    final half = p.dx - i * step < _star / 2;
    return i * 2 + (half ? 1.0 : 2.0);
  }

  Widget _rating(BuildContext context, {Color? outline}) => HonuStars(
    _hover ?? _stars,
    size: _star,
    color: _flash ? context.colors.statusDnd : null,
    outline: outline,
  );

  /// Desktop: stars to click (halves); [onPick] the rating clicked.
  /// By keys: left and right move [_hover], select picks it.
  Widget _picker(BuildContext context, ValueChanged<double> onPick) {
    void by(double d) => setState(
      () => _hover = ((_hover ?? _stars) + d).clamp(1, 10).toDouble(),
    );
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => switch (i.direction) {
            TraversalDirection.left when _hover != null && _hover! > 1 => by(
              -1,
            ),
            TraversalDirection.right when (_hover ?? _stars) < 10 => by(1),
            _ => FocusManager.instance.primaryFocus?.focusInDirection(
              i.direction,
            ),
          },
        ),
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) => setState(() => _hover = _starAt(e.localPosition)),
        onExit: (_) => setState(() => _hover = null),
        child: GestureDetector(
          onTapUp: (d) => onPick(_starAt(d.localPosition)),
          child: HonuFocusable(
            semanticLabel: 'Your rating',
            slider: _spoken((d) => onPick((_stars + d).clamp(1, 10))),
            // The mouse picks by where it is (above); this is Enter.
            tap: false,
            onSelect: () => onPick(_hover ?? _stars),
            onFocusChange: (on) => setState(() => _hover = on ? _stars : null),
            builder: (context, lit) => _rating(
              context,
              outline: lit ? context.colors.focusFill : null,
            ),
          ),
        ),
      ),
    );
  }

  SpokenSlider _spoken(ValueChanged<double> by) => (
    at: spokenStars(_stars),
    up: spokenStars(math.min(10, _stars + 1)),
    down: spokenStars(math.max(0, _stars - 1)),
    more: () => by(1),
    less: () => by(-1),
  );

  List<Widget> _yourHead(BuildContext context, Widget stars) => _head(
    context,
    jellyfin: widget.jellyfin,
    userId: widget.jellyfin.userId ?? '',
    name: 'You',
    stars: stars,
    button: widget.open
        ? _button(HonuIcons.up, 'Close', _close)
        : _button(HonuIcons.pencil, 'Write a review', _open),
  );

  @override
  Widget build(BuildContext context) {
    // The pill, growing into the card you write in; on the TV the
    // keyboard then grows out of it. The same widgets open or closed, so
    // it animates and focus comes back to the pill.
    return _BackCloses(
      open: widget.open,
      close: _close,
      child: HonuFocusable(
        focusNode: _pillNode,
        labelled: false,
        semanticLabel: 'Your review, ${spokenStars(_stars)}',
        onSelect: widget.open ? () {} : _open,
        builder: (context, lit) => desktopLayout
            ? ListenableBuilder(
                listenable: Listenable.merge([_node, _words]),
                builder: (context, _) => _Grow(
                  open: widget.open,
                  tab: _withButton,
                  height: _openHeight(writing: true),
                  tint: widget.tint,
                  lit: lit && !widget.open,
                  head: _yourHead(
                    context,
                    widget.open
                        // The same star again clears them; Post saves.
                        ? _picker(
                            context,
                            (at) =>
                                setState(() => _stars = at == _stars ? 0 : at),
                          )
                        : _picker(context, _rate),
                  ),
                  inside: _desktop(context),
                ),
              )
            : AnimatedBuilder(
                animation: _grow,
                builder: (context, _) {
                  final v = _grow.value;
                  if (v > 0.5) {
                    return _tv(
                      context,
                      HonuPod.growCurve.transform((v - 0.5) * 2),
                    );
                  }
                  return _Grow(
                    open: widget.open,
                    at: HonuPod.growCurve.transform(v * 2),
                    tab: _withButton,
                    height: _openHeight(writing: true),
                    tint: widget.tint,
                    lit: lit && !widget.open,
                    head: _yourHead(context, _rating(context)),
                    inside: _tvWords(context),
                  );
                },
              ),
      ),
    );
  }

  /// Desktop, open: the words, the count and Post.
  Widget _desktop(BuildContext context) {
    final c = context.colors;
    return _inside(
      body: Shortcuts(
        shortcuts: typingShortcuts,
        child: GestureDetector(
          onTap: _node.requestFocus,
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: _Scrolls(
              controller: _scroll,
              child: Stack(
                children: [
                  if (_words.text.isEmpty)
                    Text(
                      'What did you think?',
                      style: HonuText.body.copyWith(color: c.textTertiary),
                    ),
                  Semantics(
                    label: 'Your review',
                    textField: true,
                    child: EditableText(
                      controller: _words,
                      focusNode: _node,
                      style: HonuText.body.copyWith(color: c.textPrimary),
                      cursorColor: c.accentSage,
                      backgroundCursorColor: c.textTertiary,
                      selectionColor: c.accentSage.withValues(alpha: 0.4),
                      // Three lines show; past them it scrolls.
                      maxLines: 3,
                      minLines: 3,
                      scrollController: _scroll,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(_maxChars),
                      ],
                      // Return posts; the words wrap on their own.
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _post(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      count: Text(
        '${_words.text.length} / $_maxChars',
        style: HonuText.labelStyle.copyWith(color: c.textTertiary),
      ),
      post: HonuButton(
        label: _busy ? 'Posting…' : 'Post',
        size: HonuButtonSize.small,
        lit: _canPost,
        onPressed: _busy || (!_dirty && widget.mine != null) ? null : _post,
      ),
    );
  }

  /// The TV card's words: the caret, the hint while empty.
  Widget _tvWords(BuildContext context) {
    final c = context.colors;
    final words = _words.text;
    return _inside(
      // The newest words stay in view: older ones scroll off the top.
      // Short, they start on the first line.
      body: SingleChildScrollView(
        reverse: true,
        padding: const EdgeInsets.only(right: 14),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _lines * 3),
          child: Align(
            alignment: Alignment.topLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: words,
                    style: HonuText.body.copyWith(color: c.textPrimary),
                  ),
                  // The caret, then the hint while empty.
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      width: 2.5,
                      height: 28,
                      color: c.accentSage,
                    ),
                  ),
                  if (words.isEmpty)
                    TextSpan(
                      text: ' What did you think?',
                      style: HonuText.body.copyWith(color: c.textTertiary),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [grow]: how far the keyboard has grown out of the card.
  Widget _tv(BuildContext context, double grow) {
    final c = context.colors;
    final words = _words.text;
    // Up from the keys: your stars, left and right to change them.
    final stars = Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => switch (i.direction) {
            TraversalDirection.left => _nudge(-1),
            TraversalDirection.right => _nudge(1),
            _ => FocusManager.instance.primaryFocus?.focusInDirection(
              i.direction,
            ),
          },
        ),
      },
      child: HonuFocusable(
        semanticLabel: 'Your rating',
        slider: _spoken(_nudge),
        onSelect: () => _nudge(_stars >= 10 ? -10 : 1),
        builder: (context, lit) =>
            _rating(context, outline: lit ? c.focusFill : null),
      ),
    );
    final card = Stack(
      clipBehavior: Clip.none,
      children: [
        ..._yourHead(context, stars),
        Positioned.fill(child: _tvWords(context)),
      ],
    );
    // As wide as the card in the row; the keyboard (wider) reaches past it
    // each side, the card centred on top. (A pointer can't reach the
    // overhang: the TV has none.)
    return SizedBox(
      width: _width,
      child: OverflowBox(
        maxWidth: double.infinity,
        alignment: Alignment.topCenter,
        fit: OverflowBoxFit.deferToChild,
        // Closing, the keys let go of focus (it goes back to the pill).
        // Open, focus stays on the keys and your stars (its own scope, and
        // up and down move between them, not the page's sections) until
        // Back or Post.
        child: ExcludeFocus(
          excluding: !widget.open,
          child: FocusScope(
            node: _keysScope,
            child: Actions(
              actions: {
                DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                  onInvoke: (i) => FocusManager.instance.primaryFocus
                      ?.focusInDirection(i.direction),
                ),
              },
              child: HonuKeyboard(
                firstKey: _firstKey,
                grow: grow,
                width: 592,
                field: card,
                fieldWidth: _width,
                fieldHeight: _openHeight(writing: true),
                fieldShape: const ReviewOutline(bottom: 0),
                base: plasticBase(context, widget.tint),
                autofocus: true,
                onKey: _type,
                onDelete: () => setState(
                  () => _words.text = words.isEmpty
                      ? ''
                      : words.substring(0, words.length - 1),
                ),
                onClear: () => setState(() => _words.text = ''),
                action: _busy ? 'Posting…' : 'Post',
                onAction: _post,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
