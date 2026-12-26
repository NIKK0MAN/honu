import 'dart:async';

import 'dart:ui' show PictureRecorder;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/plastic.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(body: Center(child: child)),
);

bool _lit(WidgetTester t) =>
    t.widget<PlasticControl>(find.byType(PlasticControl)).focused;

void main() {
  testWidgets(
    'button swaps to the focus fill when focused and selects on Enter',
    (t) async {
      var pressed = 0;
      await t.pumpWidget(
        _app(HonuButton(label: 'Watch', onPressed: () => pressed++)),
      );
      expect(_lit(t), false);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(_lit(t), true);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, 1);
    },
  );

  testWidgets('a button is soft plastic on a page, a face on plastic', (
    t,
  ) async {
    final button = HonuButton(label: 'Watch', onPressed: () {});
    await t.pumpWidget(_app(button));
    expect(find.byType(PlasticPill), findsOneWidget);
    expect(find.byType(PlasticFace), findsNothing);
    await t.pumpWidget(_app(PlasticScope(child: button)));
    expect(find.byType(PlasticPill), findsNothing);
    expect(find.byType(PlasticFace), findsOneWidget);
  });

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
    var tints = 0; // its cover's colour is fetched only for a disc shown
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
              discTint: () async {
                tints++;
                return null;
              },
            ),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(HonuDisc), findsNothing, reason: 'tucked in');
    expect(tints, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(find.byType(HonuDisc), findsOneWidget, reason: 'sliding out');
    expect(tints, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(find.byType(HonuDisc), findsOneWidget, reason: 'sliding back');
    await t.pumpAndSettle();
    expect(find.byType(HonuDisc), findsNothing, reason: 'back in');
  });

  testWidgets("a disc starts in its blur's colour and fades to the cover's", (
    t,
  ) async {
    final cover = Completer<Color?>();
    Widget disc() => _app(
      SizedBox.square(
        dimension: 100,
        child: HonuDisc(tint: cover.future, first: const Color(0xFF803020)),
      ),
    );
    Color shown() => t
        .widget<TweenAnimationBuilder<Color?>>(
          find.byType(TweenAnimationBuilder<Color?>),
        )
        .tween
        .end!;
    await t.pumpWidget(disc());
    final blur = shown();
    expect(HSLColor.fromColor(blur).saturation, greaterThan(0.3));
    cover.complete(const Color(0xFF203080));
    await t.pump();
    await t.pump();
    expect(shown(), isNot(blur));
    expect(t.hasRunningAnimations, isTrue, reason: 'fading, not popping');
    await t.pumpAndSettle();
  });

  testWidgets('every icon renders', (t) async {
    await t.pumpWidget(
      _app(
        Wrap(
          children: [
            for (final i in HonuIcons.values) ...[
              HonuIcon(i),
              HonuIcon(i, filled: true),
            ],
          ],
        ),
      ),
    );
    expect(find.byType(HonuIcon), findsNWidgets(2 * HonuIcons.values.length));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'icons all fill the same box, and see-through ones are one even shade',
    (t) async {
      // Bare marks and the playback buttons are smaller on purpose.
      const small = {
        HonuIcons.more,
        HonuIcons.close,
        HonuIcons.check,
        HonuIcons.minus,
        HonuIcons.back,
        HonuIcons.chev,
        HonuIcons.up,
        HonuIcons.play,
        HonuIcons.pause,
        HonuIcons.stop,
        HonuIcons.prev,
        HonuIcons.next,
      };
      const scale = 10.0;
      for (final icon in HonuIcons.values) {
        for (final filled in [false, true]) {
          await t.runAsync(() async {
            final svg = await vg.loadPicture(
              SvgStringLoader(
                honuIconSvg(icon, const Color(0x80000000), filled),
              ),
              null,
            );
            final recorder = PictureRecorder();
            Canvas(recorder)
              ..scale(scale)
              ..drawPicture(svg.picture);
            final side = (24 * scale).toInt();
            final image = await recorder.endRecording().toImage(side, side);
            final px = (await image.toByteData())!;
            var ink = Rect.zero;
            var darkest = 0;
            for (var y = 0; y < side; y++) {
              for (var x = 0; x < side; x++) {
                final alpha = px.getUint8((y * side + x) * 4 + 3);
                if (alpha > darkest) darkest = alpha;
                if (alpha < 64) continue;
                final dot = Rect.fromLTWH(x / scale, y / scale, .1, .1);
                ink = ink == Rect.zero ? dot : ink.expandToInclude(dot);
              }
            }
            final name = '$icon filled: $filled $ink';
            expect(darkest, lessThan(132), reason: 'lines add up: $name');
            if (small.contains(icon)) return;
            // The heart's old shape is wider than tall: it fills the width.
            final heart =
                icon == HonuIcons.heart || icon == HonuIcons.heartFilled;
            for (final (edge, at) in [
              (ink.left, 2),
              (ink.right, 22),
              if (!heart) (ink.top, 2),
              if (!heart) (ink.bottom, 22),
            ]) {
              expect(edge, closeTo(at, .35), reason: name);
            }
          });
        }
      }
    },
  );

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

  testWidgets('chips in one pill are each a stop for the remote', (t) async {
    final pressed = <String>[];
    await t.pumpWidget(
      _app(
        HonuChipGroup(
          children: [
            for (final l in ['Sort', 'Explore'])
              HonuChip(
                label: l,
                selected: false,
                onPressed: () => pressed.add(l),
              ),
          ],
        ),
      ),
    );
    final size = t.getSize(find.byType(HonuChipGroup));
    expect(size.height, controlHeight);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(pressed, ['Sort', 'Explore', 'Sort']);
    expect(t.getSize(find.byType(HonuChipGroup)), size);
  });
}
