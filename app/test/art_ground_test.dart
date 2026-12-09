// A details page takes the art's colour as its ground but stays dark
// enough that every text colour reads on it, and its pods stay lighter.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/tokens.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  test('every text colour reads on the sheet, whatever the art', () {
    const c = HonuColors.dark;
    for (var hue = 0.0; hue < 360; hue += 15) {
      for (final (s, l) in [(1.0, 0.5), (0.6, 0.8), (0.3, 0.2), (0.0, 0.5)]) {
        final art = HSLColor.fromAHSL(1, hue, s, l).toColor();
        final sheet = sheetTone(art);
        for (final text in [c.textPrimary, c.textSecondary, c.textTertiary]) {
          final seen = Color.alphaBlend(text, sheet);
          expect(
            _contrast(seen, sheet),
            greaterThanOrEqualTo(4.5),
            reason: 'hue $hue, $s/$l',
          );
        }
        // The pod rises lighter than the sheet under it.
        expect(
          podTone(art).withValues(alpha: 1).computeLuminance(),
          greaterThan(sheet.computeLuminance() * 3),
        );
      }
    }
  });
}
