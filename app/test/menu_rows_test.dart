// Menus and sheets: the chosen one's mark never moves its name, and names
// line up with the heading above them.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/pod_menu.dart';
import 'package:honu/ui/sheet.dart';
import 'package:honu/ui/sort_sheet.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> show(WidgetTester t, SheetSurface surface, Widget child) async {
    t.view.physicalSize = const Size(700, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Material(
          child: Padding(
            padding: const EdgeInsets.all(60),
            child: onSurface(surface, child),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
  }

  double left(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dx;

  PodMenuRow row(String label, {bool? checked}) =>
      PodMenuRow(label: label, checked: checked, onSelect: () {});

  for (final surface in [SheetSurface.panel, SheetSurface.glass]) {
    testWidgets('menu names line up on ${surface.name}', (t) async {
      var back = 0;
      await show(
        t,
        surface,
        PodMenuPanel(
          eyebrow: 'Low Tide',
          title: 'Quality',
          onBack: () => back++,
          onDownFromLast: () {},
          rows: [row('Low', checked: false), row('High', checked: true)],
        ),
      );
      final heading = surface == SheetSurface.panel ? 'Quality' : 'QUALITY';
      expect(left(t, 'High'), left(t, 'Low'));
      expect(left(t, 'High'), left(t, heading));
      expect(find.byType(SheetRadio), findsNWidgets(2));
      await t.tap(find.text(heading));
      expect(back, 1, reason: 'the heading goes back a level');
    });
  }

  testWidgets('a lit row and a full-width button share an edge', (t) async {
    await show(
      t,
      SheetSurface.glass,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HonuSheetRow(label: 'Low', onSelect: () {}, autofocus: true),
          RowBleed(
            child: HonuButton(label: 'Start', onPressed: () {}),
          ),
        ],
      ),
    );
    Rect fill(Type of) => t.getRect(
      find.descendant(
        of: find.byType(of),
        matching: find.byType(HonuFocusable),
      ),
    );
    final row = fill(HonuSheetRow), button = fill(HonuButton);
    expect(row.width, greaterThan(100));
    expect(button.left, row.left);
    expect(button.right, row.right);
  });

  testWidgets('a row that is no choice has no mark', (t) async {
    await show(t, SheetSurface.panel, row('Details'));
    expect(find.byType(SheetRadio), findsNothing);
  });

  testWidgets('the sort sheet: chosen and not start at the heading', (t) async {
    const c = (sort: 1, only: <String>{}, genre: null, decade: null);
    await show(
      t,
      SheetSurface.glass,
      SortSheet<int>(
        eyebrow: 'Movies',
        sorts: const {0: 'Name', 1: 'Year'},
        choice: c,
        reset: c,
        onChanged: (_) {},
      ),
    );
    expect(left(t, 'Year'), left(t, 'Name'));
    expect(left(t, 'Year'), left(t, 'Sort and filter'));
  });

  testWidgets('a row takes clicks right to its edge', (t) async {
    var picked = 0;
    await show(
      t,
      SheetSurface.glass,
      RowReach(
        child: HonuSheetRow(label: 'Low', onSelect: () => picked++),
      ),
    );
    final row = t.getRect(find.byType(HonuFocusable));
    await t.tapAt(row.centerLeft + const Offset(6, 0));
    await t.tapAt(row.centerRight - const Offset(6, 0));
    expect(picked, 2);
    await t.tapAt(row.centerLeft - const Offset(6, 0));
    expect(picked, 2);
  });
}
