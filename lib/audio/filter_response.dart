import 'dart:math' as math;

// What FFmpeg's linear filters do to each frequency, from their own
// coefficients (libavfilter 9.0): the curves the Effects page draws.
// test/audio/filter_response_test.dart holds them against responses
// measured from FFmpeg itself.

/// A complex value.
typedef Cx = (double re, double im);

Cx _add(Cx a, Cx b) => (a.$1 + b.$1, a.$2 + b.$2);
Cx _mul(Cx a, Cx b) => (a.$1 * b.$1 - a.$2 * b.$2, a.$1 * b.$2 + a.$2 * b.$1);
Cx _scale(Cx a, double k) => (a.$1 * k, a.$2 * k);
Cx _div(Cx a, Cx b) {
  final d = b.$1 * b.$1 + b.$2 * b.$2;
  return ((a.$1 * b.$1 + a.$2 * b.$2) / d, (a.$2 * b.$1 - a.$1 * b.$2) / d);
}

/// z to the minus [n] at the angle [w] (radians a sample).
Cx _z(double w, double n) => (math.cos(w * n), -math.sin(w * n));

double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;

/// The level a complex response has, in dB; [floor] for none.
double cxDb(Cx h, {double floor = -200}) {
  final p = h.$1 * h.$1 + h.$2 * h.$2;
  return p <= 1e-20 ? floor : 10 * math.log(p) / math.ln10;
}

/// A filter's response: complex, at a frequency in Hz.
typedef Response = Cx Function(double hz);

const Cx _one = (1, 0);

/// A second-order section, a0 divided out.
class Section {
  Section(double b0, double b1, double b2, double a0, double a1, double a2)
    : b0 = b0 / a0,
      b1 = b1 / a0,
      b2 = b2 / a0,
      a1 = a1 / a0,
      a2 = a2 / a0;

  double b0, b1, b2;
  final double a1, a2;

  /// The response at [w] radians a sample.
  Cx at(double w) {
    final z1 = _z(w, 1), z2 = _z(w, 2);
    return _div(
      _add((b0, 0), _add(_scale(z1, b1), _scale(z2, b2))),
      _add(_one, _add(_scale(z1, a1), _scale(z2, a2))),
    );
  }
}

/// The filters of af_biquads.c.
enum BiquadKind {
  equalizer,
  bass,
  lowshelf,
  tiltshelf,
  treble,
  highshelf,
  lowpass,
  highpass,
  bandpass,
  bandreject,
  allpass,
}

