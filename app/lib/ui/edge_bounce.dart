// A row that bounces at its ends: pressing past the first or last item
// nudges the row that way and springs it back, instead of focus jumping to
// another row. Shows there is nothing more that way.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class EdgeBounce extends StatefulWidget {
  const EdgeBounce({
    super.key,
    required this.atStart,
    required this.atEnd,
    required this.child,
  });

  /// Whether focus is on the row's first / last item right now.
  final bool Function() atStart;
  final bool Function() atEnd;
  final Widget child;

  @override
  State<EdgeBounce> createState() => _EdgeBounceState();
}

class _EdgeBounceState extends State<EdgeBounce>
    with SingleTickerProviderStateMixin {
  late final _kick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  double _way = 0;

  @override
  void dispose() {
    _kick.dispose();
    super.dispose();
  }

  void _bounce(double way) {
    // One bounce at a time: presses during it are ignored, never stacked.
    if (_kick.isAnimating) return;
    _way = way;
    _kick.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (i) {
          if (i.direction == TraversalDirection.left && widget.atStart()) {
            _bounce(1);
          } else if (i.direction == TraversalDirection.right &&
              widget.atEnd()) {
            _bounce(-1);
          } else {
            // Up and down: whatever the page around the row does.
            Actions.invoke(context, i);
          }
          return null;
        },
      ),
    },
    child: AnimatedBuilder(
      animation: _kick,
      // Out and back in one smooth swing, 40 px at most.
      builder: (context, child) => Transform.translate(
        offset: Offset(_way * 40 * math.sin(math.pi * _kick.value), 0),
        child: child,
      ),
      child: widget.child,
    ),
  );
}
