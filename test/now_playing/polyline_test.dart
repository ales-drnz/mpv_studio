import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/polyline.dart';

void main() {
  const size = Size(600, 160);
  const foot = 140.0;

  Float32List points(int n, double Function(int i) y) {
    final out = Float32List(n * 2);
    for (var i = 0; i < n; i++) {
      out[i * 2] = 20.3 + 560 * i / (n - 1);
      out[i * 2 + 1] = y(i);
    }
    return out;
  }

  Future<Uint8List> draw(
    WidgetTester tester,
    double dpr,
    void Function(Canvas canvas) paint,
  ) async => (await tester.runAsync(() async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(dpr);
    canvas.drawColor(const Color(0xFF31353A), BlendMode.src);
    paint(canvas);
    final img = await rec.endRecording().toImage(
      (size.width * dpr).ceil(),
      (size.height * dpr).ceil(),
    );
    return (await img.toByteData())!.buffer.asUint8List();
  }))!;

  final noise = math.Random(11);
  final rough = [for (var i = 0; i < 1024; i++) noise.nextDouble()];
  for (final (name, xy) in [
    ('a sound', points(240, (i) => 70 + 40 * math.sin(i / 9) + 9 * rough[i])),
    ('noise', points(200, (i) => 20 + 100 * rough[i])),
    ('more points than pixels', points(1024, (i) => 60 + 30 * rough[i])),
    ('a level line', points(12, (_) => 80.27)),
    ('through its foot', points(90, (i) => foot - 14 + 30 * math.sin(i / 5))),
    ('on its foot', points(50, (i) => foot - (i.isEven ? 0.0 : 0.4))),
  ]) {
    for (final dpr in [1.0, 1.5, 3.0]) {
      testWidgets('the mesh of $name looks like its path at $dpr', (
        tester,
      ) async {
        final [mesh, path] = [
          for (final mesh in [true, false])
            await draw(tester, dpr, (canvas) {
              Polyline(xy, dpr, mesh: mesh)
                ..paintWash(canvas, const Color(0x24FFFFFF), foot)
                ..paintLine(canvas, const Color(0xFFFFFFFF), 1.5);
            }),
        ];
        var worst = 0, sum = 0;
        for (var i = 0; i < mesh.length; i++) {
          final d = (mesh[i] - path[i]).abs();
          worst = math.max(worst, d);
          sum += d;
        }
        // Smoothed edges alone, a fraction of a pixel apart.
        expect(worst, lessThan(80));
        expect(sum / mesh.length, lessThan(0.8));
      });
    }
  }
}
