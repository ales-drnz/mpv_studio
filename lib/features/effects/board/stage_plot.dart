import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/dynamics.dart';
import '../../../ui/tokens.dart';
import 'chart_marks.dart';
import 'handle_area.dart';

// What the filters do that move with time or bend the wave, drawn from
// their own formulas (libavfilter 9.0): one period of an oscillator, the
// repeats of an echo, the shape of a clipper.

/// A repeat: how late in ms and how loud, 1 for the sound itself.
class PlotTap {
  const PlotTap(this.at, this.level, {this.sweep = 0, this.move});

  final double at, level;

  /// How much further the repeat drifts, in ms.
  final double sweep;
  final AudioEffect Function(double at, double level)? move;
}

/// What a stage does over time or to the wave's shape.
class StagePlot {
  const StagePlot({
    required this.x,
    required this.y,
    required this.xUnit,
    required this.yUnit,
    this.lines = const [],
    this.names = const [],
    this.taps = const [],
    this.unity = false,
    this.add,
    this.remove,
  });

  /// The axes, from and to.
  final (double, double) x, y;
  final String xUnit, yUnit;

  /// The curves, the first in the accent, and what they are.
  final List<double Function(double x)> lines;
  final List<String> names;
  final List<PlotTap> taps;

  /// Whether a line where out equals in is of use.
  final bool unity;

  final AudioEffect Function(double at, double level)? add;
  final AudioEffect Function(int i)? remove;
}

double _wave(String shape, double p) {
  final q = p - p.floorToDouble();
  return switch (shape) {
    'triangle' => 1 - 4 * (((q + 0.25) % 1) - 0.5).abs(),
    'square' => q < 0.5 ? -1 : 1,
    'sawup' => 2 * q - 1,
    'sawdown' => 1 - 2 * q,
    _ => math.sin(2 * math.pi * q),
  };
}

/// The rise and fall of a flanger's or phaser's oscillator from its
/// lowest point: 0 to 1.
double _swing(bool sine, double p) {
  final q = p - p.floorToDouble();
  return sine ? 0.5 - 0.5 * math.cos(2 * math.pi * q) : 1 - (2 * q - 1).abs();
}

/// The nearest round figure at or over [v].
double _round(double v) {
  if (v <= 0) return 1;
  final e = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final k in const [1, 1.5, 2, 3, 4, 5, 6, 8, 10]) {
    if (v <= k * e * 1.0000001) return k * e;
  }
  return 10 * e;
}

