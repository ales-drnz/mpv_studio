import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/dynamics.dart';

/// What the scenes' effects do to the sound, sample by sample, so every
/// "after" meter and spectrum follows the stage's real settings: the bass
/// and treble shelves with FFmpeg's coefficients, and the compressor from
/// the app's own transfer curve on a level follower. Other stages pass the
/// sound through.
class ShowcaseChain {
  final _states = <int, Float64List>{};

  /// [input] (interleaved stereo at 48 kHz) after [effect], the stage at
  /// [index] of the chain.
  Float32List run(int index, AudioEffect effect, Float32List input) {
    if (!effect.enabled) return input;
    final state = _states.putIfAbsent(index, () => Float64List(8));
    return switch (effect) {
      BassEffect e => _shelf(input, state, e.gain, e.frequency, e.width),
      TrebleEffect e => _shelf(
        input,
        state,
        e.gain,
        e.frequency,
        e.width,
        high: true,
      ),
      AcompressorEffect e => _compress(input, state, e),
      _ => input,
    };
  }

  static Float32List _shelf(
    Float32List x,
    Float64List z,
    double gain,
    double frequency,
    double width, {
    bool high = false,
  }) {
    final w0 = 2 * math.pi * frequency / 48000;
    final a = math.pow(10, gain / 40).toDouble();
    final c = math.cos(w0) * (high ? -1 : 1);
    final ba = math.sqrt(2 * a) * math.sin(w0) / (2 * width);
    final sign = high ? -1 : 1;
    final a0 = (a + 1) + (a - 1) * c + ba;
    final b0 = a * ((a + 1) - (a - 1) * c + ba) / a0;
    final b1 = sign * 2 * a * ((a - 1) - (a + 1) * c) / a0;
    final b2 = a * ((a + 1) - (a - 1) * c - ba) / a0;
    final a1 = sign * -2 * ((a - 1) + (a + 1) * c) / a0;
    final a2 = ((a + 1) + (a - 1) * c - ba) / a0;
    final y = Float32List(x.length);
    for (var i = 0; i < x.length; i++) {
      final ch = (i & 1) * 2;
      final v = b0 * x[i] + z[ch];
      z[ch] = b1 * x[i] - a1 * v + z[ch + 1];
      z[ch + 1] = b2 * x[i] - a2 * v;
      y[i] = v;
    }
    return y;
  }

  static Float32List _compress(
    Float32List x,
    Float64List z,
    AcompressorEffect e,
  ) {
    double coefficient(double ms) => math.exp(-1 / (48 * math.max(ms, 0.1)));
    final attack = coefficient(e.attack), release = coefficient(e.release);
    final rms = e.detection == AcompressorDetection.rms;
    final y = Float32List(x.length);
    for (var i = 0; i + 1 < x.length; i += 2) {
      var peak = math.max(x[i].abs(), x[i + 1].abs());
      if (rms) peak *= peak;
      final k = peak > z[0] ? attack : release;
      z[0] = peak + (z[0] - peak) * k;
      final level =
          20 *
          math.log(math.max(rms ? math.sqrt(z[0]) : z[0], 1e-6)) /
          math.ln10;
      final gain = math.pow(10, (_out(level, e) - level) / 20).toDouble();
      y[i] = x[i] * gain;
      y[i + 1] = x[i + 1] * gain;
    }
    return y;
  }

  /// FFmpeg takes these three as amplitudes.
  static double _db(double v) => 20 * math.log(v) / math.ln10;

  static double _out(double level, AcompressorEffect e) => compressorDb(
    level,
    threshold: _db(e.threshold),
    ratio: e.ratio,
    knee: _db(e.knee),
    makeup: _db(e.makeup),
  );
}
