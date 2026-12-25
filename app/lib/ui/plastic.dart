// Soft plastic (Figma "Explore · Pod plastic", soft A, chosen 6 Dec 2026):
// the pods and back buttons as translucent plastic. The body is lit from
// above and shaded below, with the art's colour showing through; a raised
// ridge runs round its middle; buttons are soft domes in the same plastic,
// the focused one a cream dome. No hard rims: every edge is blurred into
// the one under it. Gradients keep to two stops (the box's limit).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'baked_paint.dart';
import 'theme.dart';
import 'tokens.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// Figma's layer blur radius as a Flutter blur sigma.
double _sigma(double radius) => radius / 2;

Paint _blurred(double radius) =>
    Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, _sigma(radius));

/// Top-to-bottom from [top] to [bottom] across [box]. Not a gradient
/// shader: the box draws tall ones as two flat blocks (the menu and side
/// keyboard bands). A 1×64 strip of flat colours, stretched, instead.
Shader _down(Color top, Color bottom, Rect box) {
  final strip = _strips.putIfAbsent((top, bottom), () {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    for (var y = 0; y < 64; y++) {
      c.drawRect(
        Rect.fromLTWH(0, y.toDouble(), 1, 1),
        Paint()..color = Color.lerp(top, bottom, y / 63)!,
      );
    }
    return rec.endRecording().toImageSync(1, 64);
  });
  return ImageShader(
    strip,
    TileMode.clamp,
    TileMode.clamp,
    (Matrix4.translationValues(
      box.left,
      box.top,
      0,
    )..scaleByDouble(box.width, box.height / 64, 1, 1)).storage,
    filterQuality: FilterQuality.low,
  );
}

final _strips = <(Color, Color), ui.Image>{};

/// A shadow inside [shape], as Figma's inner shadow: [offset] (0, 10)
/// lights the top edge.
void paintInnerShadow(
  Canvas canvas,
  Path shape,
  Color color,
  Offset offset,
  double radius,
) {
  final bounds = shape.getBounds().inflate(radius * 2 + offset.distance);
  canvas.save();
  canvas.clipPath(shape);
  canvas.drawPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addPath(shape.shift(offset), Offset.zero),
    _blurred(radius)..color = color,
  );
  canvas.restore();
}

/// The body: [base] (the art's colour, translucent) with light from above,
/// shade below and both caught on the inside edges.
void paintPlasticBody(Canvas canvas, Path shape, {required Color base}) {
  final box = shape.getBounds();
  // A little more see-through than [base] alone (7 Dec).
  canvas.drawPath(
    shape,
    Paint()..color = base.withValues(alpha: base.a * 0.85),
  );
  canvas.drawPath(
    shape,
    Paint()
      ..shader = _down(
        _white.withValues(alpha: 0.14),
        _black.withValues(alpha: 0.28),
        box,
      ),
  );
  final k = box.height < 100 ? box.height / 150 : 1.0; // small buttons
  paintInnerShadow(
    canvas,
    shape,
    _white.withValues(alpha: 0.16),
    Offset(0, 10 * k),
    18 * k,
  );
  paintInnerShadow(
    canvas,
    shape,
    _black.withValues(alpha: 0.32),
    Offset(0, -6 * k),
    30 * k,
  );
}

/// A soft edge just outside [shape]: its colour feathered out a pixel or
/// two, so a clipped outline doesn't look sharp or stepped. Paint it
/// outside the clip, over the body.
void paintSoftEdge(Canvas canvas, Path shape, Color base) => canvas.drawPath(
  shape,
  _blurred(2)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = base.withValues(alpha: base.a * 0.6),
);

/// The raised ridge: its shade on the slope below, then the soft mound.
void paintPlasticRidge(Canvas canvas, Path ridge, {double scale = 1}) {
  canvas.drawPath(
    ridge.shift(Offset(0, 9 * scale)),
    _blurred(16 * scale)..color = _black.withValues(alpha: 0.28),
  );
  canvas.drawPath(
    ridge,
    _blurred(7 * scale)
      ..shader = _down(
        _white.withValues(alpha: 0.2),
        _white.withValues(alpha: 0.05),
        ridge.getBounds(),
      ),
  );
}

/// A button's face on plastic. Resting: a faint dome with its shade.
/// Focused: a cream dome (the focus fill) with a sheen if round.
class PlasticFace extends StatelessWidget {
  const PlasticFace({
    super.key,
    required this.focused,
    required this.child,
    this.radius,
    this.chosen = false,
  });

  final bool focused;
  final Widget child;

  /// Resting but chosen (a nav tab you're on): a cream glow round its
  /// outline, from behind.
  final bool chosen;

