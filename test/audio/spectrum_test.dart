import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/pcm_joiner.dart';
import 'package:mpv_studio/audio/spectrum.dart';

typedef Tone = ({double hz, double left, double right});

/// The frames a tap hands over for a sum of tones: the latest 4096
/// samples of two channels, every [every] ms.
Iterable<PcmFrame> tap(
  List<Tone> tones, {
  int rate = 48000,
  int every = 33,
  double seconds = 1.2,
  double Function(double t)? gain,
}) sync* {
  for (var ms = 100; ms <= seconds * 1000; ms += every) {
    final end = ms * rate ~/ 1000;
    final s = Float32List(8192);
    for (var i = 0; i < 4096; i++) {
      final t = (end - 4096 + i) / rate;
      final g = gain?.call(t) ?? 1;
      for (final o in tones) {
        final v = g * math.sin(2 * math.pi * o.hz * t);
        s[2 * i] += o.left * v;
        s[2 * i + 1] += o.right * v;
      }
    }
    yield PcmFrame(
      samples: s,
      timestamp: Duration(milliseconds: ms),
      sampleRate: rate,
      channels: 2,
    );
  }
}

const settings = SpectrumSettings(
  minDb: -90,
  maxDb: 0,
  attackSmoothing: 1,
  releaseSmoothing: 1,
);

Tone tone(double hz, [double left = 1, double? right]) =>
    (hz: hz, left: left, right: right ?? left);

/// The levels in dBFS of what [frames] end with, and their frequencies.
List<(double, double)> levels(
  Iterable<PcmFrame> frames, {
  SpectrumSettings s = settings,
  SpectrumView view = const SpectrumView(),
}) {
  final a = SpectrumAnalyzer(s, view: view);
  late Float32List last;
  for (final f in frames) {
    if (a.push(f) case final l?) last = l;
  }
  return [
    for (final (i, v) in last.indexed)
      (
        s.bandLowHz *
            math.pow(s.bandHighHz / s.bandLowHz, (i + 0.5) / last.length),
        s.minDb + v * (s.maxDb - s.minDb),
      ),
  ];
}

(double, double) top(List<(double, double)> l) =>
    l.reduce((a, b) => a.$2 >= b.$2 ? a : b);

double at(List<(double, double)> l, double hz) => l
    .reduce(
      (a, b) =>
          (math.log(a.$1 / hz)).abs() <= (math.log(b.$1 / hz)).abs() ? a : b,
    )
    .$2;

