import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../audio/channel_meter.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/tokens.dart';
import 'board_meters.dart'
    show BoardPpm, StereoLevels, levelFigure, levelInWords;

/// The stereo level meter of the windows with no meter card, fed by
/// `player.stream.pcm`: two bars on the scale and in the tones of
/// [BoardPpm], and the highest peak since the track began.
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
  @override
  String get spoken =>
      'left ${levelInWords(left.db)}, right ${levelInWords(right.db)}, '
      'highest peak ${levelInWords(_top)}';

  double get _top => math.max(
    leftMeter.maxPeakDb ?? StereoLevels.minDb,
    rightMeter.maxPeakDb ?? StereoLevels.minDb,
  );

  @override
  Widget build(BuildContext context) {
    final painter = _VuPainter(
      axis: widget.axis,
      left: leftMeter,
      right: rightMeter,
      moved: moved,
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
  final ChannelMeter left, right;
  final Palette palette;
  final TextScaler scaler;

  /// The scale marks between the bars, in dB.
  static const List<double> _marks = [-20, -10, -6, 0];

  /// The width kept for the peak readout of the horizontal meter.
  static const double _readoutW = 32;

  _VuPainter({
    required this.axis,
    required this.left,
    required this.right,
    required Listenable moved,
    required this.palette,
    required this.scaler,
  }) : super(repaint: moved);

  double _t(double db) => 1 - ppmShareFromTop(db);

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

  /// One bar, rising to the right or to the top: the RMS in full, the
  /// sample peak over it in a lighter tone and the held peak as a line.
  void _bar(Canvas canvas, Rect r, ChannelMeter m) {
    final across = axis == Axis.horizontal;
    canvas.save();
    canvas.clipRRect(_track(canvas, r));
    Rect part(double from, double to) => across
        ? Rect.fromLTRB(
            r.left + from * r.width,
            r.top,
            r.left + to * r.width,
            r.bottom,
          )
        : Rect.fromLTRB(
            r.left,
            r.bottom - to * r.height,
            r.right,
            r.bottom - from * r.height,
          );
    final hot = _t(kMeterHot);
    void rise(double db, Color low, Color high) {
      if (db <= StereoLevels.minDb) return;
      final to = _t(db);
      canvas.drawRect(part(0, math.min(to, hot)), Paint()..color = low);
      if (to > hot) canvas.drawRect(part(hot, to), Paint()..color = high);
    }

    rise(
      m.peak.db,
      palette.fg.withValues(alpha: 0.38),
      palette.amber.withValues(alpha: 0.55),
    );
    rise(m.rmsDb, palette.fg, palette.amber);
    final hold = m.peak.holdDb;
    if (hold > StereoLevels.minDb) {
      final at = _t(hold);
      final thick = 1.5 / (across ? r.width : r.height);
      canvas.drawRect(
        part(math.max(0, at - thick), at),
        Paint()..color = hold > kMeterHot ? palette.amber : palette.fg,
      );
    }
    canvas.restore();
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
      _bar(canvas, lRect, left);
      _bar(canvas, rRect, right);
      // The scale: marks through the gap between the bars.
      for (final db in _marks) {
        final x = barLeft + _t(db) * barW;
        canvas.drawLine(
          Offset(x, lRect.bottom - 2),
          Offset(x, rRect.top + 2),
          mark,
        );
      }
      // The highest peak in dB, red once a sample reached full scale.
      final peaks = [?left.maxPeakDb, ?right.maxPeakDb];
      paintChartLabel(
        canvas,
        peaks.isEmpty ? '−∞' : levelFigure(peaks.reduce(math.max)),
        Offset(w, h / 2 - labelH / 2),
        left.clipped || right.clipped ? palette.red : palette.fgDim,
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
      _bar(canvas, lRect, this.left);
      _bar(canvas, rRect, right);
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
