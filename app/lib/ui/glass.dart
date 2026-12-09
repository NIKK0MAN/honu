// Honu's one glass for anything floating over the page or its art (Figma
// "Glass", chosen 30 Nov 2026): tinted by the art where there is art (as
// the pods are), frosted otherwise. Blur only where something sits over
// imagery; on the plain page the tint alone looks the same and spares the
// box's GPU.
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'pod.dart';
import 'theme.dart';
import 'tokens.dart';

/// The fill for floating glass: [tint] (the art's colour) as the pods take
/// it, else frosted.
Color glassFill(BuildContext context, Color? tint) =>
    tint == null ? context.colors.surfaceFloat : podTone(tint);

class HonuGlass extends StatelessWidget {
  const HonuGlass({
    super.key,
    required this.child,
    this.tint,
    this.circle = false,
    this.radius = HonuRadius.pill,
    this.blur = true,
  });

  final Widget child;

  /// The art behind's colour (blurhash); null: frosted.
  final Color? tint;
  final bool circle;
  final double radius;

  /// Off on the plain page (nothing behind to blur).
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: glassFill(context, tint),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
        border: Border.all(color: c.borderHairline),
      ),
      child: child,
    );
    if (!blur) return box;
    final blurred = BackdropFilter(
      filter: ui.ImageFilter.blur(
        sigmaX: HonuEffects.glassSigma,
        sigmaY: HonuEffects.glassSigma,
      ),
      child: box,
    );
    return circle
        ? ClipOval(child: blurred)
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: blurred,
          );
  }
}