/// A stage of af_biquads.c: its response at sample rate [fs], or null
/// where the filter passes the audio through (a frequency over half the
/// sample rate, no width).
///
/// [widthType] is FFmpeg's letter: h, k, o, q or s.
Response? biquadResponse(
  BiquadKind kind, {
  required double fs,
  required double frequency,
  double gain = 0,
  required double width,
  String widthType = 'q',
  int poles = 2,
  double mix = 1,
  bool normalize = false,
  bool csg = false,
  bool zeroPhase = false,
  bool zdf = false,
}) {
  final w0 = 2 * math.pi * frequency / fs;
  if (w0 <= 0 || w0 > math.pi || width <= 0) return null;
  final tilt = kind == BiquadKind.tiltshelf;
  final a = math.pow(10, gain / (tilt ? 20 : 40)).toDouble();
  final c = math.cos(w0), s = math.sin(w0);
  final alpha = switch (widthType) {
    'h' => s / (2 * frequency / width),
    'k' => s / (2 * frequency / (width * 1000)),
    'o' => s * _sinh(math.ln2 / 2 * width * w0 / s),
    's' => s / 2 * math.sqrt((a + 1 / a) * (1 / width - 1) + 2),
    _ => s / (2 * width),
  };
  if (alpha.isNaN) return null;
  // bass and treble have a wider beta than the shelves, but for zdf.
  final beta = (kind == BiquadKind.bass || kind == BiquadKind.treble) && !zdf
      ? math.sqrt(2 * a)
      : 2 * math.sqrt(a);
  final ba = beta * alpha;
  final onePole = poles == 1 && !zdf;
  final sec = switch (kind) {
    BiquadKind.equalizer => Section(
      1 + alpha * a,
      -2 * c,
      1 - alpha * a,
      1 + alpha / a,
      -2 * c,
      1 - alpha / a,
    ),
    BiquadKind.bass || BiquadKind.lowshelf || BiquadKind.tiltshelf
        when onePole =>
      _onePoleShelf(w0, gain * (tilt ? 2 : 1), low: true),
    BiquadKind.treble ||
    BiquadKind.highshelf when onePole => _onePoleShelf(w0, gain, low: false),
    BiquadKind.bass || BiquadKind.lowshelf || BiquadKind.tiltshelf => Section(
      a * ((a + 1) - (a - 1) * c + ba),
      2 * a * ((a - 1) - (a + 1) * c),
      a * ((a + 1) - (a - 1) * c - ba),
      (a + 1) + (a - 1) * c + ba,
      -2 * ((a - 1) + (a + 1) * c),
      (a + 1) + (a - 1) * c - ba,
    ),
    BiquadKind.treble || BiquadKind.highshelf => Section(
      a * ((a + 1) + (a - 1) * c + ba),
      -2 * a * ((a - 1) + (a + 1) * c),
      a * ((a + 1) + (a - 1) * c - ba),
      (a + 1) - (a - 1) * c + ba,
      2 * ((a - 1) - (a + 1) * c),
      (a + 1) - (a - 1) * c - ba,
    ),
    BiquadKind.lowpass when onePole => Section(
      1 - math.exp(-w0),
      0,
      0,
      1,
      -math.exp(-w0),
      0,
    ),
    BiquadKind.highpass when onePole => Section(
      (1 + math.exp(-w0)) / 2,
      -(1 + math.exp(-w0)) / 2,
      0,
      1,
      -math.exp(-w0),
      0,
    ),
    BiquadKind.lowpass => Section(
      (1 - c) / 2,
      1 - c,
      (1 - c) / 2,
      1 + alpha,
      -2 * c,
      1 - alpha,
    ),
    BiquadKind.highpass => Section(
      (1 + c) / 2,
      -(1 + c),
      (1 + c) / 2,
      1 + alpha,
      -2 * c,
      1 - alpha,
    ),
    BiquadKind.bandpass => Section(
      csg ? s / 2 : alpha,
      0,
      csg ? -s / 2 : -alpha,
      1 + alpha,
      -2 * c,
      1 - alpha,
    ),
    BiquadKind.bandreject => Section(
      1,
      -2 * c,
      1,
      1 + alpha,
      -2 * c,
      1 - alpha,
    ),
    BiquadKind.allpass => Section(
      1 - alpha,
      -2 * c,
      1 + alpha,
      1 + alpha,
      -2 * c,
      1 - alpha,
    ),
  };
  if (normalize && !zdf) {
    final sum = sec.b0 + sec.b1 + sec.b2;
    if (sum.abs() > 1e-6) {
      final k = (1 + sec.a1 + sec.a2) / sum;
      sec
        ..b0 *= k
        ..b1 *= k
        ..b2 *= k;
    }
  }
  if (tilt) {
    sec
      ..b0 /= a
      ..b1 /= a
      ..b2 /= a;
  }
  return (hz) {
    final h = _add(_scale(sec.at(2 * math.pi * hz / fs), mix), (1 - mix, 0));
    // Forward and backward: the magnitude twice, no phase.
    return zeroPhase ? (h.$1 * h.$1 + h.$2 * h.$2, 0) : h;
  };
}

Section _onePoleShelf(double w0, double gain, {required bool low}) {
  final g = math.pow(10, gain / 20).toDouble();
  final n = (g + 1) / (g - 1);
  final al = g == 1 ? 0.0 : n - n.sign * math.sqrt(n * n - 1);
  final b0 = ((1 + g) + (1 - g) * al) / 2;
  final b1 = ((1 - g) + (1 + g) * al) / 2;
  final r =
      math.sin(w0 / 2 - math.pi / 4) /
      math.sin(w0 / 2 + math.pi / 4) *
      (low ? -1 : 1);
  return low
      ? Section(b0 + r * b1, -b1 - r * b0, 0, 1 + r * al, -r - al, 0)
      : Section(b0 + r * b1, b1 + r * b0, 0, 1 + r * al, r + al, 0);
}

