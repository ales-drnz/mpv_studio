import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/dynamics.dart';
import '../../audio/pcm_analysis.dart' show amplitudeToDb, finiteSamples;
import '../../audio/pcm_joiner.dart';

/// The detector of a dynamics filter and the gain it asks for, run on the
/// samples that go in, as FFmpeg runs them.
class StageDetector {
  double _state = 0;

  /// Two frames in a row overlap: the detector hears each sample once.
  final _joiner = PcmJoiner();

  /// What the filter's detector reads, in dB before its input gain; and
  /// the gain it asks for now, 0 or below.
  double level = -120, reduction = 0;

  /// The deepest gain within the last frame.
  double deepest = 0;

  void push(PcmFrame f, AudioEffect e) {
    final ch = f.channels;
    if (ch < 1 || f.samples.isEmpty) return;
    final s = Float32List.sublistView(
      finiteSamples(f.samples),
      _joiner.firstNew(f) * ch,
    );
    final fs = f.sampleRate.toDouble();
    double rate(double ms) => math.min(1, 4000 / (ms * fs));
    switch (e) {
      case AcompressorEffect c:
        final rms = c.detection == AcompressorDetection.rms;
        final max = _follow(
          s,
          ch,
          gain: c.levelIn,
          rms: rms,
          loudest: c.link == AcompressorLink.maximum,
          up: rate(c.attack),
          down: rate(c.release),
        );
        final t = amplitudeToDb(c.threshold), k = amplitudeToDb(c.knee);
        final upward = c.mode == AcompressorMode.upward;
        double bend(double v) => compressorBendDb(
          v,
          threshold: t,
          ratio: c.ratio,
          knee: k,
          upward: upward,
        );
        final now = _read(rms);
        level = now - amplitudeToDb(c.levelIn);
        reduction = math.min(0, bend(now));
        deepest = math.min(0, bend(upward ? now : max));
      case AgateEffect g:
        final rms = g.detection == AgateDetection.rms;
        _follow(
          s,
          ch,
          gain: g.levelIn,
          rms: rms,
          loudest: g.link == AgateLink.maximum,
          up: rate(g.attack),
          down: rate(g.release),
        );
        final li = amplitudeToDb(g.levelIn);
        level = math.max(-120, _read(rms) - li);
        final moved = gateDb(
          level,
          threshold: amplitudeToDb(g.threshold),
          ratio: g.ratio,
          knee: amplitudeToDb(g.knee),
          range: g.range <= 0 ? -200 : amplitudeToDb(g.range),
          levelIn: li,
          rms: rms,
          upward: g.mode == AgateMode.upward,
        );
        reduction = deepest = (moved - level - li).clamp(-200, 0).toDouble();
      case AlimiterEffect l:
        var peak = 0.0;
        for (var i = 0; i < s.length; i++) {
          final a = s[i].abs();
          if (a > peak) peak = a;
        }
        level = amplitudeToDb(peak);
        reduction = deepest = math.min(
          0,
          amplitudeToDb(l.limit) - level - amplitudeToDb(l.levelIn),
        );
      default:
        var peak = 0.0;
        for (var i = 0; i < s.length; i++) {
          final a = s[i].abs();
          if (a > peak) peak = a;
        }
        level = amplitudeToDb(peak);
        reduction = deepest = 0;
    }
  }

  double _read(bool rms) => rms
      ? (_state <= 1e-12 ? -120 : 10 * math.log(_state) / math.ln10)
      : amplitudeToDb(_state);

  /// Runs the one-pole detector over [s]; the highest it read, in dB.
  double _follow(
    List<double> s,
    int ch, {
    required double gain,
    required bool rms,
    required bool loudest,
    required double up,
    required double down,
  }) {
    var top = 0.0;
    for (var i = 0; i + ch <= s.length; i += ch) {
      var a = 0.0;
      for (var c = 0; c < ch; c++) {
        final v = s[i + c].abs();
        a = loudest ? math.max(a, v) : a + v;
      }
      if (!loudest) a /= ch;
      a *= gain;
      if (rms) a *= a;
      _state += (a - _state) * (a > _state ? up : down);
      if (_state > top) top = _state;
    }
    return rms
        ? (top <= 1e-12 ? -120 : 10 * math.log(top) / math.ln10)
        : amplitudeToDb(top);
  }
}