  /// Corner radius; null: round.
  final double? radius;

  @override
  Widget build(BuildContext context) => BakedPaint(
    bleed: 28,
    painter: _FacePainter(focused, radius, context.colors.focusFill, chosen),
    child: child,
  );

  /// A focused face's painter alone, so a row can light up without its
  /// widgets changing (and losing their state).
  static CustomPainter painter(BuildContext context, {double? radius}) =>
      _FacePainter(true, radius, context.colors.focusFill, false);
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.focused, this.radius, this.cream, this.chosen);
  final bool focused;
  final double? radius;
  final Color cream;
  final bool chosen;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final round = radius == null;
    final shape = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          rect,
          Radius.circular(radius ?? size.shortestSide / 2),
        ),
      );
    if (!focused) {
      // Chosen: a cream glow from behind, round the outline, plus a thin
      // rim; the middle stays clear for the text.
      if (chosen) {
        canvas.drawPath(
          shape,
          _blurred(6)..color = cream.withValues(alpha: 0.18),
        );
      }
      canvas.drawPath(
        shape.shift(const Offset(0, 5)),
        _blurred(7)..color = _black.withValues(alpha: 0.22),
      );
      // Round: a dome lit in the middle. Pills: an even sheen, lighter at
      // the top (a dome's light on a long pill read as a white dot).
      canvas.drawPath(
        shape,
        _blurred(2.5)
          ..shader = round
              ? RadialGradient(
                  center: const Alignment(0, -0.2),
                  colors: [
                    _white.withValues(alpha: 0.2),
                    _white.withValues(alpha: 0.04),
                  ],
                ).createShader(rect)
              : _down(
                  _white.withValues(alpha: 0.12),
                  _white.withValues(alpha: 0.03),
                  rect,
                ),
      );
      if (chosen) {
        canvas.drawPath(
          shape,
          _blurred(1)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = cream.withValues(alpha: 0.5),
        );
      }
      return;
    }
    canvas.drawPath(
      shape,
      _blurred(round ? 3 : 1.5)
        ..shader = round
            ? RadialGradient(
                center: const Alignment(-0.05, -0.16),
                radius: 0.476,
                colors: [
                  cream.withValues(alpha: 0.95),
                  cream.withValues(alpha: 0.55),
                ],
              ).createShader(rect)
            : _down(
                cream.withValues(alpha: 0.97),
                cream.withValues(alpha: 0.8),
                rect,
              ),
    );
    final h = size.height;
    paintInnerShadow(
      canvas,
      shape,
      _black.withValues(alpha: 0.18),
      Offset(0, -(h * 0.08).clamp(0.0, 8.0)),
      (h * 0.15).clamp(0.0, 16.0),
    );
    if (round) {
      final w = size.width;
      canvas.drawOval(
        Rect.fromLTWH(w * 0.23, w * 0.125, w * 0.54, w * 0.27),
        _blurred(w * 0.09)..color = _white.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.focused != focused ||
      old.radius != radius ||
      old.cream != cream ||
      old.chosen != chosen;
}

/// Marks what's on plastic already (a tray, a phone sheet, the ☰ menu): its
/// buttons are faces on it, as in a pod, not plastic of their own.
class PlasticScope extends InheritedWidget {
  const PlasticScope({super.key, required super.child});

  static bool on(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlasticScope>() != null;

  @override
  bool updateShouldNotify(PlasticScope old) => false;
}

/// A plastic pill (the nav bar, the music page's seek bar): the body over a
/// background blur, its ridge 6 in, then [child].
class PlasticPill extends StatelessWidget {
  const PlasticPill({
    super.key,
    required this.base,
    required this.child,
    this.blur = true,
    this.radius,
  }) : soft = false;

  /// Everything small that floats on a page (Figma "Explore · One style" B:
  /// back buttons, Sort and Explore, search, fields): one eased layer, as a
  /// pod's shading and ridge squeezed this small read as a darker, thicker
  /// plastic.
  const PlasticPill.soft({
    super.key,
    required this.base,
    required this.child,
    this.blur = true,
    this.radius,
  }) : soft = true;

  final bool soft;

  final Color base;
  final Widget child;

  /// Corner radius; null: a pill. (A context menu is a rounded panel.)
  final double? radius;

  /// Off on the plain page (nothing behind to blur; the box allows one
  /// live blur on screen).
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final body = CustomPaint(
      painter: _PillPainter(base, radius, soft),
      child: child,
    );
    // The body in its own layer, clipped to its shape, as a pod's (drawn
    // straight onto the page, big plastic came out cut off on the box).
    return CustomPaint(
      foregroundPainter: _PillEdge(base, radius),
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius ?? 999),
          child: blur
              ? BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: HonuEffects.glassSigma,
                    sigmaY: HonuEffects.glassSigma,
                  ),
                  child: body,
                )
              : body,
        ),
      ),
    );
  }
}

