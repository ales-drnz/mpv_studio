import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fftea/fftea.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'pcm_joiner.dart';

/// The floor and the ceiling the spectrum starts with, in dBFS: up to
/// full scale, so nothing loud is cut off the top.
const double kSpectrumFloorDb = -90;
const double kSpectrumCeilingDb = 0;

/// How often to read the output's tap at [rate] Hz so that no sample goes
/// by unread: it holds the latest 4096. The engine takes 8 ms at least,
/// enough up to 384 kHz.
Duration tapInterval(int rate) => Duration(
  milliseconds: rate <= 96000
      ? 33
      : (4096 * 1000 * 0.76 / rate).floor().clamp(8, 33),
);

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

  /// The least audio between two analyses, in seconds: a screen shows no
  /// more, however often frames come.
  static const double _every = 0.02;

  final _joiner = PcmJoiner();
  int _rate = 0, _channels = 0;
  List<_Pair> _pairs = const [];
  late List<_Layer> _layers;
  List<_Layer> _evenly = const [];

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
    List<_Layer> layers(List<double> edges, List<double> centres) => [
      for (var j = 0; j <= deepest; j++)
        _Layer(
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
    _layers = layers([
      for (var i = 0; i <= points; i++) _hz(i.toDouble()),
    ], centres);
    if (linearRows > 0) {
      double even(double at) =>
          low + (_settings.bandHighHz - low) * at / linearRows;
      _evenly = layers(
        [for (var i = 0; i <= linearRows; i++) even(i.toDouble())],
        [for (var i = 0; i < linearRows; i++) even(i + 0.5)],
      );
    }
    final window = _settings.window.compute(n);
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
          evenly: _evenly,
          window: window,
          channels: view.channels,
        ),
    ];
    _db = Float64List(points);
    _tops = Float64List(points);
  }

  Float32List _read(double seconds) {
    for (final l in _layers.followedBy(_evenly)) {
      l.clear();
    }
    for (final p in _pairs) {
      p.finish();
    }
    _db.fillRange(0, points, 0);
    _tops.fillRange(0, points, 0);
    for (final l in _layers) {
      l.addTo(_db, _tops);
    }
    _covered = seconds;
    _raw = _levels(_layers, _db);
    if (linearRows > 0) {
      final even = Float64List(linearRows);
      for (final l in _evenly) {
        l.addTo(even);
      }
      _linear = _levels(_evenly, even);
    }
    final n = _settings.fftSize;
    final base = _layers.first.binHz * 2 * n;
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
  static Float64List _levels(List<_Layer> layers, Float64List db) =>
      Float64List.fromList([
        for (var i = 0; i < db.length; i++)
          layers.any((l) => l.weights[i] > 0) ? db[i] : double.negativeInfinity,
      ]);

  /// The lowest level a reading tells from silence, in dBFS.
  static const double silence = -140;

  /// [db] at point [i] as a share of the range: as it is [drawn], tilted
  /// and cut to the range, or as it is.
  double _level(int i, double db, {required bool drawn}) {
    final min = _settings.minDb, range = _settings.maxDb - min;
    if (range <= 0) return 0;
    return drawn
        ? ((db + _tilts[i] - min) / range).clamp(0.0, 1.0)
        : (math.max(db, silence) - min) / range;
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
    required this.layers,
    required List<_Layer> evenly,
    required Float32List window,
    required SpectrumChannels channels,
  }) : _before = [for (var i = 0; i < halvings; i++) _Halver()],
       _between = [for (var j = 1; j < layers.length; j++) _Halver()],
       _windows = [
         for (final (j, l) in layers.indexed)
           _Window(
             l,
             evenly.isEmpty ? null : evenly[j],
             window: window,
             channels: channels,
           ),
       ];

  /// The channels it reads; [second] is -1 for silence.
  final int first, second;
  final List<_Layer> layers;
  final List<_Halver> _before, _between;
  final List<_Window> _windows;
  Float64x2List _input = Float64x2List(0);

  void push(Float32List s, int channels, int from, int to) {
    final n = to - from;
    if (_input.length < n) _input = Float64x2List(n);
    double read(int i, int c) {
      if (c < 0) return 0;
      final v = s[i * channels + c];
      // An unstable filter's NaN would stay in the windows: silence.
      return v.isFinite ? v : 0;
    }

    for (var i = 0; i < n; i++) {
      _input[i] = Float64x2(read(from + i, first), read(from + i, second));
    }
    var block = _input;
    var length = n;
    for (final h in _before) {
      length = h.run(block, length);
      block = h.out;
    }
    _windows[0].push(block, length);
    for (final (j, h) in _between.indexed) {
      length = h.run(block, length);
      block = h.out;
      _windows[j + 1].push(block, length);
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

  /// The last samples of the block before, then the new ones.
  Float64x2List _line = Float64x2List(2 * _reach + 4096);
  Float64x2List out = Float64x2List(2048);
  bool _odd = false;

  /// Takes [n] samples of [block]; how many it left in [out].
  int run(Float64x2List block, int n) {
    const kept = 2 * _reach;
    if (_line.length < kept + n) {
      _line = Float64x2List(kept + n)..setRange(0, kept, _line);
      out = Float64x2List((n >> 1) + 1);
    }
    final line = _line, taps = _taps;
    line.setRange(kept, kept + n, block);
    var made = 0;
    for (var i = _odd ? 1 : 0; i < n; i += 2) {
      final c = i + _reach;
      var sum = line[c].scale(0.5);
      for (var k = 0, d = 1; k < _pairs; k++, d += 2) {
        sum += (line[c - d] + line[c + d]).scale(taps[k]);
      }
      out[made++] = sum;
    }
    if (n.isOdd) _odd = !_odd;
    for (var i = 0; i < kept; i++) {
      line[i] = line[n + i];
    }
    return made;
  }
}

/// The latest samples of one pair in one layer, and their transform.
class _Window {
  _Window(
    this.layer,
    this.even, {
    required Float32List window,
    required this.channels,
  }) : _weights = window,
       _ring = Float64x2List(window.length),
       _buffer = Float64x2List(2 * window.length),
       _fft = FFT(2 * window.length),
       _hop = window.length ~/ 2 {
    var sum = 0.0;
    for (final w in window) {
      sum += w;
    }
    // A full-scale sine reads 1.
    _gain = 4 / (sum * sum);
  }

  final _Layer layer;

  /// The same window read at evenly spaced frequencies.
  final _Layer? even;
  final SpectrumChannels channels;
  final Float32List _weights;
  final Float64x2List _ring, _buffer;
  final FFT _fft;
  final int _hop;
  late final double _gain;
  int _at = 0, _since = 0;

  /// The transforms since the last reading, the strongest of each bin.
  late final _power = Float64List(math.max(layer.bins, even?.bins ?? 0));
  bool _fresh = false;

  /// How many samples are still to come before the window holds one
  /// stretch of sound. Two stretches in one would read as a click that
  /// nobody heard.
  int _wait = 0;

  /// The last whole reading, which stands meanwhile.
  late final _stood = Float64List(_power.length);

  void restart() => _wait = _ring.length + _Halver._reach + 1;

  void push(Float64x2List block, int n) {
    for (var i = 0; i < n; i++) {
      _ring[_at] = block[i];
      if (++_at == _ring.length) _at = 0;
      if (_wait > 0) _wait--;
      if (++_since == _hop) _transform();
    }
  }

  void finish() {
    if (!_fresh) _transform();
    if (_fresh) {
      _stood.setAll(0, _power);
    } else {
      _power.setAll(0, _stood);
    }
    _fresh = false;
    layer.take(_power, _gain);
    even?.take(_power, _gain);
    _power.fillRange(0, _power.length, 0);
  }

  void _transform() {
    _since = 0;
    if (_wait > 0) return;
    _fresh = true;
    final n = _ring.length;
    for (var i = 0, r = _at; i < n; i++) {
      _buffer[i] = _ring[r].scale(_weights[i]);
      if (++r == n) r = 0;
    }
    _buffer.fillRange(n, 2 * n, Float64x2.zero());
    _fft.inPlaceFft(_buffer);
    for (var k = 1; k < _power.length; k++) {
      final a = _buffer[k], b = _buffer[2 * n - k];
      // Apart again: the even part is the first channel, the odd one the
      // second.
      final lx = (a.x + b.x) / 2, ly = (a.y - b.y) / 2;
      final rx = (a.y + b.y) / 2, ry = (b.x - a.x) / 2;
      double square(double x, double y) => x * x + y * y;
      final p = switch (channels) {
        SpectrumChannels.all => math.max(square(lx, ly), square(rx, ry)),
        SpectrumChannels.left => square(lx, ly),
        SpectrumChannels.right => square(rx, ry),
        SpectrumChannels.mid => square((lx + rx) / 2, (ly + ry) / 2),
        SpectrumChannels.side => square((lx - rx) / 2, (ly - ry) / 2),
      };
      if (p > _power[k]) _power[k] = p;
    }
  }
}

/// One window length: which bins each point reads, and how much it
/// counts there.
class _Layer {
  _Layer({
    required int size,
    required this.binHz,
    required List<double> edges,
    required List<double> centres,
    required this.weights,
  }) : _edges = Float64List.fromList([for (final f in edges) f / binHz]),
       _centres = Float64List.fromList([for (final f in centres) f / binHz]) {
    final last = weights.lastIndexWhere((w) => w > 0);
    // Past the last point there are the bins its reading leans on.
    bins = last < 0 ? 0 : math.min(size, _edges[last + 1].ceil() + 4);
    _power = Float64List(bins);
    _level = Float64List(bins);
  }

  final double binHz;
  final List<double> weights;
  final Float64List _edges, _centres;
  late final int bins;
  late final Float64List _power, _level;

  void clear() => _power.fillRange(0, bins, 0);

  void take(Float64List power, double gain) {
    for (var k = 0; k < bins; k++) {
      final p = power[k] * gain;
      if (p > _power[k]) _power[k] = p;
    }
  }

  /// Adds what each point reads to [out], and notes in [tops] the exact
  /// frequency of the tones that peak there.
  void addTo(Float64List out, [Float64List? tops]) {
    if (bins < 4) return;
    for (var k = 0; k < bins; k++) {
      _level[k] = 10 * math.log(_power[k] + 1e-20) / math.ln10;
    }
    var next = 1;
    for (var i = 0; i < weights.length; i++) {
      final w = weights[i];
      if (w <= 0) continue;
      final from = _edges[i], to = _edges[i + 1];
      var v = _between(_centres[i]);
      for (var k = from.ceil(); k <= to && k < bins; k++) {
        if (_level[k] > v) v = _level[k];
      }
      // A tone between two bins peaks between them: its top belongs to
      // the point that holds its frequency, in each layer the same.
      if (next < from.floor() - 1) next = from.floor() - 1;
      if (next < 1) next = 1;
      for (; next < bins - 1 && next - 1 <= to; next++) {
        final l = _level[next - 1], m = _level[next], r = _level[next + 1];
        final bend = l - 2 * m + r;
        if (m < l || m < r || bend >= 0) continue;
        final at = next + (l - r) / (2 * bend);
        if (at < from) continue;
        if (at >= to) break;
        final top = m - (l - r) * (l - r) / (8 * bend);
        if (top > v) {
          v = top;
          tops?[i] = at * binHz;
        }
      }
      out[i] += w * v;
    }
  }

  /// The level between two bins, a cubic through the four around.
  double _between(double at) {
    final k = at.floor().clamp(1, bins - 3);
    final t = (at - k).clamp(0.0, 1.0);
    final a = _level[k - 1],
        b = _level[k],
        c = _level[k + 1],
        d = _level[k + 2];
    return b +
        0.5 *
            t *
            (c -
                a +
                t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
  }
}
