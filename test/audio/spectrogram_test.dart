import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/spectrogram.dart';
import 'package:mpv_studio/audio/spectrum.dart';

const _rate = 48000;

/// The levels of [seconds] of [sound], in a spectrogram.
Spectrogram _heard(
  double seconds,
  double Function(double t) sound, {
  void Function(SpectrumAnalyzer a)? onRead,
}) {
  final a = SpectrumAnalyzer(
    const SpectrumSettings(fftSize: 2048, bandLowHz: 20, bandHighHz: 20000),
    linearRows: 512,
  );
  final g = Spectrogram();
  const size = 4096, hop = 1584;
  for (var end = size; end <= seconds * _rate; end += hop) {
    final s = Float32List(size);
    for (var i = 0; i < size; i++) {
      s[i] = sound((end - size + i) / _rate);
    }
    final f = PcmFrame(
      samples: s,
      timestamp: Duration(microseconds: (end / _rate * 1e6).round()),
      sampleRate: _rate,
      channels: 1,
    );
    if (a.push(f) != null) {
      g.add(a.rawDb, a.linearDb, a.covered);
      onRead?.call(a);
    }
  }
  return g;
}

int _row(Uint8List of, int column) {
  var top = 0;
  for (var r = 1; r < 512; r++) {
    if (of[column * 512 + r] > of[column * 512 + top]) top = r;
  }
  return top;
}

