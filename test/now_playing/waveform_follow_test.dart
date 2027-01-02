import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/wave_tool_icon.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_picture.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';

import '../support/fake_analysis.dart';
import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// A stopwatch that runs with the frames of the test.
class _FrameClock implements Stopwatch {
  _FrameClock(this._now);

  final DateTime Function() _now;
  DateTime? _from;
  int _before = 0;

  @override
  bool get isRunning => _from != null;
  @override
  int get elapsedMicroseconds =>
      _before + (_from == null ? 0 : _now().difference(_from!).inMicroseconds);
  @override
  void start() => _from ??= _now();
  @override
  void stop() {
    _before = elapsedMicroseconds;
    _from = null;
  }

  @override
  void reset() {
    _before = 0;
    if (_from != null) _from = _now();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The waveform in its page, from the whole track down to its samples.
void main() {
  const closest = 32 / 44100;

  Future<(PlaybackFake, FakeAnalysis)> open(
    WidgetTester tester, {
    bool playing = true,
    String size = '1440x900',
    Object? openError,
  }) async {
    WaveformMeter.debugStopwatch = () => _FrameClock(tester.binding.clock.now);
    addTearDown(() => WaveformMeter.debugStopwatch = Stopwatch.new);
    final analysis = FakeAnalysis(
      value: (n, c) => 0.5 * math.sin(2 * math.pi * 146.83 * n / 44100),
      length: 44100 * 337,
    )..openError = openError;
    final player = playingTrack()..analysis = analysis;
    await pumpPlayback(tester, player, size: studioSize(size));
    if (playing) {
      player
        ..emit((s) => s.copyWith(playWhenReady: true))
        ..emitExtra((p) => p.playbackState = MpvPlaybackState.playing);
      await tester.pump();
    }
    return (player, analysis);
  }

  WaveformViewport view(WidgetTester tester) =>
      tester.widget<WaveformPicture>(find.byType(WaveformPicture)).view;

  Future<void> frames(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  Future<void> toSamples(WidgetTester tester) async {
    await tester.tap(find.byTooltip('To the samples'));
    await tester.pump();
    await frames(tester, 80);
  }

  bool isOn(WidgetTester tester, String tooltip) => tester
      .widgetList<WaveToolIcon>(find.byType(WaveToolIcon))
      .singleWhere((w) => w.tooltip == tooltip)
      .on;

  testWidgets('one press goes to the samples, one comes back', (tester) async {
    final (_, analysis) = await open(tester);
    await toSamples(tester);
    expect(view(tester).visibleSecs, closest);
    expect(view(tester).scope, isTrue);
    expect(find.text('×464k'), findsOneWidget);
    expect(analysis.open, hasLength(1));
    // There already.
    final button = tester
        .widgetList<WaveToolIcon>(find.byType(WaveToolIcon))
        .singleWhere((w) => w.tooltip == 'To the samples');
    expect(button.onTap, isNull);
    await tester.tap(find.byTooltip('The whole track'));
    await tester.pump();
    await frames(tester, 80);
    expect(view(tester).visibleSecs, 337);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(analysis.open, isEmpty);
  });

  testWidgets('paused at the samples nothing asks for frames', (tester) async {
    final (player, _) = await open(tester);
    await toSamples(tester);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    player
      ..emit((s) => s.copyWith(playWhenReady: false))
      ..emitExtra((p) => p.playbackState = MpvPlaybackState.paused);
    await tester.pump();
    await frames(tester, 80);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(view(tester).scope, isFalse);
  });

  testWidgets('a view dragged away holds with no frames; Follow, off '
      'meanwhile, brings it back in one press', (tester) async {
    await open(tester);
    await toSamples(tester);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final meter = tester.getCenter(find.byType(WaveformPicture));
    expect(isOn(tester, 'Follow the playhead'), isTrue);
    await tester.sendEventToBinding(pointer.hover(meter));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
    await tester.pump();
    await tester.pump();
    expect(isOn(tester, 'Follow the playhead'), isFalse);
    final held = view(tester).viewStartAbs;
    await frames(tester, 60);
    expect(view(tester).viewStartAbs, held);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.tap(find.byTooltip('Follow the playhead'));
    await tester.pump();
    await frames(tester, 30);
    expect(isOn(tester, 'Follow the playhead'), isTrue);
    expect(view(tester).scope, isTrue);
    expect(view(tester).viewStartAbs, isNot(held));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Ctrl and the wheel close in around the pointer', (tester) async {
    await open(tester, playing: false);
    final box = tester.getRect(find.byType(WaveformPicture));
    final pan = TestPointer(1, PointerDeviceKind.trackpad);
    final at = box.centerLeft + Offset(box.width * 0.75, 0);
    final under = view(tester).secsAtX(box.width * 0.75, box.width);
    await tester.sendEventToBinding(pan.panZoomStart(at));
    for (var i = 1; i <= 22; i++) {
      await tester.sendEventToBinding(
        pan.panZoomUpdate(at, scale: math.pow(2, i).toDouble()),
      );
      await tester.pump();
      await tester.pump();
    }
    await tester.sendEventToBinding(pan.panZoomEnd());
    await tester.pumpAndSettle();
    expect(view(tester).visibleSecs, closest);
    expect(
      view(tester).secsAtX(box.width * 0.75, box.width),
      closeTo(under, 1e-6),
    );
  });

  testWidgets('the time under a mouse that drags goes with it', (tester) async {
    await open(tester, playing: false);
    final wave = tester.getRect(find.byType(WaveformPicture));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    double? pointer() =>
        tester.widget<WaveformPicture>(find.byType(WaveformPicture)).hoverX;
    await mouse.addPointer(location: wave.center);
    await mouse.moveTo(wave.center);
    await tester.pump();
    await mouse.down(wave.center);
    for (var i = 0; i < 5; i++) {
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump();
    }
    await mouse.up();
    await tester.pump();
    expect(pointer(), closeTo(wave.width / 2 + 200, 1));
  });

  testWidgets('the menu tells the sample under the pointer', (tester) async {
    await open(tester, playing: false);
    await toSamples(tester);
    await tester.tapAt(
      tester.getCenter(find.byType(WaveformPicture)) + const Offset(100, 0),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(RegExp(r'^At \d+:\d\d\.\d{6}$')),
      findsOneWidget,
    );
  });

  testWidgets('another track starts whole, with its own samples', (
    tester,
  ) async {
    final (player, analysis) = await open(tester);
    await toSamples(tester);
    final opened = analysis.opens;
    player.emit((s) => s.copyWith(duration: const Duration(minutes: 2)));
    await tester.pump();
    await frames(tester, 5);
    expect(view(tester).visibleSecs, 120);
    expect(view(tester).scope, isFalse);
    await toSamples(tester);
    expect(view(tester).visibleSecs, closest);
    expect(analysis.opens, greaterThan(opened));
    expect(analysis.open.length, lessThanOrEqualTo(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('another file in the same place has its own samples', (
    tester,
  ) async {
    final (player, analysis) = await open(tester);
    await toSamples(tester);
    final opened = analysis.opens;
    // Longer, its length told before its name.
    player.emit((s) => s.copyWith(duration: const Duration(minutes: 9)));
    await tester.pump();
    player.emit((s) => s.copyWith(path: '/music/other.flac'));
    await tester.pump();
    await frames(tester, 5);
    expect(view(tester).visibleSecs, 540);
    expect(analysis.opens, greaterThan(opened));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a file longer than it says keeps the zoom as it grows', (
    tester,
  ) async {
    final (player, analysis) = await open(tester);
    await toSamples(tester);
    final opened = analysis.opens;
    for (var i = 1; i < 5; i++) {
      player.emit(
        (s) => s.copyWith(duration: Duration(seconds: 337, milliseconds: i)),
      );
      await tester.pump();
      await frames(tester, 2);
      expect(view(tester).visibleSecs, closest);
    }
    expect(
      view(tester).duration,
      const Duration(seconds: 337, milliseconds: 4),
    );
    expect(analysis.opens, opened);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the samples go with their file', (tester) async {
    final (player, analysis) = await open(tester, playing: false);
    await toSamples(tester);
    expect(analysis.open, hasLength(1));
    player.emit((s) => s.copyWith(duration: Duration.zero));
    await tester.pump();
    await tester.pump();
    final samples = tester
        .widget<WaveformPicture>(find.byType(WaveformPicture))
        .samples!;
    expect(samples.state, SamplesState.waiting);
    expect(analysis.open, isEmpty);
  });

  testWidgets('paused, samples that failed to come are asked for again', (
    tester,
  ) async {
    final (_, analysis) = await open(tester, playing: false);
    await toSamples(tester);
    final box = tester.getRect(find.byType(WaveformPicture));
    analysis.readError = const SamplesUnavailableException(
      SamplesUnavailableReason.unreadable,
    );
    await tester.tapAt(box.bottomLeft + const Offset(20, 5));
    await tester.pumpAndSettle();
    final samples = tester
        .widget<WaveformPicture>(find.byType(WaveformPicture))
        .samples!;
    final at = view(tester).viewStartAbs;
    bool there() =>
        samples.copy((at * samples.rate).ceil() + 2, Float32List(20));
    expect(there(), isFalse);
    analysis.readError = null;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(there(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fingers that pinch and drift keep a view that follows', (
    tester,
  ) async {
    await open(tester);
    await toSamples(tester);
    final at = tester.getCenter(find.byType(WaveformPicture));
    final pan = TestPointer(1, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(pan.panZoomStart(at));
    for (var i = 1; i <= 6; i++) {
      await tester.sendEventToBinding(
        pan.panZoomUpdate(
          at,
          pan: Offset(i * 3, 0),
          scale: 1 / (1 + i / 4),
          timeStamp: Duration(milliseconds: 16 * i),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.sendEventToBinding(pan.panZoomEnd());
    await frames(tester, 30);
    expect(view(tester).visibleSecs, closeTo(closest * 2.5, 1e-9));
    expect(isOn(tester, 'Follow the playhead'), isTrue);
    // Without a pinch they scroll it away.
    await tester.sendEventToBinding(pan.panZoomStart(at));
    await tester.sendEventToBinding(
      pan.panZoomUpdate(at, pan: const Offset(30, 0)),
    );
    await tester.sendEventToBinding(pan.panZoomEnd());
    await frames(tester, 5);
    expect(isOn(tester, 'Follow the playhead'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  // Without semantics: Flutter's own trips over a moved GlobalKey in debug.
  testWidgets('from a phone to a desktop and back while it runs', (
    tester,
  ) async {
    final (_, analysis) = await open(tester, size: '412x915');
    await tester.ensureVisible(find.byTooltip('To the samples'));
    await tester.tap(find.byTooltip('To the samples'));
    await tester.pump();
    await frames(tester, 10);
    for (final size in ['1440x900', '412x915', '1440x900']) {
      // In the middle of the zoom, whose factor is told at every frame.
      tester.view.physicalSize = studioSize(size).size;
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      await frames(tester, 3);
      expect(tester.takeException(), isNull);
      expect(analysis.open.length, lessThanOrEqualTo(2));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(analysis.open, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('without samples it stops at 5 s, and the button says so', (
    tester,
  ) async {
    // Not known before the first look that asks.
    await open(
      tester,
      playing: false,
      openError: const SamplesUnavailableException(
        SamplesUnavailableReason.notReopenable,
      ),
    );
    await toSamples(tester);
    expect(view(tester).visibleSecs, greaterThanOrEqualTo(5));
    await tester.pumpAndSettle();
    final button = tester
        .widgetList<WaveToolIcon>(find.byType(WaveToolIcon))
        .singleWhere((w) => w.tooltip == 'To the samples');
    expect(button.onTap, isNull);
  });

  testWidgets('the tools fit a phone 360 wide', (tester) async {
    await open(tester, playing: false, size: '360x780');
    final button = find.byTooltip('To the samples');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expectNoOverflow(tester);
    expect(tester.getSize(button).width, greaterThanOrEqualTo(40));
    final name = tester.getRect(find.text('Waveform'));
    final first = tester.getRect(find.byTooltip('Zoom out'));
    expect(name.right, lessThanOrEqualTo(first.left));
    // At its full size, not scaled down.
    expect(name.height, greaterThanOrEqualTo(12));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(view(tester).visibleSecs, closest);
    expectNoOverflow(tester);
  });
}
