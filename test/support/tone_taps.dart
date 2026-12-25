import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The taps of a chain that plays a 1 kHz tone, [gain] dB louder than it
/// came in.
class ToneTaps {
  final open = <(AudioFilter, int, TapSide), StreamController<PcmFrame>>{};
  double gain = 0;
  double at = 0;

  Stream<PcmFrame> call(AudioFilter filter, int instance, TapSide side) {
    final key = (filter, instance, side);
    late final StreamController<PcmFrame> c;
    c = StreamController(sync: true, onCancel: () => open.remove(key));
    open[key] = c;
    return c.stream;
  }

  void play(double seconds) {
    final end = at + seconds;
    for (; at < end; at += 0.04) {
      for (final MapEntry(:key, :value) in [...open.entries]) {
        value.add(_frame(at, key.$3 == TapSide.pre ? 0 : gain));
      }
    }
  }
}

PcmFrame _frame(double end, double db) {
  const size = 4096, rate = 48000;
  final a = 0.1 * math.pow(10, db / 20);
  final last = (end * rate).round();
  final s = Float32List(size * 2);
  for (var i = 0; i < size; i++) {
    final v = a * math.sin(2 * math.pi * 1000 * (last - size + 1 + i) / rate);
    s[2 * i] = s[2 * i + 1] = v;
  }
  return PcmFrame(
    samples: s,
    timestamp: Duration(microseconds: (last / rate * 1e6).round()),
    sampleRate: rate,
    channels: 2,
  );
}
