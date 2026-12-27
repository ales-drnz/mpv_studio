import 'dart:math' as math;
import 'dart:typed_data';

/// Copies the samples from number `first` on into `out`; false when they
/// are not all there.
typedef SampleCopy = bool Function(int first, Float32List out);

/// The trigger of an oscilloscope: which moment near the playhead to show,
/// so that a sound that repeats stands still from one frame to the next.
///
/// It finds, at most [reach] from the playhead, where the sound is most like
/// what the last frame showed (normalised cross-correlation, to a small part
/// of a sample). The search runs on a thinned copy of the samples first, then
/// closes in on the full ones, so its cost hardly grows with the sample rate.
/// The first frame, and a sound unlike the last one, start from the rising
/// zero crossing nearest to the playhead.
///
/// All positions are in samples, with fractions.
class WaveformScope {
  /// The furthest from the playhead it looks, in seconds.
  static const double reach = 0.02;

  /// The most it reads on either side of the playhead, in seconds.
  static const double needs = 0.044;

  /// What is compared on either side of the moment, in seconds, the middle
  /// counting most: about what shows across [window]. More than that and the
  /// bass around a close view decides, and what is in it jumps.
  static double _contextOf(double window) => window < 0.007
      ? 0.004
      : window < 0.014
      ? 0.006
      : window < 0.03
      ? 0.01
      : 0.02;

  /// The most samples compared on either side, once closing in.
  static const int _fine = 384;

  /// What a candidate at the end of [reach] has to be better by than one at
  /// the playhead: equals go to the nearest.
  static const double _pull = 0.03;

  /// Less alike than this is another sound.
  static const double _other = 0.35;

  /// The taps of the interpolation, on each side.
  static const int _taps = 16;

  int _rate = 0;
  double _context = 0;
  int _reach = 0;
  final _levels = <_Level>[];

  /// The samples searched, and shorter lists for when not all are there.
  final _found = <(int, Float32List)>[];
  final _kernel = Float64List(2 * _taps);
  bool _primed = false;

  /// What the sound stands off zero by, taken slowly: a mean over the few
  /// periods searched would move with their phase.
  double _mean = 0;

  /// How alike the last frame and the one before were, 0 to 1.
  double _likeness = 0;

  /// How loud the last match is, next to what it was like.
  double _gain = 1;

  /// The next frame has nothing to be like: after a seek, or a new track.
  void forget() => _primed = false;

  void _prepare(int rate, double beside) {
    if (rate == _rate && beside == _context) return;
    _rate = rate;
    _context = beside;
    _primed = false;
    _reach = (reach * rate).floor();
    _levels.clear();
    // The first pass at some 11 kHz.
    var q = 1;
    while (rate / (q * 2) >= 10000) {
      q *= 2;
    }
    final context = (_context * rate).ceil();
    for (var first = true; ; first = false) {
      final half = (context / q).ceil();
      _levels.add(_Level(q, first ? half : math.min(half, _fine)));
      if (q == 1) break;
      q = math.max(1, q ~/ 4);
    }
    _found.clear();
    for (final r in [_reach, _reach ~/ 2, _reach ~/ 4]) {
      final side = r + context + (_taps + 5) * _levels.first.q;
      _found.add((r, Float32List(2 * side + 1)));
    }
    for (final level in _levels) {
      level.room(_found.first.$2.length);
    }
  }

  /// The moment to show with the playhead at [playhead]; null when the
  /// samples around it are not there. [window] is what shows, in seconds.
  double? next(
    double playhead, {
    required int rate,
    required SampleCopy copy,
    double window = 0.1,
  }) {
    if (rate <= 0 || !playhead.isFinite) return null;
    _prepare(rate, _contextOf(window));
    final centre = playhead.round();
    for (final (range, samples) in _found) {
      final first = centre - samples.length ~/ 2;
      if (!copy(first, samples)) continue;
      return first + _settle(samples, playhead - first, range.toDouble());
    }
    return null;
  }

