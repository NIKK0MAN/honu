import 'package:flutter_test/flutter_test.dart';
import 'package:honu/phone/phone_shell.dart';
import 'package:honu/phone/phone_ui.dart' show PhonePlastic;
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('tab bar: tap, tap again, and slide to a tab', (t) async {
    final chosen = <int>[];
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 354,
              child: PhoneTabBar(
                tabs: const ['Home', 'Movies', 'TV', 'Music', 'Books'],
                chosen: 0,
                onChoose: chosen.add,
              ),
            ),
          ),
        ),
      ),
    );

    // Only the tab you're on is filled in.
    final icons = t.widgetList<HonuIcon>(find.byType(HonuIcon));
    expect(
      [
        for (final i in icons)
          if (i.filled) i.icon,
      ],
      [HonuIcons.home],
    );

    await t.tap(find.bySemanticsLabel('Music'));
    await t.tap(find.bySemanticsLabel('Home')); // the one you're on: its top
    expect(chosen, [3, 0]);

    // Slide from Home to TV: one change, on release.
    chosen.clear();
    final home = t.getCenter(find.bySemanticsLabel('Home'));
    final tv = t.getCenter(find.bySemanticsLabel('TV'));
    final g = await t.startGesture(home);
    await g.moveBy(const Offset(20, 0));
    await g.moveTo(tv);
    await t.pump();
    expect(chosen, isEmpty);
    await g.up();
    await t.pumpAndSettle();
    expect(chosen, [2]);

    // Sliding back to where you are changes nothing.
    chosen.clear();
    final again = await t.startGesture(home);
    await again.moveBy(const Offset(30, 0));
    await again.moveTo(home);
    await again.up();
    await t.pumpAndSettle();
    expect(chosen, isEmpty);
  });

  testWidgets('opening: the icon goes home, then the bar grows round it', (
    t,
  ) async {
    for (final chosen in [0, 3, 4]) {
      Future<(double, Rect)> at(double glide, double shrink) async {
        await t.pumpWidget(
          MaterialApp(
            theme: honuTheme(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 354,
                  child: PhoneTabBar(
                    tabs: const ['Home', 'Movies', 'TV', 'Music', 'Books'],
                    chosen: chosen,
                    glide: glide,
                    shrink: shrink,
                    inPod: true,
                    onChoose: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        return (
          t.getCenter(find.byType(HonuIcon).at(chosen)).dx,
          t.getRect(find.byType(PhonePlastic)),
        );
      }

      final (home, bar) = await at(0, 0);
      expect(bar.width, closeTo(354, 0.01));
      // Gliding: a circle round the icon.
      var (icon, plastic) = await at(0.5, 1);
      expect(plastic.width, closeTo(plastic.height, 0.01));
      expect(plastic.center.dx, closeTo(icon, 0.01));
      // Home: the icon stays put while the bar grows, never past its ends.
      for (final shrink in [1.0, 0.7, 0.3, 0.05]) {
        (icon, plastic) = await at(0, shrink);
        expect(icon, closeTo(home, 0.01));
        expect(plastic.left, greaterThanOrEqualTo(bar.left - 0.01));
        expect(plastic.right, lessThanOrEqualTo(bar.right + 0.01));
      }
    }
  });
}
