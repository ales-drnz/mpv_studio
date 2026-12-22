import 'dart:math' as math;

// The gain computers of FFmpeg's dynamics filters (libavfilter 9.0): the
// level that comes out for a steady level going in, all in dB. A level is
// what the filter's detector reads: the RMS or the peak it is set to.
// test/audio/dynamics_test.dart holds them against FFmpeg itself.

double _db(double v) => 20 * math.log(v) / math.ln10;
double _lin(double db) => math.pow(10, db / 20).toDouble();

/// The gain of acompressor's bend at the detector's [level] (after the
/// input gain): 0 or below downward, 0 or above [upward]. [knee] is the
/// knee's width.
double compressorBendDb(
  double level, {
  required double threshold,
  required double ratio,
  required double knee,
  bool upward = false,
}) {
  final d = upward ? threshold - level : level - threshold;
  final slope = 1 - 1 / ratio;
  final double g;
  if (d <= -knee / 2) {
    g = 0;
  } else if (d < knee / 2) {
    g = slope * math.pow(d + knee / 2, 2) / (2 * knee);
  } else {
    g = slope * d;
  }
  return upward ? g : -g;
}

/// What acompressor puts out for [input]: its bend, [makeup] and the dry
/// share left by [mix], after [levelIn].
double compressorDb(
  double input, {
  required double threshold,
  required double ratio,
  required double knee,
  double makeup = 0,
  double levelIn = 0,
  double mix = 1,
  bool upward = false,
}) {
  final level = input + levelIn;
  final bend = compressorBendDb(
    level,
    threshold: threshold,
    ratio: ratio,
    knee: knee,
    upward: upward,
  );
  return level + _db(_lin(bend + makeup) * mix + 1 - mix);
}

double _hermite(
  double x,
  double x0,
  double x1,
  double p0,
  double p1,
  double m0,
  double m1,
) {
  final w = x1 - x0, t = (x - x0) / w;
  m0 *= w;
  m1 *= w;
  return (2 * p0 + m0 - 2 * p1 + m1) * t * t * t +
      (-3 * p0 - 2 * m0 + 3 * p1 - m1) * t * t +
      m0 * t +
      p0;
}

/// What agate puts out for [input]. In [rms] mode the filter works on
/// the square of the level and puts the gain it finds on the level
/// itself: its slope is twice the ratio's.
double gateDb(
  double input, {
  required double threshold,
  required double ratio,
  required double knee,
  required double range,
  double makeup = 0,
  double levelIn = 0,
  bool rms = true,
  bool upward = false,
}) {
  final n = rms ? 2.0 : 1.0;
  final k = math.ln10 / 20;
  // Natural logs, as the filter has them.
  final l = (input + levelIn) * k * n;
  final th = threshold * k * n;
  final half = knee * k / 2;
  final top = th + half, foot = th - half;
  var gain = 0.0;
  if (upward ? l > foot : l < top) {
    var o = (l - th) * ratio + th;
    if (upward && l < top) {
      o = _hermite(l, top, foot, (top - th) * ratio + th, foot, ratio, 1);
    } else if (!upward && l > foot) {
      o = _hermite(l, foot, top, (foot - th) * ratio + th, top, ratio, 1);
    }
    gain = math.max(range, (o - l) / k);
  }
  return input + levelIn + gain + makeup;
}

/// What alimiter puts out for [input]: flat from [limit] up, then raised
/// to full scale by the auto [level], then the output gain.
double limiterDb(
  double input, {
  required double limit,
  required bool level,
  double levelIn = 0,
  double levelOut = 0,
}) => math.min(input + levelIn, limit) + (level ? -limit : 0) + levelOut;

