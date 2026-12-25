// Guards the accessibility fixes made in Figma (WCAG 2.1 AA, 23 Nov 2026):
// if a token changes and text drops below the contrast we fixed, this fails.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/tokens.dart';

double _luminance(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

/// Contrast of [fg] (possibly translucent) drawn on opaque [bg].
double _contrast(Color fg, Color bg) {
  final a = fg.a;
  final mixed = Color.from(
    alpha: 1,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
  final l1 = _luminance(mixed), l2 = _luminance(bg);
  return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05);
}

void main() {
  test('small labels read on plastic; bars show their empty part', () {
    const c = HonuColors.dark, plastic = Color(0xFF555552);
    expect(_contrast(c.textOnPlastic, plastic), greaterThanOrEqualTo(4.5));
    expect(_contrast(c.track, c.ground), greaterThanOrEqualTo(3));
  });

  for (final (name, c) in [('dark', HonuColors.dark)]) {
    test('$name: text tokens pass AA (4.5:1) on the ground colour', () {
      for (final (label, fg) in [
        ('primary', c.textPrimary),
        ('secondary', c.textSecondary),
        ('tertiary', c.textTertiary),
        ('error', c.error),
        ('focus text on focus fill', c.focusOn),
      ]) {
        final bg = label.startsWith('focus') ? c.focusFill : c.ground;
        expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: label);
      }
    });

    test('$name: status colours pass 3:1 for shapes on the ground', () {
      for (final fg in [c.statusOnline, c.statusAway, c.statusDnd]) {
        expect(_contrast(fg, c.ground), greaterThanOrEqualTo(3.0));
      }
    });
  }

  test('labels are upper case like the Figma style', () {
    expect(HonuText.label('Continue watching'), 'CONTINUE WATCHING');
  });

  testWidgets('DM Sans and DM Mono ship with the app', (tester) async {
    final manifest = await rootBundle.loadString('FontManifest.json');
    final families = (jsonDecode(manifest) as List)
        .map((f) => (f as Map)['family'])
        .toSet();
    expect(families, containsAll(['DM Sans', 'DM Mono']));
  });
}
