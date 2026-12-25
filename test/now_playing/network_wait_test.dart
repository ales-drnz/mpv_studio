import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/util/sound_gate.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/shell/playback_shortcuts.dart';
import 'package:mpv_studio/util/network_wait.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// A stopwatch that runs only as far as the test takes it.
class _HandClock implements Stopwatch {
  Duration at = Duration.zero;
  @override
  bool isRunning = false;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
  @override
  void reset() => at = Duration.zero;
  @override
  int get elapsedMicroseconds => at.inMicroseconds;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// When the connection drops the track stays, and the page says why it
/// waits, when the next attempt is due and lets one ask for it now.
void main() {
  NetworkWait waiting({
    int attempt = 2,
    DateTime? at,
    NetworkCause cause = NetworkCause.network,
  }) => NetworkWait(
    phase: NetworkWaitPhase.waiting,
    attempt: attempt,
    nextRetryAt: at,
    cause: cause,
  );

  test('what the wait says', () {
    final now = DateTime(2026);
    String said(NetworkWait w, {bool paused = false}) =>
        networkWaitText(w, now, paused: paused);
    expect(
      said(waiting(at: now.add(const Duration(milliseconds: 3200)))),
      'The connection was lost. Trying again in 4 s.',
    );
    expect(said(waiting()), 'The connection was lost. Trying again.');
    expect(
      said(waiting(), paused: true),
      'The connection was lost. Play to try again.',
    );
    expect(
      said(
        const NetworkWait(
          phase: NetworkWaitPhase.givenUp,
          attempt: 12,
          cause: NetworkCause.blocked,
        ),
      ),
      'The server refused the request. Gave up after 12 attempts.',
    );
  });

  testWidgets('the page shows the wait, and Try now asks for an attempt', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    const lost = 'The connection was lost';
    expect(find.textContaining(lost), findsNothing);

    // The cache still plays: nothing to say on the page.
    player.emit(
      (s) => s.copyWith(
        wait: const NetworkWait(
          phase: NetworkWaitPhase.reading,
          cause: NetworkCause.network,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining(lost), findsNothing);

    player.emit((s) => s.copyWith(wait: waiting()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining(lost), findsOneWidget);
    await tester.tap(find.text('Try now'));
    await tester.pump();
    expect(player.calls, contains('retry'));

    player.emit((s) => s.copyWith(wait: NetworkWait.none));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining(lost), findsNothing);
  });

  testWidgets('the playhead stands still until the browser lets the sound go', (
    tester,
  ) async {
    final clock = _HandClock();
    WaveformMeter.debugStopwatch = () => clock;
    addTearDown(() => WaveformMeter.debugStopwatch = Stopwatch.new);
    final changes = StreamController<bool>.broadcast();
    addTearDown(changes.close);
    SoundGate.debugHeld = true;
    SoundGate.debugChanges = changes.stream;
    addTearDown(() {
      SoundGate.debugHeld = null;
      SoundGate.debugChanges = null;
    });
    final player = playingTrack()..emit((s) => s.copyWith(playWhenReady: true));
    await pumpPlayback(tester, player, size: studioSize('1440x900'));
    Duration head() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<BoardWavePainter>()
        .single
        .position;
    final at = player.state.playback.position;
    player.emitExtra((p) => p.playbackState = MpvPlaybackState.playing);
    await tester.pump();
    clock.at = const Duration(seconds: 8);
    await tester.pump(const Duration(milliseconds: 600));
    expect(head(), at);

    // The first click: on from there.
    SoundGate.debugHeld = false;
    changes.add(false);
    await tester.pump();
    clock.at = const Duration(seconds: 2);
    await tester.pump(const Duration(milliseconds: 600));
    expect(head(), at + const Duration(seconds: 2));
  });

  // An empty cache is buffering; a track the network holds is loading.
  for (final held in const [
    MpvPlaybackState.buffering,
    MpvPlaybackState.loading,
  ]) {
    testWidgets('the playhead stands still while ${held.name}', (tester) async {
      final clock = _HandClock();
      WaveformMeter.debugStopwatch = () => clock;
      addTearDown(() => WaveformMeter.debugStopwatch = Stopwatch.new);
      final player = playingTrack()
        ..emit((s) => s.copyWith(playWhenReady: true));
      await pumpPlayback(tester, player, size: studioSize('1440x900'));
      Duration head() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<BoardWavePainter>()
          .single
          .position;
      final at = player.state.playback.position;
      player.emitExtra((p) => p.playbackState = MpvPlaybackState.playing);
      await tester.pump();
      player.emitExtra((p) => p.playbackState = held);
      await tester.pump();
      clock.at = const Duration(seconds: 8);
      await tester.pump(const Duration(milliseconds: 600));
      expect(head(), at);

      // It goes on with the playback.
      player.emitExtra((p) => p.playbackState = MpvPlaybackState.playing);
      await tester.pump();
      clock.at = const Duration(seconds: 2);
      await tester.pump(const Duration(milliseconds: 600));
      expect(head(), at + const Duration(seconds: 2));
    });
  }

  testWidgets('the digits go to each tenth of the track', (tester) async {
    final player = playingTrack();
    KeyEventResult press(LogicalKeyboardKey key, String character) =>
        handlePlaybackKey(
          player,
          KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyA,
            logicalKey: key,
            character: character,
            timeStamp: Duration.zero,
          ),
        );
    expect(press(LogicalKeyboardKey.digit7, '7'), KeyEventResult.handled);
    expect(press(LogicalKeyboardKey.numpad0, '0'), KeyEventResult.handled);
    expect(
      player.calls,
      containsAllInOrder(['seekToPercent 70', 'seekToPercent 0']),
    );
    // A radio has no tenths.
    player
      ..calls.clear()
      ..emit((s) => s.copyWith(duration: Duration.zero));
    press(LogicalKeyboardKey.digit7, '7');
    expect(player.calls, isEmpty);
  });
}