/// The plot of [e]; null for a stage without one.
StagePlot? stagePlot(AudioEffect e) {
  double ms(double hz) => 1000 / math.max(hz, 0.001);
  switch (e) {
    case TremoloEffect t:
      final period = ms(t.f);
      return StagePlot(
        x: (0, period),
        y: (0, 100),
        xUnit: 'ms',
        yUnit: 'gain %',
        lines: [
          (x) =>
              100 *
              (1 - t.d / 2 + t.d / 2 * math.cos(2 * math.pi * x / period)),
        ],
      );
    case VibratoEffect v:
      final period = ms(v.f);
      return StagePlot(
        x: (0, period),
        y: (0, 5),
        xUnit: 'ms',
        yUnit: 'delay ms',
        lines: [
          (x) =>
              5 *
              (1 -
                  v.d *
                      (1 + math.sin(2 * math.pi * x / period - math.pi / 2)) /
                      2),
        ],
      );
    case ApulsatorEffect a:
      final period = switch (a.timing) {
        ApulsatorTiming.bpm => 60000 / a.bpm,
        ApulsatorTiming.ms => a.ms.toDouble(),
        ApulsatorTiming.hz => ms(a.hz),
      };
      double Function(double) side(double offset) => (x) {
        final p = x / period;
        final q = (p - p.floorToDouble()) / a.width.clamp(0.01, 1.99) + offset;
        final wave = _wave(a.mode.mpvValue, q);
        return 100 * (1 - a.amount + a.amount * (1 + wave) / 2);
      };
      return StagePlot(
        x: (0, period),
        y: (0, 100),
        xUnit: 'ms',
        yUnit: 'gain %',
        lines: [side(a.offsetL), side(a.offsetR)],
        names: const ['left', 'right'],
      );
    case FlangerEffect f:
      final period = ms(f.speed);
      final sine =
          f.shape == FlangerType.sinusoidal || f.shape == FlangerType.s;
      return StagePlot(
        x: (0, period),
        y: (0, _round(math.max(1, f.delay + f.depth))),
        xUnit: 'ms',
        yUnit: 'delay ms',
        lines: [
          (x) => f.delay + f.depth * _swing(sine, x / period),
          if (f.phase > 0)
            (x) => f.delay + f.depth * _swing(sine, x / period + f.phase / 100),
        ],
        names: f.phase > 0 ? const ['left', 'right'] : const [],
      );
    case AphaserEffect p:
      final period = ms(p.speed);
      final sine = p.type == AphaserType.sinusoidal || p.type == AphaserType.s;
      return StagePlot(
        x: (0, period),
        y: (0, _round(math.max(1, p.delay))),
        xUnit: 'ms',
        yUnit: 'delay ms',
        // It sets out from its longest delay.
        lines: [(x) => p.delay * _swing(sine, x / period + 0.5)],
      );
    case AechoEffect a:
      final taps = a.taps;
      final wet = a.outGain;
      return StagePlot(
        x: (0, _round(taps.fold<double>(20, (m, t) => math.max(m, t.delayMs)))),
        y: (0, 100),
        xUnit: 'ms',
        yUnit: 'level %',
        taps: [
          PlotTap(0, a.inGain * wet),
          for (final (i, t) in taps.indexed)
            PlotTap(
              t.delayMs,
              t.decay * wet,
              move: (at, level) => a.withTaps(
                [...taps]
                  ..[i] = AechoTap(
                    delayMs: at.roundToDouble().clamp(1, 90000),
                    decay: wet <= 0
                        ? t.decay
                        : ((level / wet * 100).round() / 100).clamp(0.01, 1.0),
                  ),
              ),
            ),
        ],
        add: wet <= 0
            ? null
            : (at, level) => a.withTaps([
                ...taps,
                AechoTap(
                  delayMs: at.roundToDouble().clamp(1, 90000),
                  decay: ((level / wet * 100).round() / 100).clamp(0.01, 1.0),
                ),
              ]),
        remove: taps.length < 2
            ? null
            : (i) => i == 0 ? a : a.withTaps([...taps]..removeAt(i - 1)),
      );
    case ChorusEffect c:
      final voices = c.voices;
      return StagePlot(
        x: (
          0,
          _round(
            voices.fold<double>(
              20,
              (m, v) => math.max(m, v.delayMs + v.depthMs),
            ),
          ),
        ),
        y: (0, 100),
        xUnit: 'ms',
        yUnit: 'level %',
        taps: [
          PlotTap(0, c.inGain * c.outGain),
          for (final (i, v) in voices.indexed)
            PlotTap(
              v.delayMs,
              v.decay * c.outGain,
              sweep: v.depthMs,
              move: (at, level) => c.withVoices(
                [...voices]
                  ..[i] = v.copyWith(
                    delayMs: ((at * 10).round() / 10).clamp(1, 1000),
                    decay: c.outGain <= 0
                        ? v.decay
                        : ((level / c.outGain * 100).round() / 100).clamp(
                            0.01,
                            1.0,
                          ),
                  ),
              ),
            ),
        ],
        add: c.outGain <= 0
            ? null
            : (at, level) => c.withVoices([
                ...voices,
                ChorusVoice(
                  delayMs: ((at * 10).round() / 10).clamp(1, 1000),
                  decay: ((level / c.outGain * 100).round() / 100).clamp(
                    0.01,
                    1.0,
                  ),
                  depthMs: voices.lastOrNull?.depthMs ?? 2,
                  speedHz: voices.lastOrNull?.speedHz ?? 0.5,
                ),
              ]),
        remove: voices.length < 2
            ? null
            : (i) => i == 0 ? c : c.withVoices([...voices]..removeAt(i - 1)),
      );
    case AsoftclipEffect s:
      return StagePlot(
        x: (-1, 1),
        y: (-1, 1),
        xUnit: 'in',
        yUnit: 'out',
        unity: true,
        lines: [
          (x) => softClip(
            x,
            type: s.type.mpvValue,
            threshold: s.threshold,
            output: s.output,
            param: s.param,
          ),
        ],
      );
    case AcontrastEffect a:
      return StagePlot(
        x: (-1, 1),
        y: (-1, 1),
        xUnit: 'in',
        yUnit: 'out',
        unity: true,
        lines: [
          (x) {
            final d = x * math.pi / 2;
            return math.sin(d + a.contrast / 750 * math.sin(4 * d));
          },
        ],
      );
    default:
      return null;
  }
}