void main() {
  test('sound missed for a moment draws nothing of its own', () {
    // A page held up for 200 ms: the tone goes on with a hole in it.
    for (final late in [0.2, 0.2137]) {
      var worst = -200.0;
      var end = 4096;
      final a = SpectrumAnalyzer(
        const SpectrumSettings(fftSize: 2048, bandLowHz: 20, bandHighHz: 20000),
        linearRows: 512,
      );
      for (var i = 0; i < 90; i++) {
        final s = Float32List(4096);
        for (var k = 0; k < 4096; k++) {
          s[k] = 0.5 * math.sin(2 * math.pi * 997 * (end - 4096 + k) / _rate);
        }
        final read = a.push(
          PcmFrame(
            samples: s,
            timestamp: Duration(microseconds: (end / _rate * 1e6).round()),
            sampleRate: _rate,
            channels: 1,
          ),
        );
        if (read != null && i > 20) {
          // Well above the tone and well below it.
          for (final r in [100, 200, 300]) {
            worst = math.max(worst, a.linearDb[r]);
          }
          worst = math.max(worst, a.rawDb[a.points ~/ 8]);
        }
        end += 1584;
        if (i == 40) end += (late * _rate).round();
        // Back, as a seek.
        if (i == 65) end -= _rate;
      }
      expect(worst, lessThan(-90));
    }
  });

  test('a tone is at its frequency and its level, on both scales', () {
    const hz = 5000.0;
    final g = _heard(1, (t) => 0.5 * math.sin(2 * math.pi * hz * t));
    final c = g.end - 1;
    final log = _row(g.log, c), linear = _row(g.linear, c);
    final logHz = 20 * math.pow(1000, 1 - (log + 0.5) / 512);
    final linearHz = 20 + 19980 * (1 - (linear + 0.5) / 512);
    expect(logHz, closeTo(hz, hz * 0.014));
    expect(linearHz, closeTo(hz, 40));
    for (final v in [g.log[c * 512 + log], g.linear[c * 512 + linear]]) {
      expect(Spectrogram.dbOf(v), closeTo(-6.02, 0.5));
    }
  });

  test('a column is 40 ms', () {
    final g = _heard(4, (t) => 0.5 * math.sin(2 * math.pi * 440 * t));
    expect(g.end, closeTo(100, 3));
  });

  test('a sound that stops leaves no trail', () {
    final g = _heard(
      2,
      (t) => t < 1 ? 0.5 * math.sin(2 * math.pi * 5000 * t) : 0,
    );
    final row = _row(g.log, 10);
    // The window of the highs is 43 ms long; a frame is 33 ms.
    double at(double seconds) =>
        Spectrogram.dbOf(g.log[(seconds / 0.04).floor() * 512 + row]);
    expect(at(0.9), greaterThan(-8));
    expect(at(1.2), lessThan(-120));
  });

  test('a break is empty, and there is one', () {
    final g = Spectrogram(columns: 100, rows: 8);
    final level = Float64List(8)..fillRange(0, 8, -20);
    g
      ..breakOff()
      ..add(level, level, 0.04);
    expect(g.end, 1);
    g
      ..breakOff()
      ..breakOff()
      ..add(level, level, 0.04);
    expect(g.end, 2 + Spectrogram.gapColumns);
    expect(g.log[1 * 8], Spectrogram.none);
    expect(g.log[(g.end - 1) * 8], Spectrogram.byteOf(-20));
    // The break takes no time.
    expect(g.ago(g.end - 1), closeTo(0.04, 1e-9));
    expect(g.ago(0), closeTo(0.08, 1e-9));
  });

  test('cleared, the old columns are gone', () {
    final g = Spectrogram(columns: 10, rows: 8);
    final level = Float64List(8);
    for (var i = 0; i < 25; i++) {
      g.add(level, level, 0.04);
    }
    expect((g.start, g.end), (15, 25));
    g.clear();
    expect(g.start, g.end);
  });

  test('the greys are even in lightness', () {
    for (final dark in [true, false]) {
      final greys = evenGreys(dark: dark);
      double lightness(int v) {
        final s = v / 255;
        final y = s <= 0.04045
            ? s / 12.92
            : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
        return y > 0.008856 ? 116 * math.pow(y, 1 / 3) - 16 : 903.3 * y;
      }

      final step = (lightness(greys[255]) - lightness(greys[0])) / 255;
      expect(step.sign, dark ? 1 : -1);
      for (var i = 0; i < 256; i++) {
        expect(
          lightness(greys[i]),
          closeTo(lightness(greys[0]) + step * i, 0.6),
        );
      }
    }
  });

  group('the tilt', () {
    List<double> levels(SpectrumTilt tilt, double hz, double amp) {
      const spec = SpectrumSettings(
        fftSize: 2048,
        bandLowHz: 20,
        bandHighHz: 20000,
        attackSmoothing: 1,
        releaseSmoothing: 1,
        minDb: -90,
        maxDb: 0,
      );
      final a = SpectrumAnalyzer(spec, tilt: tilt);
      Float32List? drawn;
      for (var k = 0; k < 30; k++) {
        final s = Float32List(4096);
        for (var i = 0; i < 4096; i++) {
          s[i] = amp * math.sin(2 * math.pi * hz * (k * 1584 + i) / _rate);
        }
        drawn =
            a.push(
              PcmFrame(
                samples: s,
                timestamp: Duration(
                  microseconds: ((k * 1584 + 4096) / _rate * 1e6).round(),
                ),
                sampleRate: _rate,
                channels: 1,
              ),
            ) ??
            drawn;
      }
      double top(Float32List of) => of.reduce(math.max) * 90 - 90;
      return [top(drawn!), top(a.trueLevels!), a.rawDb.reduce(math.max)];
    }

    test('adds its dB each octave, around 1 kHz', () {
      for (final (tilt, hz, more) in [
        (SpectrumTilt.fourHalf, 4000.0, 9.0),
        (SpectrumTilt.fourHalf, 1000.0, 0.0),
        (SpectrumTilt.three, 250.0, -6.0),
        (SpectrumTilt.none, 8000.0, 0.0),
      ]) {
        final [drawn, real, raw] = levels(tilt, hz, 0.1);
        expect(drawn, closeTo(-20 + more, 0.2), reason: '$tilt at $hz');
        expect(real, closeTo(-20, 0.2));
        expect(raw, closeTo(-20, 0.2));
      }
    });

    test('comes before the cut: what it lifts off the floor shows', () {
      final [drawn, real, _] = levels(SpectrumTilt.fourHalf, 16000, 1.6e-5);
      // The drawing cuts it off; the reading does not.
      expect(real, closeTo(-95.9, 0.5));
      expect(drawn, closeTo(-95.9 + 18, 0.5));
    });
  });

  test('what is held is the highest, until it is cleared', () {
    final h = SpectrumHold();
    expect(h.db, isNull);
    h
      ..take(Float64List.fromList([-20, -50]))
      ..take(Float64List.fromList([-30, -40]));
    expect(h.db, [-20, -40]);
    h.clear();
    expect(h.db, isNull);
  });
}
