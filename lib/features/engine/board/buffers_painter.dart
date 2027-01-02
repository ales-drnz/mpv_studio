import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../engine_frame.dart';
import 'buffers_timeline.dart';

class BuffersGeometry {
  BuffersGeometry(this.size, {this.named = false});

  final Size size;

  /// Room at the left for the names of the lanes.
  final bool named;

  double get left => named ? 54 : 40;
  static const double right = 10, top = 8, axis = 22;

  double get aheadTop => top;
  double get aheadBottom => size.height - axis - 90;
  double get prefetchTop => aheadBottom + 18;
  double get prefetchBottom => prefetchTop + 20;
  double get speedTop => prefetchBottom + 12;
  double get speedBottom => size.height - axis;
}

class BuffersPainter extends CustomPainter {
  BuffersPainter({
    required this.frame,
    required this.window,
    required this.target,
    required this.palette,
    this.named = false,
  });

  final EngineFrame frame;

  /// Names the lanes in the left margin.
  final bool named;
  final double window, target;
  final Palette palette;

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.center,
    Color? color,
    double size = 10,
    bool sans = false,
    FontWeight? weight,
  }) {
    final style = sans
        ? Tokens.label.copyWith(
            fontSize: size,
            fontWeight: weight ?? FontWeight.w400,
            letterSpacing: 0,
            color: color ?? palette.fgFaint,
          )
        : Tokens.numeric.copyWith(
            fontSize: size,
            color: color ?? palette.fgFaint,
          );
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.left || TextAlign.start => at.dx,
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      _ => at.dx - tp.width / 2,
    };
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(dx, at.dy - base));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = BuffersGeometry(size, named: named);
    final x0 = g.left;
    final x1 = size.width - BuffersGeometry.right;
    if (x1 <= x0) return;
    final now = frame.now;
    double x(double t) => x0 + (x1 - x0) * (t - (now - window)) / window;
    final grid = Paint()..color = palette.line;
    final minor = window / 12;
    for (var k = 0; k <= 12; k++) {
      final rel = -window + k * minor;
      final px = x0 + (x1 - x0) * k / 12;
      final isMajor = (k % 3) == 0;
      grid.strokeWidth = isMajor ? 1.2 : 0.7;
      canvas.drawLine(Offset(px, g.aheadTop), Offset(px, g.speedBottom), grid);
      if (isMajor) {
        final label = k == 12
            ? 'now'
            : window > 120
            ? '−${(-rel / 60).toStringAsFixed(-rel % 60 == 0 ? 0 : 1)} min'
            : '−${(-rel).round()} s';
        _text(
          canvas,
          label,
          Offset(px, size.height - 6),
          align: k == 12 ? TextAlign.right : TextAlign.center,
        );
      }
    }
    if (named) {
      for (final (name, at) in [
        ('Ahead', (g.aheadTop * 3 + g.aheadBottom) / 4),
        ('Prefetch', (g.prefetchTop + g.prefetchBottom) / 2),
        ('Network', (g.speedTop + g.speedBottom) / 2),
      ]) {
        _text(
          canvas,
          name,
          Offset(x0 - 6, at + 3.5),
          align: TextAlign.right,
          sans: true,
          weight: FontWeight.w600,
          color: palette.fgDim,
        );
      }
    }
    // Cached ahead, against the target.
    final top = math.max(20.0, (target * 2 / 10).ceil() * 10.0);
    double y(double v) =>
        g.aheadBottom - (g.aheadBottom - g.aheadTop) * (v / top).clamp(0, 1);
    for (final v in [0.0, top / 2, top]) {
      canvas.drawLine(
        Offset(x0, y(v)),
        Offset(x1, y(v)),
        grid..strokeWidth = 1,
      );
      _text(
        canvas,
        '${v.round()} s',
        Offset(x0 - 6, y(v) + 3.5),
        align: TextAlign.right,
      );
    }
    final pts = [
      for (final s in frame.samples)
        if (s.t >= now - window - 1) Offset(x(s.t), y(s.ahead)),
    ];
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(x0, 0, x1, size.height));
    if (pts.length > 1) {
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        line.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        Path.from(line)
          ..lineTo(pts.last.dx, y(0))
          ..lineTo(pts.first.dx, y(0))
          ..close(),
        Paint()..color = palette.fg.withValues(alpha: 0.10),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
    // The target, dashed.
    final ty = y(target);
    final dash = Paint()
      ..color = palette.fgDim.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var px = x0; px < x1; px += 8) {
      canvas.drawLine(Offset(px, ty), Offset(math.min(px + 4, x1), ty), dash);
    }
    _text(
      canvas,
      'target ${target.round()} s',
      Offset(x1 - 4, ty - 5),
      align: TextAlign.right,
      sans: true,
      size: 10.5,
      color: palette.fgDim,
    );
    // Track changes, dotted.
    final dots = Paint()
      ..color = palette.fgDim
      ..strokeWidth = 1;
    for (final c in frame.changes) {
      if (c < now - window) continue;
      final px = x(c);
      for (var py = g.aheadTop; py < g.speedBottom; py += 5) {
        canvas.drawLine(Offset(px, py), Offset(px, py + 2), dots);
      }
    }
    // Waits for the cache, in amber; the last one named.
    final waits = cacheWaits(frame.samples, now);
    for (final w in waits) {
      canvas.drawRect(
        Rect.fromLTRB(x(w.from), g.aheadTop, x(w.to), g.aheadBottom),
        Paint()..color = palette.amber.withValues(alpha: 0.16),
      );
      canvas.drawLine(
        Offset(x(w.from), g.aheadTop),
        Offset(x(w.from), g.speedBottom),
        Paint()
          ..color = palette.amber
          ..strokeWidth = 1.2,
      );
    }
    if (waits.lastOrNull case final l? when l.to >= now - window) {
      final label = 'paused ${(l.to - l.from).toStringAsFixed(1)} s';
      final lx = x(l.from) + 4;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(lx, g.aheadTop + 6, 7 + label.length * 6.2, 20),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = palette.popover);
      _text(
        canvas,
        label,
        Offset(r.center.dx, g.aheadTop + 20),
        sans: true,
        size: 11,
        color: palette.amber,
      );
    }
    // The prefetch lane: the states as they came.
    for (final run in prefetchRuns(
      frame.marks,
      frame.changes,
      from: now - window,
      now: now,
    )) {
      final (Color c, double op, Color tc) = switch (run.label) {
        'used' => (palette.green, 1.0, palette.onAccent),
        'ready' => (palette.accent, 1.0, palette.onAccent),
        'loading' => (palette.accent, 0.45, palette.fg),
        _ => (palette.surface4, 1.0, palette.fg),
      };
      final rect = Rect.fromLTRB(
        x(run.from) + 1,
        g.prefetchTop,
        x(run.to) - 1,
        g.prefetchBottom,
      );
      if (rect.width <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = c.withValues(alpha: op),
      );
      if (rect.width > 40) {
        _text(
          canvas,
          run.label,
          Offset(rect.left + 7, g.prefetchTop + 14),
          align: TextAlign.left,
          sans: true,
          size: 10.5,
          weight: FontWeight.w600,
          color: tc,
        );
      }
    }
    // The network's speed, MB/s.
    final speeds = [
      for (final s in frame.samples)
        if (s.t >= now - window - 1) (s.t, s.speed / 1e6),
    ];
    final peak = math.max(
      6.0,
      speeds.isEmpty ? 0.0 : speeds.map((s) => s.$2).reduce(math.max),
    );
    if (speeds.length > 1) {
      double sy(double v) =>
          g.speedBottom - (g.speedBottom - g.speedTop) * (v / peak).clamp(0, 1);
      final p = Path()..moveTo(x(speeds.first.$1), g.speedBottom);
      for (final (t, v) in speeds) {
        p.lineTo(x(t), sy(v));
      }
      p
        ..lineTo(x(speeds.last.$1), g.speedBottom)
        ..close();
      canvas.drawPath(
        p,
        Paint()..color = palette.fgDim.withValues(alpha: 0.25),
      );
    }
    canvas.restore();
    _text(
      canvas,
      '${peak.round()} MB/s',
      Offset(x0 + 4, g.speedTop + 9),
      align: TextAlign.left,
    );
  }

  @override
  bool shouldRebuildSemantics(BuffersPainter oldDelegate) => false;

  @override
  bool shouldRepaint(BuffersPainter old) => true;
}
