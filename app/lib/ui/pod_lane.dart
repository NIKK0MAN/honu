// The bottom-centre pod lane: which way the music mini
// player shows on the screen in front. Pages with their own pod say so with
// [PodPage]; everything else gets the full mini player.
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'focusable.dart';

/// Where a focused row's bottom sits on a library page: just above the
/// mini player's lane, with the same gap the Movies grid has.
const laneLine = 852.0;

/// Room a page needs below its last row so that row can reach [laneLine].
const laneRoom = 1080 - laneLine + 16;

/// Scrolls the page holding [context] (default: the focused item) so it
/// sits with its bottom on [laneLine]. Rows that already fit with the page
/// at the top don't move it. (Not a grid builder's context: that is the
/// whole grid.)
void liftToLane([BuildContext? context]) {
  context ??= FocusManager.instance.primaryFocus?.context;
  if (context == null) return;
  final box = context.findRenderObject();
  final scrollable = Scrollable.maybeOf(context);
  if (box == null || !box.attached || scrollable == null) return;
  final p = scrollable.position;
  final to =
      RenderAbstractViewport.of(box).getOffsetToReveal(box, 1).offset +
      p.viewportDimension -
      laneLine;
  p.animateTo(
    to.clamp(p.minScrollExtent, p.maxScrollExtent),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
  );
}

enum LaneMode {
  /// The full mini player in the bottom-centre lane.
  full,

  /// A small spinning disc sitting on the page's own pod.
  nested,

  /// Not shown (the video player, Now Playing, a sheet or dialog in front).
  hidden,
}

/// Follows the navigator to know the page in front and its [LaneMode].
class PodLane extends NavigatorObserver with ChangeNotifier {
  final _stack = <Route<dynamic>>[];
  final _modes = <Route<dynamic>, LaneMode>{};
  final _scrolls = <Route<dynamic>, ScrollController>{};
  final _rises = <Route<dynamic>, double>{};
  bool _pending = false;

  /// A page is in front, not a sheet, menu or dialog.
  bool get onPage =>
      _stack.lastOrNull is PageRoute && (_stack.last as PageRoute).opaque;

  LaneMode get mode {
    if (_stack.isEmpty) return LaneMode.hidden;
    final top = _stack.last;
    // A sheet or dialog is in front: keep the lane clear of it.
    if (top is! PageRoute || !top.opaque) return LaneMode.hidden;
    return _modes[top] ?? LaneMode.full;
  }

  /// The front page's scrolling, when its pod scrolls with it (the nested
  /// disc moves along).
  ScrollController? get scroll => _stack.isEmpty ? null : _scrolls[_stack.last];

  /// How far the front page's pod has grown upwards (its menu open): the
  /// nested disc rides up with the pill's top edge.
  double get rise => _stack.isEmpty ? 0 : _rises[_stack.last] ?? 0;

  void set(
    Route<dynamic> route,
    LaneMode mode,
    ScrollController? scroll, {
    double rise = 0,
  }) {
    if (_modes[route] == mode &&
        _scrolls[route] == scroll &&
        (_rises[route] ?? 0) == rise) {
      return;
    }
    final onlyRise = _modes[route] == mode && _scrolls[route] == scroll;
    _modes[route] = mode;
    scroll == null ? _scrolls.remove(route) : _scrolls[route] = scroll;
    _rises[route] = rise;
    // A pod menu opened by a key press (outside a frame): tell listeners
    // now, so the disc starts moving in the same frame as the pod.
    if (onlyRise &&
        SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      notifyListeners();
    } else {
      _changed();
    }
  }

  void clear(Route<dynamic> route) {
    _scrolls.remove(route);
    _rises.remove(route);
    if (_modes.remove(route) != null) _changed();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (newRoute != null) i < 0 ? _stack.add(newRoute) : _stack[i] = newRoute;
    _changed();
  }

  // Navigator callbacks can come mid-build; tell listeners after the frame.
  void _changed() {
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _pending = false;
        notifyListeners();
      })
      ..ensureVisualUpdate();
  }
}

/// The mini player's disc is perched on the front page's pod (its circle
/// grows out of that pod's pill to hold it).
final perchedDisc = ValueNotifier<bool>(false);

/// Wrap a page in this to set how the mini player shows over it.
class PodPage extends StatefulWidget {
  const PodPage({
    super.key,
    required this.lane,
    required this.mode,
    required this.child,
    this.scroll,
    this.rise = 0,
  });

  /// Null outside the app (single-screen tests).
  final PodLane? lane;
  final LaneMode mode;
  final Widget child;

  /// Set when the page's pod scrolls with the page.
  final ScrollController? scroll;

  /// How far the page's pod has grown upwards (a menu open in it).
  final double rise;

  @override
  State<PodPage> createState() => _PodPageState();
}

class _PodPageState extends State<PodPage> {
  Route<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _publish();
  }

  @override
  void didUpdateWidget(PodPage old) {
    super.didUpdateWidget(old);
    _publish();
  }

  void _publish() {
    final route = _route;
    if (route != null) {
      widget.lane?.set(route, widget.mode, widget.scroll, rise: widget.rise);
    }
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null) widget.lane?.clear(route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _PodPageMode(mode: widget.mode, child: widget.child);
}

class _PodPageMode extends InheritedWidget {
  const _PodPageMode({required this.mode, required super.child});
  final LaneMode mode;

  @override
  bool updateShouldNotify(_PodPageMode old) => old.mode != mode;
}

/// Whether the page around [context] holds the mini player's disc on its
/// pod.
bool podPageNests(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_PodPageMode>()?.mode ==
    LaneMode.nested;

/// Triangle / Y (or P) on a page with its own pod: focus jumps to the pod's
/// Play, without scrolling through the page first; again, back to where it
/// was.
class PodJump extends StatefulWidget {
  const PodJump({super.key, required this.play, required this.child});
  final FocusNode play;
  final Widget child;

  @override
  State<PodJump> createState() => _PodJumpState();
}

class _PodJumpState extends State<PodJump> {
  FocusNode? _back;

  void _jump() {
    if (widget.play.hasFocus) {
      final back = _back;
      _back = null;
      if (back?.context?.mounted ?? false) back!.requestFocus();
      return;
    }
    _back = FocusManager.instance.primaryFocus;
    widget.play.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      PodIntent: CallbackAction<PodIntent>(
        onInvoke: (_) {
          _jump();
          return null;
        },
      ),
    },
    child: widget.child,
  );
}