/// A [StagePlot] on the board, its repeats to drag.
class BoardPlot extends StatelessWidget {
  const BoardPlot({
    super.key,
    required this.plot,
    this.selected = 0,
    this.onTap,
    this.onEnd,
    this.onSelect,
    this.onAdd,
    this.onRemove,
    this.enabled = true,
  });

  final StagePlot plot;
  final int selected;
  final void Function(int i, double at, double level)? onTap;
  final VoidCallback? onEnd;
  final ValueChanged<int>? onSelect;
  final void Function(double at, double level)? onAdd;
  final ValueChanged<int>? onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _PlotGeometry(size, plot);
      final paint = CustomPaint(
        size: size,
        painter: _PlotPainter(this, geo, Tokens.palette),
      );
      final drag = onTap;
      if (drag == null || plot.taps.isEmpty) return paint;
      return HandleArea(
        handles: [
          for (final t in plot.taps) Offset(geo.x(t.at), geo.y(t.level * 100)),
        ],
        onDrag: (i, p) => drag(i, geo.atX(p.dx), geo.atY(p.dy) / 100),
        onEnd: onEnd,
        onSelect: onSelect,
        onAdd: onAdd == null || plot.add == null
            ? null
            : (p) => onAdd!(geo.atX(p.dx), geo.atY(p.dy) / 100),
        onRemove: plot.remove == null ? null : onRemove,
        child: paint,
      );
    },
  );
}

class _PlotGeometry {
  _PlotGeometry(this.size, this.plot);

  final Size size;
  final StagePlot plot;

  double get left => 38;
  double get right => size.width - 14;
  double get top => 12;
  double get bottom => size.height - 22;
  Rect get rect => Rect.fromLTRB(left, top, right, bottom);

  double x(double v) =>
      left + (right - left) * (v - plot.x.$1) / (plot.x.$2 - plot.x.$1);
  double y(double v) =>
      bottom - (bottom - top) * (v - plot.y.$1) / (plot.y.$2 - plot.y.$1);
  double atX(double px) =>
      (plot.x.$1 + (px - left) / (right - left) * (plot.x.$2 - plot.x.$1))
          .clamp(plot.x.$1, plot.x.$2);
  double atY(double py) =>
      (plot.y.$1 + (bottom - py) / (bottom - top) * (plot.y.$2 - plot.y.$1))
          .clamp(plot.y.$1, plot.y.$2);
}

class _PlotPainter extends CustomPainter {
  _PlotPainter(this.g, this.geo, this.palette);

  final BoardPlot g;
  final _PlotGeometry geo;
  final Palette palette;

