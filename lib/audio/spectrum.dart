import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'pair_transform.dart';
import 'pcm_joiner.dart';

/// The floor and the ceiling the spectrum starts with, in dBFS: up to
/// full scale, so nothing loud is cut off the top.
const double kSpectrumFloorDb = -90;
const double kSpectrumCeilingDb = 0;

/// How often to read the output's tap at [rate] Hz. It holds the latest 4096
/// samples and moves on by a block of the output at a time, commonly 21.3 ms:
/// read this often, two readings share samples and none goes by unread, up to
/// 96 kHz. Above it a block can be all the tap holds, and it is read as often
/// as the engine allows.
Duration tapInterval(int rate) {
  const block = 1024 / 48000;
  if (rate <= 48000) return const Duration(milliseconds: 33);
  final spare = (4096 / rate - block) * 1000;
  return Duration(milliseconds: (spare * 0.76).floor().clamp(8, 33));
}

/// Which part of the stereo picture a spectrum shows.
enum SpectrumChannels {
  /// At each frequency, the louder of the channels: nothing cancels out.
  all('All'),
  left('Left'),
  right('Right'),

  /// What the two sides share, (L + R) / 2.
  mid('Mid'),

  /// What sets them apart, (L − R) / 2.
  side('Side');

  const SpectrumChannels(this.label);
  final String label;
}

/// How finely a spectrum is drawn.
enum SpectrumDetail {
  /// A level for each point across.
  full('Full', 0),
  twelfth('1/12 oct', 12),
  sixth('1/6 oct', 6),
  third('1/3 oct', 3);

  const SpectrumDetail(this.label, this.perOctave);
  final String label;
  final int perOctave;
}

/// What a spectrum shows, beyond the engine's own [SpectrumSettings].
class SpectrumView {
  const SpectrumView({
    this.channels = SpectrumChannels.all,
    this.detail = SpectrumDetail.full,
  });

  final SpectrumChannels channels;
  final SpectrumDetail detail;

  SpectrumView copyWith({SpectrumChannels? channels, SpectrumDetail? detail}) =>
      SpectrumView(
        channels: channels ?? this.channels,
        detail: detail ?? this.detail,
      );

  @override
  bool operator ==(Object other) =>
      other is SpectrumView &&
      other.channels == channels &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(channels, detail);
}

/// How much a spectrum is tilted, in dB for each octave above 1 kHz (and
/// down below it): music falls towards the highs, and a tilt lays it
/// level. 0 is the true levels.
enum SpectrumTilt {
  none(0, '0'),
  three(3, '3'),
  fourHalf(4.5, '4.5');

  const SpectrumTilt(this.perOctave, this.label);
  final double perOctave;
  final String label;

  /// In words: 4.5 dB/oct.
  String get words => '$label dB/oct';

  /// What it adds at [hz], in dB.
  double at(double hz) =>
      perOctave == 0 ? 0 : perOctave * math.log(hz / 1000) / math.ln2;
}

/// The highest level at each point of a spectrum, in dBFS and with no
/// tilt, until it is cleared.
class SpectrumHold {
  Float64List? _db;

  /// Null while nothing is held.
  Float64List? get db => _db;

  void take(Float64List levels) {
    final held = _db;
    if (held == null || held.length != levels.length) {
      _db = Float64List.fromList(levels);
      return;
    }
    for (var i = 0; i < held.length; i++) {
      if (levels[i] > held[i]) held[i] = levels[i];
    }
  }

  void clear() => _db = null;
}

