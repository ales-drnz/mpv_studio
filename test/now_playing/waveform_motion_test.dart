import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_controller.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_motion.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_pinch.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';

/// A stopwatch the test moves.
class _Clock implements Stopwatch {
  bool _running = false;
  int _micros = 0;

  void pass(int ms) {
    if (_running) _micros += ms * 1000;
  }

  @override
  bool get isRunning => _running;
  @override
  int get elapsedMicroseconds => _micros;
  @override
  void start() => _running = true;
  @override
  void stop() => _running = false;
  @override
  void reset() => _micros = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Duration _ms(int ms) => Duration(milliseconds: ms);

WaveformData _live(int startSecs, int spanSecs) => WaveformData(
  start: Duration(seconds: startSecs),
  duration: Duration(seconds: spanSecs),
  min: Float32List(4),
  max: Float32List(4),
  filled: Uint8List(4),
  live: true,
);

void main() {
  late _Clock clock;
  late WaveformMotion motion;

  setUp(() {
    clock = _Clock();
    motion = WaveformMotion(clock)..width = 400;
  });

  void play({int at = 0}) =>
      motion.playhead.begin(position: _ms(at), rate: 1, playing: true);
  void track(int secs) =>
      motion.view = motion.view.withSource(duration: Duration(seconds: secs));
  void live(int start, int span) =>
      motion.view = motion.view.withSource(wave: _live(start, span));
  void place() => motion.place(still: () => false);

  group('the playhead', () {
    test('runs on between events at the rate, to the end of the track', () {
      track(10);
      play(at: 1000);
      clock.pass(100);
      expect(motion.position, _ms(1100));
      motion.playhead.rate = 2;
      expect(motion.position, _ms(1200));
      clock.pass(20000);
      expect(motion.position, _ms(10000));
    });

    test('stands still while the playback waits, or is paused', () {
      track(10);
      play(at: 1000);
      motion.playhead.setStalled(true, _ms(1500));
      clock.pass(100);
      expect(motion.moves, isFalse);
      expect(motion.position, _ms(1500));
      // An event does not set it going meanwhile.
      motion.heard(_ms(1600));
      clock.pass(100);
      expect(motion.position, _ms(1600));
      motion.playhead.setStalled(false, _ms(1600));
      clock.pass(100);
      expect(motion.position, _ms(1700));
      motion.playhead.setPlaying(false);
      clock.pass(100);
      expect(motion.moves, isFalse);
    });

    test('meets the clock of a live stream a little at a time', () {
      live(0, 60);
      play(at: 40000);
      clock.pass(100);
      motion.heard(_ms(40200));
      expect(motion.playhead.anchor, _ms(40115));
      // A track takes the engine's word.
      motion = WaveformMotion(clock = _Clock());
      track(100);
      play(at: 40000);
      clock.pass(100);
      motion.heard(_ms(40200));
      expect(motion.playhead.anchor, _ms(40200));
    });
  });

  group('a seek of a live stream', () {
    setUp(() {
      live(0, 120);
      play(at: 110000);
      place();
    });

    test('leaves out the positions from before it, for a while', () {
      motion.seekTo(_ms(50000));
      expect(motion.heard(_ms(110100)), isFalse);
      expect(motion.position, _ms(50000));
      expect(motion.heard(_ms(50200)), isTrue);
      expect(motion.heard(_ms(110000)), isTrue, reason: 'it was carried out');
      motion.seekTo(_ms(50000));
      final left = [for (var i = 0; i < 30; i++) motion.heard(_ms(110000))];
      expect(left.indexOf(true), 20);
    });

    test('slides the view to its place, or jumps with motion reduced', () {
      motion.seekTo(_ms(100000));
      place();
      expect(motion.glides, isTrue);
      final before = motion.view.viewStartAbs;
      motion.glideOn(0.09);
      place();
      expect(motion.view.viewStartAbs, lessThan(before));
      motion.glideOn(5);
      expect(motion.glides, isFalse);
      motion.seekTo(_ms(110000));
      motion.place(still: () => true);
      expect(motion.glides, isFalse);
    });

    test('a drag holds the view under the finger', () {
      final held = motion.view.viewStartAbs;
      motion
        ..startDrag()
        ..seekTo(_ms(100000));
      place();
      expect(motion.view.viewStartAbs, closeTo(held, 1e-6));
      expect(motion.shown, _ms(100000));
      expect(motion.glides, isFalse);
      motion.endDrag();
      expect(motion.dragging, isFalse);
    });

    test('back in the cache is away from live, until it goes live', () {
      expect(motion.awayFromLive, isFalse);
      motion.seekTo(_ms(50000));
      expect(motion.awayFromLive, isTrue);
      // A second short of the newest audio.
      expect(motion.goLive(), _ms(119000));
      expect(motion.awayFromLive, isFalse);
      // At the edge only the view comes back.
      motion.seekTo(_ms(118500));
      motion.view = motion.view.scrollTo(0);
      expect(motion.awayFromLive, isTrue);
      expect(motion.goLive(), isNull);
      expect(motion.awayFromLive, isFalse);
    });
  });

  group('the view of a track', () {
    setUp(() {
      track(100);
      play(at: 10000);
    });

    test('zooms around the playhead and fits again', () {
      expect(motion.panBy(50), isFalse, reason: 'all of it shows');
      motion
        ..zoom(0.5)
        ..zoom(0.5);
      expect(motion.view.visibleSecs, 25);
      expect(motion.panBy(40), isTrue);
      motion.fit();
      expect(motion.view.visibleSecs, 100);
    });

    test('pages on once the playhead left it, not during a drag', () {
      motion.zoom(0.2);
      expect(motion.view.leftRel, 0);
      motion
        ..pageOn()
        ..heard(_ms(30000));
      expect(motion.view.leftRel, 0);
      motion
        ..startDrag()
        ..pageOn();
      expect(motion.view.leftRel, 0);
      motion
        ..endDrag()
        ..pageOn();
      // The playhead a tenth in.
      expect(motion.view.leftRel, 28);
    });

    group('scrolled away from the playhead', () {
      // The playhead at 10 s; the view 20 s wide.
      setUp(() => motion.zoom(0.2));

      double follow() {
        motion.pageOn();
        return motion.view.leftRel;
      }

      test('it stays where the scroll left it while the track plays', () {
        motion.scrollTo(50);
        expect(follow(), 50);
        motion.heard(_ms(31000));
        expect(follow(), 50);
        motion
          ..panBy(-100)
          ..heard(_ms(33000));
        expect(follow(), closeTo(45, 1e-9), reason: 'the wheel too');
      });

      test('it follows again once the playhead is in it', () {
        motion.scrollTo(50);
        expect(follow(), 50);
        motion.heard(_ms(60000));
        expect(follow(), 50);
        motion.heard(_ms(71000));
        expect(follow(), 69);
      });

      test('a seek brings it to the playhead', () {
        motion.scrollTo(50);
        expect(follow(), 50);
        motion.seekDone(_ms(20000));
        expect(follow(), 18);
      });

      test('following turned off and on brings it there too', () {
        motion.scrollTo(50);
        expect(follow(), 50);
        motion.rejoin();
        expect(follow(), 8);
      });

      test('a scrollbar held still keeps the view as the playhead leaves', () {
        motion
          ..holdScroll(true)
          ..scrollTo(5)
          ..heard(_ms(30000));
        expect(follow(), 5);
        motion.holdScroll(false);
        expect(follow(), 5);
      });
    });

    test('a step is a quarter of a pixel, or 12 ms when it is faster', () {
      expect(motion.speed, 4);
      expect(motion.step(2), 0.125);
      motion.width = 40000;
      expect(motion.step(2), closeTo(4.8, 1e-9));
    });

    test('in words it stays within the track', () {
      expect(motion.inWords(_ms(-5000)), '0:00 of 1:40');
      expect(motion.inWords(_ms(105000)), '1:40 of 1:40');
      live(0, 60);
      expect(motion.inWords(_ms(65000)), '1:05, live');
    });
  });

  test('two fingers zoom and carry the view; one does not', () async {
    var view = const WaveformViewport(duration: Duration(seconds: 100));
    final pinch = WaveformPinch();
    PointerDownEvent down(int p, double x) => PointerDownEvent(
      pointer: p,
      kind: PointerDeviceKind.touch,
      position: Offset(x, 0),
    );
    PointerMoveEvent move(int p, double x) => PointerMoveEvent(
      pointer: p,
      kind: PointerDeviceKind.touch,
      position: Offset(x, 0),
    );
    pinch.down(down(1, 150));
    expect(pinch.move(move(1, 100), view, 400), isNull);
    pinch.down(down(2, 200));
    expect(pinch.active, isTrue);
    // Twice as far apart: half the time, the point between them still
    // under the fingers.
    final at = view.timeAtX(150, 400);
    view = pinch.move(move(2, 300), view, 400)!;
    expect(view.visibleSecs, 50);
    expect(view.timeAtX(200, 400), at);
    pinch.up(const PointerUpEvent(pointer: 2));
    pinch.up(const PointerUpEvent(pointer: 1));
    expect(pinch.active, isTrue, reason: 'the tap of the last one waits');
    await Future<void>.microtask(() {});
    expect(pinch.active, isFalse);
  });

  test('a waveform that leaves does not take the controls of the next', () {
    final c = WaveformController();
    final first = Object(), second = Object();
    final zoomed = <Object>[];
    void bind(Object m) => c.bind(
      m,
      zoom: (_) => zoomed.add(m),
      fit: () {},
      goLive: () {},
      rejoin: () {},
    );
    bind(first);
    bind(second);
    c
      ..unbind(first)
      ..zoomIn();
    expect(zoomed, [second]);
    c
      ..unbind(second)
      ..zoomIn();
    expect(zoomed, hasLength(1));
  });
}