  static String _figure(double v) {
    final a = v.abs();
    var s = a.toStringAsFixed(a >= 100 || a == a.roundToDouble() ? 0 : 2);
    if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
    return v < 0 && s != '0' ? '−$s' : s;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.right <= geo.left || geo.bottom <= geo.top) return;
    final p = g.plot;
    final line = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final x = p.x.$1 + (p.x.$2 - p.x.$1) * i / 4;
      final y = p.y.$1 + (p.y.$2 - p.y.$1) * i / 4;
      canvas
        ..drawLine(
          Offset(geo.x(x), geo.top),
          Offset(geo.x(x), geo.bottom),
          line,
        )
        ..drawLine(
          Offset(geo.left, geo.y(y)),
          Offset(geo.right, geo.y(y)),
          line,
        );
      paintMark(
        canvas,
        _figure(x),
        Offset(geo.x(x), size.height - 6),
        align: i == 0
            ? TextAlign.left
            : i == 4
            ? TextAlign.right
            : TextAlign.center,
        color: palette.fgFaint,
      );
      paintMark(
        canvas,
        _figure(y),
        Offset(geo.left - 6, geo.y(y) + 3.5),
        align: TextAlign.right,
        color: palette.fgFaint,
      );
    }
    paintMark(
      canvas,
      p.xUnit,
      Offset(geo.right - 4, geo.bottom - 6),
      align: TextAlign.right,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
    // In the corner, or in the middle where a curve starts from there.
    final (from, to) = p.x;
    final high = p.y.$1 + (p.y.$2 - p.y.$1) * 0.85;
    final taken = p.lines.any(
      (f) => [0.0, 0.05, 0.1].any((t) => f(from + (to - from) * t) > high),
    );
    paintMark(
      canvas,
      p.yUnit,
      Offset(taken ? (geo.left + geo.right) / 2 : geo.left + 6, geo.top + 12),
      align: taken ? TextAlign.center : TextAlign.left,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
    if (p.unity) {
      paintDashes(
        canvas,
        Offset(geo.x(p.x.$1), geo.y(p.x.$1)),
        Offset(geo.x(p.x.$2), geo.y(p.x.$2)),
        Paint()
          ..color = palette.lineRef.withValues(alpha: 0.7)
          ..strokeWidth = 1,
        4,
        4,
      );
    }
    final accent = g.enabled ? palette.accent : palette.fgFaint;
    canvas.save();
    canvas.clipRect(geo.rect.inflate(1.2));
    for (final (k, f) in p.lines.indexed.toList().reversed) {
      final n = math.max(80, (geo.right - geo.left).round());
      final path = Path();
      for (var i = 0; i <= n; i++) {
        final v = p.x.$1 + (p.x.$2 - p.x.$1) * i / n;
        final o = Offset(geo.x(v), geo.y(f(v)));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = k == 0 ? accent : palette.fgDim
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = k == 0 ? 2.4 : 1.6,
      );
    }
    canvas.restore();
    final held = g.selected.clamp(0, math.max(0, p.taps.length - 1));
    for (final (i, t) in p.taps.indexed) {
      final at = Offset(
        geo.x(t.at),
        geo.y((t.level * 100).clamp(p.y.$1, p.y.$2)),
      );
      if (t.sweep > 0) {
        // Where its oscillator takes it.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(at.dx, at.dy, geo.x(t.at + t.sweep), geo.bottom),
            const Radius.circular(3),
          ),
          Paint()..color = palette.accent.withValues(alpha: 0.14),
        );
      }
      canvas.drawLine(
        Offset(at.dx, geo.bottom),
        at,
        Paint()
          ..color = i == 0 ? palette.fgDim : accent
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
      if (t.move == null) {
        canvas.drawCircle(at, 3.5, Paint()..color = palette.fgDim);
      } else {
        paintHandle(canvas, at, held: i == held, enabled: g.enabled, radius: 6);
        if (i == held) {
          paintReading(canvas, geo.rect, at, [
            '${_figure(t.at)} ms',
            '${(t.level * 100).round()}%',
          ]);
        }
      }
    }
  }

  @override
  bool shouldRebuildSemantics(_PlotPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_PlotPainter old) => true;
}
