import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/blurhash.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tokens.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  test('art-tinted pods keep the default pod contrast in any colour', () {
    final ground = HonuColors.dark.ground;
    final arts = [
      for (var h = 0; h < 360; h += 15)
        for (final s in [0.0, 0.5, 1.0])
          for (final l in [0.15, 0.5, 0.85])
            HSLColor.fromAHSL(1, h.toDouble(), s, l).toColor(),
    ];
    for (final art in arts) {
      final pod = Color.alphaBlend(podTone(art), ground);
      final secondary = Color.alphaBlend(const Color(0xA3EDEBE3), pod);
      expect(
        _contrast(const Color(0xFFEDEBE3), pod),
        greaterThan(7),
        reason: '$art',
      );
      expect(_contrast(secondary, pod), greaterThan(4.5), reason: '$art');
      for (final status in const [
        Color(0xFFB5C499),
        Color(0xFFDEC79E),
        Color(0xFFD98C73),
      ]) {
        expect(_contrast(status, pod), greaterThan(3), reason: '$art');
      }
    }
  });

  test('the average colour comes from the blurhash', () {
    expect(blurHashColour(null), isNull);
    final c = blurHashColour('LEHV6nWB2yk8pyo0adR*.7kCMdnj')!;
    expect(c.a, 1.0);
  });

  testWidgets('the art accent: the art\'s hue, as bright as sage', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final sage = HonuColors.dark.accentSage;
    expect(artAccent(context, null), sage);
    // Grey art: a neutral as bright as sage, not sage's green.
    final grey = artAccent(context, const Color(0xFF808080));
    expect(grey.r, grey.g, reason: 'grey');
    expect(grey.g, grey.b, reason: 'grey');
    expect(grey.computeLuminance(), closeTo(sage.computeLuminance(), 0.01));
    final red = artAccent(context, const Color(0xFF6A2A24));
    expect(HSLColor.fromColor(red).hue, closeTo(5, 10));
    expect(
      red.computeLuminance(),
      closeTo(sage.computeLuminance(), 0.01),
      reason: 'reads where sage does',
    );
  });
}