class _PillEdge extends CustomPainter {
  _PillEdge(this.base, this.radius);
  final Color base;
  final double? radius;
  @override
  void paint(Canvas canvas, Size size) => paintSoftEdge(
    canvas,
    Path()..addRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius ?? size.height / 2),
      ),
    ),
    base,
  );
  @override
  bool shouldRepaint(_PillEdge old) => old.base != base || old.radius != radius;
}

class _PillPainter extends CustomPainter {
  _PillPainter(this.base, this.radius, this.soft);
  final Color base;
  final double? radius;
  final bool soft;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius ?? size.height / 2),
    );
    soft
        ? paintSoftLayer(canvas, roundedPath(box), base)
        : paintPlasticPanel(canvas, box, base);
  }

  @override
  bool shouldRepaint(_PillPainter old) =>
      old.base != base || old.radius != radius || old.soft != soft;
}

/// [PlasticPill.soft]'s layer: light all the way down and both edges eased,
/// in proportion to its height (a panel's no more than a pod's).
void paintSoftLayer(Canvas canvas, Path shape, Color base) {
  final box = shape.getBounds();
  final k = math.min(1.0, box.height / 104);
  canvas.drawPath(
    shape,
    Paint()..color = base.withValues(alpha: base.a * 0.85),
  );
  canvas.drawPath(
    shape,
    Paint()
      ..shader = _down(
        _white.withValues(alpha: 0.24),
        _white.withValues(alpha: 0.08),
        box,
      ),
  );
  paintInnerShadow(
    canvas,
    shape,
    _white.withValues(alpha: 0.14),
    Offset(0, 6 * k),
    14 * k,
  );
  paintInnerShadow(
    canvas,
    shape,
    _black.withValues(alpha: 0.2),
    Offset(0, -5 * k),
    16 * k,
  );
}

/// [box] as a plain path. A path that is just a rounded rect gets drawn
/// as one, and the box draws a big blurred rounded rect (the ridge) as a
/// block of colour; merged shapes (pods, the search keyboard) are fine.
Path roundedPath(RRect box) =>
    Path.combine(PathOperation.union, Path()..addRRect(box), Path());

/// A rounded panel's plastic, as a pod's: the body, then its ridge.
void paintPlasticPanel(Canvas canvas, RRect box, Color base) {
  paintPlasticBody(canvas, roundedPath(box), base: base);
  paintPlasticRidge(
    canvas,
    roundedPath(box.deflate(6)),
    scale: box.height < 100 ? 0.5 : 1,
  );
}

/// [child] on a plastic slab reaching [bleed] past it on every side, so
/// the slab doesn't change the layout (the TV keyboard on a page).
class PlasticSlab extends StatelessWidget {
  const PlasticSlab({
    super.key,
    required this.base,
    required this.child,
    this.bleed = 24,
    this.radius = 40,
    this.tab,
    this.tabShape,
    this.tabOverlap = 6,
  });

  final Color base;
  final Widget child;
  final double bleed;
  final double radius;

  /// A pill this size grown out of the middle of the top edge (the
  /// keyboard's typing pill). It's the top of [child]; the slab itself
  /// starts [tabOverlap] above the pill's bottom.
  final Size? tab;

  /// The tab's outline instead of a pill (a review card on the keyboard).
  final PlasticOutline? tabShape;
  final double tabOverlap;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: -bleed,
        top: tab == null ? -bleed : 0,
        right: -bleed,
        bottom: -bleed,
        child: PlasticShape(
          outline: _SlabShape(radius, bleed, tab, tabShape, tabOverlap),
          base: base,
        ),
      ),
      child,
    ],
  );
}

/// An outline for [PlasticShape]: the shape in a box [size], pulled in by
/// `inset` all round (the ridge runs 6 in). Equal outlines don't repaint.
abstract class PlasticOutline {
  const PlasticOutline();
  Path path(Size size, [double inset = 0]);
}

/// Plastic filling its box in [outline]'s shape, built as a pod is: its
/// shadow, the body in its own layer clipped to its shape, then the
/// feathered outline.
class PlasticShape extends StatelessWidget {
  const PlasticShape({super.key, required this.outline, required this.base});

