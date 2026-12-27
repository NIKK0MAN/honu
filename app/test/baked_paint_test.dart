// The picture a phone's still plastic is drawn from looks as it does drawn
// live (nothing cut off, same place, as sharp), and is dropped on a change.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/baked_paint.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/plastic.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

final _key = GlobalKey();

Future<Uint8List> _shot(WidgetTester t) async => (await t.runAsync(() async {
  final box = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await box.toImage(pixelRatio: 3);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return data!.buffer.asUint8List();
}))!;

bool _baked(WidgetTester t) => t
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(BakedPaint),
        matching: find.byType(CustomPaint),
      ),
    )
    .any((p) => '${p.painter.runtimeType}' == '_Picture');

void main() {
  setUp(() => phoneLayout = desktopLayout = true);
  tearDown(() => phoneLayout = desktopLayout = false);

  Widget page(Widget child) => MaterialApp(
    theme: honuTheme(),
    home: RepaintBoundary(
      key: _key,
      child: ColoredBox(
        color: const Color(0xFF6A7B8C),
        child: Center(child: child),
      ),
    ),
  );
  Widget pod({Widget? menu, bool disc = true}) => SizedBox(
    width: 354,
    child: FittedBox(
      child: HonuPod(
        disc: disc,
        circle: const SizedBox(),
        menu: menu,
        menuHeight: menu == null ? 0 : 300,
        content: const PlasticFace(
          focused: false,
          chosen: true,
          child: SizedBox.square(dimension: 70),
        ),
      ),
    ),
  );

  for (final (name, child) in [
    ('the mini player\'s pod', pod(disc: false)),
    ('a pod with the disc on it', pod()),
    ('a pod with its menu open', pod(menu: const SizedBox())),
    ('the tab bar\'s pill', const PodPill(size: Size(354, 60))),
  ]) {
    testWidgets('$name looks the same from its picture', (t) async {
      t.view.physicalSize = const Size(402 * 3, 874 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(page(child));
      // Grown, and not yet still for long enough.
      for (var i = 0; i < 28; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      final live = await _shot(t);
      expect(_baked(t), isFalse);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(_baked(t), isTrue);
      final picture = await _shot(t);
      // Only a thin rim's pixels may differ, by a shade.
      var off = 0, sum = 0;
      for (var i = 0; i < live.length; i++) {
        final d = (live[i] - picture[i]).abs();
        if (d > 6) off++;
        sum += d;
      }
      expect(sum / live.length, lessThan(0.2));
      expect(off / live.length, lessThan(0.0002));
    });
  }

  testWidgets('drawn live again once it changes, then a new picture', (
    t,
  ) async {
    Widget face(bool on) => page(
      PlasticFace(focused: on, child: const SizedBox.square(dimension: 52)),
    );
    await t.pumpWidget(face(false));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(_baked(t), isTrue);
    await t.pumpWidget(face(true));
    expect(_baked(t), isFalse);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(_baked(t), isTrue);
  });

  testWidgets('a window grown to the desktop layout drops the picture', (
    t,
  ) async {
    Widget face(bool on) => page(
      PlasticFace(focused: on, child: const SizedBox.square(dimension: 52)),
    );
    await t.pumpWidget(face(false));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(_baked(t), isTrue);
    phoneLayout = false;
    await t.pumpWidget(face(true));
    expect(_baked(t), isFalse);
  });

  testWidgets('TV and desktop are always drawn live', (t) async {
    phoneLayout = false;
    await t.pumpWidget(page(const PodPill(size: Size(354, 60))));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(_baked(t), isFalse);
  });
}