/// Butterworth low or high cut of [order]: asupercut and asubcut. Null
/// from half the sample rate up, where the filter does nothing.
Response? cutResponse({
  required bool high,
  required double fs,
  required double cutoff,
  required int order,
  double level = 1,
}) {
  if (cutoff <= 0 || cutoff >= fs / 2) return null;
  final k = math.tan(math.pi * cutoff / fs);
  final sections = <Section>[
    for (var i = 0; i < order ~/ 2; i++)
      () {
        final q =
            1 /
            (-2 * math.cos(math.pi * (2 * (i + 1) + order - 1) / (2 * order)));
        final a0 = 1 + k / q + k * k;
        final a1 = 2 * (k * k - 1), a2 = 1 - k / q + k * k;
        // asubcut lets the highs through.
        return high
            ? Section(1, -2, 1, a0, a1, a2)
            : Section(k * k, 2 * k * k, k * k, a0, a1, a2);
      }(),
    if (order.isOdd)
      high
          ? Section(1, -1, 0, 1 + k, k - 1, 0)
          : Section(k, k, 0, 1 + k, k - 1, 0),
  ];
  return _chain(sections, fs, level);
}

Response _chain(List<Section> sections, double fs, double level) => (hz) {
  Cx h = (level, 0);
  final w = 2 * math.pi * hz / fs;
  for (final s in sections) {
    h = _mul(h, s.at(w));
  }
  return h;
};

/// asuperpass ([stop] false) and asuperstop: a Butterworth band of
/// [order] around [center].
Response? superBandResponse({
  required bool stop,
  required double fs,
  required double center,
  required double q,
  required int order,
  double level = 1,
}) {
  if (center <= 0 || center >= fs / 2 || q <= 0) return null;
  final t0 = 2 * math.pi * center / fs;
  final de = 2 * math.tan(t0 / (2 * q)) / math.sin(t0);
  final f = order ~/ 2;
  final sections = <Section>[];
  for (var b = 0; b < f; b += 2) {
    final dd = 2 * math.sin((b + 1) * math.pi / (2 * f));
    final aa = (1 + math.pow(de / 2, 2)) / (dd * de / 2);
    final d = math.sqrt(de * dd / (aa + math.sqrt(aa * aa - 1)));
    final bb = dd * (de / 2) / d;
    final ww = bb + math.sqrt(math.max(0, bb * bb - 1));
    final tn = math.tan(t0 / 2);
    for (final th in [2 * math.atan(ww * tn), 2 * math.atan(tn / ww)]) {
      final be = 0.5 * (1 - d / 2 * math.sin(th)) / (1 + d / 2 * math.sin(th));
      final ga = (0.5 + be) * math.cos(th);
      if (stop) {
        final al = 0.5 * (0.5 + be) * (1 - math.cos(th)) / (1 - math.cos(t0));
        sections.add(
          Section(2 * al, -4 * al * math.cos(t0), 2 * al, 1, -2 * ga, 2 * be),
        );
      } else {
        final al =
            0.5 * (0.5 - be) * math.sqrt(1 + math.pow((ww - 1 / ww) / d, 2));
        sections.add(Section(2 * al, 0, -2 * al, 1, -2 * ga, 2 * be));
      }
    }
  }
  // FFmpeg designs the sections in pairs but runs only [f] of them, so
  // with an odd [f] the last pair is halved.
  return _chain(sections.take(f).toList(), fs, level);
}

/// asubboost at the most it gives: the dry sound plus the low-passed one
/// boosted. The filter lowers the boost when it would clip.
Response? subboostResponse({
  required double fs,
  required double cutoff,
  required double slope,
  required double boost,
  required double dry,
  required double wet,
  required double feedback,
  required double decay,
  required double delayMs,
}) {
  if (slope <= 0) return null;
  final w0 = 2 * math.pi * cutoff / fs;
  if (w0 <= 0 || w0 >= math.pi) return null;
  final c = math.cos(w0);
  final alpha = math.sin(w0) / 2 * math.sqrt(2 * (1 / slope - 1) + 2);
  final low = Section(
    (1 - c) / 2,
    1 - c,
    (1 - c) / 2,
    1 + alpha,
    -2 * c,
    1 - alpha,
  );
  final delay = (fs * delayMs / 1000).floorToDouble();
  return (hz) {
    final w = 2 * math.pi * hz / fs;
    final loop = _add(_one, _scale(_z(w, delay), -decay));
    final sub = _scale(_div(low.at(w), loop), boost * feedback);
    return _scale(_add((dry, 0), sub), wet);
  };
}