/// The transfer curve of compand's [points] (dB in, dB out): straight
/// between them, rounded at each by [softKnee] dB, then [gain].
class CompandCurve {
  CompandCurve(
    List<(double, double)> points, {
    double softKnee = 0.01,
    double gain = 0,
  }) {
    final sorted = [...points]..sort((a, b) => a.$1.compareTo(b.$1));
    // The gain at each input, as the filter works it out.
    final p = [for (final (x, y) in sorted) (x, y - x)];
    if (p.isEmpty || p.last.$1 != 0) p.add((0, 0));
    p.insert(0, (p.first.$1 - 2 * softKnee, p.first.$2));
    for (var i = 1; i < p.length - 1;) {
      final (ax, ay) = p[i - 1];
      final (bx, by) = p[i];
      final (cx, cy) = p[i + 1];
      if (((by - ay) * (cx - bx) - (cy - by) * (bx - ax)).abs() < 1e-9) {
        p.removeAt(i);
      } else {
        i++;
      }
    }
    _points = [for (final (x, y) in p) (x, y + gain)];
    for (var i = 1; i < _points.length - 1; i++) {
      _joints.add(_Joint(_points[i - 1], _points[i], _points[i + 1], softKnee));
    }
  }

  late final List<(double, double)> _points;
  final _joints = <_Joint>[];

  double out(double input) {
    final first = _points.first;
    if (input <= first.$1) return input + first.$2;
    for (final j in _joints) {
      if (input >= j.x1 && input <= j.x2) return input + j.gain(input);
    }
    for (var i = 1; i < _points.length; i++) {
      final (bx, by) = _points[i];
      if (input <= bx || i == _points.length - 1) {
        final (ax, ay) = _points[i - 1];
        if (bx == ax) return input + by;
        return input + ay + (by - ay) * (input - ax) / (bx - ax);
      }
    }
    return input + _points.last.$2;
  }
}

class _Joint {
  _Joint(
    (double, double) a,
    (double, double) b,
    (double, double) c,
    double radius,
  ) {
    (double, double) towards((double, double) to, double most) {
      final dx = to.$1 - b.$1, dy = to.$2 - b.$2;
      final len = math.sqrt(dx * dx + dy * dy);
      final r = math.min(radius, len * most);
      return (b.$1 + dx / len * r, b.$2 + dy / len * r);
    }

    final p1 = towards(a, 1), p2 = towards(c, 0.5);
    final cx = (p1.$1 + b.$1 + p2.$1) / 3, cy = (p1.$2 + b.$2 + p2.$2) / 3;
    x1 = p1.$1;
    x2 = p2.$1;
    _y1 = p1.$2;
    final in1 = cx - x1, out1 = cy - _y1;
    final in2 = x2 - x1, out2 = p2.$2 - _y1;
    _a = (out2 / in2 - out1 / in1) / (in2 - in1);
    _b = out1 / in1 - _a * in1;
  }

  late final double x1, x2, _y1, _a, _b;

  double gain(double x) {
    final u = x - x1;
    return _y1 + u * (_a * u + _b);
  }
}

/// The shapes of asoftclip, by FFmpeg's names.
double softClip(
  double x, {
  required String type,
  required double threshold,
  required double output,
  required double param,
}) {
  final u = x / threshold;
  final double y;
  switch (type) {
    case 'tanh':
      final e = math.exp(2 * u * param);
      y = e.isFinite ? (e - 1) / (e + 1) : 1;
    case 'atan':
      y = 2 / math.pi * math.atan(u * param);
    case 'cubic':
      y = u.abs() >= 1.5 ? u.sign : u - 0.1481 * u * u * u;
    case 'exp':
      y = 2 / (1 + math.exp(-2 * u)) - 1;
    case 'alg':
      y = u / math.sqrt(param + u * u);
    case 'quintic':
      y = u.abs() >= 1.25 ? u.sign : u - 0.08192 * math.pow(u, 5);
    case 'sin':
      y = u.abs() >= math.pi / 2 ? u.sign : math.sin(u);
    case 'erf':
      const c = 2 / 1.7724538509055159;
      // The filter's own series is cut short; this is the function.
      var term = u, sum = u;
      if (u.abs() > 3) return u.sign * threshold * output;
      for (var i = 1; i < 60; i++) {
        term *= -u * u / i;
        sum += term / (2 * i + 1);
      }
      y = c * sum;
    default: // hard
      y = u.clamp(-1.0, 1.0);
  }
  return y * threshold * output;
}
