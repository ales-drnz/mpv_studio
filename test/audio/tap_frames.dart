import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

// Sound as the engine hands it over: not a sample after the other, but the
// latest [size] of them each time, which overlap the frame before, end where
// it ended at a high rate, and leave a gap when the interface was late.

/// The latest 4096 samples per channel, the last being number [end] - 1.
PcmFrame tapFrame(
  int end,
  int rate,
  double Function(int n, int c) x, {
  int ch = 2,
  int size = 4096,
  Duration? at,
}) {
  final s = Float32List(size * ch);
  for (var i = 0; i < size; i++) {
    for (var c = 0; c < ch; c++) {
      s[i * ch + c] = x(end - size + i, c);
    }
  }
  return PcmFrame(
    samples: s,
    timestamp: at ?? Duration(microseconds: (end * 1e6 / rate).round()),
    sampleRate: rate,
    channels: ch,
  );
}

double Function(int, int) tone(double hz, double amp, int rate) =>
    (n, c) => amp * math.sin(2 * math.pi * hz * n / rate);