/// crossfeed: what reaches an ear from its own channel and from the
/// other one.
({Response direct, Response cross}) crossfeedResponse({
  required double fs,
  required double strength,
  required double range,
  required double slope,
  required double levelIn,
  required double levelOut,
  bool zeroPhase = false,
}) {
  final a = math.pow(10, -30 * strength / 40).toDouble();
  final w0 = 2 * math.pi * (1 - range) * 2100 / fs;
  final c = math.cos(w0);
  final alpha = math.sin(w0) / 2 * math.sqrt((a + 1 / a) * (1 / slope - 1) + 2);
  final ba = 2 * math.sqrt(a) * alpha;
  final side = Section(
    a * ((a + 1) - (a - 1) * c + ba),
    2 * a * ((a - 1) - (a + 1) * c),
    a * ((a + 1) - (a - 1) * c - ba),
    (a + 1) + (a - 1) * c + ba,
    -2 * ((a - 1) + (a + 1) * c),
    (a + 1) + (a - 1) * c - ba,
  );
  final level = levelIn * levelOut;
  Cx s(double hz) {
    final h = side.at(2 * math.pi * hz / fs);
    return zeroPhase ? (h.$1 * h.$1 + h.$2 * h.$2, 0) : h;
  }

  return (
    direct: (hz) => _scale(_add(_one, s(hz)), level / 2),
    cross: (hz) => _scale(_add(_one, _scale(s(hz), -1)), level / 2),
  );
}

/// crystalizer at intensity [i], short of clipping: a lift of the highs,
/// or a low-pass below 0.
Response crystalizerResponse({required double fs, required double i}) => (hz) {
  final z1 = _z(2 * math.pi * hz / fs, 1);
  if (i >= 0) return _add((1 + i, 0), _scale(z1, -i));
  return _div(_one, _add((1 - i, 0), _scale(z1, i)));
};

/// The upper edges of superequalizer's bands, in Hz; the 18th band is all
/// above the last.
const List<double> kSuperequalizerEdges = [
  65.406392, 92.498606, 130.81278, 184.99721, 261.62557, 369.99442, //
  523.25113, 739.9884, 1046.5023, 1479.9768, 2093.0045, 2959.9536,
  4186.0091, 5919.9072, 8372.0181, 11839.814, 16744.036,
];

/// superequalizer with its 18 [gains] (linear): flat bands that meet in a
/// step some 25 Hz wide.
Response superequalizerResponse({
  required double fs,
  required List<double> gains,
}) {
  final sigma = 5.69 * fs / 48000;
  double step(double x) => 0.5 * (1 + _erf(x / (sigma * math.sqrt2)));
  return (hz) {
    var h = gains[17];
    for (var k = 0; k < 17; k++) {
      final e = kSuperequalizerEdges[k];
      final next = gains[k + 1];
      if (gains[k] == next) continue;
      h += (gains[k] - next) * (step(e - hz) + step(e + hz) - 1);
    }
    return (h, 0);
  };
}

/// Abramowitz and Stegun 7.1.26: within 1.5e-7.
double _erf(double x) {
  final t = 1 / (1 + 0.3275911 * x.abs());
  final y =
      1 -
      t *
          (0.254829592 +
              t *
                  (-0.284496736 +
                      t *
                          (1.421413741 +
                              t * (-1.453152027 + t * 1.061405429)))) *
          math.exp(-x * x);
  return x < 0 ? -y : y;
}

/// The shapes of an anequalizer band, in the order of its `t` option.
enum AneqShape { butterworth, chebyshev1, chebyshev2 }

