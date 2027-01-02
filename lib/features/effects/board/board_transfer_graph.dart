import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../stage_curve.dart';
import 'chart_marks.dart';
import 'handle_area.dart';

/// The display of a stage that works on the level: what comes out for
/// each level going in, with the unity line dashed, the curve without the
/// makeup dotted, what the stage takes off as an amber wedge, the knee as
/// a band, the stage's own handles with their readings, and the level its
/// detector reads now as an amber dot.
class BoardTransferGraph extends StatelessWidget {
  const BoardTransferGraph({
    super.key,
    required this.transfer,
    this.input,
    this.selected = 0,
    this.onHandle,
    this.onEnd,
    this.onSelect,
    this.onKnee,
    this.onAdd,
    this.onRemove,
    this.enabled = true,
  });

  final StageTransfer transfer;

  /// The level the detector reads now, in dBFS.
  final double? input;

  /// The point whose reading shows, among those of a curve of points.
  final int selected;
  final void Function(int i, double x, double y)? onHandle;
  final VoidCallback? onEnd;
  final ValueChanged<int>? onSelect;

  /// A wheel turn: up is positive.
  final ValueChanged<int>? onKnee;
  final void Function(double x, double y)? onAdd;
  final ValueChanged<int>? onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _Geometry(size, transfer.floor, transfer.headroom);
      final paint = CustomPaint(
        size: size,
        painter: _TransferPainter(this, geo, Tokens.palette),
      );
      final drag = onHandle;
      if (drag == null) return paint;
      final handles = transfer.handles;
      final add = onAdd;
      return HandleArea(
        handles: [
          for (final h in handles)
            Offset(geo.x(h.x), geo.y(h.y).clamp(geo.top, geo.bottom)),
        ],
        // The threshold is a line down the whole plot.
        distance: (i, p) {
          final h = handles[i];
          final at = Offset(geo.x(h.x), geo.y(h.y).clamp(geo.top, geo.bottom));
          return h.kind == HandleKind.threshold
              ? (p.dx - at.dx).abs()
              : (p - at).distance;
        },
        far: add == null,
        onDrag: (i, p) => drag(i, geo.dbAtX(p.dx), geo.dbAtY(p.dy)),
        onEnd: onEnd,
        onSelect: onSelect,
        onWheel: onKnee == null ? null : (_, turn) => onKnee!(turn),
        onAdd: add == null
            ? null
            : (p) => add(geo.dbAtX(p.dx), geo.dbAtY(p.dy)),
        onRemove: onRemove,
        child: paint,
      );
    },
  );
}

class _Geometry {
  _Geometry(this.size, this.floor, this.headroom);

  final Size size;
  final double floor, headroom;

  double get left => 34;
  double get right => size.width - 12;
  double get top => 12;
  double get bottom => size.height - 22;
  Rect get plot => Rect.fromLTRB(left, top, right, bottom);

  double x(double db) => left + (right - left) * (db - floor) / -floor;
  double y(double db) =>
      bottom - (bottom - top) * (db - floor) / (headroom - floor);
  double dbAtX(double px) =>
      ((px - left) / (right - left) * -floor + floor).clamp(floor, 0);
  double dbAtY(double py) =>
      ((bottom - py) / (bottom - top) * (headroom - floor) + floor).clamp(
        floor,
        headroom,
      );
}

class _TransferPainter extends CustomPainter {
  _TransferPainter(this.g, this.geo, this.palette);

