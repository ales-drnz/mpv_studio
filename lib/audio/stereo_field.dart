import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'pcm_joiner.dart';

/// The stereo picture of the last [window] of sound: where its samples
/// sit between the two sides, and how alike the sides are.
///
/// Fed the frames of a tap as they come; each sample counts once.
class StereoField {
  StereoField({this.points = 2400});

  /// How much sound a reading covers.
  static const Duration window = Duration(milliseconds: 600);

  /// How far back [trace] goes, and how often it notes a value.
  static const Duration traced = Duration(seconds: 30);
  static const Duration traceStep = Duration(milliseconds: 100);

  /// Under this mean power (−90 dBFS) there is nothing to compare.
  static const double _silence = 1e-9;

  /// How many samples the picture keeps, spread over the window.
  final int points;

  final _joiner = PcmJoiner();
  final _blocks = Queue<_Block>();
  double _seconds = 0;

  /// The kept samples as mid and side, (L + R) / 2 and (L − R) / 2, in a
  /// ring: [head] is where the next one goes, [count] how many there are.
  late final mid = Float32List(points);
  late final side = Float32List(points);
  int head = 0, count = 0;
  double _skip = 0;

  /// The correlation of the two sides over the window: +1 the same sound
  /// on both, 0 nothing in common, −1 one the other turned over. Null in
  /// silence, or with one side silent: there is nothing to compare.
  double? get correlation => _correlation;
  double? _correlation;

  /// [correlation] every [traceStep], the latest last; null where there
  /// was none.
  final trace = Queue<double?>();
  double _sinceTrace = 0;

  void add(PcmFrame f) {
    final ch = f.channels;
    if (ch < 1 || f.sampleRate < 1) return;
    final s = f.samples;
    final frames = s.length ~/ ch;
    final from = _joiner.firstNew(f);
    if (from >= frames) return;
    // The ring holds the window: one sample in so many is drawn.
    final every = math.max(
      1.0,
      f.sampleRate * window.inMicroseconds / 1e6 / points,
    );
    var lr = 0.0, ll = 0.0, rr = 0.0;
    for (var i = from; i < frames; i++) {
      var l = s[i * ch].toDouble(), r = ch > 1 ? s[i * ch + 1].toDouble() : l;
      if (!l.isFinite) l = 0;
      if (!r.isFinite) r = 0;
      lr += l * r;
      ll += l * l;
      rr += r * r;
      _skip += 1;
      if (_skip >= every) {
        _skip -= every;
        mid[head] = (l + r) / 2;
        side[head] = (l - r) / 2;
        head = (head + 1) % points;
        if (count < points) count++;
      }
    }
    final n = frames - from;
    final seconds = n / f.sampleRate;
    _blocks.addLast(_Block(n, seconds, lr, ll, rr));
    _seconds += seconds;
    final most = window.inMicroseconds / 1e6;
    while (_blocks.length > 1 && _seconds - _blocks.first.seconds >= most) {
      _seconds -= _blocks.removeFirst().seconds;
    }
    _correlation = _read();
    _sinceTrace += seconds;
    final step = traceStep.inMicroseconds / 1e6;
    while (_sinceTrace >= step) {
      _sinceTrace -= step;
      trace.addLast(_correlation);
      while (trace.length > traced.inMicroseconds ~/ traceStep.inMicroseconds) {
        trace.removeFirst();
      }
    }
  }

  double? _read() {
    var n = 0;
    var lr = 0.0, ll = 0.0, rr = 0.0;
    for (final b in _blocks) {
      n += b.n;
      lr += b.lr;
      ll += b.ll;
      rr += b.rr;
    }
    if (ll < _silence * n || rr < _silence * n) return null;
    return (lr / math.sqrt(ll * rr)).clamp(-1.0, 1.0);
  }

  /// Forgets everything heard.
  void clear() {
    _blocks.clear();
    trace.clear();
    _seconds = _sinceTrace = _skip = 0;
    head = count = 0;
    _correlation = null;
  }
}

class _Block {
  const _Block(this.n, this.seconds, this.lr, this.ll, this.rr);

  final int n;
  final double seconds, lr, ll, rr;
}

/// Where a sample goes in the half disc of a stereo picture: [angle] from
/// the middle, in radians (−π/4 the left alone, +π/4 the right alone,
/// ±π/2 the sides in opposite phase), and its level in dBFS.
({double angle, double db}) stereoPoint(double mid, double side) {
  // Upside down is the same place.
  final m = mid.abs();
  final s = mid < 0 ? side : -side;
  final size = math.sqrt(mid * mid + side * side);
  return (
    angle: math.atan2(s, m),
    db: size <= 1e-9 ? -180 : 20 * math.log(size) / math.ln10,
  );
}