  /// [next] within [x], whose first sample is number 0.
  double _settle(Float32List x, double head, double range) {
    final n = x.length;
    // Tapered to the ends (1 - t^2)^2, which leaves the least of the waves.
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final t = 2 * (i + 0.5) / n - 1, w = 1 - t * t;
      sum += x[i] * w * w;
    }
    final level = sum / n * 15 / 8;
    _mean = _primed ? _mean + (level - _mean) * 0.02 : level;
    final mean = _mean;
    var power = 0.0;
    for (var i = 0; i < n; i++) {
      final v = x[i] - mean;
      x[i] = v;
      power += v * v;
    }
    power /= n;
    // Silence looks the same anywhere.
    if (!(power > 1e-11)) {
      _primed = false;
      _likeness = 0;
      return head;
    }
    for (final level in _levels) {
      level.thin(x, power);
    }
    final from = head - range, to = head + range;
    var at = _primed ? _match(head, from, to) : double.nan;
    if (at.isNaN || _likeness < _other) {
      _primed = false;
      at = _crossing(x, head, from, to);
    }
    return _keep(at, from, to);
  }

  /// Where the sound is most like the last frame's, to a part of a sample.
  double _match(double head, double from, double to) {
    final coarse = _levels.first..scan(from, to);
    var best = double.nan, bestScore = double.negativeInfinity;
    // The two best places, each seen closer.
    var barred = double.nan;
    for (var k = 0; k < 2; k++) {
      final start = coarse.peak(head, to - head, barred);
      if (start.isNaN) break;
      barred = start;
      var at = start, like = coarse.found;
      // A sound all above what the thin samples hold has no loudness there.
      final gain = coarse.faint ? null : coarse.gainAt(start);
      for (var l = 1; l < _levels.length; l++) {
        final level = _levels[l];
        final wide = _levels[l - 1].q / level.q + 1;
        at = level.climb(at, wide, gain, from, to);
        like = level.found;
      }
      final score = like - _pull * (at - head).abs() / (to - head);
      if (score > bestScore) {
        bestScore = score;
        best = at;
        _likeness = like;
        _gain = gain ?? _levels.last.gainAt(at);
      }
    }
    return best;
  }

  /// The rising zero crossing nearest to [head]: one that comes from well
  /// below zero, so that a ripple does not count.
  double _crossing(Float32List x, double head, double from, double to) {
    final near = _levels.first.crossing(head, from, to);
    if (near.isNaN) return head;
    final q = _levels.first.q + 1;
    var best = near, off = double.infinity;
    for (var i = near.floor() - q; i <= near.floor() + q; i++) {
      if (i < 0 || i + 1 >= x.length) continue;
      final a = x[i], b = x[i + 1];
      if (a >= 0 || b < 0) continue;
      final at = i + a / (a - b);
      if ((at - near).abs() < off) {
        off = (at - near).abs();
        best = at;
      }
    }
    return best.clamp(from, to).toDouble();
  }

  /// Notes what is shown at [at], after a last correction of it, and
  /// returns that.
  double _keep(double at, double from, double to) {
    final gain = _primed ? _gain : 1.0;
    for (var pass = 0; ; pass++) {
      for (final level in _levels) {
        level.gather(at, _sinc(level.partOf(at)));
      }
      if (!_primed || pass == 2) break;
      // Least squares, over all the levels: the thin ones see the long waves
      // of a bass, the full one the detail.
      var up = 0.0, down = 0.0;
      for (final level in _levels) {
        level.lean(gain);
        up += level.up;
        down += level.down;
      }
      if (!(down > 0)) break;
      final next = (at + (up / down).clamp(-1, 1)).clamp(from, to).toDouble();
      final moved = (next - at).abs();
      if (moved < 0.002) break;
      at = next;
    }
    // What a steady sound looks like is averaged over a few frames, so that
    // noise on it does not make it wander; one that changes is followed.
    final fresh = _primed
        ? (1 - (_likeness - 0.6) * 2).clamp(0.2, 1.0).toDouble()
        : 1.0;
    for (final level in _levels) {
      level.keep((1 - fresh) * gain, fresh);
    }
    _primed = true;
    return at;
  }

  /// The windowed sinc that reads [part] of a sample on.
  Float64List _sinc(double part) {
    var sum = 0.0;
    for (var k = 0; k < 2 * _taps; k++) {
      final d = k - (_taps - 1) - part;
      final s = d.abs() < 1e-9 ? 1.0 : math.sin(math.pi * d) / (math.pi * d);
      final w = math.cos(math.pi * d / (2 * _taps + 1));
      sum += _kernel[k] = s * w * w;
    }
    for (var k = 0; k < 2 * _taps; k++) {
      _kernel[k] /= sum;
    }
    return _kernel;
  }
}

