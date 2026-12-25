// The phone's round buttons: lit under a finger only, tappable to the edge.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/phone/phone_details.dart' show PhoneTabsPill;
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/plastic.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('alone, in a shared pill, and search', (t) async {
    touchInUse.value = true;
    addTearDown(() => touchInUse.value = false);
    final words = TextEditingController();
    addTearDown(words.dispose);
    var taps = 0;
    Widget button(String label) => PhoneIconButton(
      icon: HonuIcons.menu,
      semanticLabel: label,
      onPressed: () => taps++,
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Column(
            children: [
              button('Alone'),
              SizedBox(
                height: PhoneSearchBar.height,
                child: PhoneSearchBar(
                  controller: words,
                  open: false,
                  onOpen: () => taps++,
                  onClose: () {},
                ),
              ),
              PhoneButtonGroup(children: [button('Sort'), button('Explore')]),
              PhoneButton(label: 'Send', onPressed: () => taps++),
              PhoneChip(label: 'Drama', onPressed: () => taps++),
              // Chosen: rimmed, cream only under a finger.
              PhoneChip(label: 'Horror', lit: true, onPressed: () => taps++),
              PhoneTabsPill(
                tabs: const [('a', 'Cast'), ('b', 'Extras')],
                chosen: 'a',
                onChoose: (_) => taps++,
              ),
            ],
          ),
        ),
      ),
    );
    int lit() => t
        .widgetList<PlasticFace>(find.byType(PlasticFace))
        .where((f) => f.focused)
        .length;
    for (final label in [
      'Alone',
      'Sort',
      'Search',
      'Send',
      'Drama',
      'Horror',
      'Extras',
    ]) {
      taps = 0;
      expect(lit(), 0);
      final finger = await t.startGesture(
        t.getTopLeft(find.bySemanticsLabel(label)) + const Offset(3, 20),
      );
      await t.pump(const Duration(milliseconds: 150));
      expect(lit(), 1, reason: label);
      await finger.up();
      await t.pump(const Duration(milliseconds: 150));
      expect(lit(), 0, reason: label);
      expect(taps, 1, reason: label);
    }
  });
}