/// The spectrum the app draws, computed from the samples themselves.
///
/// * Each channel has its own transform: a sound on one side reads its
///   own level, and one in antiphase does not vanish as it would in a
///   mono mix.
/// * The window grows an octave at a time below 1 kHz, up to 16384
///   samples (at 44.1 and 48 kHz) under 250 Hz, so close bass notes stay
///   apart while the highs keep the quick window of
///   [SpectrumSettings.fftSize]. The long windows run on halved rates, so
///   they cost no more than the short one.
/// * The transform is padded to twice its length and read between its
///   bins: a steady tone reads its level to a tenth of a dB wherever it
///   falls.
///
/// A level is a share of the range of the settings, 0 (its floor) to 1
/// (its ceiling), log-spaced from `bandLowHz` to `bandHighHz`; level i of
/// n is centred on (i + 0.5) / n. Above half the sample rate there is
/// nothing.
class SpectrumAnalyzer {
  SpectrumAnalyzer(
    this._settings, {
    this.view = const SpectrumView(),
    this.points = 1024,
    this.tilt = SpectrumTilt.none,
    this.linearRows = 0,
  });

  final SpectrumSettings _settings;
  final SpectrumView view;

  /// How many levels the full detail has.
  final int points;

  /// Added to the levels before they are cut to the range.
  final SpectrumTilt tilt;

  /// How many evenly spaced levels [linearDb] has; none by default.
  final int linearRows;

  /// The levels of the last reading in dBFS, neither smoothed, tilted nor
  /// cut, [points] of them; minus infinity where there is nothing.
  Float64List get rawDb => _raw;
  Float64List _raw = Float64List(0);

  /// The same at [linearRows] frequencies evenly spaced.
  Float64List get linearDb => _linear;
  Float64List _linear = Float64List(0);

  /// The last reading as [push] gives it but with no tilt and not cut to
  /// the range: under 0 and over 1 it goes on.
  Float32List? get trueLevels => _true;
  Float32List? _true;
  Float32List? _trueShown;

  /// How much sound the last reading covers, in seconds.
  double get covered => _covered;
  double _covered = 0;

  /// How much went by unread before it, in seconds.
  double get missed => _missed;
  double _missed = 0, _missing = 0;

  /// The least audio between two analyses, in seconds: a screen shows no
  /// more, however often frames come.
  static const double _every = 0.02;

  final _joiner = PcmJoiner();
  int _rate = 0, _channels = 0;
  List<_Pair> _pairs = const [];
  late List<_Layer> _layers;

  /// Where the points and the evenly spaced rows read each layer.
  late List<_Reading> _logRead;
  List<_Reading> _evenRead = const [];

  /// What the tilt adds at each point.
  late final _tilts = Float64List.fromList([
    for (var i = 0; i < points; i++) tilt.at(_hz(i + 0.5)),
  ]);

  double _hz(double at) {
    final low = math.max(_settings.bandLowHz, 1.0);
    return low * math.pow(_settings.bandHighHz / low, at / points);
  }

  late Float64List _db;
  late Float64List _tops;
  Float32List? _shown;
  int _pending = 0;

  /// The frequency of the strongest tone in the last reading, finer than
  /// the points; null when nothing stands out.
  double? get loudestHz => _loudest;
  double? _loudest;

  /// Takes the new samples of [f]; the levels when enough came for a new
  /// reading, else null. A new list each time.
  Float32List? push(PcmFrame f) {
    if (f.channels < 1 || f.sampleRate < 1 || f.samples.isEmpty) return null;
    if (f.sampleRate != _rate || f.channels != _channels) _build(f);
    final frames = f.samples.length ~/ f.channels;
    final from = _joiner.firstNew(f);
    if (from >= frames) return null;
    if (_joiner.broke) {
      _missing += math.max(0, _joiner.elapsed - frames / _rate);
    }
    for (final p in _pairs) {
      if (_joiner.broke) p.restart();
      p.push(f.samples, f.channels, from, frames);
    }
    _pending += frames - from;
    if (_pending < _every * _rate) return null;
    final seconds = _pending / _rate;
    _pending = 0;
    return _read(seconds);
  }