/// The samples thinned to one in [q], without what is too high to be told
/// apart there, and what the last frame showed at
/// that rate: [half] of them on either side.
class _Level {
  _Level(this.q, this.half)
    : last = Float64List(2 * half + 1),
      _now = Float64List(2 * half + 3),
      _low = Float64List(q == 1 ? 0 : _span * q),
      weight = Float64List(2 * half + 1) {
    for (var i = 0; i < weight.length; i++) {
      final d = (i - half) / (0.4 * half);
      _weights += weight[i] = math.exp(-d * d / 2);
    }
    // A sinc that lets through up to a third of the thin rate.
    var sum = 0.0;
    for (var i = 0; i < _low.length; i++) {
      final d = i - (_low.length - 1) / 2, a = math.pi * d * 0.66 / q;
      final w = math.cos(math.pi * d / _low.length);
      sum += _low[i] = math.sin(a) / a * w * w;
    }
    for (var i = 0; i < _low.length; i++) {
      _low[i] /= sum;
    }
  }

  final int q, half;
  final Float64List last, weight;

  /// What is at the place shown now, and one more at either end for the
  /// slope.
  final Float64List _now;
  double _weights = 0;

  /// The filter over [_span] thin samples that thins.
  static const int _span = 6;
  final Float64List _low;

  Float32List _x = Float32List(0), _like = Float32List(0);
  int _count = 0, _from = 0, _to = -1;

  /// The energy of [last], and what noise too faint to match on adds.
  double _own = 0, _floor = 0;

  /// How alike the place found last is.
  double found = 0;

  void room(int samples) {
    _like = Float32List(samples ~/ q + 1);
    if (q > 1) _x = Float32List(samples ~/ q + 1);
  }

  void thin(Float32List x, double power) {
    _count = x.length ~/ q;
    _floor = 1e-4 * power * _weights;
    if (q == 1) {
      _x = x;
      return;
    }
    final low = _low, taps = low.length;
    // Those whose filter would reach past the ends are never looked at.
    for (var j = 0; j < _count; j++) {
      final first = j * q + (q - taps) ~/ 2;
      var v = 0.0;
      if (first >= 0 && first + taps <= x.length) {
        for (var k = 0; k < taps; k++) {
          v += x[first + k] * low[k];
        }
      }
      _x[j] = v;
    }
  }

  /// The place here of sample [at], and back.
  double _in(double at) => (at - (q - 1) / 2) / q;
  double _out(double j) => j * q + (q - 1) / 2;

  double partOf(double at) {
    final j = _in(at);
    return j - j.floorToDouble();
  }

  /// Reads what is at sample [at] with [kernel], made for its [partOf].
  void gather(double at, Float64List kernel) {
    final x = _x, now = _now, taps = kernel.length;
    final first = _in(at).floor() - half - taps ~/ 2;
    for (var i = 0; i < now.length; i++) {
      var v = 0.0;
      for (var k = 0, j = first + i; k < taps; k++, j++) {
        v += x[j] * kernel[k];
      }
      now[i] = v;
    }
  }

  /// The two sums whose ratio is how many samples [gather]ed to go on for
  /// the best fit to the last frame, [gain] times as loud.
  double up = 0, down = 0;
  void lean(double gain) {
    final now = _now, last = this.last, weight = this.weight;
    var a = 0.0, b = 0.0;
    for (var i = 0; i < last.length; i++) {
      final slope = now[i + 2] - now[i];
      final w = weight[i] * slope;
      a += w * (gain * last[i] - now[i + 1]);
      b += w * slope;
    }
    // The slope is over 2 q samples, and one here stands for q.
    up = a / 2;
    down = b / (4 * q);
  }

  /// Takes what was [gather]ed into what the last frame showed.
  void keep(double old, double fresh) {
    var e = 0.0;
    for (var i = 0; i < last.length; i++) {
      final v = last[i] = old * last[i] + fresh * _now[i + 1];
      e += weight[i] * v * v;
    }
    _own = e;
  }

