import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../audio/level_follower.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';
import 'board_meters.dart' show StereoLevels, levelInWords;

/// A stereo peak meter fed by `player.stream.pcm`. Two bars (left and
/// right) with pro PPM ballistics (fast attack, slow release, a latched
/// peak-hold marker) and flat green, amber and red zones. The ballistics
/// live in [LevelFollower]; this widget pushes frame peaks, ticks and
/// paints.
/// It only ticks while there is something to show: frames arriving or bars
/// still falling. Subscribing arms the PCM tap (shared with the spectrum);
/// it disarms on unmount.
///
/// [axis] picks horizontal bars (default) or vertical bars (for a slim
/// meter beside the transport).
class VuMeter extends StatefulWidget {
  final Axis axis;
  const VuMeter({super.key, this.axis = Axis.horizontal});

  @override
  State<VuMeter> createState() => _VuMeterState();
}

class _VuMeterState extends State<VuMeter>
    with SingleTickerProviderStateMixin, StereoLevels {
  static const double _minDb = StereoLevels.minDb;
  static const double _maxDb = 0;

  @override
  String get spoken =>
      'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}, '
      'peak ${levelInWords(math.max(left.holdDb, right.holdDb))}';

  @override
  Widget build(BuildContext context) {
    final painter = _VuPainter(
      axis: widget.axis,
      left: left,
      right: right,
      moved: moved,
      minDb: _minDb,
      maxDb: _maxDb,
      palette: Tokens.palette,
      scaler: chartTextScaler(context),
    );
    final vertical = widget.axis == Axis.vertical;
    return Semantics(
      label: 'Output level',
      value: spoken,
      excludeSemantics: true,
      child: SizedBox(
        width: vertical ? 40 : null,
        height: vertical ? null : 30,
        child: RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: painter),
        ),
      ),
    );
  }
}

class _VuPainter extends CustomPainter {
  final Axis axis;
  final LevelFollower left, right;
  final double minDb, maxDb;

  double get dbL => left.db.clamp(minDb, maxDb);
  double get dbR => right.db.clamp(minDb, maxDb);
  double get holdL => left.holdDb.clamp(minDb, maxDb);
  double get holdR => right.holdDb.clamp(minDb, maxDb);
  final Palette palette;
  final TextScaler scaler;
  static const double _amberDb = -18;
  static const double _redDb = -6;

  /// The scale marks between the bars, in dB.
  static const List<double> _marks = [-20, -6, 0];

  /// The width kept for the peak readout of the horizontal meter.
  static const double _readoutW = 32;

  _VuPainter({
    required this.axis,
    required this.left,
    required this.right,
    required Listenable moved,
    required this.minDb,
    required this.maxDb,
    required this.palette,
    required this.scaler,
  }) : super(repaint: moved);

