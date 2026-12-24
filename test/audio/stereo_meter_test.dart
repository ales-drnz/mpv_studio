import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/stereo_meter.dart';

void main() {
  /// A frame at [ms] whose samples are all [left] and [right]; [channels]
  /// of 1 has the left alone.
  PcmFrame frame(int ms, double left, double right, {int channels = 2}) {
    final s = Float32List(480 * channels);
    for (var i = 0; i < 480; i++) {
      s[i * channels] = left;
      if (channels > 1) s[i * channels + 1] = right;
    }
    return PcmFrame(
      samples: s,
      timestamp: Duration(milliseconds: ms),
      sampleRate: 48000,
      channels: channels,
    );
  }

  const heard = Duration(seconds: 3);
  StereoMeter meter() => StereoMeter(minDb: -60, truePeak: false);

  test('each channel has its own level; one channel shows on both', () {
    final m = meter()..add(frame(10, 0.5, 0.1), position: heard);
    expect(m.left.maxPeakDb, closeTo(-6.02, 0.01));
    expect(m.right.maxPeakDb, closeTo(-20, 0.01));
    final mono = meter()..add(frame(10, 0.5, 0, channels: 1), position: heard);
    expect(mono.right.maxPeakDb, mono.left.maxPeakDb);
  });

  test('the highest levels of the next track start once it is heard', () {
    final m = meter()..add(frame(10, 0.9, 0.9), position: heard);
    m.trackNamed();
    // The end of the track before, still on its way out.
    m.add(frame(20, 0.8, 0.8), position: heard);
    m.trackStarted();
    m.add(frame(30, 0.7, 0.7), position: Duration.zero);
    // Heard from here: the joint is a peak of neither.
    const now = Duration(milliseconds: 10);
    m.add(frame(40, 0.6, 0.6), position: now);
    m.add(frame(80, 0.5, 0.5), position: now);
    // The first frame past the joint clears what was before it.
    m.add(frame(90, 0.1, 0.1), position: now);
    expect(m.left.maxPeakDb, closeTo(-20, 0.01));
    m.add(frame(100, 0.25, 0.25), position: now);
    m.add(frame(110, 0.1, 0.1), position: now);
    expect(m.left.maxPeakDb, closeTo(-12.04, 0.01));
  });

  test('a track already playing keeps its highest levels', () {
    final m = meter()
      ..trackUnderWay()
      ..add(frame(10, 0.5, 0.5), position: heard)
      ..add(frame(20, 0.1, 0.1), position: heard);
    expect(m.left.maxPeakDb, closeTo(-6.02, 0.01));
  });

  test('the clock follows the frames, and a jump back counts as one', () {
    final m = meter()..add(frame(5000, 0.1, 0.1), position: heard);
    expect(m.clock, const Duration(milliseconds: 33));
    m.add(frame(5100, 0.1, 0.1), position: heard);
    expect(m.clock, const Duration(milliseconds: 133));
    m.add(frame(20, 0.1, 0.1), position: heard);
    expect(m.clock, const Duration(milliseconds: 166));
  });

  test('silence brings the bars to rest; the highest levels stay', () {
    final m = meter()..add(frame(10, 0.5, 0.5), position: heard);
    expect(m.resting, isFalse);
    for (var i = 0; i < 1000 && !m.resting; i++) {
      m.silence(0.016);
    }
    expect(m.resting, isTrue);
    expect(m.left.maxPeakDb, closeTo(-6.02, 0.01));
    m.resetMax();
    expect(m.left.maxPeakDb, isNull);
  });
}