/// The dB of one band of anequalizer at [hz]: 4th order, [width] in Hz.
double Function(double hz) aneqBandDb({
  required double fs,
  required double frequency,
  required double width,
  required double gain,
  AneqShape shape = AneqShape.butterworth,
}) {
  if (gain == 0 || frequency <= 0 || frequency >= fs / 2 || width <= 0) {
    return (_) => 0;
  }
  final gb = switch (shape) {
    AneqShape.butterworth =>
      gain <= -6
          ? gain + 3
          : gain >= 6
          ? gain - 3
          : gain * 0.5,
    AneqShape.chebyshev1 =>
      gain <= -6
          ? gain + 1
          : gain >= 6
          ? gain - 1
          : gain * 0.9,
    AneqShape.chebyshev2 =>
      gain <= -6
          ? -3.0
          : gain >= 6
          ? 3.0
          : gain * 0.3,
  };
  final wb = 2 * math.pi * width / fs, w0 = 2 * math.pi * frequency / fs;
  final g2 = math.pow(10, gain / 10).toDouble();
  final gb2 = math.pow(10, gb / 10).toDouble();
  // How far [hz] is from the centre, 1 at the band's edges.
  double at(double hz) {
    final w = 2 * math.pi * hz / fs;
    final s = math.sin(w);
    if (s.abs() < 1e-12) return double.infinity;
    return ((math.cos(w0) - math.cos(w)) / s / math.tan(wb / 2)).abs();
  }

  // The shape's rise over the band, squared: x^8 or the 4th Chebyshev.
  double t4(double x) => 8 * x * x * x * x - 8 * x * x + 1;
  return (hz) {
    final x = at(hz);
    if (x == double.infinity) return 0;
    final double h2;
    switch (shape) {
      case AneqShape.butterworth || AneqShape.chebyshev1:
        final e2 = (g2 - gb2) / (gb2 - 1);
        final f = shape == AneqShape.butterworth ? x * x * x * x : t4(x);
        h2 = (g2 + e2 * f * f) / (1 + e2 * f * f);
      case AneqShape.chebyshev2:
        final e2 = (g2 - gb2) / (gb2 - 1);
        final f = x < 1e-9 ? double.infinity : t4(1 / x);
        if (f == double.infinity) return gain;
        h2 = (e2 + g2 * f * f) / (e2 + f * f);
    }
    return h2 <= 0 ? -200 : 10 * math.log(h2) / math.ln10;
  };
}

/// atilt: a slope across [width] Hz from [freq], by [order] sections.
Response? tiltResponse({
  required double fs,
  required double freq,
  required double slope,
  required double width,
  required int order,
  double level = 1,
}) {
  if (freq <= 0 || freq >= fs / 2 || order < 2) return null;
  final r = math.pow((freq + width) / freq, 1 / (order - 1)).toDouble();
  final t = 1 / fs, w1 = 2 * math.pi * freq;
  double warp(double w) => w1 * math.tan(w * t / 2) / math.tan(w1 * t / 2);
  final k = 1 / math.tan(t / 2);
  final sections = [
    for (var i = 0; i < order; i++)
      () {
        final b0 = warp(w1 * math.pow(r, i - slope));
        final a0 = warp(w1 * math.pow(r, i));
        final d = a0 + k, g = a0 / b0;
        return Section(
          g * (b0 + k) / d,
          g * (b0 - k) / d,
          0,
          1,
          (a0 - k) / d,
          0,
        );
      }(),
  ];
  return _chain(sections, fs, level);
}

/// aphaser's feedback comb with its delay at [delayMs].
Response phaserResponse({
  required double fs,
  required double inGain,
  required double outGain,
  required double delayMs,
  required double decay,
}) => (hz) {
  final d = math.max(1.0, delayMs * fs / 1000);
  final den = _add(_one, _scale(_z(2 * math.pi * hz / fs, d), -decay));
  return _div((inGain * outGain, 0), den);
};

/// flanger with its delay at [delayMs]; [width] and [regen] in percent.
Response flangerResponse({
  required double fs,
  required double delayMs,
  required double regen,
  required double width,
}) => (hz) {
  final w = width / 100, fb = regen / 100;
  final dry = 1 / (1 + w), wet = w / (1 + w) * (1 - fb.abs());
  final z = _z(2 * math.pi * hz / fs, delayMs * fs / 1000);
  return _add((dry, 0), _div(_scale(z, wet), _add(_one, _scale(z, -fb))));
};

/// biquad with its raw coefficients.
Response? rawBiquadResponse({
  required double fs,
  required List<double> b,
  required List<double> a,
  double mix = 1,
  bool normalize = false,
}) {
  if (a[0] == 0) return null;
  final sec = Section(b[0], b[1], b[2], a[0], a[1], a[2]);
  if (normalize) {
    final sum = sec.b0 + sec.b1 + sec.b2;
    if (sum.abs() > 1e-6) {
      final k = (1 + sec.a1 + sec.a2) / sum;
      sec
        ..b0 *= k
        ..b1 *= k
        ..b2 *= k;
    }
  }
  return (hz) => _add(_scale(sec.at(2 * math.pi * hz / fs), mix), (1 - mix, 0));
}

