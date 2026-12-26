// A page section (a row, a grid, a details screen's first screen). It owns
// how focus and scrolling behave around it, like TV apps do:
// - Moving into it lands on the item last focused there, or on the first
//   visit its [entry] or first item (not whichever tile is nearest).
// - The page scrolls so the section sits [top] px from the top (Figma 04e,
//   07b); inside a section taller than the screen, it then follows the
//   focused item. Items don't also scroll the page themselves.
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'pod_lane.dart';

class FocusSection extends StatefulWidget {
  const FocusSection({
    super.key,
    required this.controller,
    required this.child,
    this.top = 180,
    this.entry,
    this.toLane = false,
    this.toEnd = false,
    this.alwaysEntry = false,
  });

  final ScrollController controller;
  final double top;
  final Widget child;

  /// Where focus lands on the first visit (default: the first item).
  final FocusNode? entry;

  /// Instead of [top]: the section sits with its bottom on the lane line,
  /// just above the mini player (library pages: the first rows don't move
  /// the page).
  final bool toLane;

  /// The page's last sections share one screen: entering any of them
  /// scrolls to the very end, so moving between them doesn't shift it.
  final bool toEnd;

  /// Coming back from another section lands on [entry], not where you were
  /// (a page's top: always Play), and focus moved into it by the page
  /// isn't redirected to a remembered item.
  final bool alwaysEntry;

  /// True when [scrollable] is a page whose sections place themselves, so a
  /// focused item inside shouldn't scroll it too.
  static bool manages(BuildContext context, ScrollableState scrollable) {
    final managed = context.getInheritedWidgetOfExactType<_Managed>();
    return managed != null &&
        managed.controller == scrollable.widget.controller;
  }

  @override
  State<FocusSection> createState() => FocusSectionState();
}

/// Space kept below a focused item and the screen's bottom edge.
const _margin = 40.0;

class FocusSectionState extends State<FocusSection> {
  final _node = FocusNode(canRequestFocus: false, skipTraversal: true);
  FocusNode? _last;
  bool _inside = false;