  void _build(PcmFrame f) {
    _rate = f.sampleRate;
    _channels = f.channels;
    _shown = _trueShown = _true = null;
    _pending = 0;
    _missing = 0;
    // A high rate is halved to 44.1 or 48 kHz first, while that keeps the
    // highest frequency shown.
    var halvings = 0;
    while (_rate / (2 << halvings) >= 44000 &&
        _settings.bandHighHz <= _Halver.passes * _rate / (2 << halvings)) {
      halvings++;
    }
    final n = _settings.fftSize;
    final base = _rate / (1 << halvings);
    final low = math.max(_settings.bandLowHz, 1.0);
    final centres = [for (var i = 0; i < points; i++) _hz(i + 0.5)];

    // Layer j has a window of n × 2^j, and serves under its crossover,
    // faded over the octave around it.
    var deepest = 0;
    while ((n << (deepest + 1)) <= 16384) {
      deepest++;
    }
    double under(int j, double f) => j == 0
        ? 1
        : j > deepest
        ? 0
        : (math.log(250 * 16384 / (n << j) / f) / math.ln2 + 0.5).clamp(
            0.0,
            1.0,
          );
    List<_Reading> readings(List<double> edges, List<double> centres) => [
      for (var j = 0; j <= deepest; j++)
        _Reading(
          size: n,
          binHz: base / (1 << j) / (2 * n),
          edges: edges,
          centres: centres,
          weights: [
            for (final f in centres)
              f >= _rate / 2 ? 0.0 : under(j, f) - under(j + 1, f),
          ],
        ),
    ];
    _logRead = readings([
      for (var i = 0; i <= points; i++) _hz(i.toDouble()),
    ], centres);
    if (linearRows > 0) {
      double even(double at) =>
          low + (_settings.bandHighHz - low) * at / linearRows;
      _evenRead = readings(
        [for (var i = 0; i <= linearRows; i++) even(i.toDouble())],
        [for (var i = 0; i < linearRows; i++) even(i + 0.5)],
      );
    }
    _layers = [
      for (var j = 0; j <= deepest; j++)
        _Layer([_logRead[j], if (linearRows > 0) _evenRead[j]]),
    ];
    final window = Float64List.fromList(_settings.window.compute(n));
    _pairs = [
      for (
        var c = 0;
        c < (view.channels == SpectrumChannels.all ? _channels : 1);
        c += 2
      )
        _Pair(
          first: c,
          second: c + 1 < _channels ? c + 1 : (_channels == 1 ? 0 : -1),
          halvings: halvings,
          layers: _layers,
          window: window,
          channels: view.channels,
        ),
    ];
    _db = Float64List(points);
    _tops = Float64List(points);
  }

  Float32List _read(double seconds) {
    for (final l in _layers) {
      l.clear();
    }
    for (final p in _pairs) {
      p.finish();
    }
    for (final l in _layers) {
      l.toDb();
    }
    _db.fillRange(0, points, 0);
    _tops.fillRange(0, points, 0);
    for (var j = 0; j < _layers.length; j++) {
      _logRead[j].addTo(_layers[j].level, _db, _tops);
    }
    _covered = seconds;
    _missed = _missing;
    _missing = 0;
    _raw = _levels(_logRead, _db);
    if (linearRows > 0) {
      final even = Float64List(linearRows);
      for (var j = 0; j < _layers.length; j++) {
        _evenRead[j].addTo(_layers[j].level, even);
      }
      _linear = _levels(_evenRead, even);
    }
    final n = _settings.fftSize;
    final base = _logRead.first.binHz * 2 * n;
    // The rise and the fall are per hop of the engine's own analysis.
    final hops = (seconds * base * _settings.overlapFactor / n).clamp(0, 64);
    final rise = 1 - math.pow(1 - _settings.attackSmoothing, hops).toDouble();
    final fall = 1 - math.pow(1 - _settings.releaseSmoothing, hops).toDouble();
    Float32List smooth(Float32List? before, {required bool drawn}) {
      final out = Float32List(points);
      for (var i = 0; i < points; i++) {
        final to = _level(i, _raw[i], drawn: drawn);
        if (before == null) {
          out[i] = to;
        } else {
          final was = before[i];
          out[i] = was + (to > was ? rise : fall) * (to - was);
        }
      }
      return out;
    }

    final shown = _shown = smooth(_shown, drawn: true);
    // The loudest tone is that of the sound, not of the picture.
    final out = _trueShown = smooth(_trueShown, drawn: false);
    var top = 0;
    for (var i = 1; i < points; i++) {
      if (out[i] > out[top]) top = i;
    }
    _loudest = out[top] > 0 && _tops[top] > 0 ? _tops[top] : null;
    _true = _banded(out);
    return _banded(shown);
  }

