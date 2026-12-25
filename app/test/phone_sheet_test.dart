import 'package:flutter_test/flutter_test.dart';
import 'package:honu/phone/phone_sort_sheet.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a pulled-down sheet follows the finger back up', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PhoneSheet(
              eyebrow: 'Album',
              title: 'Hold menu',
              children: [SizedBox(height: 60)],
            ),
          ),
        ),
      ),
    );
    double pull() => t
        .widget<AnimatedContainer>(find.byType(AnimatedContainer))
        .transform!
        .getTranslation()
        .y;

    final g = await t.startGesture(t.getCenter(find.text('Hold menu')));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 20));
      await t.pump();
    }
    expect(pull(), greaterThan(60), reason: 'pulled down');
    // Back up without letting go: the sheet comes with it.
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, -20));
      await t.pump();
    }
    expect(pull(), lessThan(20));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Hold menu'), findsOneWidget, reason: 'still open');
  });
}
