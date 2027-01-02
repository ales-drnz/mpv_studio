import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/playback_scope.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';

import 'playback_fake.dart';

void main() {
  /// Frame [i] of a tone, 1584 samples on from the one before and
  /// overlapping it, as the engine hands them over.
  ///
  /// A new level starts after the samples handed over already.
  var sent = 0, changed = 0;
  var level = (0.0, 0.0), older = (0.0, 0.0);
  PcmFrame frame(int i, double left, double right) {
    const held = 4096;
    final first = i * 1584;
    if (level != (left, right)) {
      (older, level) = (level, (left, right));
      changed = sent;
    }
    final s = Float32List(2 * held);
    for (var k = 0; k < held; k++) {
      final v = math.sin(2 * math.pi * 1000 * (i * 1584 + k) / 48000);
      final (l, r) = first + k < changed ? older : level;
      s[2 * k] = l * v;
      s[2 * k + 1] = r * v;
    }
    sent = first + held;
    return PcmFrame(
      samples: s,
      timestamp: Duration(microseconds: 1000000 + i * 33000),
      sampleRate: 48000,
      channels: 2,
    );
  }

  late StreamController<PcmFrame> pcm;
  late StreamController<void> restarts;
  late PlaybackFake player;

  Future<void> pumpMeter(WidgetTester tester) async {
    sent = changed = 0;
    level = older = (0.0, 0.0);
    pcm = StreamController<PcmFrame>.broadcast();
    restarts = StreamController<void>.broadcast();
    addTearDown(pcm.close);
    addTearDown(restarts.close);
    player = playingTrack()
      ..pcmSource = (() => pcm.stream)
      ..restartSource = (() => restarts.stream);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            child: PlaybackScope(
              player: player,
              child: const SizedBox(
                width: BoardPpm.wideWidth,
                height: 150,
                child: BoardPpm(narrow: false),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> play(
    WidgetTester tester,
    int from,
    int to,
    double left,
    double right,
  ) async {
    for (var i = from; i < to; i++) {
      pcm.add(frame(i, left, right));
      await tester.pump(const Duration(milliseconds: 33));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the boxes read the peak, the true peak and the RMS', (
    tester,
  ) async {
    await pumpMeter(tester);
    await play(tester, 0, 20, 0.1, 0.05);
    // A sine reads the same on all three.
    expect(find.textContaining('−20.0'), findsNWidgets(3));
    expect(find.textContaining('−26.0'), findsNWidgets(3));
    // The sound stops: the highest levels stay, the RMS empties.
    await settle(tester);
    expect(find.textContaining('−20.0'), findsNWidgets(2));
    expect(find.textContaining('−∞'), findsNWidgets(2));
    await tester.tap(find.byType(BoardPpm));
    await tester.pump();
    expect(find.textContaining('−∞'), findsNWidgets(6));
  });

  // The page opens over a track that plays: the engine tells its path
  // again, and its start is past.
  testWidgets('the highest levels hold in a track already playing', (
    tester,
  ) async {
    await pumpMeter(tester);
    player.emit((s) => s.copyWith());
    await tester.pump();
    await play(tester, 0, 10, 0.5, 0.5);
    await play(tester, 10, 40, 0.1, 0.1);
    expect(find.textContaining('−6.0'), findsNWidgets(2));
    // The step of this signal goes above its samples.
    expect(find.textContaining('−5.8'), findsNWidgets(2));
    expect(find.textContaining('−20.0'), findsNWidgets(2));
  });

  testWidgets('the end of the track before is not counted for the next', (
    tester,
  ) async {
    await pumpMeter(tester);
    await play(tester, 0, 10, 1.2, 1.2);
    expect(find.textContaining('+1.6'), findsNWidgets(6));
    player.emit(
      (s) => s.copyWith(
        file: s.file.copyWith(path: '/music/next.flac'),
        playback: s.playback.copyWith(position: Duration.zero),
      ),
    );
    await tester.pump();
    // What was on its way still comes after the new path, and after the
    // start of the new track.
    await play(tester, 10, 13, 1.2, 1.2);
    restarts.add(null);
    await tester.pump();
    await play(tester, 13, 18, 1.2, 1.2);
    await play(tester, 30, 33, 0.1, 0.1);
    player.emit(
      (s) => s.copyWith(
        playback: s.playback.copyWith(
          position: const Duration(milliseconds: 40),
        ),
      ),
    );
    await play(tester, 40, 60, 0.1, 0.1);
    expect(find.textContaining('+1.6'), findsNothing);
    expect(find.textContaining('−20.0'), findsNWidgets(6));
    // A seek in the same track keeps them.
    restarts.add(null);
    await tester.pump();
    expect(find.textContaining('−20.0'), findsNWidgets(6));
    await settle(tester);
  });
}
