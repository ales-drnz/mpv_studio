import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_curve.dart';

void main() {
  Float32List sine(double f, int n) => Float32List.fromList([
    for (var i = 0; i < n; i++) math.sin(2 * math.pi * f * i + 0.3),
  ]);

  // Where the nearest sample falls beside the peak, the peak is there still.
  for (final f in [0.01, 0.1, 0.25, 0.4]) {
    test('a tone at $f of the rate comes back with its true peaks', () {
      const count = 20000, at = 100.0, step = 0.0973;
      final out = Float32List(count);
      WaveCurve.draw(sine(f, 2200), at, step, out, count);
      var worst = 0.0, peak = 0.0;
      for (var i = 0; i < count; i++) {
        final real = math.sin(2 * math.pi * f * (at + i * step) + 0.3);
        worst = math.max(worst, (out[i] - real).abs());
        peak = math.max(peak, out[i]);
      }
      // As far as the curve goes in 2048th of a sample.
      expect(worst, lessThan(0.0003 + 2 * math.pi * f / 2048));
      expect(peak, closeTo(1, 0.0001));
    });
  }

  test('the curve goes through every sample', () {
    final random = math.Random(5);
    final samples = Float32List.fromList([
      for (var i = 0; i < 400; i++) random.nextDouble() * 2 - 1,
    ]);
    final out = Float32List(300);
    WaveCurve.draw(samples, 40, 1, out, 300);
    for (var i = 0; i < 300; i++) {
      expect(out[i], samples[40 + i]);
    }
  });

  test('a level signal stays level between its samples', () {
    final out = Float32List(500);
    WaveCurve.draw(Float32List(100)..fillRange(0, 100, 0.7), 20, 0.1, out, 500);
    expect(out, everyElement(closeTo(0.7, 1e-6)));
  });
}
