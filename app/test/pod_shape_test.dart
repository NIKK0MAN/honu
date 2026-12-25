import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/pod.dart';

void main() {
  // The tail's joins once shot far past the pod as it began to grow.
  test('a growing tail stays in the pod, in one piece', () {
    final pod = (Offset.zero & const Size(660, 150)).inflate(0.1);
    for (var i = 0; i <= 200; i++) {
      final tail = i / 200;
      for (final shape in [podShape(tail: tail), podRidge(tail: tail)]) {
        // Along the outline itself: a path's bounds count its curves'
        // control points.
        final outline = shape.computeMetrics().toList();
        expect(outline.length, 1, reason: 'tail $tail');
        for (var at = 0.0; at < outline.single.length; at += 4) {
          final p = outline.single.getTangentForOffset(at)!.position;
          expect(pod.contains(p), isTrue, reason: 'tail $tail: $p');
        }
      }
    }
  });
}