  /// [db] with nothing where no layer reads: over half the sample rate.
  static Float64List _levels(List<_Reading> layers, Float64List db) {
    final out = Float64List(db.length)
      ..fillRange(0, db.length, double.negativeInfinity);
    for (final l in layers) {
      out.setRange(l.first, l.end, db, l.first);
    }
    return out;
  }

  /// The lowest level a reading tells from silence, in dBFS.
  static const double silence = -140;

  /// [db] at point [i] as a share of the range: as it is [drawn], tilted
  /// and cut to the range, or as it is.
  double _level(int i, double db, {required bool drawn}) {
    final min = _settings.minDb, range = _settings.maxDb - min;
    if (range <= 0) return 0;
    if (!drawn) return ((db > silence ? db : silence) - min) / range;
    final to = (db + _tilts[i] - min) / range;
    return to > 0 ? (to < 1 ? to : 1) : 0;
  }

  /// [db], levels in dBFS as [rawDb] has them, in the form [push] gives
  /// when [drawn], else in that of [trueLevels].
  Float32List shape(Float64List db, {bool drawn = true}) {
    return _banded(
      Float32List.fromList([
        for (var i = 0; i < points; i++) _level(i, db[i], drawn: drawn),
      ]),
    );
  }

  /// [full] by fractions of an octave, each at its strongest level.
  Float32List _banded(Float32List full) {
    final per = view.detail.perOctave;
    if (per == 0) return full;
    final octaves =
        math.log(_settings.bandHighHz / math.max(_settings.bandLowHz, 1.0)) /
        math.ln2;
    final n = (octaves * per).round().clamp(2, points);
    final out = Float32List(n)..fillRange(0, n, double.negativeInfinity);
    for (var i = 0; i < points; i++) {
      final b = i * n ~/ points;
      if (full[i] > out[b]) out[b] = full[i];
    }
    return out;
  }
}

/// Two channels on their way through the layers: one transform reads
/// both, as the real and the imaginary part of one signal.
class _Pair {
  _Pair({
    required this.first,
    required this.second,
    required int halvings,
    required List<_Layer> layers,
    required Float64List window,
    required SpectrumChannels channels,
  }) : _before = [for (var i = 0; i < halvings; i++) _Halver()],
       _between = [for (var j = 1; j < layers.length; j++) _Halver()],
       _windows = [
         for (final l in layers) _Window(l, window: window, channels: channels),
       ];

  /// The channels it reads; [second] is -1 for silence.
  final int first, second;
  final List<_Halver> _before, _between;
  final List<_Window> _windows;
  Float64List _a = Float64List(0), _b = Float64List(0);

  void push(Float32List s, int channels, int from, int to) {
    final n = to - from;
    if (_a.length < n) {
      _a = Float64List(n);
      _b = Float64List(n);
    }
    _read(s, channels, first, from, n, _a);
    if (second >= 0) _read(s, channels, second, from, n, _b);
    var a = _a, b = _b;
    var length = n;
    for (final h in _before) {
      length = h.run(a, b, length);
      a = h.a;
      b = h.b;
    }
    _windows[0].push(a, b, length);
    for (var j = 0; j < _between.length; j++) {
      final h = _between[j];
      length = h.run(a, b, length);
      a = h.a;
      b = h.b;
      _windows[j + 1].push(a, b, length);
    }
  }

  static void _read(
    Float32List s,
    int channels,
    int channel,
    int from,
    int n,
    Float64List into,
  ) {
    for (var i = 0, at = from * channels + channel; i < n; i++) {
      final v = s[at];
      // An unstable filter's NaN would stay in the windows: silence.
      into[i] = v - v == 0 ? v : 0;
      at += channels;
    }
  }

  /// What comes next does not go on from what came.
  void restart() {
    for (final w in _windows) {
      w.restart();
    }
  }

