// A details page takes the art's colour as its ground but stays dark
// enough that every text colour reads on it, and its pods stay lighter.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/blurhash.dart';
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
      for (final (s, l) in [
        (1.0, 0.5),
        (0.6, 0.8),
        (0.3, 0.2),
        (0.0, 0.5),
        (0.0, 0.0),
        (0.0, 1.0),
        (0.04, 0.9),
      ]) {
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

  // A picture of [count] pixels per colour, as RGBA bytes.
  ByteData picture(Map<Color, int> colours) {
    final bytes = BytesBuilder();
    colours.forEach((c, count) {
      for (var i = 0; i < count; i++) {
        bytes.add([
          (c.r * 255).round(),
          (c.g * 255).round(),
          (c.b * 255).round(),
          255,
        ]);
      }
    });
    return ByteData.sublistView(bytes.toBytes());
  }

  bool neutral(Color c) => chroma(c) < 0.01;
  bool greenish(Color c) {
    final hsl = HSLColor.fromColor(c);
    return chroma(c) > 0.01 && hsl.hue > 75 && hsl.hue < 170;
  }

  test('grey art gives neutral tones, never green', () {
    // Greys as covers' blurs average them, leaning a hair green or teal
    // (808s & Heartbreak, Black Classical Music on the server).
    for (final grey in const [
      Color(0xFF858585),
      Color(0xFFC2C6C5),
      Color(0xFF828985),
      Color(0xFF181818),
      Color(0xFFFFFFFF),
      Color(0xFF000000),
    ]) {
      for (final tone in [sheetTone(grey), podTone(grey)]) {
        expect(neutral(tone), isTrue, reason: '$grey → $tone');
        expect(greenish(tone), isFalse, reason: '$grey → $tone');
      }
    }
    // Real colour still tints.
    expect(neutral(sheetTone(const Color(0xFF697D6A))), isFalse);
  });

  test('a picture\'s colour: average, grey, or its one highlight', () {
    const red = Color(0xFFC0352D), orange = Color(0xFFEC773A);
    // A colourful picture: its average.
    expect(
      artColour(picture({red: 50, const Color(0xFF2D3AC0): 50})),
      const Color(0xFF763776),
    );
    // Grey: grey.
    final grey = artColour(picture({const Color(0xFF808080): 100}));
    expect(grey, const Color(0xFF808080));
    // Black and white: a neutral grey.
    final bw = artColour(
      picture({const Color(0xFF000000): 60, const Color(0xFFFFFFFF): 40}),
    );
    expect(neutral(bw), isTrue);
    // Black and white with a red title (5%): the red.
    expect(
      artColour(
        picture({
          const Color(0xFF000000): 55,
          const Color(0xFFFFFFFF): 40,
          red: 5,
        }),
      ),
      red,
    );
    // An orange square on a grey photo (2%, like Madvillainy): the orange.
    expect(
      artColour(picture({const Color(0xFF777777): 98, orange: 2})),
      orange,
    );
    // A speck under 1% is noise: neutral.
    expect(
      neutral(artColour(picture({const Color(0xFF777777): 199, red: 1}))),
      isTrue,
    );
    // A red square on a white cover (12%, like Yeezus): the red, not pink.
    expect(artColour(picture({const Color(0xFFF4F4F4): 88, red: 12})), red);
    // Blue lips on a grey face (30% colour, 5% strong blue): the blue.
    expect(
      artColour(
        picture({
          const Color(0xFF606066): 70,
          const Color(0xFF6A6A80): 25,
          const Color(0xFF39618B): 5,
        }),
      ),
      const Color(0xFF39618B),
    );
    // Many colours on grey (a rainbow): no one highlight, so the
    // average, which comes out grey.
    expect(
      neutral(
        artColour(
          picture({
            const Color(0xFF808080): 85,
            const Color(0xFFC0352D): 5,
            const Color(0xFF2DC035): 5,
            const Color(0xFF2D3AC0): 5,
          }),
        ),
      ),
      isTrue,
    );
    // Two highlights: the bigger one wins, unmixed.
    expect(
      artColour(
        picture({
          const Color(0xFF000000): 90,
          red: 6,
          const Color(0xFF2D3AC0): 4,
        }),
      ),
      red,
    );
  });

  test('a highlight colour still leaves text readable', () {
    const c = HonuColors.dark;
    for (final accent in const [
      Color(0xFFC0352D),
      Color(0xFFEC773A),
      Color(0xFFFFEE00),
      Color(0xFF28D7FF),
    ]) {
      final sheet = sheetTone(accent);
      for (final text in [c.textPrimary, c.textSecondary, c.textTertiary]) {
        expect(
          _contrast(Color.alphaBlend(text, sheet), sheet),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });
}
