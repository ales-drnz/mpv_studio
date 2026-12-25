import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/pair_transform.dart';

void main() {
  for (final size in [16, 32, 256, 512, 1024, 2048]) {
    test('the transform of $size samples is the one of the definition', () {
      final noise = math.Random(size);
      Float64List some() => Float64List.fromList([
        for (var i = 0; i < size; i++) noise.nextDouble() * 2 - 1,
      ]);
      final a = some(), b = some(), window = some();
      final at = size ~/ 3, n = 2 * size;
      final transform = PairTransform(size);
      // All the bins, then the lowest alone, the way a long window is read.
      for (final bins in [size, size ~/ 8]) {
        transform.run(a, b, at, window, bins);
        final step = math.max(1, bins ~/ 40);
        for (var k = 1; k < bins; k += step) {
          for (final bin in [k, n - k]) {
            var re = 0.0, im = 0.0;
            for (var i = 0; i < size; i++) {
              final from = (at + i) % size;
              final x = a[from] * window[i], y = b[from] * window[i];
              final angle = -2 * math.pi * ((bin * i) % n) / n;
              final c = math.cos(angle), s = math.sin(angle);
              re += x * c - y * s;
              im += x * s + y * c;
            }
            expect(transform.re[bin], closeTo(re, 1e-9), reason: '$bin');
            expect(transform.im[bin], closeTo(im, 1e-9), reason: '$bin');
          }
        }
      }
    });
  }
}
