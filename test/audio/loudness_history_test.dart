import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/loudness_history.dart';

const _l = Loudness(momentary: -14, shortTerm: -15, integrated: -16);

void _play(LoudnessHistory h, double from, double to) {
  for (var i = 0; from + i / 10 <= to + 1e-9; i++) {
    h.add(_l, Duration(milliseconds: ((from + i / 10) * 1000).round()));
  }
}

void main() {
  test('what plays on is one run', () {
    final h = LoudnessHistory();
    _play(h, 0, 20);
    expect(h.runs, hasLength(1));
    expect(h.runs.single.why, isNull);
    expect(h.seconds, closeTo(20, 0.01));
  });

  test('a jump is a break, with both its ends', () {
    final h = LoudnessHistory();
    _play(h, 0, 50);
    _play(h, 66, 80);
    expect(h.runs, hasLength(2));
    expect(h.runs.last.why, LoudnessBreak.jump);
    expect(h.runs.last.detail, '0:50 to 1:06');
  });

  test('a jump back too, however short', () {
    final h = LoudnessHistory();
    _play(h, 0, 10);
    _play(h, 9, 12);
    expect(h.runs.last.why, LoudnessBreak.jump);
  });

  test('a seek under the usual step is one when the player says so', () {
    final h = LoudnessHistory();
    _play(h, 0, 10);
    h.breakOff(LoudnessBreak.jump);
    _play(h, 11, 12);
    expect(h.runs, hasLength(2));
  });

  test('a change of the chain says where', () {
    final h = LoudnessHistory();
    _play(h, 100, 122);
    h.breakOff(LoudnessBreak.chain);
    _play(h, 122.1, 130);
    expect(h.runs.last.why, LoudnessBreak.chain);
    expect(h.runs.last.detail, '2:02');
  });

  test('a new track is not called a jump', () {
    final h = LoudnessHistory();
    _play(h, 100, 122);
    h.breakOff(LoudnessBreak.track);
    h.breakOff(LoudnessBreak.jump);
    _play(h, 0, 5);
    expect(h.runs.last.why, LoudnessBreak.track);
    expect(h.runs.last.detail, isNull);
  });

  test('the seek that ends the start of a track is no jump', () {
    final h = LoudnessHistory();
    _play(h, 100, 122);
    h.breakOff(LoudnessBreak.track);
    _play(h, 0, 0.2);
    h.breakOff(LoudnessBreak.jump);
    _play(h, 0.3, 5);
    expect(h.runs, hasLength(2));
    expect(h.runs.last.why, LoudnessBreak.track);
  });

  test('breaks in a row are one', () {
    final h = LoudnessHistory();
    _play(h, 0, 30);
    for (final at in [40.0, 60.0, 90.0]) {
      _play(h, at, at + 0.2);
    }
    _play(h, 120, 130);
    expect(h.runs, hasLength(2));
    expect(h.runs.last.detail, '0:30 to 2:00');
  });

  test('the floor the meter starts at is no reading', () {
    final h = LoudnessHistory()
      ..add(
        const Loudness(momentary: -120.7, shortTerm: -120.7, integrated: -70),
        Duration.zero,
      );
    final p = h.runs.single.points.single;
    expect((p.momentary, p.shortTerm, p.integrated), (null, null, null));
  });

  test('a paused position adds nothing', () {
    final h = LoudnessHistory();
    _play(h, 0, 5);
    final n = h.runs.single.points.length;
    for (var i = 0; i < 20; i++) {
      h.add(_l, const Duration(seconds: 5));
    }
    expect(h.runs.single.points, hasLength(n));
  });

  test('it keeps the latest seconds only', () {
    final h = LoudnessHistory(keep: 60);
    _play(h, 0, 30);
    _play(h, 100, 200);
    expect(h.seconds, closeTo(60, 0.2));
    expect(h.runs, hasLength(1));
    expect(h.runs.last.end, closeTo(200, 0.01));
  });
}
