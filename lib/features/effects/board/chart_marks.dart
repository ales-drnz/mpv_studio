import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart' show MetaRule;

// The marks the board's graphs share: labels on their baseline, dashed
// lines, and the reading beside a handle.

/// [s] with its baseline at [at].
void paintMark(
  Canvas canvas,
  String s,
  Offset at, {
  TextAlign align = TextAlign.center,
  double size = 10,
  Color? color,
  bool sans = false,
}) {
  final c = color ?? Tokens.palette.fgFaint;
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: sans
          ? Tokens.label.copyWith(
              fontSize: size,
              fontWeight: FontWeight.w400,
              letterSpacing: 0,
              color: c,
            )
          : Tokens.numeric.copyWith(fontSize: size, color: c),
    ),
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

double _width(String s, double size) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: Tokens.numeric.copyWith(fontSize: size),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// A dashed line from [a] to [b].
void paintDashes(
  Canvas canvas,
  Offset a,
  Offset b,
  Paint p,
  double on,
  double off,
) {
  final d = b - a;
  final len = d.distance;
  if (!len.isFinite || len == 0 || !(on + off > 0)) return;
  final u = d / len;
  for (var t = 0.0; t < len; t += on + off) {
    canvas.drawLine(a + u * t, a + u * math.min(t + on, len), p);
  }
}

/// Dashes along the whole of the line through [points], evenly spaced
/// round its corners.
void paintDashedLine(
  Canvas canvas,
  List<Offset> points,
  Paint p,
  double on,
  double off,
) {
  // Dash k runs from k periods along the line: counted, never stepped by
  // a remainder that rounding could leave at nothing.
  final period = on + off;
  if (!(period > 0)) return;
  var from = 0.0;
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], d = points[i] - a;
    final len = d.distance;
    if (!len.isFinite || len == 0) continue;
    final u = d / len, to = from + len;
    final last = (to / period).floor();
    for (var k = (from / period).floor(); k <= last; k++) {
      final x = math.max(k * period, from);
      final y = math.min(k * period + on, to);
      if (y > x) canvas.drawLine(a + u * (x - from), a + u * (y - from), p);
    }
    from = to;
  }
}

/// A handle's reading beside [at], its [parts] apart with a hairline
/// between, always whole within [plot].
void paintReading(
  Canvas canvas,
  Rect plot,
  Offset at,
  List<String> parts, {
  Offset offset = const Offset(18, -30),
}) {
  final palette = Tokens.palette;
  const gap = MetaRule.space;
  final widths = [for (final s in parts) _width(s, 11)];
  final w =
      9 +
      widths.fold<double>(0, (a, b) => a + b) +
      (parts.length - 1) * (2 * gap + 1);
  double x = at.dx + offset.dx;
  // On the handle's other side where there is no room on this one.
  if (x + w > plot.right - 4) x = at.dx - offset.dx.abs() - w;
  x = x.clamp(plot.left + 2, math.max(plot.left + 2, plot.right - w - 4));
  final double y = (at.dy + offset.dy).clamp(
    plot.top + 2,
    math.max(plot.top + 2, plot.bottom - 24),
  );
  final r = RRect.fromRectAndRadius(
    Rect.fromLTWH(x, y, w, 22),
    const Radius.circular(6),
  );
  canvas
    ..drawRRect(r, Paint()..color = palette.surface2)
    ..drawRRect(
      r.deflate(0.5),
      Paint()
        ..color = palette.line2
        ..style = PaintingStyle.stroke,
    );
  var tx = x + 4.5;
  for (final (i, s) in parts.indexed) {
    if (i > 0) {
      canvas.drawRect(
        Rect.fromLTWH(tx + gap, y + 7, 1, 8),
        Paint()..color = palette.fg.withValues(alpha: 0.35),
      );
      tx += 2 * gap + 1;
    }
    paintMark(
      canvas,
      s,
      Offset(tx, y + 15),
      align: TextAlign.left,
      size: 11,
      color: palette.fg,
    );
    tx += widths[i];
  }
}

/// A handle: the accent's dot in a ring of the ground, [name] on it where
/// there are several, a halo when [held].
void paintHandle(
  Canvas canvas,
  Offset p, {
  String? name,
  bool held = true,
  bool enabled = true,
  double radius = 7,
}) {
  final palette = Tokens.palette;
  final accent = enabled ? palette.accent : palette.fgFaint;
  final r = name == null ? radius : 9.0;
  if (held) {
    canvas.drawCircle(
      p,
      r + 7,
      Paint()..color = accent.withValues(alpha: 0.14),
    );
  }
  canvas.drawCircle(p, r + 1.25, Paint()..color = palette.surface);
  if (held || name == null) {
    canvas.drawCircle(p, r - 1.25, Paint()..color = accent);
  } else {
    canvas.drawCircle(
      p,
      r - 1.25,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }
  if (name != null) {
    paintMark(
      canvas,
      name,
      p + const Offset(0, 3.6),
      size: 10,
      color: held ? palette.onAccent : palette.fg,
    );
  }
}
