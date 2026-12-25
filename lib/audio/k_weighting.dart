import 'dart:math' as math;

/// The K weighting of ITU-R BS.1770 for one channel: the shelf of the
/// head, then the high-pass, worked out for the sample rate.
class KWeighting {
  KWeighting(int rate) {
    // The analogue filters behind the coefficients the standard prints
    // for 48 kHz.
    var k = math.tan(math.pi * 1681.974450955533 / rate);
    const q = 0.7071752369554196;
    final vh = math.pow(10, 3.999843853973347 / 20).toDouble();
    final vb = math.pow(vh, 0.4996667741545416).toDouble();
    var a0 = 1 + k / q + k * k;
    _b0 = (vh + vb * k / q + k * k) / a0;
    _b1 = 2 * (k * k - vh) / a0;
    _b2 = (vh - vb * k / q + k * k) / a0;
    _a1 = 2 * (k * k - 1) / a0;
    _a2 = (1 - k / q + k * k) / a0;
    k = math.tan(math.pi * 38.13547087602444 / rate);
    const q2 = 0.5003270373238773;
    a0 = 1 + k / q2 + k * k;
    _c1 = 2 * (k * k - 1) / a0;
    _c2 = (1 - k / q2 + k * k) / a0;
  }

  late final double _b0, _b1, _b2, _a1, _a2, _c1, _c2;
  double _x1 = 0, _x2 = 0, _y1 = 0, _y2 = 0, _z1 = 0, _z2 = 0;

  double next(double x) {
    final y = _b0 * x + _b1 * _x1 + _b2 * _x2 - _a1 * _y1 - _a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    final z = y - 2 * _y1 + _y2 - _c1 * _z1 - _c2 * _z2;
    _y2 = _y1;
    _y1 = y;
    _z2 = _z1;
    _z1 = z;
    return z;
  }
}

/// How much channel [c] of [channels] counts in a loudness: the
/// surrounds of 5.1 half as much again, its low-frequency channel not.
double loudnessWeight(int c, int channels) => channels < 6
    ? 1
    : c == 3
    ? 0
    : c > 3
    ? 1.41
    : 1;

/// The loudness in LUFS of a K-weighted mean [power].
double lufsOf(double power) =>
    power <= 1e-20 ? -200 : -0.691 + 10 * math.log(power) / math.ln10;
