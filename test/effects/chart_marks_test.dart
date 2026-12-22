import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/effects/board/chart_marks.dart';

class _Lines implements Canvas {
  final lines = <(Offset, Offset)>[];

  @override
  void drawLine(Offset a, Offset b, Paint p) {
    lines.add((a, b));
    // A pattern that never ends takes all the memory there is.
    if (lines.length > 100000) throw StateError('endless dashes');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('dashes go round the corners of a line, evenly, and end', () {
    final rnd = math.Random(1);
    for (var n = 0; n < 200; n++) {
      final points = [
        for (var i = 0; i < 64; i++)
          Offset(i * 9.37, 100 + 60 * rnd.nextDouble()),
      ];
      final c = _Lines();
      paintDashedLine(c, points, Paint(), 3, 3);
      var length = 0.0, drawn = 0.0;
      for (var i = 1; i < points.length; i++) {
        length += (points[i] - points[i - 1]).distance;
      }
      for (final (a, b) in c.lines) {
        drawn += (b - a).distance;
      }
      expect(drawn, closeTo(length / 2, 3.1));
    }
  });

  test('nothing to dash draws nothing', () {
    final c = _Lines();
    paintDashedLine(c, const [], Paint(), 3, 3);
    paintDashedLine(c, const [Offset.zero, Offset.zero], Paint(), 3, 3);
    paintDashedLine(
      c,
      const [Offset.zero, Offset(double.infinity, 0)],
      Paint(),
      3,
      3,
    );
    paintDashes(c, Offset.zero, const Offset(0, double.nan), Paint(), 3, 3);
    expect(c.lines, isEmpty);
  });
}
