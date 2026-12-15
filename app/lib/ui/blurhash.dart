// Blurhash (PRD BR-5): the tiny code Jellyfin sends with each image,
// decoded to a soft blur of its colours, shown while the picture loads.
// The standard algorithm (blurha.sh), decoded small and scaled up smooth.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/image_store.dart';

import 'theme.dart';

const _chars =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz#\$%*+,-.:;=?@[]^_{|}~';

int _decode83(String s) {
  var v = 0;
  for (final ch in s.split('')) {
    v = v * 83 + _chars.indexOf(ch);
  }
  return v;
}

double _toLinear(int v) {
  final x = v / 255;
  return x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4) * 1.0;
}

int _toSrgb(double v) {
  final x = v.clamp(0.0, 1.0);
  return x <= 0.0031308
      ? (x * 12.92 * 255 + 0.5).floor()
      : ((1.055 * math.pow(x, 1 / 2.4) - 0.055) * 255 + 0.5).floor();
}

double _signPow(double v, double e) =>
    (v < 0 ? -1 : 1) * math.pow(v.abs(), e).toDouble();

/// The average colour of the picture behind [hash] (its first term), or
/// null when there is no hash.
Color? blurHashColour(String? hash) {
  if (hash == null || hash.length < 6) return null;
  return Color(0xFF000000 | _decode83(hash.substring(2, 6)));
}

/// RGBA pixels, [width]×[height], for [hash]; null when it isn't one.
Uint8List? decodeBlurHash(String hash, int width, int height) {
  if (hash.length < 6) return null;
  final size = _decode83(hash[0]);
  final ny = size ~/ 9 + 1, nx = size % 9 + 1;
  if (hash.length != 4 + 2 * nx * ny) return null;
  final maxAc = (_decode83(hash[1]) + 1) / 166;
  final colours = <List<double>>[];
  for (var i = 0; i < nx * ny; i++) {
    if (i == 0) {
      final v = _decode83(hash.substring(2, 6));
      colours.add([
        _toLinear(v >> 16),
        _toLinear((v >> 8) & 255),
        _toLinear(v & 255),
      ]);
    } else {
      final v = _decode83(hash.substring(4 + i * 2, 6 + i * 2));
      colours.add([
        _signPow(((v ~/ (19 * 19)) - 9) / 9, 2) * maxAc,
        _signPow((((v ~/ 19) % 19) - 9) / 9, 2) * maxAc,
        _signPow(((v % 19) - 9) / 9, 2) * maxAc,
      ]);
    }
  }
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var r = 0.0, g = 0.0, b = 0.0;
      for (var j = 0; j < ny; j++) {
        for (var i = 0; i < nx; i++) {
          final basis =
              math.cos(math.pi * x * i / width) *
              math.cos(math.pi * y * j / height);
          final c = colours[i + j * nx];
          r += c[0] * basis;
          g += c[1] * basis;
          b += c[2] * basis;
        }
      }
      final p = (y * width + x) * 4;
      out[p] = _toSrgb(r);
      out[p + 1] = _toSrgb(g);
      out[p + 2] = _toSrgb(b);
      out[p + 3] = 255;
    }
  }
  return out;
}

// Decoded blurs, by hash (a screenful of tiles reuses them on the way back).
final _cache = <String, Future<ui.Image?>>{};

Future<ui.Image?> _image(String hash) => _cache.putIfAbsent(hash, () {
  if (_cache.length > 400) _cache.remove(_cache.keys.first);
  const w = 24, h = 24;
  final pixels = decodeBlurHash(hash, w, h);
  if (pixels == null) return Future.value();
  final done = Completer<ui.Image?>();
  ui.decodeImageFromPixels(
    pixels,
    w,
    h,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
});

/// The blur for [hash], filling its box; the surface colour until decoded
/// (a frame) or when there's no hash.
class BlurHashBox extends StatelessWidget {
  const BlurHashBox(this.hash, {super.key});
  final String? hash;

  @override
  Widget build(BuildContext context) {
    final fill = ColoredBox(color: context.colors.surfaceGlass);
    final h = hash;
    if (h == null) return fill;
    return FutureBuilder(
      future: _image(h),
      builder: (context, snap) => snap.data == null
          ? fill
          : RawImage(
              image: snap.data,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            ),
    );
  }
}

/// A picture from the server: its blur at once, the picture fading in
/// over it when it arrives (and staying the blur if it can't load).
class HonuImage extends StatelessWidget {
  const HonuImage({
    super.key,
    required this.url,
    required this.headers,
    required this.width,
    this.blurHash,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fade = const Duration(milliseconds: 200),
  });

  final String url;
  final Map<String, String> headers;

  /// Decoded at this width (the tile's, so big images stay cheap); null:
  /// at full size (the big art).
  final int? width;
  final String? blurHash;
  final BoxFit fit;
  final Alignment alignment;

  /// How long the picture takes to fade in over its blur.
  final Duration fade;

  @override
  Widget build(BuildContext context) {
    final blur = BlurHashBox(blurHash);
    return Image(
      // On a phone, through its picture store (kept on disk, offline too).
      image: ResizeImage.resizeIfNeeded(
        width,
        null,
        ImageStore.used
            ? StoredImage(url, headers)
            : NetworkImage(url, headers: headers),
      ),
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) => sync
          ? child
          : Stack(
              fit: StackFit.expand,
              children: [
                blur,
                AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: fade,
                  curve: Curves.easeOut,
                  child: child,
                ),
              ],
            ),
      errorBuilder: (_, _, _) => blur,
    );
  }
}
