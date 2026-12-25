import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/stereo_field.dart';

const _rate = 48000;

/// Feeds [field] [seconds] of [sound], in frames that overlap as a tap's.
void _play(
  StereoField field,
  double seconds,
  (double, double) Function(double t) sound, {
  double from = 0,
  int channels = 2,
}) {
  const size = 4096, hop = 1584;
  final total = (seconds * _rate).round();
  for (var end = size; end <= total; end += hop) {
    final s = Float32List(size * channels);
    for (var i = 0; i < size; i++) {
      final (l, r) = sound(from + (end - size + i) / _rate);
      s[i * channels] = l;
      if (channels > 1) s[i * channels + 1] = r;
    }
    field.add(
      PcmFrame(
        samples: s,
        timestamp: Duration(microseconds: ((from + end / _rate) * 1e6).round()),
        sampleRate: _rate,
        channels: channels,
      ),
    );
  }
}

double _sine(double t, double hz, [double phase = 0]) =>
    0.5 * math.sin(2 * math.pi * hz * t + phase);

void main() {
  test('equal channels correlate fully', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 440), _sine(t, 440)));
    expect(f.correlation, closeTo(1, 1e-6));
  });

  test('a level apart changes nothing', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 440), _sine(t, 440) / 8));
    expect(f.correlation, closeTo(1, 1e-6));
  });

  test('opposite phase reads −1', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 440), -_sine(t, 440)));
    expect(f.correlation, closeTo(-1, 1e-6));
  });

  test('a quarter turn, and two noises, read 0', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 500), _sine(t, 500, math.pi / 2)));
    expect(f.correlation, closeTo(0, 0.01));

    // The same samples each time a frame overlaps the one before.
    final a = math.Random(1), b = math.Random(2);
    final left = [for (var i = 0; i < _rate + 9; i++) a.nextDouble() - 0.5];
    final right = [for (var i = 0; i < _rate + 9; i++) b.nextDouble() - 0.5];
    final g = StereoField();
    _play(g, 1, (t) {
      final i = (t * _rate).round();
      return (left[i], right[i]);
    });
    expect(g.correlation, closeTo(0, 0.03));
  });

  test('silence, and one side alone, have no value', () {
    final f = StereoField();
    expect(f.correlation, isNull);
    _play(f, 1, (_) => (0, 0));
    expect(f.correlation, isNull);
    _play(f, 1, (t) => (_sine(t, 440), 0), from: 1);
    expect(f.correlation, isNull);
    expect(f.trace, everyElement(isNull));
  });

  test('a mono file is the same on both sides', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 440), 0), channels: 1);
    expect(f.correlation, closeTo(1, 1e-6));
  });

  test('it forgets what is older than 600 ms', () {
    final f = StereoField();
    _play(f, 1, (t) => (_sine(t, 440), -_sine(t, 440)));
    _play(f, 0.75, (t) => (_sine(t, 440), _sine(t, 440)), from: 1);
    expect(f.correlation, greaterThan(0.9));
  });

  test('the trace has ten values a second, and thirty seconds', () {
    final f = StereoField();
    _play(f, 5, (t) => (_sine(t, 440), _sine(t, 440)));
    expect(f.trace.length, closeTo(50, 1));
    _play(f, 40, (t) => (_sine(t, 440), _sine(t, 440)), from: 5);
    expect(f.trace, hasLength(300));
  });

  group('the place of a sample', () {
    test('mono is in the middle, at its level', () {
      final p = stereoPoint(1, 0);
      expect(p.angle, 0);
      expect(p.db, closeTo(0, 1e-9));
      expect(stereoPoint(-0.5, 0).angle, closeTo(0, 1e-9));
      expect(stereoPoint(-0.5, 0).db, closeTo(-6.02, 0.01));
    });

    test('one side alone is at 45 degrees, left at the left', () {
      expect(stereoPoint(0.5, 0.5).angle, closeTo(-math.pi / 4, 1e-9));
      expect(stereoPoint(-0.5, -0.5).angle, closeTo(-math.pi / 4, 1e-9));
      expect(stereoPoint(0.5, -0.5).angle, closeTo(math.pi / 4, 1e-9));
    });

    test('opposite phase lies flat', () {
      expect(stereoPoint(0, 0.7).angle.abs(), closeTo(math.pi / 2, 1e-9));
    });
  });
}
