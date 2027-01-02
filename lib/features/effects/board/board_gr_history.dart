import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import 'chart_marks.dart';

/// The last seconds of a stage that holds the level down: the peaks that
/// went in from the foot, what it took off from the top in amber, and the
/// level it holds them under.
class BoardGrHistory extends StatelessWidget {
  const BoardGrHistory({
    super.key,
    required this.history,
    required this.length,
    this.ceiling,
  });

  /// Peak in and reduction, in dB, oldest first.
  final List<(double, double)> history;

  /// How many of them fill the width.
  final int length;

  /// In dBFS, at the input.
  final double? ceiling;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _HistoryPainter(this, Tokens.palette),
  );
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter(this.g, this.palette);

  final BoardGrHistory g;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(4, 12, size.width - 30, size.height - 22);
    if (plot.width <= 0 || plot.height <= 0) return;
    // One scale for both: 0 at the top to −36 dB.
    double y(double db) =>
        plot.top + plot.height * (-db.clamp(-36.0, 0.0) / 36);
    for (var d = 0; d >= -36; d -= 6) {
      canvas.drawLine(
        Offset(plot.left, y(d.toDouble())),
        Offset(plot.right, y(d.toDouble())),
        Paint()
          ..color = palette.line
          ..strokeWidth = d % 12 == 0 ? 1.2 : 0.8,
      );
      if (d % 12 == 0) {
        paintMark(
          canvas,
          d == 0 ? '0' : '−${-d}',
          Offset(plot.right + 6, y(d.toDouble()) + 3.5),
          align: TextAlign.left,
          color: palette.fgFaint,
        );
      }
    }
    final n = g.history.length;
    double x(int i) => plot.right - plot.width * (n - 1 - i) / (g.length - 1);
    if (n > 1) {
      final level = Path()..moveTo(x(0), plot.bottom);
      final cut = Path()..moveTo(x(0), plot.top);
      final edge = Path();
      for (final (i, (peak, gr)) in g.history.indexed) {
        level.lineTo(x(i), y(peak));
        cut.lineTo(x(i), y(gr));
        i == 0 ? edge.moveTo(x(i), y(gr)) : edge.lineTo(x(i), y(gr));
      }
      level
        ..lineTo(plot.right, plot.bottom)
        ..close();
      cut
        ..lineTo(plot.right, plot.top)
        ..close();
      canvas
        ..save()
        ..clipRect(plot)
        ..drawPath(level, Paint()..color = palette.fg.withValues(alpha: 0.16))
        ..drawPath(cut, Paint()..color = palette.amber.withValues(alpha: 0.28))
        ..drawPath(
          edge,
          Paint()
            ..color = palette.amber
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        )
        ..restore();
    }
    if (g.ceiling case final c? when c > -36) {
      paintDashes(
        canvas,
        Offset(plot.left, y(c)),
        Offset(plot.right, y(c)),
        Paint()
          ..color = palette.accent
          ..strokeWidth = 1.4,
        5,
        3,
      );
    }
    paintMark(
      canvas,
      'peaks in, gain taken off',
      Offset(plot.left, size.height - 6),
      align: TextAlign.left,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
  }

  @override
  bool shouldRebuildSemantics(_HistoryPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_HistoryPainter old) => true;
}