void main() {
  for (final w in WindowFunction.values) {
    for (final size in [512, 2048, 4096]) {
      test('a tone reads its level and its place, ${w.name} $size', () {
        final s = settings.copyWith(window: w, fftSize: size);
        var worst = 0.0;
        for (final hz in [
          33.0,
          61.7,
          178.0,
          355.0,
          997.0,
          1000.0,
          3151.3,
          17777.0,
        ]) {
          final (f, db) = top(levels(tap([tone(hz, 0.5)]), s: s));
          worst = math.max(worst, (db + 6.02).abs());
          // Within a bin of its window.
          final bin = 48000 / (hz < 170 ? 16384 : size);
          expect((f - hz).abs(), lessThan(math.max(bin / 2, hz * 0.008)));
        }
        debugPrint('LEVEL ${w.name} $size worst ${worst.toStringAsFixed(3)}');
        // Without a window two tones' skirts lean on each other.
        expect(worst, lessThan(w == WindowFunction.rectangular ? 0.6 : 0.1));
      });
    }
  }

  for (final rate in [44100, 88200, 96000, 192000, 384000]) {
    test('levels hold from bass to 20 kHz at $rate Hz', () {
      final every = rate > 96000 ? 8 : 33;
      for (final hz in [50.0, 700.0, 19500.0]) {
        final (f, db) = top(
          levels(tap([tone(hz)], rate: rate, every: every, seconds: 0.7)),
        );
        expect(db, closeTo(0, 0.12), reason: '$hz');
        expect(f, closeTo(hz, math.max(3, hz * 0.008)));
      }
    });
  }

  // At a high rate the output takes its sound in blocks longer than what the
  // tap holds: some of it is missed between any two frames.
  for (final (rate, step) in [(96000, 4864), (192000, 9664)]) {
    test('no level stands still while sound is missed at $rate Hz', () {
      final a = SpectrumAnalyzer(
        const SpectrumSettings(fftSize: 2048, bandLowHz: 20, bandHighHz: 20000),
      );
      // Tones from the bass up, all 40 dB lower after a second.
      const tones = [100.0, 400.0, 1500.0, 9000.0];
      var end = 4096;
      Float64List? loud;
      for (var i = 0; end < 2 * rate; i++, end += step) {
        final s = Float32List(4096);
        for (var k = 0; k < 4096; k++) {
          final at = (end - 4096 + k) / rate;
          for (final hz in tones) {
            s[k] += (at < 1 ? 0.2 : 0.002) * math.sin(2 * math.pi * hz * at);
          }
        }
        a.push(
          PcmFrame(
            samples: s,
            timestamp: Duration(microseconds: (end / rate * 1e6).round()),
            sampleRate: rate,
            channels: 1,
          ),
        );
        if (end < rate) loud = a.rawDb;
      }
      double at(Float64List db, double hz) {
        final p = a.points * math.log(hz / 20) / math.log(1000);
        var top = double.negativeInfinity;
        for (var i = (p * 0.97).floor(); i <= (p * 1.03).ceil(); i++) {
          top = math.max(top, db[i]);
        }
        return top;
      }

      // At 192 kHz the tap holds two turns of 100 Hz, no more.
      for (final hz in tones) {
        expect(at(loud!, hz), closeTo(-13.98, 1.5), reason: '$hz');
        expect(at(a.rawDb, hz), closeTo(-53.98, 1.5), reason: '$hz later');
      }
    });
  }

  test('nothing folds back from above the audible at 96 kHz', () {
    final l = levels(tap([tone(30000)], rate: 96000));
    expect(top(l).$2, lessThan(-80));
  });

  test('two bass notes stay apart', () {
    final l = levels(tap([tone(50, 0.4), tone(65, 0.4)]));
    expect(at(l, 50), closeTo(-7.96, 0.5));
    expect(at(l, 65), closeTo(-7.96, 0.5));
    expect(at(l, 57.5), lessThan(-20));
  });

  test('each channel reads its own level', () {
    double read(double left, double right, SpectrumChannels c) => top(
      levels(tap([tone(1000, left, right)]), view: SpectrumView(channels: c)),
    ).$2;
    expect(read(1, 0, SpectrumChannels.all), closeTo(0, 0.1));
    expect(read(1, -1, SpectrumChannels.all), closeTo(0, 0.1));
    expect(read(1, 0, SpectrumChannels.left), closeTo(0, 0.1));
    expect(read(1, 0, SpectrumChannels.right), lessThan(-85));
    expect(read(1, 1, SpectrumChannels.mid), closeTo(0, 0.1));
    expect(read(1, 1, SpectrumChannels.side), lessThan(-85));
    expect(read(1, -1, SpectrumChannels.side), closeTo(0, 0.1));
    expect(read(1, -1, SpectrumChannels.mid), lessThan(-85));
  });

  test('the centre of 5.1 shows', () {
    final s = Float32List(4096 * 6);
    for (var i = 0; i < 4096; i++) {
      s[i * 6 + 2] = math.sin(2 * math.pi * 2000 * i / 48000);
    }
    final f = PcmFrame(
      samples: s,
      timestamp: Duration.zero,
      sampleRate: 48000,
      channels: 6,
    );
    expect(at(levels([f]), 2000), closeTo(0, 0.1));
  });

  test('bands keep the strongest level', () {
    final l = levels(
      tap([tone(1000)]),
      view: const SpectrumView(detail: SpectrumDetail.third),
    );
    expect(l, hasLength(30));
    expect(top(l).$2, closeTo(0, 0.1));
  });

  test('nothing is drawn above half the sample rate', () {
    final l = levels(tap([tone(7000, 0.5)], rate: 16000));
    expect(top(l).$2, closeTo(-6.02, 0.1));
    expect(at(l, 9000), -90);
  });

  test('the fall follows the audio, not the frames', () {
    final s = settings.copyWith(releaseSmoothing: 0.1);
    double after(int every) => at(
      levels(
        tap(
          [tone(3000)],
          every: every,
          seconds: 0.9,
          gain: (t) => t < 0.5 ? 1 : 0,
        ),
        s: s,
      ),
      3000,
    );
    expect(after(25), closeTo(after(50), 3));
  });

  test('the new part of overlapping frames is found', () {
    final j = PcmJoiner();
    final frames = tap([tone(440), tone(1234.5)]).take(4).toList();
    expect(j.firstNew(frames[0]), 0);
    for (final f in frames.skip(1)) {
      expect(4096 - j.firstNew(f), closeTo(33 * 48, 1));
    }
  });

  test('the cost of a frame', () {
    final frames = tap([tone(440)], seconds: 4).toList();
    for (final size in [2048, 4096]) {
      final a = SpectrumAnalyzer(settings.copyWith(fftSize: size));
      frames.take(20).forEach(a.push);
      final sw = Stopwatch()..start();
      frames.skip(20).forEach(a.push);
      debugPrint(
        'COST $size ${sw.elapsedMicroseconds ~/ (frames.length - 20)} us',
      );
    }
  });
}