  double _t(double db) => ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);

  Color _holdColor(double db) => db >= _redDb
      ? palette.red
      : db >= _amberDb
      ? palette.amber
      : palette.green;

  /// The bar's pill and its empty track (the inactive track tone, which
  /// reads on the stage and on cards in both themes).
  RRect _track(Canvas canvas, Rect r) {
    final rrect = RRect.fromRectAndRadius(
      r,
      Radius.circular(r.shortestSide / 2),
    );
    canvas.drawRRect(rrect, Paint()..color = palette.surface4);
    return rrect;
  }

  void _barH(Canvas canvas, Rect r, double db, double hold) {
    final rrect = _track(canvas, r);
    canvas.save();
    canvas.clipRRect(rrect);
    final litW = _t(db) * r.width;
    final amberX = _t(_amberDb) * r.width;
    final redX = _t(_redDb) * r.width;
    void seg(double x0, double x1, Color c) {
      final a = x0.clamp(0.0, litW);
      final b = x1.clamp(0.0, litW);
      if (b > a) {
        canvas.drawRect(
          Rect.fromLTRB(r.left + a, r.top, r.left + b, r.bottom),
          Paint()..color = c,
        );
      }
    }

    seg(0, amberX, palette.green);
    seg(amberX, redX, palette.amber);
    seg(redX, r.width, palette.red);
    canvas.restore();
    if (hold > minDb) {
      final hx = r.left + _t(hold) * r.width;
      canvas.drawLine(
        Offset(hx, r.top),
        Offset(hx, r.bottom),
        Paint()
          ..color = _holdColor(hold)
          ..strokeWidth = 1.5,
      );
    }
  }

  void _barV(Canvas canvas, Rect r, double db, double hold) {
    final rrect = _track(canvas, r);
    canvas.save();
    canvas.clipRRect(rrect);
    final litTopY = r.bottom - _t(db) * r.height;
    final amberY = r.bottom - _t(_amberDb) * r.height;
    final redY = r.bottom - _t(_redDb) * r.height;
    void seg(double yTop, double yBottom, Color c) {
      final a = math.max(yTop, litTopY);
      final b = yBottom;
      if (b > a) {
        canvas.drawRect(
          Rect.fromLTRB(r.left, a, r.right, b),
          Paint()..color = c,
        );
      }
    }

    seg(amberY, r.bottom, palette.green);
    seg(redY, amberY, palette.amber);
    seg(r.top, redY, palette.red);
    canvas.restore();
    if (hold > minDb) {
      final hy = r.bottom - _t(hold) * r.height;
      canvas.drawLine(
        Offset(r.left, hy),
        Offset(r.right, hy),
        Paint()
          ..color = _holdColor(hold)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final mark = Paint()
      ..color = palette.lineRef
      ..strokeWidth = 1;
    final labelH = chartLabelHeight(scaler: scaler);
    if (axis == Axis.horizontal) {
      const labelW = 12.0, barH = 8.0, gap = Tokens.s4;
      final barLeft = labelW + Tokens.s8;
      final barW = w - barLeft - Tokens.s8 - _readoutW;
      if (barW <= 0) return;
      final topY = (h - (barH * 2 + gap)) / 2;
      final lRect = Rect.fromLTWH(barLeft, topY, barW, barH);
      final rRect = Rect.fromLTWH(barLeft, topY + barH + gap, barW, barH);
      for (final (text, rect) in [('L', lRect), ('R', rRect)]) {
        paintChartLabel(
          canvas,
          text,
          Offset(0, rect.center.dy - labelH / 2),
          palette.fgFaint,
          scaler: scaler,
        );
      }
      _barH(canvas, lRect, dbL, holdL);
      _barH(canvas, rRect, dbR, holdR);
      // The scale: marks through the gap between the bars.
      for (final db in _marks) {
        final x = barLeft + _t(db) * barW;
        canvas.drawLine(
          Offset(x, lRect.bottom - 2),
          Offset(x, rRect.top + 2),
          mark,
        );
      }
      // The held peak in dB, red at full scale (clipping).
      final peak = math.max(holdL, holdR);
      paintChartLabel(
        canvas,
        peak <= minDb ? '-inf' : peak.round().toString(),
        Offset(w, h / 2 - labelH / 2),
        peak >= -0.1 ? palette.red : palette.fgDim,
        scaler: scaler,
        end: true,
      );
    } else {
      const barW = 8.0, gap = Tokens.s4;
      final barsH = h - labelH - Tokens.s4;
      final totalW = barW * 2 + gap;
      final left = (w - totalW) / 2;
      final lRect = Rect.fromLTWH(left, 0, barW, barsH);
      final rRect = Rect.fromLTWH(left + barW + gap, 0, barW, barsH);
      _barV(canvas, lRect, dbL, holdL);
      _barV(canvas, rRect, dbR, holdR);
      for (final db in _marks) {
        final y = barsH - _t(db) * barsH;
        canvas.drawLine(
          Offset(lRect.right - 2, y),
          Offset(rRect.left + 2, y),
          mark,
        );
      }
      for (final (text, rect) in [('L', lRect), ('R', rRect)]) {
        paintChartLabel(
          canvas,
          text,
          Offset(rect.center.dx, barsH + Tokens.s4),
          palette.fgFaint,
          scaler: scaler,
          center: true,
        );
      }
    }
  }

  @override
  bool shouldRebuildSemantics(_VuPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_VuPainter old) =>
      old.axis != axis ||
      old.left != left ||
      old.right != right ||
      old.palette != palette ||
      old.scaler != scaler;
}
