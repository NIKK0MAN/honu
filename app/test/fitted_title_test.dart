// A long page title steps down a size instead of being cut short.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/fitted_title.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('short stays big; long steps down to fit', (t) async {
    Future<double> sizeFor(String title) async {
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 700,
              child: FittedTitle(title, color: const Color(0xFFFFFFFF)),
            ),
          ),
        ),
      );
      return t.widget<Text>(find.byType(Text)).style!.fontSize!;
    }

    expect(await sizeFor('Endless'), 88);
    expect(
      await sizeFor('Bando Stone and The New World'),
      lessThan(88),
      reason: 'two lines at 88 would cut it short',
    );
  });
}
