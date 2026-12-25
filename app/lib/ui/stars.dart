// Star ratings: stored out of 10, as Jellyfin rates titles,
// shown as five stars in halves (Figma "Soft · Reviews"). Filled up to
// the rating, the rest outlined.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class HonuStars extends StatelessWidget {
  const HonuStars(
    this.stars, {
    super.key,
    this.size = 18,
    this.color,
    this.outline,
  });

  /// 0 to 10 (each star is two).
  final double stars;
  final double size;

  /// Defaults to sage.
  final Color? color;

  /// Each star's outline when lit (focused or hovered); defaults to [color].
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: spokenStars(stars),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: size * 0.2,
        children: [
          for (var i = 0; i < 5; i++)
            SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: _Star(
                  (stars / 2 - i).clamp(0, 1).toDouble(),
                  color ?? c.accentSage,
                  outline ?? color ?? c.accentSage,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [stars] (out of 10) out loud, as the five drawn.
String spokenStars(double stars) {
  if (stars <= 0) return 'not rated';
  final v = stars / 2;
  return '${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)} stars out of 5';
}

class _Star extends CustomPainter {
  _Star(this.fill, this.color, this.outline);

  /// 0 empty, 0.5 half, 1 full.
  final double fill;
  final Color color, outline;

  static Path shape(Size size) {
    final r = size.width / 2, inner = r * 0.45;
    final c = Offset(r, r * 1.05);
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final d = i.isEven ? r : inner;
      final p = c + Offset(math.cos(a) * d, math.sin(a) * d);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape(size);
    if (fill > 0) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(0, 0, size.width * fill, size.height))
        ..drawPath(path, Paint()..color = color)
        ..restore();
    }
    // The outline on top, so a lit outline shows round filled stars too.
    canvas.drawPath(
      path,
      Paint()
        // Full strength: at 55% the empty stars all but vanished on
        // light cards.
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.085
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Star old) =>
      old.fill != fill || old.color != color || old.outline != outline;
}
