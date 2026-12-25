import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/blurhash.dart';

void main() {
  test('decodes a blurhash: its average is the hash\'s base colour', () {
    const hash = 'LEHV6nWB2yk8pyo0adR*.7kCMdnj'; // blurha.sh's example
    const n = 32;
    final px = decodeBlurHash(hash, n, n)!;
    expect(px.length, n * n * 4);
    expect(px[3], 255, reason: 'opaque');
    // The base colour is chars 2–5 (base 83) as 0xRRGGBB; the other parts
    // are waves that average out, so the picture's mean (taken in sRGB,
    // close enough for a soft blur) sits near it.
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz#\$%*+,-.:;=?@[]^_{|}~';
    var dc = 0;
    for (final c in hash.substring(2, 6).split('')) {
      dc = dc * 83 + chars.indexOf(c);
    }
    final base = [dc >> 16, (dc >> 8) & 255, dc & 255];
    for (var ch = 0; ch < 3; ch++) {
      var sum = 0;
      for (var i = ch; i < px.length; i += 4) {
        sum += px[i];
      }
      expect(sum / (n * n), closeTo(base[ch], 12), reason: 'channel $ch');
    }
    expect(decodeBlurHash('nope', 4, 3), isNull);
    expect(decodeBlurHash('LEHV6nWB2yk8', 4, 3), isNull, reason: 'cut short');
  });
}