  void finish() {
    for (final w in _windows) {
      w.finish();
    }
  }
}

/// Halves a rate: a half-band filter, 95 dB down where it would fold.
class _Halver {
  /// The highest frequency it keeps whole, as a share of the new rate.
  static const double passes = 0.4535;

  static const _pairs = 33;
  static const _reach = 2 * _pairs - 1;

  static final Float64List _taps = () {
    double bessel(double x) {
      var sum = 1.0, term = 1.0;
      for (var k = 1; k < 40; k++) {
        term *= (x / (2 * k)) * (x / (2 * k));
        sum += term;
      }
      return sum;
    }

    const beta = 9.51;
    final t = Float64List(_pairs);
    var sum = 0.0;
    for (var k = 0; k < _pairs; k++) {
      final n = 2 * k + 1;
      final r = n / (_reach + 1);
      t[k] =
          (k.isEven ? 1 : -1) /
          (math.pi * n) *
          bessel(beta * math.sqrt(1 - r * r)) /
          bessel(beta);
      sum += t[k];
    }
    for (var k = 0; k < _pairs; k++) {
      t[k] *= 0.25 / sum;
    }
    return t;
  }();

  /// The last samples of the block before, then the new ones, of each
  /// channel.
  Float64List _lineA = Float64List(2 * _reach + 4096);
  Float64List _lineB = Float64List(2 * _reach + 4096);

  /// What the last [run] left.
  Float64List a = Float64List(2048), b = Float64List(2048);
  bool _odd = false;

  /// Takes [n] samples of [fromA] and [fromB]; how many it left in [a]
  /// and [b].
  int run(Float64List fromA, Float64List fromB, int n) {
    const kept = 2 * _reach;
    if (_lineA.length < kept + n) {
      _lineA = Float64List(kept + n)..setRange(0, kept, _lineA);
      _lineB = Float64List(kept + n)..setRange(0, kept, _lineB);
      a = Float64List((n >> 1) + 1);
      b = Float64List((n >> 1) + 1);
    }
    final lineA = _lineA..setRange(kept, kept + n, fromA);
    final lineB = _lineB..setRange(kept, kept + n, fromB);
    final toA = a, toB = b, taps = _taps;
    var made = 0;
    for (var i = _odd ? 1 : 0; i < n; i += 2) {
      final c = i + _reach;
      var sumA = 0.5 * lineA[c], sumB = 0.5 * lineB[c];
      for (var k = 0, l = c - 1, r = c + 1; k < _pairs; k++, l -= 2, r += 2) {
        final tap = taps[k];
        sumA += (lineA[l] + lineA[r]) * tap;
        sumB += (lineB[l] + lineB[r]) * tap;
      }
      toA[made] = sumA;
      toB[made++] = sumB;
    }
    if (n.isOdd) _odd = !_odd;
    lineA.setRange(0, kept, lineA, n);
    lineB.setRange(0, kept, lineB, n);
    return made;
  }
}

/// The latest samples of one pair in one layer, and their transform.
class _Window {
  _Window(this.layer, {required Float64List window, required this.channels})
    : _weights = window,
      _a = Float64List(window.length),
      _b = Float64List(window.length),
      _transformer = PairTransform(window.length),
      _hop = window.length ~/ 2 {
    var sum = 0.0;
    for (final w in window) {
      sum += w;
    }
    // A full-scale sine reads 1.
    _gain = 4 / (sum * sum);
  }

  final _Layer layer;
  final SpectrumChannels channels;
  final Float64List _weights;

  /// The two channels, each a ring.
  final Float64List _a, _b;
  final PairTransform _transformer;
  final int _hop;
  late final double _gain;
  int _at = 0, _since = 0;

  /// The transforms since the last reading, the strongest of each bin.
  late final _power = Float64List(layer.bins);
  bool _fresh = false;

  /// How many samples are still to come before the window holds one
  /// stretch of sound. Two stretches in one would read as a click that
  /// nobody heard.
  int _wait = 0;

