import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/level_difference.dart';
import 'package:mpv_studio/audio/pcm_joiner.dart';
import 'package:mpv_studio/audio/spectrogram.dart';
import 'package:mpv_studio/audio/spectrum.dart';
import 'package:mpv_studio/audio/stereo_meter.dart';

import 'tap_frames.dart';

void main() {
  for (final (name, rate, step) in [
    ('no hole 48k', 48000, 1600),
    ('late frames 48k (150 ms)', 48000, 7200),
    ('ao=null 96k', 96000, 4864),
  ]) {
    test('true peak of a -6.02 dBFS 997 Hz tone: $name', () {
      final m = StereoMeter(minDb: -60, truePeak: true);
      final x = tone(997, 0.5, rate);
      for (var end = 8192; end < rate * 5; end += step) {
        m.add(tapFrame(end, rate, x), position: const Duration(seconds: 1));
      }
      expect(m.left.maxTruePeakDb, closeTo(-6.02, 0.1));
    });
  }

  test('bars come back from one infinite sample', () {
    final m = StereoMeter(minDb: -60, truePeak: true);
    final x = tone(997, 0.1, 48000);
    for (var end = 4096; end < 480000; end += 1600) {
      m.add(
        tapFrame(end, 48000, (n, c) => n == 9000 ? double.infinity : x(n, c)),
        position: const Duration(seconds: 1),
      );
    }
    expect(m.left.peak.db, closeTo(-20, 1));
  });

  test('the RMS is a number while a NaN is in its window', () {
    final m = StereoMeter(minDb: -60, truePeak: true);
    final x = tone(997, 0.1, 48000);
    m.add(
      tapFrame(4096, 48000, (n, c) => n == 2000 ? double.nan : x(n, c)),
      position: const Duration(seconds: 1),
    );
    expect(m.left.rmsDb.isNaN, isFalse);
  });

  for (final (name, rate, step) in [
    ('192k block 21.3 ms', 192000, 4096),
    ('96k late 45 ms', 96000, 4320),
    ('48k', 48000, 1600),
  ]) {
    test('level match says something in 60 s: $name', () {
      final d = LevelDifference();
      final x = tone(997, 0.25, rate), y = tone(997, 0.5, rate);
      for (var end = rate; end < rate * 60; end += step) {
        d.addInput(tapFrame(end, rate, x, ch: 1));
        d.addOutput(tapFrame(end, rate, y, ch: 1));
      }
      expect(d.ready || d.hopeless, isTrue);
    });
  }

  for (final (rate, fft, step) in [
    (352800, 2048, 7526),
    (192000, 2048, 4096),
    (192000, 512, 4096),
    (192000, 1024, 4096),
  ]) {
    test('the bass moves at $rate, FFT $fft', () {
      final a = SpectrumAnalyzer(
        SpectrumSettings(fftSize: fft, bandLowHz: 20, bandHighHz: 20000),
      );
      double at(double hz) {
        final i = (math.log(hz / 20) / math.log(1000) * 1024).floor();
        return a.rawDb.sublist(math.max(0, i - 20), i + 20).reduce(math.max);
      }

      double x(int n, int c) {
        final g = n < 2 * rate ? 0.5 : 0.005;
        return g * math.sin(2 * math.pi * 60 * n / rate) / 2 +
            g * math.sin(2 * math.pi * 200 * n / rate) / 2;
      }

      (double, double)? loud;
      for (var end = 8192; end < 4 * rate; end += step) {
        a.push(tapFrame(end, rate, x));
        if (loud == null && end > 1.9 * rate) loud = (at(60), at(200));
      }
      expect(loud!.$1, greaterThan(-30));
      expect(loud.$1 - at(60), greaterThan(20));
    });
  }

  test('sound goes on after a pause: no sample counts twice', () {
    final j = PcmJoiner();
    final r = math.Random(1);
    final noise = [for (var i = 0; i < 20000; i++) r.nextDouble()];
    double x(int n, int c) => noise[n];
    j.firstNew(tapFrame(8192, 48000, x));
    final from = j.firstNew(
      tapFrame(8192 + 1024, 48000, x, at: const Duration(seconds: 5)),
    );
    expect(from, 4096 - 1024);
  });

  test('a spectrogram counts the time that passed', () {
    const rate = 96000;
    final a = SpectrumAnalyzer(SpectrumSettings.defaults, linearRows: 64);
    final g = Spectrogram(rows: 64);
    final x = tone(997, 0.5, rate);
    for (var end = 4096; end < 10 * rate; end += 4864) {
      if (a.push(tapFrame(end, rate, x)) != null) {
        g.add(a.rawDb, a.linearDb, a.covered, missed: a.missed);
      }
    }
    expect(g.end * 0.04, closeTo(10, 0.3));
  });

  for (final (rate, step) in [(48000, 1600), (96000, 4864), (192000, 4096)]) {
    // A tone of -12 dBFS: the spread of its level, and what is read two
    // octaves and more under a 3 kHz one, where there is nothing.
    test('levels at $rate, step $step', () {
      var worst = 0.0, ghost = -200.0;
      for (final hz in [60.0, 150.0, 400.0, 3000.0]) {
        final a = SpectrumAnalyzer(SpectrumSettings.defaults);
        var lo = 200.0, hi = -200.0;
        final x = tone(hz, 0.25, rate);
        for (var end = 8192; end < 4 * rate; end += step) {
          if (a.push(tapFrame(end, rate, x)) == null || end < 2 * rate) {
            continue;
          }
          int i(double f) => (math.log(f / 20) / math.log(1000) * 1024).floor();
          final at = a.rawDb.sublist(i(hz) - 8, i(hz) + 9).reduce(math.max);
          lo = math.min(lo, at);
          hi = math.max(hi, at);
          if (hz == 3000) {
            ghost = math.max(
              ghost,
              a.rawDb.sublist(0, i(700)).reduce(math.max),
            );
          }
        }
        worst = math.max(worst, math.max(hi + 12.04, -12.04 - lo));
      }
      expect(worst, lessThan(1.5));
      expect(ghost, lessThan(-60));
    });
  }

  test('the true peak after a pause and a resume', () {
    final m = StereoMeter(minDb: -60, truePeak: true);
    const rate = 48000;
    final x = tone(997, 0.5, rate);
    void add(int end, double pause) => m.add(
      tapFrame(
        end,
        rate,
        x,
        at: Duration(microseconds: ((end / rate + pause) * 1e6).round()),
      ),
      position: const Duration(seconds: 1),
    );
    var end = 8192;
    for (var i = 0; i < 30; i++, end += 1600) {
      add(end, 0);
    }
    final before = m.left.maxTruePeakDb;
    final all = <double>[];
    for (var p = 1; p < 9; p++, end += 1024) {
      add(end, p * 3.0);
      all.add(m.left.maxTruePeakDb!);
    }
    expect(m.left.maxTruePeakDb, closeTo(before!, 0.1));
  });
}
