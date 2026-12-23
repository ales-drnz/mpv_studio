import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_board_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_controls.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_painter.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// The progress of the scan stands beside the waveform's controls: never
/// over the waveform, and gone once the scan ends.
void main() {
  setUpAll(loadStudioFonts);

  WaveformData scan({required bool decoding}) {
    const n = 400;
    return WaveformData(
      duration: const Duration(minutes: 5, seconds: 37),
      min: Float32List(n)..fillRange(0, n, -0.4),
      max: Float32List(n)..fillRange(0, n, 0.4),
      filled: Uint8List(n)..fillRange(0, n, 1),
      decoding: decoding,
      coverageBins: decoding ? 28 : null,
      totalBins: decoding ? 400 : null,
    );
  }

  for (final size in ['1440x900', '1024x700', '800x1280']) {
    testWidgets('the scan shows beside the waveform at $size', (tester) async {
      final player = playingTrack()..waveform = scan(decoding: true);
      await pumpPlayback(tester, player, size: studioSize(size));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final shown = find.byType(WaveformScanIndicator);
      expect(shown, findsOneWidget);
      expect(find.text('7%'), findsOneWidget);
      final wave = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            (w.painter is BoardWavePainter || w.painter is WaveformPainter),
      );
      expect(tester.getRect(shown).overlaps(tester.getRect(wave)), isFalse);

      // The time under the pointer takes its place in the card's bar.
      if (size != '800x1280') {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(wave));
        await tester.pump();
        await tester.pump();
        expect(shown, findsNothing);
        expect(tester.takeException(), isNull);
        await mouse.moveTo(Offset.zero);
        await tester.pump();
        await tester.pump();
        expect(shown, findsOneWidget);
        await mouse.removePointer();
      }

      player
        ..waveform = scan(decoding: false)
        ..emit((s) => s);
      await tester.pump();
      await tester.pump();
      expect(shown, findsNothing);
    });
  }
}
