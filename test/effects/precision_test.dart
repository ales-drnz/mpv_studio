import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/board_eq_graph.dart';
import 'package:mpv_studio/features/effects/board/stage_levels.dart';
import 'package:mpv_studio/features/effects/stage_curve.dart';

PcmFrame sine(double hz, double db, int block) {
  final amp = math.pow(10, db / 20);
  final s = Float32List(8192);
  for (var i = 0; i < 4096; i++) {
    s[2 * i] = s[2 * i + 1] =
        amp * math.sin(2 * math.pi * hz * (block * 4096 + i) / 48000);
  }
  return PcmFrame(
    samples: s,
    timestamp: Duration(microseconds: (block * 4096 / 48000 * 1e6).round()),
    sampleRate: 48000,
    channels: 2,
  );
}

void main() {
  for (final q in [10.0, 50.0, 200.0]) {
    for (final width in [300.0, 1200.0]) {
      test('a peak of Q $q draws its whole gain, $width wide', () {
        final f = stageResponse(
          EqualizerEffect(
            frequency: 1234,
            gain: 12,
            width: q,
            widthType: EqualizerWidthType.q,
          ),
          fs: 48000,
        )!;
        double top(List<double> nodes) => sampleResponse(
          f,
          width: width,
          edge: 30,
          nodes: nodes,
        ).map((p) => p.$2).reduce(math.max);
        expect(top([1234]), closeTo(12, 0.01));
        // Even one no node names, once it is a pixel wide.
        if (q <= 50 && width > 1000) expect(top([]), closeTo(12, 0.01));
      });
    }
  }

  test('a transient reads its own level on a stage', () async {
    final c = StreamController<PcmFrame>();
    final l = StreamLevels(c.stream);
    c.add(sine(1000, -50, 0));
    c.add(sine(1000, 0, 1));
    await Future<void>.delayed(Duration.zero);
    expect(l.side.left, closeTo(0, 0.05));
    await c.close();
    l.dispose();
  });

  for (final (lo, hi) in [(-90.0, 0.0), (-60.0, 0.0), (-120.0, -10.0)]) {
    testWidgets('the spectrum sits on its own scale, $lo to $hi', (
      tester,
    ) async {
      final c = StreamController<PcmFrame>.broadcast(sync: true);
      final spectrum = SpectrumSettings(
        minDb: lo,
        maxDb: hi,
        attackSmoothing: 1,
        releaseSmoothing: 1,
      );
      final l = StageLevels(
        taps: (_, _, side) => side == TapSide.pre ? c.stream : Stream.empty(),
        filter: AudioFilter.equalizer,
        instance: 0,
        spectrum: spectrum,
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 600,
              height: 330,
              child: BoardEqGraph(levels: l, spectrum: spectrum),
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        c.add(sine(1500, -26, i));
      }
      await tester.pump();
      // The top of the fill at 1.5 kHz, read off the pixels.
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      late ByteData px;
      await tester.runAsync(() async {
        final image = await box.toImage();
        px = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        image.dispose();
      });
      // The plot: 10 to 568 across, 10 to 310 down.
      final x = (10 + 558 * math.log(75) / math.log(1000)).floor();
      int alpha(int y) => px.getUint8((y * 600 + x) * 4 + 3);
      final y = 10 + 300 * (hi + 26) / (hi - lo);
      expect(alpha(290), greaterThan(0), reason: 'the fill');
      var first = 290;
      while (first > 10 && alpha(first - 1) > 0) {
        first--;
      }
      expect(first, closeTo(y, 4));
      l.dispose();
      await c.close();
    });
  }
}
