// Builds Flutter themes from the Honu tokens.
import 'package:material_ui/material_ui.dart';

import 'layout.dart' show phoneLayout;
import 'motion.dart';
import 'tokens.dart';

/// Honu is dark only (the light theme was dropped, 7 Dec 2026).
ThemeData honuTheme() {
  const c = HonuColors.dark;
  final text = TextTheme(
    displayLarge: HonuText.display,
    displayMedium: HonuText.title,
    displaySmall: HonuText.section,
    headlineMedium: HonuText.heading,
    titleMedium: HonuText.tileTitle,
    bodyLarge: HonuText.body,
    bodyMedium: HonuText.bodySmall,
    labelLarge: HonuText.button,
    labelSmall: HonuText.labelStyle,
  ).apply(bodyColor: c.textPrimary, displayColor: c.textPrimary);
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: c.ground,
    fontFamily: 'DM Sans',
    textTheme: text,
    extensions: [c],
    // Each platform's own page transition, with the page clipped to its
    // bounds: rows that draw past the screen edge (scrolled posters) would
    // otherwise trail behind a sliding page (macOS).
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final e in const PageTransitionsTheme().builders.entries)
          e.key: _Clipped(e.value),
      },
    ),
  );
}

extension HonuThemeContext on BuildContext {
  /// The current Honu colour tokens.
  HonuColors get colors => Theme.of(this).extension<HonuColors>()!;
}

class _Clipped extends PageTransitionsBuilder {
  const _Clipped(this.inner);
  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      phoneLayout
          ? _SwipeBack(
              route: route,
              child: ClipRect(
                child: QuickFade(child: BackByVoice(child: child)),
              ),
            )
          : ClipRect(child: QuickFade(child: child)),
    );
  }
}

/// VoiceOver's two-finger Z goes back (a page) or closes (a tray).
class BackByVoice extends StatelessWidget {
  const BackByVoice({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    onDismiss: Navigator.of(context).canPop()
        ? () => Navigator.of(context).maybePop()
        : null,
    child: child,
  );
}

/// A phone page whose own dragging the swipe back would fight (Explore's
/// wall): back only by its button.
const noSwipeBack = RouteSettings(name: 'no-swipe-back');

/// A phone page swiped right, from anywhere on it, slides back to the one
/// before, as iOS's edge swipe does. Around the page, so its rows that
/// scroll sideways get the swipe first.
class _SwipeBack extends StatefulWidget {
  const _SwipeBack({required this.route, required this.child});
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<_SwipeBack> {
  bool _on = false;
  double _width = 1;

  PageRoute<dynamic> get _route => widget.route;

  void _start(DragStartDetails _) {
    _on =
        _route.isCurrent &&
        _route.popGestureEnabled &&
        _route.settings.name != noSwipeBack.name;
    if (!_on) return;
    _width = context.size?.width ?? 1;
    _route.handleStartBackGesture(progress: 1);
  }

  void _update(DragUpdateDetails d) {
    if (!_on) return;
    final shown = _route.animation!.value - d.primaryDelta! / _width;
    _route.handleUpdateBackGestureProgress(progress: shown.clamp(0.0, 1.0));
  }

  void _end(DragEndDetails d) {
    if (!_on) return;
    _on = false;
    // As iOS: a quick flick decides; otherwise past halfway goes back.
    final speed = d.velocity.pixelsPerSecond.dx / _width;
    final back = speed.abs() >= 1 ? speed > 0 : _route.animation!.value < 0.5;
    if (!back) return _route.handleCancelBackGesture();
    final navigator = _route.navigator!;
    navigator.pop();
    final a = _route.animation!;
    if (!a.isAnimating) return navigator.didStopUserGesture();
    late final AnimationStatusListener done;
    done = (_) {
      navigator.didStopUserGesture();
      a.removeStatusListener(done);
    };
    a.addStatusListener(done);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragStart: _start,
    onHorizontalDragUpdate: _update,
    onHorizontalDragEnd: _end,
    onHorizontalDragCancel: () {
      if (_on) _route.handleCancelBackGesture();
      _on = false;
    },
    child: widget.child,
  );
}