  final BoardTransferGraph g;
  final _Geometry geo;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.right <= geo.left || geo.bottom <= geo.top) return;
    final t = g.transfer;
    final accent = g.enabled ? palette.accent : palette.fgFaint;
    String mark(int d) => d == 0
        ? '0'
        : d > 0
        ? '+$d'
        : '−${-d}';
    Paint grid(bool major) => Paint()
      ..color = palette.line
      ..strokeWidth = major ? 1.2 : 0.8;
    final foot = t.floor.round();
    for (var d = (foot / 6).ceil() * 6; d <= 0; d += 6) {
      final major = d % 12 == 0;
      final x = geo.x(d.toDouble());
      canvas.drawLine(Offset(x, geo.top), Offset(x, geo.bottom), grid(major));
      if (major) {
        paintMark(
          canvas,
          mark(d),
          Offset(x, size.height - 6),
          align: d == foot
              ? TextAlign.left
              : d == 0
              ? TextAlign.right
              : TextAlign.center,
          color: palette.fgFaint,
        );
      }
    }
    for (var d = (foot / 6).ceil() * 6; d <= t.headroom; d += 6) {
      final major = d % 12 == 0;
      final y = geo.y(d.toDouble());
      canvas.drawLine(
        Offset(geo.left, y),
        Offset(geo.right, y),
        d == 0 && t.headroom > 0
            ? (Paint()
                ..color = palette.lineRef.withValues(alpha: 0.55)
                ..strokeWidth = 1.2)
            : grid(major),
      );
      if (major) {
        paintMark(
          canvas,
          mark(d),
          Offset(geo.left - 6, y + 3.5),
          align: TextAlign.right,
          color: palette.fgFaint,
        );
      }
    }
    paintMark(
      canvas,
      'input dB',
      Offset(geo.right - 2, geo.bottom - 6),
      align: TextAlign.right,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
    paintMark(
      canvas,
      'output dB',
      Offset(geo.left + 6, geo.top + 12),
      align: TextAlign.left,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
    paintDashes(
      canvas,
      Offset(geo.x(t.floor), geo.y(t.floor)),
      Offset(geo.x(0), geo.y(0)),
      Paint()
        ..color = palette.lineRef.withValues(alpha: 0.7)
        ..strokeWidth = 1,
      4,
      4,
    );
    canvas.save();
    canvas.clipRect(geo.plot);
    final bare = t.bare ?? t.out;
    final step = -t.floor / 240;
    final xs = [for (var i = 0; i <= 240; i++) t.floor + i * step];
    // What the stage takes off: between unity and the curve without
    // makeup, where that is lower.
    if (t.reduces) {
      final wedge = Path();
      for (final (i, x) in xs.indexed) {
        final o = Offset(geo.x(x), geo.y(x));
        i == 0 ? wedge.moveTo(o.dx, o.dy) : wedge.lineTo(o.dx, o.dy);
      }
      for (final x in xs.reversed) {
        wedge.lineTo(geo.x(x), geo.y(math.min(x, math.max(bare(x), t.floor))));
      }
      wedge.close();
      canvas.drawPath(
        wedge,
        Paint()..color = palette.amber.withValues(alpha: 0.16),
      );
    }
    if (t.bare case final f?) {
      final dots = Paint()
        ..color = palette.fgFaint
        ..strokeWidth = 1.2;
      Offset? last;
      var run = 0.0;
      for (final x in xs) {
        final o = Offset(geo.x(x), geo.y(f(x)));
        if (last != null) {
          // 2 on, 3 off along the curve.
          if (run % 5 < 2) canvas.drawLine(last, o, dots);
          run += (o - last).distance;
        }
        last = o;
      }
    }
    final curve = Path();
    for (final (i, x) in xs.indexed) {
      final o = Offset(
        geo.x(x),
        geo.y(t.out(x).clamp(t.floor - 40, t.headroom + 40)),
      );
      i == 0 ? curve.moveTo(o.dx, o.dy) : curve.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      curve,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.4,
    );
    if (t.knee case (final from, final to)) {
      canvas.drawRect(
        Rect.fromLTRB(geo.x(from), geo.top, geo.x(to), geo.bottom),
        Paint()..color = palette.fg.withValues(alpha: 0.04),
      );
    }
    canvas.restore();
    final points = [
      for (final h in t.handles)
        if (h.kind == HandleKind.point) h,
    ];
    final many = points.length > 1;
    for (final (i, h) in t.handles.indexed) {
      final p = Offset(
        geo.x(h.x.clamp(t.floor, 0)),
        geo.y(h.y).clamp(geo.top, geo.bottom),
      );
      switch (h.kind) {
        case HandleKind.threshold:
          _threshold(canvas, p, accent);
          paintReading(canvas, geo.plot, Offset(p.dx, geo.top + 46), [
            h.label,
          ], offset: const Offset(8, -30));
        case HandleKind.slope:
          _diamond(canvas, p, accent);
          paintReading(canvas, geo.plot, p, [
            h.label,
          ], offset: const Offset(-60, 12));
        case HandleKind.level || HandleKind.point:
          final held = !many || i == g.selected;
          paintHandle(canvas, p, held: held, enabled: g.enabled, radius: 6.5);
          if (held) {
            paintReading(canvas, geo.plot, p, [
              ...h.label.split(' → '),
            ], offset: const Offset(14, 10));
          }
      }
    }
    if (g.input case final i? when i > t.floor) {
      final p = Offset(
        geo.x(math.min(i, 0)),
        geo.y(t.out(i)).clamp(geo.top, geo.bottom),
      );
      canvas
        ..drawLine(
          Offset(p.dx, geo.bottom),
          p,
          Paint()
            ..color = palette.amber.withValues(alpha: 0.6)
            ..strokeWidth = 1,
        )
        ..drawCircle(p, 5, Paint()..color = palette.amber);
    }
  }

  /// The threshold: a dashed line with its grip on top, and a dot where
  /// the curve crosses it.
  void _threshold(Canvas canvas, Offset p, Color accent) {
    final x = p.dx;
    paintDashes(
      canvas,
      Offset(x, geo.top),
      Offset(x, geo.bottom),
      Paint()
        ..color = accent
        ..strokeWidth = 1.4,
      5,
      3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 9, geo.top - 2, 18, 14),
        const Radius.circular(5),
      ),
      Paint()..color = accent,
    );
    final tick = Paint()
      ..color = palette.onAccent
      ..strokeWidth = 1.6;
    canvas
      ..drawLine(Offset(x - 4, geo.top + 5), Offset(x - 6, geo.top + 5), tick)
      ..drawLine(Offset(x + 4, geo.top + 5), Offset(x + 6, geo.top + 5), tick)
      ..drawCircle(p, 6.5 + 1.25, Paint()..color = palette.surface2)
      ..drawCircle(p, 6.5 - 1.25, Paint()..color = accent);
  }

  void _diamond(Canvas canvas, Offset p, Color accent) {
    Path of(double r) => Path()
      ..moveTo(p.dx, p.dy - r)
      ..lineTo(p.dx + r, p.dy)
      ..lineTo(p.dx, p.dy + r)
      ..lineTo(p.dx - r, p.dy)
      ..close();
    canvas
      ..drawCircle(p, 13, Paint()..color = accent.withValues(alpha: 0.14))
      ..drawPath(of(9.2), Paint()..color = palette.surface2)
      ..drawPath(of(6.4), Paint()..color = accent);
  }

  @override
  bool shouldRebuildSemantics(_TransferPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_TransferPainter old) => true;
}