/// The curves of aemphasis, by FFmpeg's names.
Response? emphasisResponse({
  required String type,
  required bool production,
  required double fs,
  double level = 1,
}) {
  final t = 1 / fs;
  final shelf = switch (type) {
    '50kf' => (50e-6, 4750.0),
    '75kf' => (75e-6, 3269.0),
    _ => null,
  };
  if (shelf case (final tau, final div)) {
    final f = 1 / (2 * math.pi * tau), nyq = fs / 2;
    final gain = math.sqrt(1 + nyq * nyq / (f * f));
    final corner = f * math.sqrt(gain - 1);
    final q = math.pow(fs / div + 19.5, -0.25).toDouble();
    return biquadResponse(
      BiquadKind.highshelf,
      fs: fs,
      frequency: corner,
      gain: 20 * math.log(production ? gain : 1 / gain) / math.ln10,
      width: q,
    ).let((h) => h == null ? null : (hz) => _scale(h(hz), level));
  }
  double us(double tau) => 1 / (2 * math.pi * tau * 1e-6);
  final (double, double, double)? c = switch (type) {
    'col' => (100, 500, 1590),
    'emi' => (70, 500, 2500),
    'bsi' => (50, 353, 3180),
    'riaa' => (us(3180), us(318), us(75)),
    'cd' => (us(50), us(15), us(0.1)),
    '50fm' => (us(50), us(50 / 20), us(50 / 50)),
    '75fm' => (us(75), us(75 / 20), us(75 / 50)),
    _ => null,
  };
  if (c == null) return null;
  final i = c.$1 * 2 * math.pi, j = c.$2 * 2 * math.pi, k = c.$3 * 2 * math.pi;
  final num = [2 * t + j * t * t, 2 * j * t * t, -2 * t + j * t * t];
  final den = [
    4 + 2 * i * t + 2 * k * t + i * k * t * t,
    -8 + 2 * i * k * t * t,
    4 - 2 * i * t - 2 * k * t + i * k * t * t,
  ];
  final n = production ? den : num, d = production ? num : den;
  final sec = Section(n[0], n[1], n[2], d[0], d[1], d[2]);
  final at1k = sec.at(2 * math.pi * 1000 * t);
  final g = 1 / math.sqrt(at1k.$1 * at1k.$1 + at1k.$2 * at1k.$2);
  final low = biquadResponse(
    BiquadKind.lowpass,
    fs: fs,
    frequency: math.min(0.45 * fs, 21000),
    width: 0.707,
  )!;
  return (hz) => _scale(_mul(sec.at(2 * math.pi * hz * t), low(hz)), g * level);
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// firequalizer's gain in dB at [hz] through its [entries] (Hz, dB,
/// sorted): straight in Hz between them, flat past the ends.
double firEntriesDb(List<(double, double)> entries, double hz) {
  if (entries.isEmpty) return 0;
  if (hz <= entries.first.$1) return entries.first.$2;
  for (var i = 1; i < entries.length; i++) {
    final (x1, y1) = entries[i];
    if (hz > x1) continue;
    final (x0, y0) = entries[i - 1];
    return x1 == x0 ? y1 : y0 + (y1 - y0) * (hz - x0) / (x1 - x0);
  }
  return entries.last.$2;
}

/// adynamicequalizer holding a gain of [amount] dB (its own figure: a
/// bell moves twice as much), below 0 for a cut. [shape] is FFmpeg's
/// name: bell, lowshelf or highshelf.
Response? dynamicEqResponse({
  required String shape,
  required double fs,
  required double frequency,
  required double q,
  required double amount,
}) {
  if (frequency <= 0 || frequency >= fs / 2 || q <= 0) return null;
  final a = math.pow(10, amount / 20).toDouble();
  var g = math.tan(math.pi * frequency / fs);
  var k = 1 / q;
  final double m0, m1, m2;
  switch (shape) {
    case 'lowshelf':
      g /= math.sqrt(a);
      (m0, m1, m2) = (1, k * (a - 1), a * a - 1);
    case 'highshelf':
      g *= math.sqrt(a);
      (m0, m1, m2) = (a * a, k * (1 - a) * a, 1 - a * a);
    default:
      k /= a;
      (m0, m1, m2) = (1, k * (a * a - 1), 0);
  }
  return (hz) {
    final Cx s = (0, math.tan(math.pi * hz / fs) / g);
    final den = _add(_add(_mul(s, s), _scale(s, k)), _one);
    return _add((m0, 0), _div(_add(_scale(s, m1), (m2, 0)), den));
  };
}
