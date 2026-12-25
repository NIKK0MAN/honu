// Back on a scrolled page first goes back to its top (and focus to [top]);
// only Back at the top leaves the page. TV apps do this so a long page is
// never a trap.
import 'package:material_ui/material_ui.dart';

class BackToTop extends StatelessWidget {
  const BackToTop({
    super.key,
    required this.controller,
    required this.child,
    this.top,
    this.first,
  });

  final ScrollController controller;
  final Widget child;

  /// Focused once the page is back at its top (its main button).
  final FocusNode? top;

  /// Gets Back first (closing a menu); true when it used it. One handler
  /// for the page: two PopScopes would both run on every Back.
  final bool Function()? first;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop || (first?.call() ?? false)) return;
      if (!scrollToTop(controller, top)) Navigator.of(context).pop();
    },
    child: child,
  );
}

/// Scrolls [controller] back to the top and focuses [top]. False when it
/// was already there.
bool scrollToTop(ScrollController controller, FocusNode? top) {
  if (!controller.hasClients || controller.offset <= 1) return false;
  controller.animateTo(
    0,
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOutCubic,
  );
  top?.requestFocus();
  return true;
}
