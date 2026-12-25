import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import '../../../audio/stereo_field.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';
import 'sound_feed.dart';

/// A correlation in figures: its sign and two decimals, or a dash where
/// there is nothing to compare.
String correlationFigure(double? c) => c == null
    ? Tokens.noValue
    : '${c <= -0.005 ? '−' : '+'}${c.abs().toStringAsFixed(2)}';

/// Where the sound sits between the two sides, and how alike they are:
/// the half disc at the left; the correlation as a figure, a bar and the
/// last thirty seconds at the right.
class StereoView extends StatelessWidget {
  const StereoView({super.key, required this.stereo, this.phone = false});

  final StereoReadings stereo;

  /// The bar over the disc, the figure left to the heading.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final scaler = chartTextScaler(context);
    final palette = Tokens.palette;
    final disc = Semantics(
      image: true,
      label: 'Stereo picture of the last 600 milliseconds',
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: _DiscPainter(stereo, palette, scaler)),
          ),
          RepaintBoundary(
            child: CustomPaint(painter: _RingPainter(palette, scaler)),
          ),
        ],
      ),
    );
    final bar = SizedBox(
      height: 14 + 2 + scaler.scale(Tokens.chartLabelSize),
      child: RepaintBoundary(
        child: CustomPaint(painter: _BarPainter(stereo, palette, scaler)),
      ),
    );
    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar,
          const SizedBox(height: 8),
          Expanded(child: disc),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        // The disc as large as the height lets it.
        final side = math.min(c.maxWidth * 0.55, 2 * c.maxHeight + 60);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 28,
          children: [
            SizedBox(width: side, child: disc),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 34,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Correlation',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.label.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Tokens.fgDim,
                            ),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: CorrelationFigure(stereo, size: 24),
                          ),
                        ),
                      ],
                    ),
                  ),
                  bar,
                  const SizedBox(height: 10),
                  Expanded(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _TracePainter(stereo, palette, scaler),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The correlation in figures, for a screen reader to a tenth.
class CorrelationFigure extends StatelessWidget {
  const CorrelationFigure(this.stereo, {super.key, required this.size});

  final StereoReadings stereo;
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stereo,
    builder: (context, _) {
      final c = stereo.field.correlation;
      return Semantics(
        label: 'Correlation',
        value: c == null ? 'no value' : c.toStringAsFixed(1),
        excludeSemantics: true,
        child: Text(
          correlationFigure(c),
          maxLines: 1,
          style: Tokens.numeric.copyWith(
            fontSize: size,
            height: 1.2,
            fontWeight: FontWeight.w500,
            color: Tokens.fg,
          ),
        ),
      );
    },
  );
}

/// The half disc: its rim is full scale and its centre 48 dB under it.
({Offset centre, double radius}) _disc(Size size) => (
  centre: Offset(size.width / 2, size.height - 18),
  radius: math.max(0, math.min(size.width / 2 - 16, size.height - 18 - 20)),
);

const double _depth = 48;

/// The samples of the window, the older the fainter.
class _DiscPainter extends CustomPainter {
  _DiscPainter(this.stereo, this.palette, this.scaler) : super(repaint: stereo);

  final StereoReadings stereo;
  final Palette palette;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final (:centre, :radius) = _disc(size);
    if (radius < 8) return;
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: radius),
      math.pi,
      math.pi,
      false,
      Paint()..color = palette.isDark ? palette.surface2 : palette.inset,
    );
    final f = stereo.field;
    if (f.correlation == null && f.count == 0) return;
    const ages = [0.22, 0.4, 0.7];
    final start = f.count < f.points ? 0 : f.head;
    for (var age = 0; age < 3; age++) {
      final from = f.count * age ~/ 3, to = f.count * (age + 1) ~/ 3;
      final at = Float32List((to - from) * 2);
      var n = 0;
      for (var i = from; i < to; i++) {
        final k = (start + i) % f.points;
        final p = stereoPoint(f.mid[k], f.side[k]);
        final r = radius * (1 + p.db / _depth);
        if (r <= 0) continue;
        final rr = math.min(r, radius);
        at[n++] = centre.dx + rr * math.sin(p.angle);
        at[n++] = centre.dy - rr * math.cos(p.angle);
      }
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.sublistView(at, 0, n),
        Paint()
          ..color = palette.accent.withValues(alpha: ages[age])
          ..strokeWidth = 1.15
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_DiscPainter old) =>
      old.stereo != stereo || old.palette != palette;

  @override
  bool shouldRebuildSemantics(_DiscPainter old) => false;
}

/// The levels as rings, the sides as lines, over the samples.
class _RingPainter extends CustomPainter {
  _RingPainter(this.palette, this.scaler);

  final Palette palette;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final (:centre, :radius) = _disc(size);
    if (radius < 8) return;
    final ring = Paint()
      ..color = palette.line2
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final tall = scaler.scale(Tokens.chartLabelSize);
    void label(String text, Offset at, {bool center = true, bool end = false}) {
      paintChartLabel(
        canvas,
        text,
        at,
        palette.fgFaint,
        scaler: scaler,
        center: center,
        end: end,
      );
    }

