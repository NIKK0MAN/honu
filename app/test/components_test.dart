import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tokens.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(body: Center(child: child)),
);

/// The pill/circle decoration colour of the first component under [finder].
Color? _fill(WidgetTester t, Finder finder) {
  final box = t
      .widgetList<Container>(
        find.descendant(of: finder, matching: find.byType(Container)),
      )
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .firstWhere((d) => d.color != null);
  return box.color;
}

void main() {
  const c = HonuColors.dark;

  testWidgets(
    'button swaps to the focus fill when focused and selects on Enter',
    (t) async {
      var pressed = 0;
      await t.pumpWidget(
        _app(HonuButton(label: 'Watch', onPressed: () => pressed++)),
      );
      expect(_fill(t, find.byType(HonuButton)), c.surfaceFloat);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(_fill(t, find.byType(HonuButton)), c.focusFill);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, 1);
    },
  );

  testWidgets('segmented control reports the chosen option', (t) async {
    int? chosen;
    await t.pumpWidget(
      _app(
        HonuSegmented<int>(
          options: const {0: 'Album', 1: 'Queue'},
          selected: 0,
          onChanged: (v) => chosen = v,
        ),
      ),
    );
    await t.tap(find.text('Queue'));
    expect(chosen, 1);
  });

  testWidgets('toggle flips its value', (t) async {
    bool? value;
    await t.pumpWidget(
      _app(
        HonuToggle(
          value: false,
          semanticLabel: 'Test',
          onChanged: (v) => value = v,
        ),
      ),
    );
    await t.tap(find.byType(HonuToggle));
    expect(value, isTrue);
  });

  testWidgets('poster shows the focus outline only when focused', (t) async {
    await t.pumpWidget(
      _app(
        HonuPoster(
          title: 'Red Horizon',
          subtitle: '2 seasons',
          art: const ColoredBox(color: Color(0xFF884422)),
          onSelect: () {},
        ),
      ),
    );
    bool outlined() => t
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .any((a) => (a.foregroundDecoration as BoxDecoration?)?.border != null);
    expect(outlined(), isFalse);
    expect(
      find.text('2 SEASONS'),
      findsOneWidget,
      reason: 'labels are upper case',
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(outlined(), isTrue);
  });

  testWidgets('an opened album keeps its disc out while away', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            ctx = context;
            return HonuAlbum(
              title: 'Still Water',
              width: 100,
              art: const SizedBox(),
              onSelect: () {},
            );
          },
        ),
      ),
    );
    double width() => t.getSize(find.byType(AnimatedContainer)).width;
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(width(), 140, reason: 'focused: room for the disc');
    Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => const Scaffold()));
    await t.pumpAndSettle();
    Navigator.of(ctx).pop();
    await t.pump();
    expect(width(), 140, reason: 'back from the album: still out');
    await t.pumpAndSettle();
    expect(width(), 140);
  });

  testWidgets('a disc is drawn only while out (cheap scrolling)', (t) async {
    await t.pumpWidget(
      _app(
        Column(
          children: [
            const Focus(autofocus: true, child: SizedBox()),
            HonuAlbum(
              title: 'Still Water',
              width: 100,
              art: const SizedBox(),
              onSelect: () {},
            ),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(HonuDisc), findsNothing, reason: 'tucked in');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(find.byType(HonuDisc), findsOneWidget, reason: 'sliding out');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(find.byType(HonuDisc), findsOneWidget, reason: 'sliding back');
    await t.pumpAndSettle();
    expect(find.byType(HonuDisc), findsNothing, reason: 'back in');
  });

  testWidgets('every icon renders', (t) async {
    await t.pumpWidget(
      _app(Wrap(children: [for (final i in HonuIcons.values) HonuIcon(i)])),
    );
    expect(find.byType(HonuIcon), findsNWidgets(HonuIcons.values.length));
    expect(t.takeException(), isNull);
  });

  testWidgets('icon buttons carry a spoken name', (t) async {
    await t.pumpWidget(
      _app(
        HonuIconButton(
          icon: HonuIcons.back,
          semanticLabel: 'Back',
          onPressed: () {},
        ),
      ),
    );
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
  });

  testWidgets('focus and selection never change a component\'s size', (
    t,
  ) async {
    var selected = 0;
    late StateSetter set;
    await t.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, s) {
            set = s;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HonuButton(label: 'Watch', onPressed: () {}),
                HonuChip(label: 'Sci-fi', selected: false, onPressed: () {}),
                HonuSegmented<int>(
                  options: const {0: 'Dark', 1: 'Light'},
                  selected: selected,
                  onChanged: (_) {},
                ),
              ],
            );
          },
        ),
      ),
    );
    Size size(Type type) => t.getSize(find.byType(type));
    final before = [size(HonuButton), size(HonuChip), size(HonuSegmented<int>)];
    await t.sendKeyEvent(LogicalKeyboardKey.tab); // focus the button
    await t.pumpAndSettle();
    expect(size(HonuButton), before[0]);
    await t.sendKeyEvent(LogicalKeyboardKey.tab); // focus the chip (ring)
    await t.pumpAndSettle();
    expect(size(HonuChip), before[1]);
    set(() => selected = 1); // move the selection
    await t.pumpAndSettle();
    expect(size(HonuSegmented<int>), before[2]);
  });
}
