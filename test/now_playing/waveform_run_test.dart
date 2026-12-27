import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show WaveformData;
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_motion.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_scope.dart';

/// A stopwatch the test moves.
class _Clock implements Stopwatch {
  bool _running = false;
  double _micros = 0;

  void pass(double secs) {
    if (_running) _micros += secs * 1e6;
  }

  @override
  bool get isRunning => _running;
  @override
  int get elapsedMicroseconds => _micros.round();
  @override
  void start() => _running = true;
  @override
  void stop() => _running = false;
  @override
  void reset() => _micros = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The samples of a tone, there while [there] is set.
class _Tone extends ChangeNotifier implements WaveformSamples {
  static const hz = 146.83;
  bool there = true;

  @override
  SamplesState get state => SamplesState.ready;
  @override
  int get rate => 44100;
  @override
  double get originSecs => 0;

  @override
  bool copy(int first, Float32List out) {
    if (!there) return false;
    for (var i = 0; i < out.length; i++) {
      final turns = 2 * math.pi * hz * (first + i) / rate;
      out[i] = 0.4 * math.sin(turns) + 0.2 * math.sin(2 * turns + 1);
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Clock clock;
  late WaveformMotion motion;
  late _Tone tone;
  const frame = 1 / 60;
  const closest = 32 / 44100;

  /// The time the playback is really at, and that of the frames.
  late double played, now;

  Duration at(double secs) => Duration(microseconds: (secs * 1e6).round());

  setUp(() {
    clock = _Clock();
    tone = _Tone();
    played = 100;
    now = 0;
    motion = WaveformMotion(clock)
      ..width = 1000
      ..samples = tone
      ..source(duration: const Duration(seconds: 300))
      ..allow(closest);
  });

  void play() {
    motion.playhead.begin(position: at(played), rate: 1, playing: true);
    motion.arrange(follow: true);
  }

  /// One frame, built [late] seconds after its time.
  void step({double dt = frame, double late = 0, bool follow = true}) {
    played += dt * motion.playhead.rate;
    now += dt;
    clock.pass(dt + late);
    motion.frame(dt);
    motion.arrange(follow: follow, now: now);
    clock.pass(-late);
  }

  void steps(int n) {
    for (var i = 0; i < n; i++) {
      step();
    }
  }

  void zoomTo(double window) => motion.zoom(window / motion.view.visibleSecs);

  double headX() => motion.view.headX(motion.shown, motion.width);

  group('between 0.2 and 5 s', () {
    test('the playhead stands in the middle and the sound runs evenly, '
        'whatever the clocks say', () {
      play();
      zoomTo(1);
      steps(60);
      expect(headX(), closeTo(500, 1e-6));
      final rnd = math.Random(3);
      final moves = <double>[];
      var left = motion.view.viewStartAbs;
      for (var i = 0; i < 600; i++) {
        // Built up to 4 ms late; every 50 ms an event up to 5 ms off.
        step(late: rnd.nextDouble() * 0.004);
        if (i % 3 == 0) {
          motion.heard(at(played + rnd.nextDouble() * 0.01 - 0.005));
        }
        moves.add((motion.view.viewStartAbs - left) * 1000);
        left = motion.view.viewStartAbs;
        expect(headX(), closeTo(500, 1e-6));
      }
      // 16.67 pixels a frame; the least tremble is under what shows.
      for (final m in moves) {
        expect(m, closeTo(frame * 1000, 0.5));
      }
      expect(left + 0.5, closeTo(played, 0.006));
    });

    test('it is reached without a jump, and left without one', () {
      play();
      zoomTo(20);
      steps(5);
      motion.scrollTo(98);
      motion.arrange(follow: true);
      steps(1);
      motion.zoom(0.1, glide: true);
      var x = headX();
      for (var i = 0; i < 90; i++) {
        step();
        // A fifth of the width a frame at the most, on the way.
        expect((headX() - x).abs(), lessThan(200), reason: 'frame $i');
        x = headX();
      }
      expect(motion.runs, isTrue);
      expect(x, closeTo(500, 1e-6));
      motion.zoom(10, glide: true);
      for (var i = 0; i < 30; i++) {
        step();
        expect((headX() - x).abs(), lessThan(20));
        x = headX();
      }
      expect(motion.runs, isFalse);
    });

    test('at the start and the end of the track the playhead moves', () {
      played = 0;
      play();
      zoomTo(2);
      steps(6);
      expect(motion.view.viewStartAbs, 0);
      expect(headX(), closeTo(50, 4));
      steps(120);
      expect(headX(), closeTo(500, 1));
      motion.seekTo(at(played = 299.5));
      steps(20);
      expect(motion.view.viewStartAbs, 298);
      expect(headX(), greaterThan(750));
      steps(60);
      expect(headX(), closeTo(1000, 1e-6));
      expect(motion.moves, isFalse, reason: 'nothing asks for frames');
    });

    test('a pause on the way to the middle does not jump', () {
      play();
      zoomTo(2);
      motion.panBy(-300);
      motion.rejoin();
      steps(3);
      final x = headX();
      expect((x - 500).abs(), greaterThan(100));
      motion.playhead.setPlaying(false);
      motion.arrange(follow: true);
      expect(headX(), closeTo(x, 5));
      steps(60);
      expect(headX(), closeTo(500, 1e-6));
      expect(motion.moves, isFalse);
    });

    test('a change of rate does not jump', () {
      play();
      zoomTo(1);
      steps(40);
      for (final rate in [2.0, 0.25, 4.0, 1.0]) {
        final from = motion.view.viewStartAbs;
        motion.setRate(rate);
        step();
        expect(
          motion.view.viewStartAbs - from,
          closeTo(frame * rate, 0.002),
          reason: '$rate',
        );
        steps(20);
      }
    });

    test('a position from before the seek is left out', () {
      play();
      zoomTo(1);
      steps(10);
      motion.seekTo(at(played = 50));
      expect(motion.heard(at(100.2)), isFalse);
      step();
      expect(motion.view.viewStartAbs, closeTo(49.5, 0.1));
      motion.seekDone(at(played));
      expect(motion.heard(at(played + 0.01)), isTrue);
    });
  });

  group('the oscilloscope', () {
    setUp(() {
      play();
      zoomTo(closest);
      steps(30);
    });

    test('stands still on a tone, the playhead in the middle', () {
      expect(motion.view.scope, isTrue);
      var from = motion.view.viewStartAbs;
      for (var i = 0; i < 300; i++) {
        step();
        if (i % 6 == 0) motion.heard(at(played + (i % 5 - 2) * 0.002));
        expect(headX(), closeTo(500, 1e-6));
        final turns = (motion.view.viewStartAbs - from) * _Tone.hz;
        final off = (turns - turns.roundToDouble()) / _Tone.hz / closest;
        expect(off.abs() * 1000, lessThan(0.5), reason: 'pixels, frame $i');
        expect(
          (motion.view.viewStartAbs + closest / 2 - motion.head).abs(),
          lessThanOrEqualTo(WaveformScope.reach + 1e-9),
        );
        from = motion.view.viewStartAbs;
      }
    });

    test('draws at most some 80 times a second', () {
      var drawn = 0;
      for (var i = 0; i < 240; i++) {
        clock.pass(1 / 240);
        if (motion.frame(1 / 240)) drawn++;
      }
      expect(drawn, inInclusiveRange(55, 88));
    });

    test('a zoom, by a button or the wheel, goes on following', () {
      for (final x in [null, 900.0]) {
        for (final factor in [2.0, 0.5]) {
          motion.zoom(factor, x: x, glide: true);
          for (var i = 0; i < 30; i++) {
            step();
            expect(motion.holds, isFalse, reason: 'x $x, frame $i');
            expect(headX(), closeTo(500, 1e-6));
          }
          expect(motion.runs, isTrue);
        }
      }
    });

    test('a zoom while a seek is on its way goes on following', () {
      motion
        ..seekTo(at(120))
        ..playhead.setStalled(true, at(120));
      motion.zoom(0.5, x: 900, glide: true);
      steps(3);
      motion.playhead.setStalled(false, at(120));
      played = 120;
      steps(60);
      expect(motion.holds, isFalse);
      expect(motion.runs, isTrue);
      expect(headX(), closeTo(500, 1e-6));
    });

    test('a pause settles exactly on the position, then nothing moves', () {
      motion.playhead.setPlaying(false);
      motion.arrange(follow: true);
      expect(motion.view.scope, isFalse);
      expect(motion.moves, isTrue);
      steps(60);
      expect(motion.moves, isFalse);
      final head = motion.position.inMicroseconds / 1e6;
      final middle = motion.view.viewStartAbs + closest / 2;
      expect(middle, closeTo(head, 0.6e-6));
      expect(headX(), closeTo(500, 1e-6));
      // On again from there.
      motion.playhead.setPlaying(true);
      motion.arrange(follow: true);
      steps(3);
      expect(motion.view.scope, isTrue);
    });

    test('begins under 0.2 s and ends over 0.24, once each', () {
      final seen = <bool>[];
      for (final w in [0.21, 0.199, 0.21, 0.23, 0.199, 0.25, 0.21]) {
        zoomTo(w);
        step();
        seen.add(motion.view.scope);
      }
      expect(seen, [true, true, true, true, true, false, false]);
    });

    test('with samples missing it holds a moment, then goes on', () {
      final held = motion.view.viewStartAbs;
      tone.there = false;
      step();
      step();
      expect(motion.view.viewStartAbs, held);
      steps(20);
      expect(motion.view.viewStartAbs + closest / 2, closeTo(played, 0.05));
      tone.there = true;
      steps(2);
      expect(motion.view.scope, isTrue);
    });

    test('a loop of a few ms keeps the view inside its reach', () {
      motion.loop = (played, played + 0.005);
      final a = played;
      for (var i = 0; i < 120; i++) {
        if (i % 3 == 0) motion.heard(at(a + (i % 5) * 0.001));
        step();
        final middle = motion.view.viewStartAbs + closest / 2;
        expect(middle, inInclusiveRange(a - 0.0125, a + 0.0175));
      }
    });
  });

  group('a view the user moved', () {
    test('holds under 5 s until Follow or a seek', () {
      play();
      zoomTo(1);
      steps(30);
      motion.panBy(40);
      motion.arrange(follow: true);
      final from = motion.view.viewStartAbs;
      steps(120);
      expect(motion.view.viewStartAbs, from);
      expect(motion.holds, isTrue);
      expect(motion.viewMoves, isFalse);
      expect(motion.untilSeen, double.infinity);
      motion.rejoin();
      steps(60);
      expect(motion.holds, isFalse);
      expect(headX(), closeTo(500, 1e-6));
      motion.panBy(-4000);
      steps(2);
      expect(motion.holds, isTrue);
      motion.seekTo(at(played = 200));
      steps(60);
      expect(motion.runs, isTrue);
      expect(headX(), closeTo(500, 1e-6));
    });

    test('is let go by the whole track, and by a scrollbar that is gone', () {
      play();
      zoomTo(1);
      steps(30);
      motion
        ..panBy(4000)
        ..holdScroll(true);
      steps(1);
      expect(motion.holds, isTrue);
      motion.fit();
      steps(1);
      // No bar to let go of any more.
      zoomTo(1);
      expect(motion.holds, isFalse);
      steps(40);
      expect(motion.runs, isTrue);
      expect(headX(), closeTo(500, 1e-6));
    });

    test('a seek while a zoom closes in on the pointer rejoins it', () {
      play();
      zoomTo(1);
      steps(30);
      motion.panBy(400);
      steps(1);
      motion.zoom(0.6, x: 900, glide: true);
      steps(2);
      motion.seekTo(at(played = 200));
      steps(60);
      expect(motion.holds, isFalse);
      expect(headX(), closeTo(500, 1e-6));
    });

    test('paused, a click in it does not move it', () {
      motion
        ..playhead.begin(position: at(100), rate: 1, playing: false)
        ..arrange(follow: true)
        ..zoom(closest / 300);
      motion.arrange(follow: true);
      final from = motion.view.viewStartAbs;
      final to = motion.timeAt(800);
      motion.seekTo(to);
      motion.arrange(follow: true);
      expect(motion.view.viewStartAbs, from);
      // The nearest sample, and the playhead exactly on it.
      final n = (from + 0.8 * closest) * 44100;
      expect(
        headX(),
        closeTo((n.round() / 44100 - from) / closest * 1000, 1e-3),
      );
    });

    test('a zoom around the pointer keeps the time under it', () {
      motion
        ..playhead.begin(position: at(100), rate: 1, playing: false)
        ..arrange(follow: true);
      final under = motion.view.secsAtX(700, 1000);
      for (var i = 0; i < 30; i++) {
        motion.zoom(0.6, x: 700, glide: true);
        step();
        motion.arrange(follow: true);
      }
      steps(60);
      expect(motion.view.visibleSecs, closeTo(closest, 1e-12));
      expect(motion.view.secsAtX(700, 1000), closeTo(under, 1e-9));
    });
  });

  group('to the samples', () {
    test('it glides to the playhead, and back to the whole track', () {
      play();
      motion.toSamples();
      var last = motion.view.visibleSecs;
      expect(last, lessThan(300), reason: 'the first frame answers');
      for (var i = 0; i < 70; i++) {
        step();
        expect(motion.view.visibleSecs, lessThanOrEqualTo(last));
        last = motion.view.visibleSecs;
      }
      expect(last, closest);
      expect(headX(), closeTo(500, 1e-6));
      motion.fit(glide: true);
      steps(70);
      expect(motion.view.visibleSecs, 300);
      expect(motion.view.canZoomOut, isFalse);
    });

    test('asked for too early, it goes on once they can be read', () {
      motion.allow(5);
      play();
      motion.toSamples();
      steps(70);
      expect(motion.view.visibleSecs, 5);
      motion.allow(closest);
      steps(70);
      expect(motion.view.visibleSecs, closest);
      // No longer to be had: as near as the overview is good for.
      motion.allow(5);
      expect(motion.view.visibleSecs, 5);
    });
  });

  test('with motion reduced it pages, twice a second at the most', () {
    motion.playhead.begin(position: at(100), rate: 1, playing: true);
    motion
      ..arrange(follow: true, still: true)
      ..toSamples()
      ..arrange(follow: true, still: true, now: 1);
    expect(motion.view.visibleSecs, closest);
    final starts = <double>{};
    for (var i = 0; i < 180; i++) {
      clock.pass(frame);
      motion.arrange(follow: true, still: true, now: 1 + i * frame);
      starts.add(motion.view.viewStartAbs);
      expect(motion.viewMoves, isFalse);
    }
    expect(starts.length, inInclusiveRange(5, 7));
  });

  test('a live stream that starts ends a zoom under way', () {
    motion = WaveformMotion(clock)..width = 1000;
    motion.zoom(0.6, glide: true);
    expect(motion.moves, isTrue);
    motion.source(
      wave: WaveformData(
        duration: const Duration(seconds: 60),
        min: Float32List(4),
        max: Float32List(4),
        filled: Uint8List(4),
        live: true,
      ),
    );
    steps(60);
    expect(motion.moves, isFalse, reason: 'nothing asks for frames');
  });

  test('a seek of the track before leaves no position out', () {
    play();
    zoomTo(1);
    motion
      ..seekTo(at(250))
      ..source(duration: const Duration(seconds: 200));
    expect(motion.heard(Duration.zero), isTrue);
  });

  test('another track starts whole', () {
    play();
    zoomTo(closest);
    steps(10);
    motion.source(duration: const Duration(seconds: 200));
    motion.arrange(follow: true);
    expect(motion.view.visibleSecs, 200);
    expect(motion.runs, isFalse);
  });
}
