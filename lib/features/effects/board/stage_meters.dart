import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ui/meter_scale.dart';
import '../../../ui/tokens.dart';

/// The board's vertical meter: a clip light over each bar, which runs from
/// −60 to 0 dBFS, the held peak as a line.
class BoardVMeter extends StatelessWidget {
  const BoardVMeter({
    super.key,
    required this.levels,
    this.peaks,
    this.clips,
    this.barWidth = 10,
    this.gap = 3,
  });

  final List<double> levels;
  final List<double>? peaks;

  /// The clip lights, always there once given; none on the small meters.
  final List<bool>? clips;
  final double barWidth, gap;

  double get width => levels.length * barWidth + (levels.length - 1) * gap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: CustomPaint(
      size: Size.infinite,
      painter: _VMeterPainter(this, Tokens.palette),
    ),
  );
}

class _VMeterPainter extends CustomPainter {
  _VMeterPainter(this.m, this.palette);

  final BoardVMeter m;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    // 7 above for the clip light, 5 below for the scale's last figure.
    for (final (i, level) in m.levels.indexed) {
      final x = i * (m.barWidth + m.gap);
      paintLevelBar(
        canvas,
        Rect.fromLTRB(x, _barTop, x + m.barWidth, size.height - _barFoot),
        palette,
        peakDb: level,
        holdDb: m.peaks?[i] ?? kMeterFloor,
      );
      if (m.clips case final clips?) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 0, m.barWidth, 4),
            const Radius.circular(1.5),
          ),
          Paint()..color = clips[i] ? palette.red : palette.surface4,
        );
      }
    }
  }

  @override
  bool shouldRebuildSemantics(_VMeterPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_VMeterPainter old) =>
      !listEquals(old.m.levels, m.levels) ||
      !listEquals(old.m.peaks, m.peaks) ||
      !listEquals(old.m.clips, m.clips) ||
      old.m.barWidth != m.barWidth ||
      old.m.gap != m.gap ||
      old.palette != palette;
}

/// Where a [BoardVMeter]'s bars start and end in its box.
const double _barTop = 7, _barFoot = 5;

/// The scale between two [BoardVMeter]s, a tick towards each: the same
/// figures read for both.
class BoardMeterScale extends StatelessWidget {
  const BoardMeterScale({super.key});

  static const double width = 36;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    // It stands still between the bars that move.
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _MeterScalePainter(Tokens.palette),
      ),
    ),
  );
}

class _MeterScalePainter extends CustomPainter {
  _MeterScalePainter(this.palette);

  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height - _barTop - _barFoot;
    double y(int db) => _barTop + h * ppmShareFromTop(db.toDouble());
    void ticks(int db, double length, Color color) {
      final at = y(db).roundToDouble() - 0.5;
      final ink = Paint()..color = color;
      canvas
        ..drawRect(Rect.fromLTWH(0, at, length, 1), ink)
        ..drawRect(Rect.fromLTWH(size.width - length, at, length, 1), ink);
    }

    TextPainter figure(int db) => TextPainter(
      text: TextSpan(
        text: db == 0 ? '0' : '−${-db}',
        style: Tokens.numeric.copyWith(fontSize: 10, color: palette.fgFaint),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final probe = figure(0);
    final marks = ppmScaleMarks(h, probe.height);
    probe.dispose();
    for (final db in ppmScaleTicks(h)) {
      if (!marks.contains(db)) ticks(db, 2, palette.lineRef);
    }
    for (final db in marks) {
      ticks(db, 4, palette.fgFaint);
      final tp = figure(db);
      tp
        ..paint(
          canvas,
          Offset((size.width - tp.width) / 2, y(db) - tp.height / 2),
        )
        ..dispose();
    }
  }

  @override
  bool shouldRebuildSemantics(_MeterScalePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_MeterScalePainter old) => old.palette != palette;
}

/// A gain reduction meter: 0 at the top to −24, finer near the top,
/// amber from there down, the held reduction as a line, the scale beside
/// it.
class BoardGrMeter extends StatelessWidget {
  const BoardGrMeter({super.key, required this.reduction, this.hold});

  /// In dB, 0 or below.
  final double reduction;
  final double? hold;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 38,
    child: CustomPaint(
      size: Size.infinite,
      painter: _GrPainter(reduction, hold, Tokens.palette),
    ),
  );
}

class _GrPainter extends CustomPainter {
  _GrPainter(this.gr, this.hold, this.palette);

  final double gr;
  final double? hold;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height - 10;
    double y(double d) => 5 + h * grShare(d);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 5, 12, h),
        const Radius.circular(2),
      ),
      Paint()..color = palette.surface4.withValues(alpha: 0.55),
    );
    if (gr < 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, 5, 12, y(gr)),
          const Radius.circular(2),
        ),
        Paint()..color = palette.amber,
      );
    }
    if (hold case final hd? when hd < 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, y(hd), 12, 2),
        Paint()..color = palette.amber,
      );
    }
    for (final d in const [0, -3, -6, -12, -24]) {
      final tp = TextPainter(
        text: TextSpan(
          text: d == 0 ? '0' : '−${-d}',
          style: Tokens.numeric.copyWith(fontSize: 9.5, color: palette.fgFaint),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(16, y(d.toDouble()) - tp.height / 2));
      tp.dispose();
    }
  }

  @override
  bool shouldRebuildSemantics(_GrPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_GrPainter old) => true;
}

/// How far down a gain reduction meter [db] is, 0 to 1: the first 6 dB
/// take its first half, down to −24.
double grShare(double db) {
  final d = -db.clamp(-24.0, 0.0);
  return d <= 6 ? d / 12 : 0.5 + math.log(d / 6) / math.ln2 / 4;
}
