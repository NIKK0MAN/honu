// Honu design tokens, copied from the Figma file "Honu — Wireframes"
// (variables: Color, Layout; styles: Honu/*). Change them in Figma first,
// then here, so the two never drift.
import 'package:material_ui/material_ui.dart';

/// Colour tokens. Two instances: [dark] and [light] (Figma modes).
@immutable
class HonuColors extends ThemeExtension<HonuColors> {
  const HonuColors({
    required this.ground,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.surfaceSubtle,
    required this.surfaceGlass,
    required this.surfaceGlassStrong,
    required this.surfaceFloat,
    required this.borderHairline,
    required this.focusFill,
    required this.focusOn,
    required this.accentSage,
    required this.statusOnline,
    required this.statusAway,
    required this.statusDnd,
    required this.error,
    required this.overlayDim,
    required this.shadow,
  });

  final Color ground;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color surfaceSubtle;
  final Color surfaceGlass;
  final Color surfaceGlassStrong;
  final Color surfaceFloat;
  final Color borderHairline;
  final Color focusFill;
  final Color focusOn;
  final Color accentSage;
  final Color statusOnline;
  final Color statusAway;
  final Color statusDnd;
  final Color error;
  final Color overlayDim;
  final Color shadow;

  static const dark = HonuColors(
    ground: Color(0xFF191B18),
    textPrimary: Color(0xFFEDEBE3),
    textSecondary: Color(0xA3EDEBE3),
    textTertiary: Color(0x85EDEBE3),
    surfaceSubtle: Color(0x0DEDEBE3),
    surfaceGlass: Color(0x17EDEBE3),
    surfaceGlassStrong: Color(0x24EDEBE3),
    // Frosted (Figma Glass A): the ground at 45% over a blur. Anything
    // floating with no art to take its colour from.
    surfaceFloat: Color(0x73131512),
    borderHairline: Color(0x24EDEBE3),
    focusFill: Color(0xFFEDEBE3),
    focusOn: Color(0xFF131512),
    accentSage: Color(0xFFB5C499),
    statusOnline: Color(0xFFB5C499),
    statusAway: Color(0xFFDEC79E),
    statusDnd: Color(0xFFD98C73),
    error: Color(0xFFD98C73),
    overlayDim: Color(0x73131512),
    shadow: Color(0x80000000),
  );

  /// Small labels on plastic (pods, trays, the mini player) and on the art's
  /// colour: [textTertiary] is for the plain page only.
  Color get textOnPlastic => textPrimary.withValues(alpha: 0.8);

  /// The unfilled part of a progress bar.
  Color get track => textPrimary.withValues(alpha: 0.42);

  /// Only the ground changes: a details page grounds itself in the art's
  /// colour and everything drawn in the ground follows it.
  @override
  HonuColors copyWith({Color? ground}) => ground == null
      ? this
      : HonuColors(
          ground: ground,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          textTertiary: textTertiary,
          surfaceSubtle: surfaceSubtle,
          surfaceGlass: surfaceGlass,
          surfaceGlassStrong: surfaceGlassStrong,
          surfaceFloat: surfaceFloat,
          borderHairline: borderHairline,
          focusFill: focusFill,
          focusOn: focusOn,
          accentSage: accentSage,
          statusOnline: statusOnline,
          statusAway: statusAway,
          statusDnd: statusDnd,
          error: error,
          overlayDim: overlayDim,
          shadow: shadow,
        );

  // Theme switches are instant; no colour tweening needed.
  @override
  HonuColors lerp(HonuColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// Spacing (Figma Layout collection), in logical pixels at 1080p.
abstract final class HonuSpace {
  /// Where the text beside the art starts on split pages (details,
  /// album, artist, book): its first line level with the back button.
  static const besideBack = 80.0;

  /// TV-safe area: content never closer to the edge than this.
  static const safe = EdgeInsets.symmetric(horizontal: 96, vertical: 54);
}

abstract final class HonuRadius {
  static const pill = 999.0;
  static const sheet = 40.0;
  static const card = 32.0;
}

abstract final class HonuSize {
  static const pod = Size(660, 150);
}

/// Text styles (Figma Honu/*). Colour comes from the theme, not the style.
/// Label styles are upper case in Figma: call [HonuText.label] on the string.
abstract final class HonuText {
  static const _sans = 'DM Sans';
  static const _mono = 'DM Mono';

  static TextStyle _style(
    String family,
    double size,
    FontWeight weight, {
    double? height,
    double tracking = 0,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    // DM Sans is one variable font: pick weight and optical size explicitly
    // (optical size follows the type size, like Figma's "auto").
    fontVariations: family == _sans
        ? [
            FontVariation.weight(weight.value.toDouble()),
            FontVariation.opticalSize(size.clamp(9, 40).toDouble()),
          ]
        : null,
    height: height,
    letterSpacing: size * tracking,
  );

  static final display = _style(_sans, 104, FontWeight.w500, tracking: -0.03);
  static final title = _style(_sans, 88, FontWeight.w500, tracking: -0.03);
  static final section = _style(_sans, 64, FontWeight.w500, tracking: -0.02);
  static final heading = _style(_sans, 44, FontWeight.w500, tracking: -0.02);
  static final button = _style(_sans, 24, FontWeight.w500);
  static final tileTitle = _style(_sans, 20, FontWeight.w500);
  static final body = _style(_sans, 26, FontWeight.w400, height: 1.45);
  static final bodySmall = _style(_sans, 22, FontWeight.w400, height: 1.4);

  /// Song titles and long descriptions: the TV's smallest reading size.
  static final bodyMedium = _style(_sans, 24, FontWeight.w400, height: 1.4);
  static final labelStyle = _style(_mono, 18, FontWeight.w400, tracking: 0.10);

  /// A character's name under an actor's.
  static final castRole = _style(_sans, 20, FontWeight.w400, height: 1.3);

  /// Labels are set in capitals, like the Figma style's text case.
  static String label(String text) => text.toUpperCase();
}

/// Phone type (Figma "Visual — Mobile"): phones draw at their real size,
/// not on the TV canvas, so they have their own scale.
abstract final class HonuPhoneText {
  static final title = HonuText._style(
    HonuText._sans,
    32,
    FontWeight.w500,
    tracking: -0.02,
  );
  static final button = HonuText._style(HonuText._sans, 16, FontWeight.w500);
  static final body = HonuText._style(HonuText._sans, 15, FontWeight.w400);
  static final bodyMedium = HonuText._style(
    HonuText._sans,
    15,
    FontWeight.w500,
  );
  static final meta = HonuText._style(HonuText._mono, 13, FontWeight.w400);
  static final label = HonuText._style(
    HonuText._mono,
    11,
    FontWeight.w400,
    tracking: 0.08,
  );
}

/// Shadows and blurs (Figma effect styles). Figma blur radius ≈ 2× sigma.
abstract final class HonuEffects {
  static List<BoxShadow> lift(HonuColors c) => [
    BoxShadow(color: c.shadow, blurRadius: 50, offset: const Offset(0, 24)),
  ];

  static List<BoxShadow> pod(HonuColors c) => [
    BoxShadow(color: c.shadow, blurRadius: 50, offset: const Offset(0, 20)),
  ];

  /// Background blur sigma for glass, pods (40 in Figma) and sheets (60).
  static const glassSigma = 20.0;

  /// Highlight ring on a focused or hovered avatar or disc.
  static const ringWidth = 3.0;
}
