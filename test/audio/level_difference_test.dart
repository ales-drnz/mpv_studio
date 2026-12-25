import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/k_weighting.dart';
import 'package:mpv_studio/audio/level_difference.dart';

/// The frame of a tap that ends at [end] seconds of the track.
PcmFrame _frame(
  double end,
  double Function(double t) sound, {
  int rate = 48000,
  int channels = 2,
}) {
  const size = 4096;
  final s = Float32List(size * channels);
  final last = (end * rate).round();
  for (var i = 0; i < size; i++) {
    final v = sound((last - size + 1 + i) / rate);
    for (var c = 0; c < channels; c++) {
      s[i * channels + c] = v;
    }
  }
  return PcmFrame(
    samples: s,
    timestamp: Duration(microseconds: (last / rate * 1e6).round()),
    sampleRate: rate,
    channels: channels,
  );
}

double _db(double db) => math.pow(10, db / 20).toDouble();

/// Plays [seconds] of [input] through a chain that gives [output].
LevelDifference _measure(
  double Function(double t) input,
  double Function(double t) output, {
  double seconds = 4,
  int rate = 48000,
  double ahead = 0,
}) {
  final d = LevelDifference();
  for (var t = 1.0; t < 1 + seconds; t += 0.033) {
    d.addInput(_frame(t + ahead, input, rate: rate));
    d.addOutput(_frame(t, output, rate: rate));
  }
  return d;
}

double _tone(double t, [double hz = 1000]) =>
    0.25 * math.sin(2 * math.pi * hz * t);

void main() {
  test('a tone at 997 Hz and full scale reads −3.01 LUFS', () {
    for (final rate in [44100, 48000, 96000]) {
      final k = KWeighting(rate);
      var sum = 0.0;
      for (var i = 0; i < 2 * rate; i++) {
        final y = k.next(math.sin(2 * math.pi * 997 * i / rate));
        if (i >= rate) sum += y * y;
      }
      expect(lufsOf(sum / rate), closeTo(-3.01, 0.02), reason: '$rate Hz');
    }
  });

  test('a gain reads as itself', () {
    for (final g in [6.0, -4.5, 0.0]) {
      final d = _measure(_tone, (t) => _tone(t) * _db(g));
      expect(d.value, closeTo(g, 0.01));
    }
  });

  test('at 44.1 and 96 kHz too', () {
    for (final rate in [44100, 96000]) {
      final d = _measure(_tone, (t) => _tone(t) * _db(3), rate: rate);
      expect(d.value, closeTo(3, 0.01), reason: '$rate Hz');
    }
  });

  test('it weighs what the ear does: a bass boost counts less', () {
    double mix(double t, double bass) => _tone(t) + bass * _tone(t, 40);
    final d = _measure((t) => mix(t, 1), (t) => mix(t, _db(6)));
    expect(d.value, inExclusiveRange(0.3, 3));
  });

  test('nothing before three seconds of the same passage', () {
    expect(_measure(_tone, _tone, seconds: 2.5).value, isNull);
    expect(_measure(_tone, _tone, seconds: 3.5).value, isNotNull);
  });

  test('silence does not count', () {
    final d = _measure((_) => 0, (_) => 0, seconds: 6);
    expect(d.value, isNull);
    expect(d.hopeless, isFalse);
  });

  test('a delay of 25 ms does not matter', () {
    double sound(double t) => _tone(t) * (0.6 + 0.4 * math.sin(3 * t));
    final d = _measure(sound, (t) => sound(t - 0.025) * _db(-3), seconds: 6);
    expect(d.value, closeTo(-3, 0.1));
  });

  test('a chain that looks far ahead cannot be measured, and says so', () {
    final d = _measure(_tone, _tone, seconds: 9, ahead: 16);
    expect(d.value, isNull);
    expect(d.hopeless, isTrue);
  });

  test('once ready it stays', () {
    final d = _measure(_tone, (t) => _tone(t) * _db(2));
    final v = d.value;
    for (var t = 9.0; t < 14; t += 0.033) {
      d.addInput(_frame(t, _tone));
      d.addOutput(_frame(t, (t) => _tone(t) * _db(12)));
    }
    expect(d.value, v);
  });

  test('a jump back starts over', () {
    final d = LevelDifference();
    for (final from in [50.0, 10.0]) {
      for (var t = from; t < from + 2; t += 0.033) {
        d.addInput(_frame(t, _tone));
        d.addOutput(_frame(t, _tone));
      }
    }
    expect(d.value, isNull);
  });
}
