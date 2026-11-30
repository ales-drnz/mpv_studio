import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Music-like samples for the board's meters: a spread of tones falling
/// at about 3 dB an octave, through [eq] (dB at a frequency), each
/// channel scaled to its peak in dBFS.
PcmFrame boardFrame({
  required double leftDb,
  required double rightDb,
  double Function(double hz)? eq,
  int length = 4096,
  int rate = 48000,
  int seed = 3,
}) {
  final rnd = math.Random(seed);
  final tones = <(double, double, double)>[];
  for (var i = 0; i < 72; i++) {
    final f = 30 * math.pow(600, i / 71).toDouble();
    final jitter = 0.6 + 0.8 * rnd.nextDouble();
    final boost = eq == null ? 1.0 : math.pow(10, eq(f) / 20).toDouble();
    tones.add((f, jitter * boost / math.sqrt(f / 30), rnd.nextDouble() * 6.3));
  }
  final mono = Float64List(length);
  for (final (f, a, phase) in tones) {
    final w = 2 * math.pi * f / rate;
    for (var n = 0; n < length; n++) {
      mono[n] += a * math.sin(w * n + phase);
    }
  }
  var peak = 0.0;
  for (final v in mono) {
    peak = math.max(peak, v.abs());
  }
  final l = math.pow(10, leftDb / 20) / peak;
  final r = math.pow(10, rightDb / 20) / peak;
  final samples = Float32List(length * 2);
  for (var n = 0; n < length; n++) {
    samples[2 * n] = mono[n] * l;
    samples[2 * n + 1] = mono[n] * r;
  }
  return PcmFrame(
    samples: samples,
    timestamp: Duration.zero,
    sampleRate: rate,
    channels: 2,
  );
}

/// A tap's frames: loud enough to leave the held peaks at [hold], then
/// long enough at [level] for the bars to settle there.
Stream<PcmFrame> boardTap({
  required (double, double) level,
  required (double, double) hold,
  double Function(double hz)? eq,
}) {
  final loud = boardFrame(leftDb: hold.$1, rightDb: hold.$2, eq: eq);
  final settled = boardFrame(leftDb: level.$1, rightDb: level.$2, eq: eq);
  return Stream.fromIterable([
    for (var i = 0; i < 10; i++) loud,
    for (var i = 0; i < 48; i++) settled,
  ]);
}