  final PlasticOutline outline;
  final Color base;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      CustomPaint(painter: _SlabShadow(outline)),
      RepaintBoundary(
        child: ClipPath(
          clipper: _SlabClip(outline),
          child: CustomPaint(painter: _SlabBody(outline, base)),
        ),
      ),
      IgnorePointer(child: CustomPaint(painter: _SlabEdge(outline, base))),
    ],
  );
}

/// The slab's outline in its own box (the child plus [bleed] round it;
/// with a [tab], the tab's top is the box's top).
class _SlabShape extends PlasticOutline {
  const _SlabShape(
    this.radius,
    this.bleed,
    this.tab,
    this.tabShape,
    this.overlap,
  );
  final double radius;
  final double bleed;
  final Size? tab;
  final PlasticOutline? tabShape;
  final double overlap;

  static const fillet = 24.0;

  @override
  Path path(Size size, [double inset = 0]) {
    final tab = this.tab;
    final top = tab == null ? 0.0 : tab.height - overlap;
    final body = roundedPath(
      RRect.fromLTRBR(
        inset,
        top + inset,
        size.width - inset,
        size.height - inset,
        Radius.circular(radius - inset),
      ),
    );
    if (tab == null) return body;
    final left = (size.width - tab.width) / 2, right = left + tab.width;
    final r = tab.height / 2 - inset;
    // The pill's top half round (or [tabShape]), its sides running into
    // the slab through a concave fillet each side (Figma "Soft · TV
    // keyboard" C).
    final neck =
        tabShape?.path(tab, inset).shift(Offset(left, 0)) ??
        (Path()..addRRect(
          RRect.fromLTRBAndCorners(
            left + inset,
            inset,
            right - inset,
            top + inset + 1,
            topLeft: Radius.circular(r),
            topRight: Radius.circular(r),
          ),
        ));
    final cy = top - fillet, fr = fillet + inset;
    for (final (x, cx) in [
      (left - fillet, left - fillet),
      (right - inset, right + fillet),
    ]) {
      neck.addPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Rect.fromLTWH(x, cy, fr, fr + 1)),
          Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: fr)),
        ),
        Offset.zero,
      );
    }
    return Path.combine(PathOperation.union, body, neck);
  }

  @override
  bool operator ==(Object other) =>
      other is _SlabShape &&
      other.radius == radius &&
      other.bleed == bleed &&
      other.tab == tab &&
      other.tabShape == tabShape &&
      other.overlap == overlap;

  @override
  int get hashCode => Object.hash(radius, bleed, tab, tabShape, overlap);
}

class _SlabShadow extends CustomPainter {
  _SlabShadow(this.shape);
  final PlasticOutline shape;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    shape.path(size).shift(const Offset(0, 26)),
    _blurred(50)..color = _black.withValues(alpha: 0.32),
  );

  @override
  bool shouldRepaint(_SlabShadow old) => old.shape != shape;
}

class _SlabClip extends CustomClipper<Path> {
  _SlabClip(this.shape);
  final PlasticOutline shape;

  @override
  Path getClip(Size size) => shape.path(size);

  @override
  bool shouldReclip(_SlabClip old) => old.shape != shape;
}

class _SlabBody extends CustomPainter {
  _SlabBody(this.shape, this.base);
  final PlasticOutline shape;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    paintPlasticBody(canvas, shape.path(size), base: base);
    paintPlasticRidge(canvas, shape.path(size, 6));
  }

  @override
  bool shouldRepaint(_SlabBody old) => old.shape != shape || old.base != base;
}

class _SlabEdge extends CustomPainter {
  _SlabEdge(this.shape, this.base);
  final PlasticOutline shape;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) =>
      paintSoftEdge(canvas, shape.path(size), base);

  @override
  bool shouldRepaint(_SlabEdge old) => old.shape != shape || old.base != base;
}

/// A sunken groove (a seek bar's track): dark, shaded from above.
void paintGroove(Canvas canvas, RRect groove) {
  final shape = Path()..addRRect(groove);
  canvas.drawPath(
    shape.shift(const Offset(0, 1)),
    _blurred(1)..color = _white.withValues(alpha: 0.1),
  );
  canvas.drawPath(shape, Paint()..color = _black.withValues(alpha: 0.24));
  paintInnerShadow(
    canvas,
    shape,
    _black.withValues(alpha: 0.4),
    const Offset(0, 2),
    3,
  );
}

/// [paintGroove] as a widget, its ends round: a seek bar's track.
class PlasticGroove extends StatelessWidget {
  const PlasticGroove({super.key, this.child});
  final Widget? child;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: const _GroovePainter(), child: child);
}

class _GroovePainter extends CustomPainter {
  const _GroovePainter();
  @override
  void paint(Canvas canvas, Size size) => paintGroove(
    canvas,
    RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    ),
  );
  @override
  bool shouldRepaint(_GroovePainter old) => false;
}

