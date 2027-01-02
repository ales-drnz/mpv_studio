import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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

/// The lines of a frequency axis over [plot], as on log paper: one for
/// each digit of each decade, the tens the strongest and 2 and 5 next.
void paintLogGrid(
  Canvas canvas,
  Rect plot, {
  required double low,
  required double high,
  required double Function(double hz) x,
  required Palette palette,
}) {
  final line = palette.line;
  for (var decade = 10.0; decade <= high; decade *= 10) {
    for (var m = 1; m < 10; m++) {
      final f = decade * m;
      if (f < low || f > high) continue;
      final strength = switch (m) {
        1 => 1.8,
        2 || 5 => 1.0,
        _ => 0.5,
      };
      final at = x(f);
      if (at < plot.left - 0.5 || at > plot.right + 0.5) continue;
      canvas.drawLine(
        Offset(at, plot.top),
        Offset(at, plot.bottom),
        Paint()
          ..color = line.withValues(alpha: math.min(1, line.a * strength))
          ..strokeWidth = 1,
      );
    }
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
  Color? color,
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
  canvas.drawRRect(r, Paint()..color = palette.popover);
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
      color: color ?? palette.fg,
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
