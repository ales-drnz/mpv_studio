import 'dart:math' as math;
import 'dart:typed_data';

/// The curve a converter plays through the samples: the one signal below
/// half the sample rate that passes through all of them. Its peaks can lie
/// between two samples, and above both.
///
/// Each point is the sum of the [taps] samples around it, weighed by a sinc
/// under a Kaiser window. The weights are worked out once, for [phases]
/// places between two samples; a point takes those of the nearest, at most
/// a 2048th of a sample away.
abstract final class WaveCurve {
  static const int taps = 32, phases = 1024;

  /// The samples a point needs before and after the one at or before it.
  static const int before = taps ~/ 2 - 1, after = taps ~/ 2;

  /// The window's shape: flat to within 0.001 dB up to 0.42 of the rate.
  static const double _beta = 8.6;

  static final Float32List _weights = _weigh();

  /// The modified Bessel function of order 0, which shapes the window.
  static double _bessel(double x) {
    var sum = 1.0, term = 1.0;
    for (var k = 1; term > sum * 1e-12; k++) {
      final half = x / (2 * k);
      term *= half * half;
      sum += term;
    }
    return sum;
  }

  static Float32List _weigh() {
    // One row more, so that a point can round up to the next sample.
    final out = Float32List((phases + 1) * taps);
    final row = Float64List(taps);
    final top = _bessel(_beta);
    for (var p = 0; p <= phases; p++) {
      var sum = 0.0;
      for (var k = 0; k < taps; k++) {
        final x = k - before - p / phases;
        final r = x / after;
        final window = r.abs() >= 1
            ? 0.0
            : _bessel(_beta * math.sqrt(1 - r * r)) / top;
        // On a sample the others weigh nothing, to the last bit.
        final sinc = x == 0
            ? 1.0
            : (x == x.roundToDouble()
                  ? 0.0
                  : math.sin(math.pi * x) / (math.pi * x));
        sum += row[k] = sinc * window;
      }
      // A constant signal stays where it is.
      for (var k = 0; k < taps; k++) {
        out[p * taps + k] = row[k] / sum;
      }
    }
    return out;
  }

  /// Writes [count] points of the curve through [samples] to [out], the
  /// first at sample [at] (counted from the first of [samples], fractions
  /// allowed) and each [step] samples after the last.
  ///
  /// [samples] holds the [before] and [after] samples around every point,
  /// all of them finite.
  static void draw(
    Float32List samples,
    double at,
    double step,
    Float32List out,
    int count,
  ) {
    final w = _weights;
    for (var i = 0; i < count; i++) {
      final x = at + i * step;
      final n = x.floor();
      var k = ((x - n) * phases).round() * taps;
      var s = n - before;
      var sum = 0.0;
      for (final end = k + taps; k < end; k += 8, s += 8) {
        sum +=
            samples[s] * w[k] +
            samples[s + 1] * w[k + 1] +
            samples[s + 2] * w[k + 2] +
            samples[s + 3] * w[k + 3] +
            samples[s + 4] * w[k + 4] +
            samples[s + 5] * w[k + 5] +
            samples[s + 6] * w[k + 6] +
            samples[s + 7] * w[k + 7];
      }
      out[i] = sum;
    }
  }
}
