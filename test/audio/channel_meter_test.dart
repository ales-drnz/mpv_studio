import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/audio/channel_meter.dart';

void main() {
  /// [secs] of a sine on the left of a stereo signal, the right silent.
  Float32List sine(
    double hz,
    double amp, {
    int rate = 48000,
    double secs = 1,
    double phase = 0,
  }) {
    final n = (rate * secs).round();
    final s = Float32List(2 * n);
    for (var i = 0; i < n; i++) {
      s[2 * i] = amp * math.sin(2 * math.pi * hz * i / rate + phase);
    }
    return s;
  }

  void feed(ChannelMeter m, Float32List s, {int rate = 48000, int by = 1584}) {
    for (var at = 0; at < s.length ~/ 2; at += by) {
      m.add(
        Float32List.sublistView(s, 2 * at, math.min(s.length, 2 * (at + by))),
        channels: 2,
        channel: 0,
        sampleRate: rate,
      );
    }
  }

  for (final rate in [44100, 48000, 96000, 192000]) {
    test('a sine reads the same on the RMS and on the peak at $rate', () {
      final m = ChannelMeter();
      feed(m, sine(1000, 0.1, rate: rate), rate: rate);
      expect(m.rmsDb, closeTo(-20, 0.01));
      expect(m.maxPeakDb, closeTo(-20, 0.02));
    });
  }

  test('a square wave reads 3 dB more on the RMS than its peak', () {
    final s = sine(100, 1);
    for (var i = 0; i < s.length; i += 2) {
      s[i] = s[i] >= 0 ? 0.5 : -0.5;
    }
    final m = ChannelMeter();
    feed(m, s);
    expect(m.maxPeakDb, closeTo(-6.02, 0.01));
    expect(m.rmsDb, closeTo(-6.02 + 3.01, 0.01));
  });

  test('the RMS looks at the last 300 ms and no further', () {
    final m = ChannelMeter();
    feed(m, sine(1000, 1));
    m.silence(0.15);
    // Half of the window is silent: half the energy.
    expect(m.rmsDb, closeTo(-3.01, 0.2));
    m.silence(0.16);
    expect(m.rmsDb, -60);
  });

  test('the peak between two samples is found', () {
    // A quarter of the rate, 45 degrees off: every sample sits 3 dB below
    // the top of the wave.
    final m = ChannelMeter();
    feed(m, sine(12000, 0.5, phase: math.pi / 4));
    expect(m.maxPeakDb, closeTo(-9.03, 0.01));
    expect(m.maxTruePeakDb, closeTo(-6.02, 0.3));
  });

  test('the size of the parts does not change the reading', () {
    final s = sine(11025, 0.7, phase: 0.6);
    final readings = [
      for (final by in [1, 5, 11, 480, 4096])
        (() {
          final m = ChannelMeter();
          feed(m, s, by: by);
          return (m.maxPeakDb, m.maxTruePeakDb, m.rmsDb);
        })(),
    ];
    for (final r in readings) {
      expect(r.$1, readings.first.$1);
      expect(r.$2, closeTo(readings.first.$2!, 1e-9));
      expect(r.$3, closeTo(readings.first.$3, 1e-9));
    }
  });

  test('only a sample at full scale lights the clip', () {
    final near = ChannelMeter();
    feed(near, Float32List.fromList([0.9995, 0]));
    expect(near.clipped, isFalse);
    final full = ChannelMeter();
    feed(full, Float32List.fromList([-32767 / 32768, 0]));
    expect(full.clipped, isTrue);
  });

  test('the highest levels stay until they are reset', () {
    final m = ChannelMeter();
    feed(m, sine(1000, 0.5));
    m
      ..silence(20)
      ..reset();
    expect(m.maxPeakDb, closeTo(-6.02, 0.02));
    m.resetMax();
    expect(m.maxPeakDb, isNull);
    expect(m.maxTruePeakDb, isNull);
  });

  test('a level over full scale reads over 0', () {
    final m = ChannelMeter();
    feed(m, sine(1000, 1.5));
    expect(m.maxPeakDb, closeTo(3.52, 0.02));
  });
}