  double _both = 0, _here = 0;

  /// Sums [_x] around place [j] with itself and with the last frame; false
  /// past the ends.
  bool _sums(int j) {
    final x = _x, last = this.last, weight = this.weight;
    final first = j - half;
    if (first < 0 || first + last.length > _count) return false;
    var both = 0.0, own = 0.0;
    for (var i = 0; i < last.length; i++) {
      final v = x[first + i], w = weight[i] * v;
      both += w * last[i];
      own += w * v;
    }
    _both = both;
    _here = own;
    return true;
  }

  double _alike(int j) =>
      _sums(j) ? _both / math.sqrt((_here + _floor) * (_own + _floor)) : -1;

  /// Whether next to nothing of the last frame is in the thin samples.
  bool get faint => _own < 100 * _floor;

  /// How loud the sound at sample [at] is next to the last frame's.
  double gainAt(double at) =>
      _sums(_in(at).round()) && _own > 0 ? _both / _own : 1;

  /// Compares every place between [from] and [to].
  void scan(double from, double to) {
    _from = _in(from).ceil();
    _to = _in(to).floor();
    for (var j = _from; j <= _to; j++) {
      _like[j] = _alike(j);
    }
  }

  /// The top of the curve through three neighbours: how far from the middle
  /// one, and how high.
  static (double, double) _top(double a, double b, double c) {
    final bend = a - 2 * b + c;
    if (bend >= 0) return (0, b);
    final d = ((a - c) / (2 * bend)).clamp(-0.5, 0.5).toDouble();
    return (d, b - (a - c) * d / 4);
  }

  /// The best of the peaks scanned, those nearer to [head] first among
  /// equals, [range] being the furthest; not the one at [barred].
  double peak(double head, double range, double barred) {
    var best = double.nan, bestScore = double.negativeInfinity;
    for (var j = _from; j <= _to; j++) {
      final v = _like[j];
      if (j > _from && _like[j - 1] > v || j < _to && _like[j + 1] >= v) {
        continue;
      }
      final (d, top) = j == _from || j == _to
          ? (0.0, v)
          : _top(_like[j - 1], v, _like[j + 1]);
      final at = _out(j + d);
      if (at == barred) continue;
      final score = top - WaveformScope._pull * (at - head).abs() / range;
      if (score > bestScore) {
        bestScore = score;
        best = at;
        found = top;
      }
    }
    return best;
  }

  /// The best place within [wide] of these samples from [at]. How loud it is
  /// counts too, being [gain] times the last frame: over a stretch short for
  /// a bass, a shift and another loudness look the same.
  double climb(double at, double wide, double? gain, double from, double to) {
    final middle = _in(at), first = (middle - wide).ceil();
    final end = (middle + wide).floor();
    var best = first, most = double.negativeInfinity;
    for (var j = first; j <= end; j++) {
      final v = _like[j] = gain == null
          ? _alike(j)
          : _sums(j)
          ? 2 * gain * _both / (_here + gain * gain * _own + 1e-30)
          : -1;
      if (v > most) {
        most = v;
        best = j;
      }
    }
    var (d, top) = (0.0, most);
    if (best > first && best < end) {
      (d, top) = _top(_like[best - 1], most, _like[best + 1]);
    }
    found = top;
    return _out(best + d).clamp(from, to).toDouble();
  }

  /// The rising zero crossing nearest to [head]; NaN when there is none.
  double crossing(double head, double from, double to) {
    final first = math.max(0, _in(from).floor() - half ~/ 4);
    final end = math.min(_count - 1, _in(to).ceil());
    var power = 0.0;
    for (var j = first; j < end; j++) {
      power += _x[j] * _x[j];
    }
    final low = -0.2 * math.sqrt(power / math.max(1, end - first));
    var armed = false, best = double.nan, off = double.infinity;
    for (var j = first; j < end; j++) {
      final a = _x[j], b = _x[j + 1];
      if (a < low) armed = true;
      if (!armed || a >= 0 || b < 0) continue;
      armed = false;
      final at = _out(j + a / (a - b));
      if (at < from || at > to || (at - head).abs() >= off) continue;
      off = (at - head).abs();
      best = at;
    }
    return best;
  }
}
