import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/spectrum.dart';

/// The loudest band of a sine at [hz] and [db], as (Hz, dBFS).
(double, double) _sine(
  double hz,
  double db,
  SpectrumSettings s, {
  int rate = 48000,
}) {
  final n = 16384;
  final amp = math.pow(10, db / 20);
  final frame = PcmFrame(
    samples: Float32List.fromList([
      for (var i = 0; i < n; i++) amp * math.sin(2 * math.pi * hz * i / rate),
    ]),
    timestamp: Duration.zero,
    sampleRate: rate,
    channels: 1,
  );
  final bands = SpectrumReader().read(BandProcessor(s).process(frame)!, s);
  var top = 0;
  for (var i = 1; i < bands.length; i++) {
    if (bands[i] > bands[top]) top = i;
  }
  return (
    s.bandLowHz *
        math.pow(s.bandHighHz / s.bandLowHz, (top + 0.5) / bands.length),
    s.minDb + bands[top] * (s.maxDb - s.minDb),
  );
}

void main() {
  for (final w in WindowFunction.values) {
    for (final hz in [100.0, 1000.0, 3150.0, 10000.0, 18000.0]) {
      test('a sine at $hz Hz reads its level and place, ${w.name}', () {
        final s = SpectrumSettings(window: w, minDb: -90, maxDb: 0);
        for (final db in [-6.0, -20.0, -50.0]) {
          final (f, level) = _sine(hz, db, s);
          // The window's scalloping between bins: 3.9 dB without one.
          final loss = w == WindowFunction.rectangular ? 4.0 : 1.5;
          expect(level, inInclusiveRange(db - loss, db + 0.1));
          final octaves = math.log(f / hz) / math.ln2;
          expect(octaves.abs(), lessThan(hz < 200 ? 0.35 : 0.16));
        }
      });
    }
  }

  test('nothing is drawn above half the sample rate', () {
    const s = SpectrumSettings(minDb: -90, maxDb: 0);
    final (f, level) = _sine(7000, -6, s, rate: 16000);
    expect(f, closeTo(7000, 800));
    expect(level, closeTo(-6, 1.5));
  });

  test('the fall follows the time of the audio, not the frames', () {
    const s = SpectrumSettings(minDb: -90, maxDb: 0, releaseSmoothing: 0.1);
    FftFrame at(double v, int ms) => FftFrame(
      bins: Float32List(1024)..fillRange(0, 1024, v),
      bands: Float32List(64),
      timestamp: Duration(milliseconds: ms),
      sampleRate: 48000,
      bandLowHz: 20,
      bandHighHz: 20000,
    );
    final every = SpectrumReader()..read(at(0.8, 0), s);
    final seldom = SpectrumReader()..read(at(0.8, 0), s);
    late Float32List a;
    for (var ms = 32; ms <= 320; ms += 32) {
      a = every.read(at(0, ms), s);
    }
    final b = seldom.read(at(0, 320), s);
    expect(a[30], closeTo(b[30], 1e-3));
    expect(a[30], lessThan(0.2));
  });
}