  /// The samples at the end of the ring that are of one stretch.
  int get _whole => _a.length - math.min(_wait, _a.length);

  /// How many the stretch before had when sound was missed again. At a high
  /// rate the output takes blocks longer than its tap holds, and no stretch
  /// ever fills the window: then each is read at its own length, less finely
  /// but as it is, and nothing stands still.
  late int _usual = _a.length;

  /// The least samples worth a reading.
  static const int _least = 32;

  /// The window over the last [_shortOf] samples alone.
  late final _short = Float64List(_a.length);
  int _shortOf = 0;
  double _shortScale = 1;

  /// The last reading, which stands meanwhile.
  late final _stood = Float64List(_power.length);

  void restart() {
    _usual = _whole;
    _wait = _a.length + _Halver._reach + 1;
  }

  void _shorten(int n) {
    if (n == _shortOf) return;
    _shortOf = n;
    final size = _a.length;
    _short.fillRange(0, size, 0);
    var all = 0.0, sum = 0.0;
    for (var i = 0; i < n; i++) {
      sum += _short[size - n + i] = _weights[(i + 0.5) * size ~/ n];
    }
    for (final w in _weights) {
      all += w;
    }
    _shortScale = all * all / (sum * sum);
  }

  void push(Float64List a, Float64List b, int n) {
    final size = _a.length;
    for (var i = 0; i < n;) {
      // Up to the end of the ring or to the next transform.
      final some = math.min(n - i, math.min(size - _at, _hop - _since));
      _a.setRange(_at, _at + some, a, i);
      _b.setRange(_at, _at + some, b, i);
      i += some;
      _at += some;
      if (_at == size) _at = 0;
      _wait = math.max(0, _wait - some);
      _since += some;
      if (_since == _hop) _transform();
    }
  }

  void finish() {
    if (!_fresh) _transform();
    if (!_fresh && _whole >= math.max(_usual, _least)) {
      // In steps, so that stretches of about one length share a window.
      _shorten(_whole & ~15);
      _measure(_short, _shortScale);
    }
    if (_fresh) {
      _stood.setAll(0, _power);
    } else {
      _power.setAll(0, _stood);
    }
    _fresh = false;
    layer.take(_power, _gain);
    _power.fillRange(0, _power.length, 0);
  }

  void _transform() {
    _since = 0;
    if (_wait == 0) _measure(_weights, 1);
  }

  /// Reads the ring through [window], whose level is [scale] times too low.
  void _measure(Float64List window, double scale) {
    _fresh = true;
    final power = _power, bins = power.length;
    final PairTransform(:re, :im) = _transformer
      ..run(_a, _b, _at, window, bins);
    final all = channels == SpectrumChannels.all;
    // How much of each channel the others hear.
    final (l, r) = switch (channels) {
      SpectrumChannels.all || SpectrumChannels.left => (1.0, 0.0),
      SpectrumChannels.right => (0.0, 1.0),
      SpectrumChannels.mid => (0.5, 0.5),
      SpectrumChannels.side => (0.5, -0.5),
    };
    final quarter = 0.25 * scale;
    for (var k = math.max(layer.from, 1), j = re.length - k; k < bins; k++) {
      final ax = re[k], ay = im[k], bx = re[j], by = im[j];
      j--;
      // Apart again: the even part is the first channel, the odd one the
      // second. Both are twice as large here.
      final lx = ax + bx, ly = ay - by, rx = ay + by, ry = bx - ax;
      double p;
      if (all) {
        p = lx * lx + ly * ly;
        final other = rx * rx + ry * ry;
        if (other > p) p = other;
      } else {
        final x = l * lx + r * rx, y = l * ly + r * ry;
        p = x * x + y * y;
      }
      p *= quarter;
      if (p > power[k]) power[k] = p;
    }
  }
}

/// One window length: the levels of its bins, which all its [_Reading]s
/// share.
class _Layer {
  _Layer(List<_Reading> readings)
    : from = readings.map((r) => r.lowest).reduce(math.min),
      bins = readings.map((r) => r.bins).reduce(math.max);