    final foot = size.height - 4 - tall * 0.8;
    final roomy = radius / 4 > chartLabelWidth('−00', scaler: scaler) + 4;
    for (final db in const [-12, -24, -36]) {
      final r = radius * (1 + db / _depth);
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: r),
        math.pi,
        math.pi,
        false,
        ring,
      );
      if (!roomy && db != -24) continue;
      label('−${-db}', Offset(centre.dx - r, foot));
      label('−${-db}', Offset(centre.dx + r, foot));
    }
    label('0', Offset(centre.dx - radius, foot));
    label('0', Offset(centre.dx + radius, foot));
    label('dB', Offset(centre.dx, foot));
    canvas.drawLine(centre, centre.translate(0, -radius), ring);
    final ref = Paint()
      ..color = palette.lineRef
      ..strokeWidth = 1;
    canvas.drawLine(
      centre.translate(-radius, 0),
      centre.translate(radius, 0),
      ref,
    );
    final d = radius * math.sqrt1_2;
    for (final side in const [-1, 1]) {
      for (var r = 0.0; r < radius; r += 6) {
        final a = r * math.sqrt1_2;
        final b = math.min(r + 2, radius) * math.sqrt1_2;
        canvas.drawLine(
          centre.translate(side * a, -a),
          centre.translate(side * b, -b),
          ref,
        );
      }
    }
    label('M', centre.translate(0, -radius - 4 - tall));
    label(
      'L',
      centre.translate(-d - 5, -d - 2 - tall),
      center: false,
      end: true,
    );
    label('R', centre.translate(d + 5, -d - 2 - tall), center: false);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.palette != palette || old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(_RingPainter old) => false;
}

/// The correlation from −1 to +1, filled from the middle; red under 0,
/// where the sides cancel in mono. Empty when there is no value.
class _BarPainter extends CustomPainter {
  _BarPainter(this.stereo, this.palette, this.scaler) : super(repaint: stereo);

  final StereoReadings stereo;
  final Palette palette;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, middle = w / 2;
    const top = 3.0, high = 8.0;
    canvas.drawRRect(
      RRect.fromLTRBR(0, top, w, top + high, const Radius.circular(high / 2)),
      Paint()..color = palette.surface4,
    );
    if (stereo.field.correlation case final c?) {
      final paint = Paint()..color = c < 0 ? palette.red : palette.accent;
      final x = middle + c * (middle - 4);
      canvas
        ..drawRect(
          Rect.fromLTRB(
            math.min(x, middle),
            top,
            math.max(x, middle),
            top + high,
          ),
          paint,
        )
        ..drawRRect(
          RRect.fromLTRBR(
            x - 2,
            0,
            x + 2,
            top + high + 3,
            const Radius.circular(2),
          ),
          paint,
        );
    }
    canvas.drawLine(
      Offset(middle, 1),
      Offset(middle, top + high + 2),
      Paint()
        ..color = palette.fgDim
        ..strokeWidth = 1,
    );
    const y = top + high + 5;
    void label(String text, double x, {bool center = false, bool end = false}) {
      paintChartLabel(
        canvas,
        text,
        Offset(x, y),
        palette.fgFaint,
        scaler: scaler,
        center: center,
        end: end,
      );
    }

    label('−1', 0);
    label('0', middle, center: true);
    label('+1', w, end: true);
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.stereo != stereo || old.palette != palette || old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(_BarPainter old) => false;
}

/// The correlation over the last thirty seconds, with no line where
/// there was no value.
class _TracePainter extends CustomPainter {
  _TracePainter(this.stereo, this.palette, this.scaler)
    : super(repaint: stereo);

  final StereoReadings stereo;
  final Palette palette;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final trace = stereo.field.trace;
    final w = size.width, bottom = size.height - 18;
    if (bottom < 24 || w < 80 || trace.every((c) => c == null)) return;
    const left = 24.0;
    final middle = (4 + bottom) / 2, half = middle - 4;
    final tall = scaler.scale(Tokens.chartLabelSize);
    for (final (v, text) in const [(1, '+1'), (0, '0'), (-1, '−1')]) {
      final y = middle - v * half;
      canvas.drawLine(
        Offset(left, y),
        Offset(w, y),
        Paint()
          ..color = v == 0 ? palette.lineRef : palette.line2
          ..strokeWidth = 1,
      );
      paintChartLabel(
        canvas,
        text,
        Offset(left - 6, y - tall / 2),
        palette.fgFaint,
        scaler: scaler,
        end: true,
      );
    }
    final total =
        StereoField.traced.inMicroseconds /
        StereoField.traceStep.inMicroseconds;
    final step = (w - left) / total;
    final line = Path(), wash = Path();
    var x = w - (trace.length - 1) * step;
    double? from;
    void close(double at) {
      if (from == null) return;
      wash
        ..lineTo(at, middle)
        ..close();
      from = null;
    }

    for (final c in trace) {
      if (c == null) {
        close(x - step);
      } else {
        final y = middle - c * half;
        if (from == null) {
          from = x;
          line.moveTo(x, y);
          wash
            ..moveTo(x, middle)
            ..lineTo(x, y);
        } else {
          line.lineTo(x, y);
          wash.lineTo(x, y);
        }
      }
      x += step;
    }
    close(x - step);
    canvas
      ..drawPath(wash, Paint()..color = palette.accentWash)
      ..drawPath(
        line,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
    final y = size.height - 4 - tall * 0.8;
    final wide = chartLabelWidth('−00 s', scaler: scaler);
    final every = (w - left) / 3 > wide * 1.6 ? 10 : 30;
    for (var s = 0; s <= 30; s += every) {
      paintChartLabel(
        canvas,
        s == 0 ? 'now' : '−$s s',
        Offset(w - (w - left) * s / 30, y),
        palette.fgFaint,
        scaler: scaler,
        center: s != 0 && s != 30,
        end: s == 0,
      );
    }
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      old.stereo != stereo || old.palette != palette || old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(_TracePainter old) => false;
}
