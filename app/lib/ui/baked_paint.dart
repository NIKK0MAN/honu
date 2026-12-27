// Soft plastic costs a lot to draw (a dozen blurred shadows a pod), and it's
// drawn again on every frame something near it moves: under a spinning disc,
// all the time. On a phone a still piece is turned into a picture once, and
// that's drawn instead; while it changes (growing, folding) it's drawn live.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'layout.dart';

class BakedPaint extends StatefulWidget {
  const BakedPaint({
    super.key,
    required this.painter,
    required this.bleed,
    this.child,
  });

  final CustomPainter painter;

  /// How far the painting reaches past the box (its shadows).
  final double bleed;
  final Widget? child;

  /// Unchanged for this long, it's still.
  static const rest = Duration(milliseconds: 300);

  @override
  State<BakedPaint> createState() => _BakedPaintState();
}

class _BakedPaintState extends State<BakedPaint> {
  _Picture? _picture;
  (Size, double)? _seen; // size and scale at the last look
  Timer? _look;

  RenderBox? get _box => context.findRenderObject() as RenderBox?;

  void _lookSoon() => _look ??= Timer(BakedPaint.rest, _bake);

  // The window resized: the picture may be too small now.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.maybeSizeOf(context);
    if (phoneLayout) _lookSoon();
  }

  @override
  void didUpdateWidget(BakedPaint old) {
    super.didUpdateWidget(old);
    // Also when a window has grown out of the phone's layout: a picture kept
    // from then would be drawn in place of what it is now.
    if (!phoneLayout ||
        widget.painter.runtimeType != old.painter.runtimeType ||
        widget.painter.shouldRepaint(old.painter)) {
      _drop();
      _look?.cancel();
      _look = null;
    }
    if (!phoneLayout) return;
    if (_picture == null || _box?.size != _picture!.size) _lookSoon();
  }

  void _bake() {
    _look = null;
    final box = _box;
    if (!mounted || !phoneLayout) return;
    if (box == null || !box.hasSize || box.size.isEmpty) return;
    final size = box.size;
    // As sharp as it's shown: pods are laid out big and scaled down.
    final screen = box.getTransformTo(null);
    final pixels = MediaQuery.devicePixelRatioOf(context);
    final scale = pixels * screen.getMaxScaleOnAxis();
    if (_picture?.size == size && _picture?.scale == scale) return;
    if (_seen != (size, scale)) {
      // Still growing, maybe: look again.
      _seen = (size, scale);
      return _lookSoon();
    }
    // On whole screen pixels, so its edges are as sharp as drawn live.
    final at = MatrixUtils.transformPoint(screen, Offset.zero) * pixels;
    final full = (Offset.zero & size).inflate(widget.bleed);
    final l = (at.dx + full.left * scale).floorToDouble();
    final t = (at.dy + full.top * scale).floorToDouble();
    final w = (at.dx + full.right * scale).ceil() - l.toInt();
    final h = (at.dy + full.bottom * scale).ceil() - t.toInt();
    if (w < 1 || h < 1 || w > 4096 || h > 4096) return;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)
      ..translate(at.dx - l, at.dy - t)
      ..scale(scale);
    widget.painter.paint(canvas, size);
    final picture = rec.endRecording();
    final image = picture.toImageSync(w, h);
    picture.dispose();
    setState(() {
      _drop();
      _picture = _Picture(
        image,
        size,
        scale,
        Rect.fromLTWH(
          (l - at.dx) / scale,
          (t - at.dy) / scale,
          w / scale,
          h / scale,
        ),
        widget.painter,
      );
    });
  }

  void _drop() {
    _picture?.image.dispose();
    _picture = null;
  }

  @override
  void dispose() {
    _look?.cancel();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _picture ?? widget.painter, child: widget.child);
}

class _Picture extends CustomPainter {
  _Picture(this.image, this.size, this.scale, this.where, this.live);
  final ui.Image image;
  final Size size;
  final double scale;

  /// Where it goes, its shadows' room and all.
  final Rect where;
  final CustomPainter live;

  @override
  void paint(Canvas canvas, Size now) {
    if (now != size) return live.paint(canvas, now);
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      where,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_Picture old) => old.image != image;
}
