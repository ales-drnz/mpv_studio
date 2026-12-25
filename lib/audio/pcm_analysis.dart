import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Pure-Dart analysis of the engine's [PcmFrame] taps: the maths the
/// visualizers run on every audio frame, kept out of the widgets so a
/// painter only ever receives finished numbers.
///
/// Everything here is stateless and side-effect free; stateful followers
/// (ballistics, peak-hold) live in `level_follower.dart`.

/// Linear amplitude (0..) → dBFS. Silence floors at [floorDb] instead of
/// running off to −∞.
double amplitudeToDb(double amp, {double floorDb = -120}) =>
    amp <= 1e-9 ? floorDb : 20 * (math.log(amp) / math.ln10);

/// Largest absolute sample (0..1) across every channel of [f].
double framePeak(PcmFrame f) {
  var peak = 0.0;
  final s = f.samples;
  for (var i = 0; i < s.length; i++) {
    final a = s[i].abs();
    if (a > peak) peak = a;
  }
  return peak.toDouble();
}

/// Per-channel peak amplitudes for the first two channels. Mono frames
/// report the same value on both sides.
({double left, double right}) channelPeaks(PcmFrame f) {
  final s = f.samples;
  final ch = f.channels;
  if (ch <= 1) {
    final p = framePeak(f);
    return (left: p, right: p);
  }
  var l = 0.0, r = 0.0;
  for (var i = 0; i + 1 < s.length; i += ch) {
    final al = s[i].abs();
    if (al > l) l = al;
    final ar = s[i + 1].abs();
    if (ar > r) r = ar;
  }
  return (left: l.toDouble(), right: r.toDouble());
}

/// Rotate an L/R sample pair into vectorscope space: `x` = side (width),
/// `y` = mid (centre). Both roughly in −1..1 for full-scale input.
({double x, double y}) midSide(double l, double r) {
  const invSqrt2 = 0.70710678;
  return (x: (l - r) * invSqrt2, y: (l + r) * invSqrt2);
}