  /// Focus left because another page (or a menu) opened on top.
  bool _covered = false;
  bool _justEntered = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_remember);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_remember);
    _node.dispose();
    super.dispose();
  }

  void _remember() {
    final p = FocusManager.instance.primaryFocus;
    if (!_inside || p == null || !p.ancestors.contains(_node)) return;
    _last = p;
    // Moving within a section taller than the screen (an episode grid):
    // keep the item in view. Not on entering, which places the section.
    if (!_justEntered) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keepInView(p));
    }
  }

  /// Scrolls the least needed so [item] sits below the header area and
  /// above the bottom edge.
  void _keepInView(FocusNode item) {
    final c = widget.controller;
    // Gone by now (a menu row after the menu closed): nothing to keep.
    if (!mounted || !(item.context?.mounted ?? false)) return;
    if (FocusManager.instance.primaryFocus != item) return;
    final box = item.context?.findRenderObject();
    final section = context.findRenderObject();
    if (!c.hasClients || box == null || section == null) return;
    final viewport = RenderAbstractViewport.of(section);
    final p = c.position;
    final topAt = viewport.getOffsetToReveal(box, 0).offset; // item at top
    final bottomAt = viewport.getOffsetToReveal(box, 1).offset; // at bottom
    const headroom = 180.0, margin = _margin;
    double? to;
    if (p.pixels > topAt - headroom) to = topAt - headroom;
    if (p.pixels < bottomAt + margin) to = bottomAt + margin;
    if (to == null) return;
    c.animateTo(
      to.clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  /// The section has [node] (focus is in it).
  bool holds(FocusNode? node) => node?.ancestors.contains(_node) ?? false;

  /// Moves focus in, as arriving does: where you were, else its entry,
  /// else its first item. False when it has nothing to focus.
  bool focusIn() {
    final last = widget.alwaysEntry ? null : _last;
    final target =
        last != null && (last.context?.mounted ?? false) && holds(last)
        ? last
        : (widget.entry?.context?.mounted ?? false)
        ? widget.entry
        : _node.traversalDescendants.firstOrNull;
    target?.requestFocus();
    return target != null;
  }

  /// Whether the section has something further [direction] (up or down)
  /// from [from].
  bool hasBeyond(FocusNode from, TraversalDirection direction) {
    final r = from.rect;
    return _node.traversalDescendants.any(
      (n) =>
          n != from &&
          (direction == TraversalDirection.down
              ? n.rect.top >= r.bottom - 1
              : n.rect.bottom <= r.top + 1),
    );
  }

  /// Moves from [from] to the closest item in the next row [direction]
  /// (up or down) within this section; false when there's none.
  bool focusNextRow(FocusNode from, TraversalDirection direction) {
    final r = from.rect;
    final down = direction == TraversalDirection.down;
    final beyond = [
      for (final n in _node.traversalDescendants)
        if (n != from &&
            (down ? n.rect.top >= r.bottom - 1 : n.rect.bottom <= r.top + 1))
          n,
    ];
    if (beyond.isEmpty) return false;
    // The row: the nearest edge that way, give or take half a tile.
    double gap(FocusNode n) =>
        down ? n.rect.top - r.bottom : r.top - n.rect.bottom;
    final near = beyond.map(gap).reduce((a, b) => a < b ? a : b);
    final row = beyond.where((n) => gap(n) <= near + r.height / 2);
    double across(FocusNode n) => (n.rect.center.dx - r.center.dx).abs();
    row.reduce((a, b) => across(a) <= across(b) ? a : b).requestFocus();
    return true;
  }

  void _left() {
    _inside = false;
    _covered = !(ModalRoute.of(context)?.isCurrent ?? true);
  }

  void _entered() {
    _inside = true;
    _justEntered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _justEntered = false);
    // Focus given back as what covered this page closes: the scroll is where
    // you left it (the mouse opens things without moving the focus).
    if (_covered) {
      _covered = false;
      _last = FocusManager.instance.primaryFocus;
      return;
    }
    // A section whose way in is always its entry: whatever was focused
    // stays (the page asked for it: Play, the description).
    if (widget.alwaysEntry) {
      _scroll(FocusManager.instance.primaryFocus);
      return;
    }
    final last = _last;
    // The remembered item went away (a pod menu changing level) and focus
    // came back to its replacement: keep that, don't redirect.
    if (last != null && !(last.context?.mounted ?? false)) {
      _last = FocusManager.instance.primaryFocus;
      return;
    }
    final target =
        last != null &&
            (last.context?.mounted ?? false) &&
            last.ancestors.contains(_node)
        ? last
        : (widget.entry?.context?.mounted ?? false
              ? widget.entry
              : _node.traversalDescendants.firstOrNull);
    if (target != null && target != FocusManager.instance.primaryFocus) {
      target.requestFocus();
    }
    _scroll(target);
  }

  /// Puts the section's top [FocusSection.top] px down, unless that would
  /// leave [target] below the screen (coming back up into a tall episode
  /// grid lands on its last row): then just enough to show [target].
  /// Scrolls the section back to its place at the top (after switching
  /// seasons, so the season tabs show). Runs after any scroll that the
  /// focus change itself started.
  void reveal() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scroll(null);
    }),
  );

  void _scroll(FocusNode? target) {
    final c = widget.controller;
    if (!c.hasClients) return;
    // Hidden under another page: it isn't laid out for the window's new
    // shape, and the scroll would wait and play once you're back.
    if (!TickerMode.getValuesNotifier(context).value.enabled) return;
    final box = context.findRenderObject();
    if (box == null) return;
    final viewport = RenderAbstractViewport.of(box);
    final p = c.position;
    if (widget.toLane) {
      liftToLane(context);
      return;
    }
    if (widget.toEnd) {
      c.animateTo(
        p.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    var to = viewport.getOffsetToReveal(box, 0).offset - widget.top;
    final item = target?.context?.findRenderObject();
    if (item != null) {
      final bottomAt = viewport.getOffsetToReveal(item, 1).offset;
      if (to < bottomAt + _margin) to = bottomAt + _margin;
    }
    c.animateTo(
      to.clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    onFocusChange: (v) => v ? _entered() : _left(),
    child: _Managed(controller: widget.controller, child: widget.child),
  );
}

class _Managed extends InheritedWidget {
  const _Managed({required this.controller, required super.child});
  final ScrollController controller;

  @override
  bool updateShouldNotify(_Managed old) => old.controller != controller;
}

/// Up and Down on a page of [sections] (in page order): within a section
/// while it has something that way; past its edge, into the neighbouring
/// section (where you were in it, else its first item), whatever happens
/// to sit nearest on screen. Without this, Down from a pod on the right
/// skipped a section whose items sit on the left. False when it didn't
/// move focus (left and right, or no section that way): move as usual.
bool stepSection(
  List<GlobalKey<FocusSectionState>> sections,
  TraversalDirection direction,
) {
  if (direction != TraversalDirection.up &&
      direction != TraversalDirection.down) {
    return false;
  }
  final focus = FocusManager.instance.primaryFocus;
  final live = [
    for (final k in sections)
      if (k.currentState case final s? when s.mounted) s,
  ];
  final at = live.indexWhere((s) => s.holds(focus));
  if (focus == null || at < 0) return false;
  // More of this section that way (a grid's next row): the nearest tile
  // in that row. Flutter's own pick skipped past a shorter last row to a
  // later section (Episodes straight to Cast).
  if (live[at].hasBeyond(focus, direction)) {
    return live[at].focusNextRow(focus, direction);
  }
  final step = direction == TraversalDirection.down ? 1 : -1;
  for (var i = at + step; i >= 0 && i < live.length; i += step) {
    if (live[i].focusIn()) return true;
  }
  return false;
}
