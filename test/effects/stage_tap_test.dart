import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_levels.dart';
import 'package:mpv_studio/features/effects/stage_detector.dart';

import '../audio/tap_frames.dart';

void main() {
  test('a stage detector falls at the rate of its release', () {
    const rate = 48000;
    const e = AcompressorEffect(
      enabled: true,
      attack: 1,
      release: 2000,
      detection: AcompressorDetection.peak,
    );
    // Full scale for a second, then -60.
    double x(int n, int c) => n < rate ? 1 : 0.001;
    final taps = StageDetector(), once = StageDetector();
    var fed = 0;
    for (var end = 4800; end <= rate + 24000; end += 1600) {
      taps.push(tapFrame(end, rate, x), e);
      once.push(tapFrame(end, rate, x, size: end - fed), e);
      fed = end;
    }
    expect(taps.level, closeTo(once.level, 0.5));
  });

  test('a detector recovers from one NaN sample', () {
    const e = AcompressorEffect(enabled: true);
    final d = StageDetector();
    final x = tone(997, 0.5, 48000);
    d.push(tapFrame(4096, 48000, (n, c) => n == 100 ? double.nan : x(n, c)), e);
    for (var end = 8192; end < 480000; end += 4096) {
      d.push(tapFrame(end, 48000, x), e);
    }
    expect(d.level.isFinite, isTrue);
  });

  test('a 5.1 stage shows its centre channel', () async {
    final c = StreamController<PcmFrame>.broadcast(sync: true);
    final l = StageLevels(
      taps: (f, i, s) => c.stream,
      filter: AudioFilter.acompressor,
      instance: 0,
    );
    final x = tone(997, 1, 48000);
    c.add(tapFrame(4096, 48000, (n, ch) => ch == 2 ? x(n, ch) : 0, ch: 6));
    expect(l.pre.level, greaterThan(-1));
  });
}
