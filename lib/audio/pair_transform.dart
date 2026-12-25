import 'dart:math' as math;
import 'dart:typed_data';

/// The transform of two real signals at once, as the real and the
/// imaginary part of one, over [size] samples padded with silence to
/// twice as many.
///
/// It knows that the second half is silence, and that a long window is
/// read only at its lowest bins, and leaves out what that makes useless.
/// Plain lists of doubles: dart2js boxes each Float64x2.
///
/// One for each size: transforms run one at a time, so they share the
/// room they work in.
class PairTransform {
  factory PairTransform(int size) => _bySize[size] ??= PairTransform._(size);

  PairTransform._(this.size)
    : assert(size >= 16 && size & (size - 1) == 0),
      re = Float64List(2 * size),
      im = Float64List(2 * size) {
    final n = 2 * size;
    // Passes of four after a first one of four or eight.
    _first = n.bitLength.isOdd ? 4 : 8;
    final groups = n ~/ _first;
    _places = Int32List(groups);
    for (var i = 0; i < groups; i++) {
      var place = 0;
      for (var rest = i, span = groups; span > 1; span >>= 2) {
        place = place << 2 | rest & 3;
        rest >>= 2;
      }
      _places[i] = place * _first;
    }
    for (var m = _first; m < n; m *= 4) {
      final t = Float64List(6 * m);
      for (var k = 0; k < m; k++) {
        for (var d = 1; d < 4; d++) {
          final angle = -2 * math.pi * (k * d) / (4 * m);
          t[6 * k + 2 * d - 2] = math.cos(angle);
          t[6 * k + 2 * d - 1] = math.sin(angle);
        }
      }
      _turns.add(t);
    }
  }

  static final _bySize = <int, PairTransform>{};

  /// How many samples it takes: a power of two.
  final int size;

  /// The result: bin k, and at 2 × [size] − k its mirror.
  final Float64List re, im;

  late final int _first;
  late final Int32List _places;
  final _turns = <Float64List>[];

  /// Transforms the ring [a], [b], whose oldest sample is at [at],
  /// weighed by [window]. Only the bins under [bins], from 1, and their
  /// mirrors are sure to be there after.
  void run(Float64List a, Float64List b, int at, Float64List window, int bins) {
    if (_first == 4) {
      _start4(a, b, at, window);
    } else {
      _start8(a, b, at, window);
    }
    final last = _turns.length - 1;
    var m = _first;
    for (var p = 0; p < last; p++, m *= 4) {
      _pass(_turns[p], m);
    }
    // Under an eighth of the bins no result falls on a value still to be
    // read.
    if (bins <= m >> 1) {
      _lowest(_turns[last], m, bins);
    } else {
      _pass(_turns[last], m);
    }
  }

  /// The first pass, by four: two of each four samples are silence.
  void _start4(Float64List a, Float64List b, int at, Float64List window) {
    final re = this.re, im = this.im, places = _places;
    final half = size >> 1, mask = size - 1;
    for (var i = 0; i < half; i++) {
      final r0 = at + i & mask, r1 = at + i + half & mask;
      final w0 = window[i], w1 = window[i + half];
      final x0 = a[r0] * w0, y0 = b[r0] * w0;
      final x1 = a[r1] * w1, y1 = b[r1] * w1;
      final o = places[i];
      re[o] = x0 + x1;
      im[o] = y0 + y1;
      re[o + 1] = x0 + y1;
      im[o + 1] = y0 - x1;
      re[o + 2] = x0 - x1;
      im[o + 2] = y0 - y1;
      re[o + 3] = x0 - y1;
      im[o + 3] = y0 + x1;
    }
  }

