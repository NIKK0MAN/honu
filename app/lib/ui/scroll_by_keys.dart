// Up and Down scroll a box of text (a long review, a description) while it
// has more that way; at its ends it steps aside, so the press moves focus
// on as usual (to the next section, the pod).
import 'package:material_ui/material_ui.dart';

class ScrollByKeys extends StatelessWidget {
  const ScrollByKeys({
    super.key,
    required this.controller,
    required this.step,
    required this.child,
  });

  final ScrollController controller;

  /// How far one press scrolls.
  final double step;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {DirectionalFocusIntent: _Scroll(controller, step, context)},
    child: child,
  );
}

class _Scroll extends Action<DirectionalFocusIntent> {
  _Scroll(this.controller, this.step, this.outside);
  final ScrollController controller;
  final double step;

  /// Above this handler: where a press it doesn't use goes on to.
  final BuildContext outside;

  double _room(TraversalDirection d) {
    if (!controller.hasClients) return 0;
    final p = controller.position;
    return switch (d) {
      TraversalDirection.down => p.maxScrollExtent - p.pixels,
      TraversalDirection.up => p.pixels,
      _ => 0,
    };
  }

  @override
  void invoke(DirectionalFocusIntent intent) {
    // Nothing more that way: the press moves focus, through whatever the
    // page does with it (section by section on details). A switched-off
    // action would swallow it instead.
    if (_room(intent.direction) <= 1) {
      Actions.maybeInvoke(outside, intent);
      return;
    }
    final p = controller.position;
    final by = intent.direction == TraversalDirection.down ? step : -step;
    controller.animateTo(
      (p.pixels + by).clamp(0, p.maxScrollExtent),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }
}
