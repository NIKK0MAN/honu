// A playlist cover's square (Figma M22g): drag the photo to move it, pinch
// or scroll to zoom. The picked photo is decoded upright (Flutter applies
// its EXIF turn, which the server ignored: covers came out sideways) and
// saved as a new square PNG, so what you see is what's sent.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show GestureDisposition, PointerScrollEvent, ScaleGestureRecognizer;
import 'package:material_ui/material_ui.dart';

/// [bytes] as an image, turned upright.
Future<ui.Image> decodeUpright(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}

/// Whether [bytes] is a JPEG that only looks right turned: phones store a
/// photo as the sensor saw it, with the turn noted beside it (EXIF).
bool isTurned(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  try {
    if (d.getUint16(0) != 0xFFD8) return false;
    // Its parts, up to the picture itself.
    for (var at = 2; d.getUint8(at) == 0xFF && d.getUint8(at + 1) != 0xDA;) {
      // "Exif", then a small TIFF file, in either byte order.
      if (d.getUint8(at + 1) == 0xE1 && d.getUint32(at + 4) == 0x45786966) {
        final tiff = at + 10;
        final order = d.getUint16(tiff) == 0x4949 ? Endian.little : Endian.big;
        final list = tiff + d.getUint32(tiff + 4, order);
        for (var i = 0; i < d.getUint16(list, order); i++) {
          final entry = list + 2 + i * 12;
          if (d.getUint16(entry, order) == 0x0112) {
            return d.getUint16(entry + 8, order) > 1;
          }
        }
      }
      at += 2 + d.getUint16(at + 2);
    }
  } on RangeError {
    // Cut short or odd: sent as it is.
  }
  return false;
}

/// [bytes] to send as a poster or cover: a turned photo drawn upright (a
/// PNG, at most [most] pixels along), as the server drops the note when it
/// makes WebP; anything else untouched.
Future<Uint8List> uprightPhoto(Uint8List bytes, {int most = 2400}) async {
  if (!isTurned(bytes)) return bytes;
  final image = await decodeUpright(bytes);
  final size = Size(image.width.toDouble(), image.height.toDouble());
  final to = size * math.min(1, most / size.longestSide);
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Offset.zero & size,
    Offset.zero & to,
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final upright = await picture.toImage(to.width.round(), to.height.round());
  picture.dispose();
  image.dispose();
  final data = await upright.toByteData(format: ui.ImageByteFormat.png);
  upright.dispose();
  return data!.buffer.asUint8List();
}

/// The biggest square in the middle of an image [size].
Rect centreSquare(Size size) {
  final side = size.shortestSide;
  return Rect.fromLTWH(
    (size.width - side) / 2,
    (size.height - side) / 2,
    side,
    side,
  );
}

/// [crop] kept square and inside an image [size]: no smaller than a tenth
/// of its short side (or 64 px), no bigger than the short side.
Rect clampCrop(Rect crop, Size size) {
  final short = size.shortestSide;
  final double side = crop.width.clamp(
    math.min(short, math.max(64.0, short / 10)),
    short,
  );
  final centre = crop.center;
  return Rect.fromLTWH(
    (centre.dx - side / 2).clamp(0.0, size.width - side),
    (centre.dy - side / 2).clamp(0.0, size.height - side),
    side,
    side,
  );
}

/// [crop] of [image] as a square PNG, at most [size] pixels across.
Future<Uint8List> renderCover(
  ui.Image image,
  Rect crop, {
  int size = 1000,
}) async {
  final out = math.max(1, math.min(size, crop.width.round()));
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    crop,
    Rect.fromLTWH(0, 0, out.toDouble(), out.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final square = await picture.toImage(out, out);
  picture.dispose();
  final data = await square.toByteData(format: ui.ImageByteFormat.png);
  square.dispose();
  return data!.buffer.asUint8List();
}

/// The square you move and zoom: [crop] (in the image's pixels) is what
/// shows; [onChanged] gets each new one.
class CoverCropView extends StatefulWidget {
  const CoverCropView({
    super.key,
    required this.image,
    required this.crop,
    required this.onChanged,
    this.max = 360,
    this.circle = false,
  });

  /// For a picture shown round (a profile's): the corners it loses dimmed,
  /// the circle it keeps outlined.
  final bool circle;

  /// Its widest (a side panel: its content column).
  final double max;
  final ui.Image image;
  final Rect crop;
  final ValueChanged<Rect> onChanged;

  @override
  State<CoverCropView> createState() => _CoverCropViewState();
}

class _CoverCropViewState extends State<CoverCropView> {
  Rect _start = Rect.zero;
  Offset _moved = Offset.zero;

  Size get _size =>
      Size(widget.image.width.toDouble(), widget.image.height.toDouble());

  void _zoomBy(double factor) => widget.onChanged(
    clampCrop(
      Rect.fromCenter(
        center: widget.crop.center,
        width: widget.crop.width / factor,
        height: widget.crop.width / factor,
      ),
      _size,
    ),
  );

  GestureScaleUpdateCallback _update(double view) => (d) {
    _moved += d.focalPointDelta;
    final side = _start.width / d.scale;
    widget.onChanged(
      clampCrop(
        Rect.fromCenter(
          center: _start.center - _moved * (side / view),
          width: side,
          height: side,
        ),
        _size,
      ),
    );
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final view = math.min(box.maxWidth, widget.max);
      return Center(
        child: Listener(
          // Desktop: the scroll wheel or trackpad zooms.
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              _zoomBy(math.exp(-e.scrollDelta.dy / 400));
            }
          },
          // Claims the finger at once, so a drag down moves the photo
          // instead of pulling the sheet closed.
          child: RawGestureDetector(
            gestures: {
              _EagerScale: GestureRecognizerFactoryWithHandlers<_EagerScale>(
                _EagerScale.new,
                (r) => r
                  ..onStart = (_) {
                    _start = widget.crop;
                    _moved = Offset.zero;
                  }
                  ..onUpdate = _update(view),
              ),
            },
            child: SizedBox.square(
              dimension: view,
              child: CustomPaint(
                painter: _CropPainter(widget.image, widget.crop, widget.circle),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.crop, this.circle);
  final ui.Image image;
  final Rect crop;
  final bool circle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      crop,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    // Thirds, to place the picture.
    final line = Paint()..color = const Color(0x40FFFFFF);
    for (final k in [1, 2]) {
      final x = size.width * k / 3, y = size.height * k / 3;
      canvas
        ..drawRect(Rect.fromLTWH(x, 0, 1, size.height), line)
        ..drawRect(Rect.fromLTWH(0, y, size.width, 1), line);
    }
    if (circle) {
      final round = Path()..addOval(Offset.zero & size);
      canvas
        ..drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(Offset.zero & size),
            round,
          ),
          Paint()..color = const Color(0xB3000000),
        )
        ..drawPath(
          round,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0xCCFFFFFF),
        );
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.crop != crop || old.circle != circle;
}

/// A pinch or drag that wins the moment it touches down: the sheet's
/// pull-to-close and its list's scroll never get the finger.
class _EagerScale extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
