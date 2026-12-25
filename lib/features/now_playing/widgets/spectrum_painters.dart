import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../ui/tokens.dart';
import '../../effects/board/chart_marks.dart' show paintLogGrid;
import 'spectrum_geometry.dart';
import 'spectrum_levels.dart';

/// The grid under the spectrum, with its dB and its Hz.
class SpectrumGridPainter extends CustomPainter {
  SpectrumGridPainter(this.geo, this.palette, {this.tilted = false});

  final SpectrumGeometry geo;
  final Palette palette;

  /// Whether the levels turn around 1 kHz, which a mark then says.
  final bool tilted;

  static const _hz = [
    (20.0, '20'),
    (50.0, '50'),
    (100.0, '100'),
    (200.0, '200'),
    (500.0, '500'),
    (1000.0, '1k'),
    (2000.0, '2k'),
    (5000.0, '5k'),
    (10000.0, '10k'),
    (20000.0, '20k'),
  ];

  void _label(
    Canvas canvas,
    String text,
    double x,
    double baseline, {
    required bool end,
    bool centre = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: Tokens.numeric.copyWith(fontSize: 10, color: palette.fgFaint),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = end
        ? x - tp.width
        : centre
        ? x - tp.width / 2
        : x;
    final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(dx, baseline - ascent));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= SpectrumGeometry.padL || h <= 30) return;
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    final bottom = geo.bottom;
    for (final db in geo.marks) {
      final y = geo.fy(db.toDouble());
      canvas.drawLine(Offset(SpectrumGeometry.padL, y), Offset(w, y), grid);
      // The foot's own label would run into the frequencies.
      if (y < bottom - 6) {
        _label(
          canvas,
          db == 0 ? '0' : '−${-db}',
          SpectrumGeometry.padL - 6,
          y + 3.5,
          end: true,
        );
      }
    }
    // The left edge has no mark of its own: the levels are there.
    final shown = [
      for (final m in _hz)
        if (geo.fx(m.$1) > SpectrumGeometry.padL + 1 && m.$1 <= geo.highHz) m,
    ];
    paintLogGrid(
      canvas,
      Rect.fromLTRB(SpectrumGeometry.padL, 0, w, bottom),
      low: geo.lowHz,
      high: geo.highHz,
      x: geo.fx,
      palette: palette,
    );
    if (tilted && geo.lowHz < 1000 && geo.highHz > 1000) {
      final x = geo.fx(1000);
      canvas.drawPath(
        Path()
          ..moveTo(x - 4, bottom + 1)
          ..lineTo(x + 4, bottom + 1)
          ..lineTo(x, bottom - 4)
          ..close(),
        Paint()..color = palette.fgDim,
      );
    }
    for (final (i, (f, label)) in shown.indexed) {
      final x = geo.fx(f);
      // At the edge a label ends there, and on a phone the one before
      // would touch it.
      final edge = x > w - 10;
      if (i == shown.length - 2) {
        final last = geo.fx(shown.last.$1);
        if (last > w - 10 && last - x < 38) continue;
      }
      _label(canvas, label, x, h - 4, end: edge, centre: !edge);
    }
  }

  @override
  bool shouldRebuildSemantics(SpectrumGridPainter oldDelegate) => false;

  @override
  bool shouldRepaint(SpectrumGridPainter old) =>
      old.geo != geo || old.palette != palette || old.tilted != tilted;
}

/// The levels as a line over a wash, and the cross at the pointer.
class SpectrumCurvePainter extends CustomPainter {
  SpectrumCurvePainter({
    required this.geo,
    required this.levels,
    required this.hover,
    required this.palette,
  }) : super(repaint: Listenable.merge([levels, hover]));

  final SpectrumGeometry geo;
  final SpectrumLevels levels;
  final ValueNotifier<Offset?> hover;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= SpectrumGeometry.padL || h <= 30) return;
    final bands = levels.bands;
    if (bands == null || bands.length < 2) return;
    final bottom = geo.bottom;
    final n = bands.length;
    final line = _line(bands);
    final held = levels.held;
    if (held != null && held.length > 1) {
      canvas.drawPath(
        _line(held),
        Paint()
          ..color = palette.fgFaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final area = Path.from(line)
      ..lineTo(geo.xOf(n - 1, n), bottom)
      ..lineTo(geo.xOf(0, n), bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = palette.accentWash);
    canvas.drawPath(
      line,
      Paint()
        ..color = palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    final at = hover.value;
    if (at == null) return;
    final f = geo.freqAt(at.dx);
    final x = geo.fx(f), y = geo.yOf(geo.at(bands, f));
    final dash = Paint()
      ..color = palette.fgDim
      ..strokeWidth = 1;
    for (var yy = SpectrumGeometry.padT; yy < bottom; yy += 6) {
      canvas.drawLine(Offset(x, yy), Offset(x, math.min(yy + 3, bottom)), dash);
    }
    if (held != null && held.length > 1) {
      final top = Offset(x, geo.yOf(geo.at(held, f)));
      canvas
        ..drawCircle(top, 3, Paint()..color = palette.surface)
        ..drawCircle(
          top,
          3,
          Paint()
            ..color = palette.fgDim
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
    canvas.drawCircle(Offset(x, y), 4, Paint()..color = palette.accent);
  }

  Path _line(Float32List levels) {
    final n = levels.length;
    final line = Path()..moveTo(geo.xOf(0, n), geo.yOf(levels[0]));
    for (var i = 1; i < n; i++) {
      line.lineTo(geo.xOf(i, n), geo.yOf(levels[i]));
    }
    return line;
  }

  @override
  bool shouldRepaint(SpectrumCurvePainter old) =>
      old.geo != geo || old.levels != levels || old.palette != palette;

  @override
  bool shouldRebuildSemantics(SpectrumCurvePainter oldDelegate) => false;
}
