import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/shell/transport_bar.dart';
import 'package:mpv_studio/util/reactive.dart';

import '../now_playing/playback_fake.dart';
import '../now_playing/playback_harness.dart';
import '../support/layout_harness.dart';

/// While a track plays only what moves is painted: the time, the playhead
/// and the levels, not the page they are on.
void main() {
  /// The boundary the page around [live] is painted in.
  RenderRepaintBoundary pageOf(WidgetTester tester, Finder live) {
    final area = find.ancestor(of: live, matching: find.byType(LiveArea));
    RenderObject? at = tester.renderObject(area.first).parent;
    while (at is! RenderRepaintBoundary) {
      at = at!.parent;
    }
    return at;
  }

  PcmFrame frame(int i) {
    final level = 0.2 + 0.7 * ((i * 7) % 10) / 10;
    return PcmFrame(
      samples: Float32List.fromList([
        for (var k = 0; k < 4096; k++)
          level * math.sin(2 * math.pi * 1000 * (i * 1584 + k ~/ 2) / 48000),
      ]),
      timestamp: Duration(microseconds: 1000000 + i * 33000),
      sampleRate: 48000,
      channels: 2,
    );
  }

  Future<void> play(
    WidgetTester tester,
    PlaybackFake player,
    StreamController<PcmFrame> pcm,
    int from,
  ) async {
    for (var i = from; i < from + 20; i++) {
      pcm.add(frame(i));
      player.emit(
        (s) => s.copyWith(position: Duration(milliseconds: 40000 + i * 331)),
      );
      await tester.pump(const Duration(milliseconds: 33));
    }
  }

  Future<void> expectStill(
    WidgetTester tester,
    PlaybackFake player,
    StreamController<PcmFrame> pcm,
    List<Finder> live,
  ) async {
    await play(tester, player, pcm, 0);
    final pages = [for (final f in live) pageOf(tester, f)];
    for (final p in pages) {
      p.debugResetMetrics();
    }
    await play(tester, player, pcm, 20);
    for (final (i, p) in pages.indexed) {
      expect(
        p.debugSymmetricPaintCount + p.debugAsymmetricPaintCount,
        0,
        reason: 'the page around ${live[i]} was painted again',
      );
    }
    // Stops the timers of the meters.
    await tester.pumpWidget(const SizedBox());
  }

  (PlaybackFake, StreamController<PcmFrame>) sounding() {
    final pcm = StreamController<PcmFrame>.broadcast(sync: true);
    addTearDown(pcm.close);
    return (playingTrack()..pcmSource = (() => pcm.stream), pcm);
  }

  for (final size in ['1440x900', '1024x700']) {
    testWidgets('Now Playing stays as painted at $size', (tester) async {
      final (player, pcm) = sounding();
      await pumpPlayback(tester, player, size: studioSize(size));
      await expectStill(tester, player, pcm, [
        find.byType(WaveformMeter),
        find.byType(BoardPpm),
        find.byType(BoardSound),
      ]);
    });
  }

  testWidgets('the window around the transport bar stays as painted', (
    tester,
  ) async {
    final (player, pcm) = sounding();
    await pumpStudio(
      tester,
      Scaffold(
        body: LayoutBuilder(
          builder: (context, _) => Column(
            children: [
              const Spacer(),
              TransportBar(player: player),
            ],
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    await expectStill(tester, player, pcm, [
      find.byType(MiniPpm),
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is SeekLinePainter,
      ),
    ]);
  });
}
