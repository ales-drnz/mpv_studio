import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples.dart';

import '../support/fake_player.dart';

/// The samples of a [signal] at hand, for the drawing alone: ready at once,
/// apart from those [missing].
class SignalSamples extends WaveformSamples {
  SignalSamples(this.signal, {this.rate = 44100, this.originSecs = 0})
    : super(FakePlayer());

  final Float32List signal;

  @override
  final int rate;
  @override
  final double originSecs;
  @override
  SamplesState state = SamplesState.ready;
  @override
  int revision = 1;

  /// Whether sample n is not read yet.
  bool Function(int n)? missing;

  void changed() {
    revision++;
    notifyListeners();
  }

  double _at(int n) => n < 0 || n >= signal.length ? 0 : signal[n];

  bool _gone(int from, int to) {
    final missing = this.missing;
    if (missing == null) return false;
    for (var n = from; n < to; n++) {
      if (missing(n)) return true;
    }
    return false;
  }

  @override
  bool copy(int first, Float32List out) {
    if (_gone(first, first + out.length)) return false;
    for (var i = 0; i < out.length; i++) {
      out[i] = _at(first + i);
    }
    return true;
  }

  @override
  SampleSpan? span(int first, int end) {
    if (_gone(first, end)) return null;
    var lo = double.infinity, hi = double.negativeInfinity, power = 0.0;
    for (var n = first; n < end; n++) {
      final v = _at(n);
      lo = math.min(lo, v);
      hi = math.max(hi, v);
      power += v * v;
    }
    return (lo: lo, hi: hi, rms: math.sqrt(power / (end - first)));
  }

  @override
  void spans(
    double first,
    double step, {
    required Float32List lo,
    required Float32List hi,
    required Float32List rms,
    required Uint8List known,
  }) {
    for (var c = 0; c < lo.length; c++) {
      final s = span(
        (first + c * step).floor(),
        (first + (c + 1) * step).floor() + 1,
      );
      known[c] = s == null ? 0 : 1;
      if (s == null) continue;
      lo[c] = s.lo;
      hi[c] = s.hi;
      rms[c] = s.rms;
    }
  }

  /// The overview the engine makes of the same signal.
  WaveformData overview({int bins = 2000}) {
    final lo = Float32List(bins), hi = Float32List(bins);
    final rms = Float32List(bins);
    final width = signal.length / bins;
    for (var b = 0; b < bins; b++) {
      final from = (b * width).floor();
      final s = span(from, math.max(from + 1, ((b + 1) * width).floor()))!;
      lo[b] = s.lo;
      hi[b] = s.hi;
      rms[b] = s.rms;
    }
    return WaveformData(
      duration: Duration(microseconds: (signal.length / rate * 1e6).round()),
      min: lo,
      max: hi,
      rms: rms,
      filled: Uint8List(bins)..fillRange(0, bins, 1),
    );
  }
}
