// The art's colour as a pod, a page's ground, a tray and an accent.
part of 'pod.dart';

/// A pod surface in [art]'s hue at one fixed brightness, so text and
/// status colours keep their contrast whatever the art: as bright as
/// option C on Figma 00D (#3A4836), a little above Moss lift, so colours
/// show.
Color podTone(Color art) => _tone(
  art,
  const Color(0xFF3A4836).computeLuminance(),
  0.45,
).withValues(alpha: 0.92);

/// A page's ground in [art]'s hue (details): much
/// darker than its pods, so they stand out lighter and every text colour
/// keeps its contrast on it (a test checks).
Color sheetTone(Color art) => _tone(art, 0.011, 0.35);

/// [art]'s hue, gently saturated, at the lightness giving [luminance].
Color _tone(Color art, double luminance, double maxSaturation) {
  final hsl = HSLColor.fromColor(art);
  // Grey art (black-and-white covers) gives a neutral tone: its hue is
  // noise, and lifting it would turn it green or pink. Colourful art gives
  // a gentle tint of it (pale colours need more saturation to show).
  final saturation = isGreyArt(art)
      ? 0.0
      : (hsl.saturation * 0.9).clamp(0.08, maxSaturation);
  final target = luminance;
  // Find the lightness that matches the default pod's brightness.
  var lo = 0.0, hi = 0.6;
  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) / 2;
    final l = HSLColor.fromAHSL(
      1,
      hsl.hue,
      saturation,
      mid,
    ).toColor().computeLuminance();
    if (l < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lo).toColor();
}

/// The page behind [tint]'s art, the same in every layout.
Color artGround(BuildContext context, Color? tint) =>
    tint == null ? context.colors.ground : sheetTone(tint);

/// A page beside its art (details, album, Now Playing, artist, book)
/// grounded in the art's colour ([sheetTone]): the background and
/// everything drawn in the ground. No art: the plain ground.
class ArtGround extends StatelessWidget {
  const ArtGround({super.key, required this.tint, required this.builder});

  final Color? tint;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final tint = this.tint;
    if (tint == null) return builder(context);
    final ground = sheetTone(tint);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: ground,
        extensions: [context.colors.copyWith(ground: ground)],
      ),
      child: Builder(builder: builder),
    );
  }
}

/// The plastic's base: [tint] (the art's colour) as the pods take it,
/// translucent, else the frosted float.
Color plasticBase(BuildContext context, Color? tint) => tint == null
    ? context.colors.surfaceFloat
    : podTone(tint).withValues(alpha: 0.72);

/// Text that reads on [ground]: near-black on a light one, white on a dark
/// one (whichever has the more contrast).
Color onColour(Color ground) => ground.computeLuminance() > 0.18
    ? const Color(0xFF141414)
    : const Color(0xFFFFFFFF);

/// The open tray under a ring in [ring]: its hue, dimmed to the plain
/// plastic's darkness, so text on it reads as well as on the plain tray
/// (checked: 7:1 for primary text, any hue).
Color trayColour(Color ring) {
  final hsl = HSLColor.fromColor(ring);
  return hsl
      .withLightness(0.14)
      .withSaturation(math.min(hsl.saturation, 0.3))
      .toColor()
      .withValues(alpha: 0.92);
}

/// The small label on a page's pod or the mini player. A phone draws its
/// pods at about half size: there it comes out at 11 pt, the app's smallest,
/// on an iPad at 13.
TextStyle podLabel(BuildContext context) {
  final style = HonuText.labelStyle.copyWith(
    color: context.colors.textOnPlastic,
  );
  if (!phoneLayout) return style;
  final size =
      (isTablet ? 13 : 11) *
      HonuSize.pod.width /
      phonePodBase(phonePodWidth(context));
  return style.copyWith(fontSize: size, letterSpacing: size * 0.08);
}

/// [art]'s hue as an accent (the playing ring, the equaliser): as bright
/// as [sage] (the theme's), so it reads where sage does; grey art a
/// neutral of that brightness; no art keeps sage.
Color artAccent(BuildContext context, Color? art, {Color? sage}) {
  sage ??= context.colors.accentSage;
  if (art == null) return sage;
  final hsl = HSLColor.fromColor(art);
  // Blurs average the cover, so even colourful art comes out muted: lift
  // its saturation; only greys stay neutral.
  final saturation = isGreyArt(art)
      ? 0.0
      : (hsl.saturation * 1.6).clamp(0.4, 0.8);
  final target = sage.computeLuminance();
  var lo = 0.0, hi = 1.0;
  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) / 2;
    final l = HSLColor.fromAHSL(
      1,
      hsl.hue,
      saturation,
      mid,
    ).toColor().computeLuminance();
    if (l < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lo).toColor();
}
