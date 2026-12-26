// Blurhash: the tiny code Jellyfin sends with each image,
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

/// Colours taken from the pictures themselves (see [artColour]), by their
/// blur's hash: once a cover has been sampled, its blur's colour gives way.
final sampledArt = <String, Color>{};

/// The colour of the picture behind [hash]: its sampled colour if it has
/// one, else its blur's average (the first term); null when there is no
/// hash.
Color? blurHashColour(String? hash) {
  if (hash == null || hash.length < 6) return null;
  return sampledArt[hash] ??
      Color(0xFF000000 | _decode83(hash.substring(2, 6)));
}

/// How far [c] is from grey: 0 for black, white and greys, 1 for a pure
/// colour.
double chroma(Color c) =>
    math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b));

/// Below this [chroma] a colour is taken as grey: its hue is noise (a
/// black-and-white cover's average leans a little green or red), so it
/// gets a neutral tone.
const greyChroma = 0.05;

/// Whether [c] is grey enough that its cover may hide a highlight colour
/// the blur averaged away, worth sampling the picture itself for.
bool isGreyArt(Color c) => chroma(c) < greyChroma;

/// The colour to take from a picture's [rgba] pixels: their average, or,
/// when it is mostly (65%) black, white and grey, the one colour it has
/// (a red title, an orange square, blue lips) if at least 1% of it wears
/// that and most of its colour is that one.
Color artColour(ByteData rgba) {
  var r = 0, g = 0, b = 0, n = 0, greys = 0;
  // Strong-coloured pixels by hue, in 12 slices: r, g, b, count.
  final slices = List.generate(12, (_) => [0, 0, 0, 0]);
  for (var i = 0; i + 3 < rgba.lengthInBytes; i += 4) {
    final (pr, pg, pb) = (
      rgba.getUint8(i),
      rgba.getUint8(i + 1),
      rgba.getUint8(i + 2),
    );
    r += pr;
    g += pg;
    b += pb;
    n++;
    final pixel = Color.fromARGB(255, pr, pg, pb);
    if (chroma(pixel) < 0.12) greys++;
    if (chroma(pixel) < 0.25) continue;
    final slice = slices[HSLColor.fromColor(pixel).hue ~/ 30 % 12];
    slice[0] += pr;
    slice[1] += pg;
    slice[2] += pb;
    slice[3]++;
  }
  if (n == 0) return const Color(0xFF000000);
  final average = Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  if (greys < n * 0.65) return average;
  // The busiest slice and its neighbours (a colour can straddle two).
  var best = 0;
  for (var i = 1; i < 12; i++) {
    if (slices[i][3] > slices[best][3]) best = i;
  }
  final accent = [0, 0, 0, 0];
  for (final i in [best - 1, best, best + 1]) {
    for (var k = 0; k < 4; k++) {
      accent[k] += slices[i % 12][k];
    }
  }
  final coloured = slices.fold(0, (sum, s) => sum + s[3]);
  if (accent[3] < n / 100 || accent[3] < coloured * 0.6) return average;
  return Color.fromARGB(
    255,
    accent[0] ~/ accent[3],
    accent[1] ~/ accent[3],
    accent[2] ~/ accent[3],
  );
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

/// The pictures on screen lately, whatever their size ([pictureOf]).
final _lately = <String, ImageProvider>{};

/// What shows while the picture at [url] is on its way: the same one in
/// another size if it was just on screen (a phone's page and the desktop's
/// ask for different ones), else [otherwise].
class PictureMeanwhile extends StatelessWidget {
  const PictureMeanwhile({
    super.key,
    required this.url,
    required this.image,
    required this.otherwise,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });
  final String url;

  /// The one on its way.
  final ImageProvider image;
  final Widget otherwise;
  final BoxFit fit;
  final Alignment alignment;

  /// [image], of [url], is on screen.
  static void seen(String url, ImageProvider image) {
    final id = pictureOf(url);
    _lately.remove(id);
    if (_lately.length >= 300) _lately.remove(_lately.keys.first);
    _lately[id] = image;
  }

  @override
  Widget build(BuildContext context) {
    final other = _lately[pictureOf(url)];
    if (other == null || other == image) return otherwise;
    return Image(
      image: other,
      fit: fit,
      alignment: alignment,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, _) => frame == null ? otherwise : child,
      errorBuilder: (_, _, _) => otherwise,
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
    this.missing,
  });

  /// In its place if it can't load (its blur if null).
  final Widget? missing;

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
    // Through the picture store (kept on disk, offline too).
    final image = ResizeImage.resizeIfNeeded(
      width,
      null,
      serverImage(url, headers),
    );
    return Image(
      image: image,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) {
        if (sync || frame != null) PictureMeanwhile.seen(url, image);
        return sync
            ? child
            : Stack(
                fit: StackFit.expand,
                children: [
                  PictureMeanwhile(
                    url: url,
                    image: image,
                    fit: fit,
                    alignment: alignment,
                    otherwise: blur,
                  ),
                  AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: fade,
                    curve: Curves.easeOut,
                    child: child,
                  ),
                ],
              );
      },
      errorBuilder: (_, _, _) => missing ?? blur,
    );
  }
}