/// A cover in the plastic style (Figma "Soft · CDs and covers", bare
/// case): [child] (the art) with a faint light on its top edge, a faint
/// gloss and a soft edge. Focused: a cream glow from behind and a cream
/// rim, in place of a hard border. [surface] off draws only the focus
/// (round a book, which draws its own spine).
class PlasticCover extends StatelessWidget {
  const PlasticCover({
    super.key,
    required this.focused,
    required this.child,
    this.surface = true,
  });

  final bool focused;
  final bool surface;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cream = context.colors.focusFill;
    return CustomPaint(
      painter: focused ? _CoverGlow(cream) : null,
      foregroundPainter: _CoverFace(focused ? cream : null, surface),
      child: child,
    );
  }
}

Path _coverShape(Size size) => Path()..addRect(Offset.zero & size);

class _CoverGlow extends CustomPainter {
  _CoverGlow(this.cream);
  final Color cream;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    (Offset.zero & size).inflate(4),
    _blurred(12)..color = cream.withValues(alpha: 0.16),
  );
  @override
  bool shouldRepaint(_CoverGlow old) => old.cream != cream;
}

class _CoverFace extends CustomPainter {
  _CoverFace(this.cream, this.surface);
  final Color? cream;
  final bool surface;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = _coverShape(size);
    if (surface) {
      paintInnerShadow(
        canvas,
        shape,
        _white.withValues(alpha: 0.12),
        const Offset(0, 2),
        4,
      );
      paintInnerShadow(
        canvas,
        shape,
        _black.withValues(alpha: 0.22),
        const Offset(0, -2),
        6,
      );
      canvas.drawPath(
        shape,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.center,
            colors: [Color(0x0FFFFFFF), Color(0x00FFFFFF)],
          ).createShader(Offset.zero & size),
      );
      paintSoftEdge(canvas, shape, _black.withValues(alpha: 0.3));
    }
    final rim = cream;
    if (rim != null) {
      // Brighter than a chosen tab's rim: on the TV it's the focus.
      canvas.drawPath(
        shape,
        _blurred(1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = rim.withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(_CoverFace old) =>
      old.cream != cream || old.surface != surface;
}

/// A CD in the plastic (Figma "Soft · CDs and covers", tinted disc): the
/// cover's [tone] see-through, its grooves and a ridge near the rim, a
/// cream hub like a focused button, the hole, a sheen.
void paintPlasticDisc(Canvas canvas, Size size, Color tone, Color cream) {
  final d = size.shortestSide, r = d / 2;
  final c = size.center(Offset.zero);
  final body = Path()..addOval(Rect.fromCircle(center: c, radius: r));
  canvas.drawPath(
    body.shift(const Offset(0, 6)),
    _blurred(14)..color = _black.withValues(alpha: 0.35),
  );
  paintPlasticBody(canvas, body, base: tone.withValues(alpha: 0.73));
  final groove = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = _white.withValues(alpha: 0.07);
  for (final f in [0.86, 0.74, 0.62]) {
    canvas.drawCircle(c, r * f, groove);
  }
  final k = d / 258;
  canvas.drawCircle(
    c,
    r - 6 * k,
    _blurred(4 * k)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * k
      ..color = _white.withValues(alpha: 0.2),
  );
  final hub = Path()..addOval(Rect.fromCircle(center: c, radius: d * 0.18));
  canvas.drawPath(
    hub.shift(Offset(0, 3 * k)),
    _blurred(8 * k)..color = _black.withValues(alpha: 0.25),
  );
  canvas.drawPath(
    hub,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.1),
        colors: [cream.withValues(alpha: 0.95), cream.withValues(alpha: 0.6)],
      ).createShader(hub.getBounds()),
  );
  paintInnerShadow(
    canvas,
    hub,
    _black.withValues(alpha: 0.18),
    Offset(0, -3 * k),
    6 * k,
  );
  final hole = Path()..addOval(Rect.fromCircle(center: c, radius: d * 0.05));
  canvas.drawPath(hole, Paint()..color = _black.withValues(alpha: 0.55));
  paintInnerShadow(
    canvas,
    hole,
    _black.withValues(alpha: 0.5),
    Offset(0, 2 * k),
    3 * k,
  );
  canvas.drawOval(
    Rect.fromLTWH(c.dx - r + d * 0.18, c.dy - r + d * 0.08, d * 0.44, d * 0.2),
    _blurred(d * 0.12)..color = _white.withValues(alpha: 0.16),
  );
  paintSoftEdge(canvas, body, tone.withValues(alpha: 0.67));
}
