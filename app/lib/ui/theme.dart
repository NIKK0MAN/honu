// Builds Flutter themes from the Honu tokens.
import 'package:material_ui/material_ui.dart';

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
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    ClipRect(child: child),
  );
}