  /// The first pass, by eight: four of each eight samples are silence.
  void _start8(Float64List a, Float64List b, int at, Float64List window) {
    final re = this.re, im = this.im, places = _places;
    final step = size >> 2, mask = size - 1;
    const h = math.sqrt1_2;
    for (var i = 0; i < step; i++) {
      final i1 = i + step, i2 = i1 + step, i3 = i2 + step;
      final r0 = at + i & mask, r1 = at + i1 & mask;
      final r2 = at + i2 & mask, r3 = at + i3 & mask;
      final w0 = window[i], w1 = window[i1];
      final w2 = window[i2], w3 = window[i3];
      final x0 = a[r0] * w0, y0 = b[r0] * w0;
      final x1 = a[r1] * w1, y1 = b[r1] * w1;
      final x2 = a[r2] * w2, y2 = b[r2] * w2;
      final x3 = a[r3] * w3, y3 = b[r3] * w3;
      final o = places[i];
      // The even bins.
      var sx = x0 + x2, sy = y0 + y2, dx = x0 - x2, dy = y0 - y2;
      var px = x1 + x3, py = y1 + y3, qx = x1 - x3, qy = y1 - y3;
      re[o] = sx + px;
      im[o] = sy + py;
      re[o + 2] = dx + qy;
      im[o + 2] = dy - qx;
      re[o + 4] = sx - px;
      im[o + 4] = sy - py;
      re[o + 6] = dx - qy;
      im[o + 6] = dy + qx;
      // The odd ones: the samples turned by an eighth each.
      final tx1 = h * (x1 + y1), ty1 = h * (y1 - x1);
      final tx3 = h * (y3 - x3), ty3 = -h * (x3 + y3);
      sx = x0 + y2;
      sy = y0 - x2;
      dx = x0 - y2;
      dy = y0 + x2;
      px = tx1 + tx3;
      py = ty1 + ty3;
      qx = tx1 - tx3;
      qy = ty1 - ty3;
      re[o + 1] = sx + px;
      im[o + 1] = sy + py;
      re[o + 3] = dx + qy;
      im[o + 3] = dy - qx;
      re[o + 5] = sx - px;
      im[o + 5] = sy - py;
      re[o + 7] = dx - qy;
      im[o + 7] = dy + qx;
    }
  }

  /// Joins each four transforms of [m] into one.
  void _pass(Float64List turns, int m) {
    final re = this.re, im = this.im;
    final n = re.length;
    for (var from = 0; from < n; from += 4 * m) {
      final to = from + m;
      for (var i0 = from, t = 0; i0 < to; i0++, t += 6) {
        final i1 = i0 + m, i2 = i1 + m, i3 = i2 + m;
        final c1 = turns[t], s1 = turns[t + 1];
        final c2 = turns[t + 2], s2 = turns[t + 3];
        final c3 = turns[t + 4], s3 = turns[t + 5];
        var x = re[i1], y = im[i1];
        final x1 = x * c1 - y * s1, y1 = x * s1 + y * c1;
        x = re[i2];
        y = im[i2];
        final x2 = x * c2 - y * s2, y2 = x * s2 + y * c2;
        x = re[i3];
        y = im[i3];
        final x3 = x * c3 - y * s3, y3 = x * s3 + y * c3;
        x = re[i0];
        y = im[i0];
        final sx = x + x2, sy = y + y2, dx = x - x2, dy = y - y2;
        final px = x1 + x3, py = y1 + y3, qx = x1 - x3, qy = y1 - y3;
        re[i0] = sx + px;
        im[i0] = sy + py;
        re[i1] = dx + qy;
        im[i1] = dy - qx;
        re[i2] = sx - px;
        im[i2] = sy - py;
        re[i3] = dx - qy;
        im[i3] = dy + qx;
      }
    }
  }

  /// The last pass, for the bins under [bins] and their mirrors alone.
  void _lowest(Float64List turns, int m, int bins) {
    final re = this.re, im = this.im;
    final m2 = 2 * m, m3 = 3 * m;
    for (var k = 1, t = 6; k < bins; k++, t += 6) {
      final c1 = turns[t], s1 = turns[t + 1];
      final c2 = turns[t + 2], s2 = turns[t + 3];
      final c3 = turns[t + 4], s3 = turns[t + 5];
      var x1 = re[k + m], y1 = im[k + m];
      var x2 = re[k + m2], y2 = im[k + m2];
      var x3 = re[k + m3], y3 = im[k + m3];
      re[k] += x1 * c1 - y1 * s1 + (x2 * c2 - y2 * s2) + (x3 * c3 - y3 * s3);
      im[k] += x1 * s1 + y1 * c1 + (x2 * s2 + y2 * c2) + (x3 * s3 + y3 * c3);
      // The mirror turns the other way.
      final j = m - k;
      x1 = re[j + m];
      y1 = im[j + m];
      x2 = re[j + m2];
      y2 = im[j + m2];
      x3 = re[j + m3];
      y3 = im[j + m3];
      re[j + m3] =
          re[j] +
          (x1 * c1 + y1 * s1) +
          (x2 * c2 + y2 * s2) +
          (x3 * c3 + y3 * s3);
      im[j + m3] =
          im[j] +
          (y1 * c1 - x1 * s1) +
          (y2 * c2 - x2 * s2) +
          (y3 * c3 - x3 * s3);
    }
  }
}