  /// The bins that are read: [from] and up, under [bins].
  final int from, bins;
  late final _power = Float64List(bins);

  /// The level of each bin in dB, after [toDb].
  late final level = Float64List(bins);

  void clear() => _power.fillRange(0, bins, 0);

  void take(Float64List power, double gain) {
    final into = _power;
    for (var k = from; k < bins; k++) {
      final p = power[k] * gain;
      if (p > into[k]) into[k] = p;
    }
  }

  void toDb() {
    final power = _power, level = this.level;
    const scale = 10 / math.ln10;
    for (var k = from; k < bins; k++) {
      level[k] = scale * math.log(power[k] + 1e-20);
    }
  }
}

/// Which bins of a layer each point of a scale reads, and how much they
/// count there.
class _Reading {
  _Reading({
    required int size,
    required this.binHz,
    required List<double> edges,
    required List<double> centres,
    required List<double> weights,
  }) : _edges = Float64List.fromList([for (final f in edges) f / binHz]),
       _weights = Float64List.fromList(weights) {
    first = math.max(0, weights.indexWhere((w) => w > 0));
    end = weights.lastIndexWhere((w) => w > 0) + 1;
    // Past the last point there are the bins its reading leans on.
    bins = end == 0 ? 0 : math.min(size, _edges[end].ceil() + 4);
    if (bins < 4) {
      lowest = 0;
      return;
    }
    lowest = (_edges[first].floor() - 2).clamp(0, bins - 4);
    for (var i = first; i < end; i++) {
      // The level between two bins, a cubic through the four around.
      final at = centres[i] / binHz;
      final k = at.floor().clamp(1, bins - 3);
      final t = (at - k).clamp(0.0, 1.0);
      _around[i] = k - 1;
      _cubic[4 * i] = t * (-1 + t * (2 - t)) / 2;
      _cubic[4 * i + 1] = 1 + t * t * (3 * t - 5) / 2;
      _cubic[4 * i + 2] = t * (1 + t * (4 - 3 * t)) / 2;
      _cubic[4 * i + 3] = t * t * (t - 1) / 2;
    }
  }

  final double binHz;
  final Float64List _edges, _weights;

  /// The points that read this layer: [first] and up, under [end].
  late final int first, end;

  /// The bins they read: [lowest] and up, under [bins].
  late final int lowest, bins;

  /// The first of the four bins around each point, and how much each of
  /// the four counts.
  late final _around = Int32List(_weights.length);
  late final _cubic = Float64List(4 * _weights.length);

  /// Adds what each point reads of [level] to [out], and notes in [tops]
  /// the exact frequency of the tones that peak there.
  void addTo(Float64List level, Float64List out, [Float64List? tops]) {
    final edges = _edges, around = _around, cubic = _cubic, bins = this.bins;
    if (bins < 4) return;
    var next = 1;
    for (var i = first; i < end; i++) {
      final from = edges[i], to = edges[i + 1];
      final a = around[i], c = 4 * i;
      var v =
          cubic[c] * level[a] +
          cubic[c + 1] * level[a + 1] +
          cubic[c + 2] * level[a + 2] +
          cubic[c + 3] * level[a + 3];
      for (var k = from.ceil(); k <= to && k < bins; k++) {
        if (level[k] > v) v = level[k];
      }
      // A tone between two bins peaks between them: its top belongs to
      // the point that holds its frequency, in each layer the same.
      final least = from.floor() - 1;
      if (next < least) next = least;
      for (; next < bins - 1 && next - 1 <= to; next++) {
        final l = level[next - 1], m = level[next], r = level[next + 1];
        if (m < l || m < r) continue;
        final bend = l - 2 * m + r;
        if (bend >= 0) continue;
        final at = next + (l - r) / (2 * bend);
        if (at < from) continue;
        if (at >= to) break;
        final top = m - (l - r) * (l - r) / (8 * bend);
        if (top > v) {
          v = top;
          tops?[i] = at * binHz;
        }
      }
      out[i] += _weights[i] * v;
    }
  }
}
