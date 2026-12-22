import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show SpectrumSettings;

import '../../../audio/spectrum.dart';
import '../../../ui/meter_scale.dart';
import '../../../ui/tokens.dart';
import '../stage_curve.dart';
import 'chart_marks.dart';
import 'handle_area.dart';

/// The frequency axis of the board's graphs: 20 Hz to 20 kHz, log.
const double _fMin = 20, _fMax = 20000;

double _logT(double f) => math.log(f / _fMin) / math.log(_fMax / _fMin);

double _freqAtT(double t) =>
    _fMin * math.pow(_fMax / _fMin, t.clamp(0.0, 1.0)).toDouble();

/// The board's frequency display: a grid of Hz and dB, the stage's input
/// spectrum as a dashed line and its output as a faint fill, the curve in
/// the accent over a wash from 0 dB, and the stage's nodes, which drag
/// (across for the frequency, up and down for the gain where they have
/// one; the wheel for the width) with the reading of the one held beside
/// it. Without a curve it is the spectrum in and out alone.
class BoardEqGraph extends StatelessWidget {
  const BoardEqGraph({
    super.key,
    this.response,
    this.second,
    this.span,
    this.dbRange = 12,
    this.nodes = const [],
    this.selected = 0,
    this.onNode,
    this.onNodeEnd,
    this.onSelect,
    this.onWheel,
    this.onAdd,
    this.onRemove,
    this.pre,
    this.post,
    this.spectrum,
    this.compact = false,
    this.enabled = true,
  });

  final double Function(double hz)? response;

  /// Another curve, drawn dashed.
  final double Function(double hz)? second;

  /// The two curves the stage moves between, the room between shaded.
  final (double Function(double hz), double Function(double hz))? span;
  final double dbRange;

  final List<StageNode> nodes;

  /// The node whose reading shows.
  final int selected;
  final void Function(int i, double hz, double db)? onNode;
  final VoidCallback? onNodeEnd;
  final ValueChanged<int>? onSelect;

  /// A wheel turn over a node: up is positive.
  final void Function(int i, int turn)? onWheel;

  /// A double click beside the nodes, and on one.
  final void Function(double hz, double db)? onAdd;
  final ValueChanged<int>? onRemove;

  /// The spectra before and after the stage, and how their bands map.
  final Float32List? pre, post;
  final SpectrumSettings? spectrum;

  /// The small graph of the rack's foot: tighter margins, smaller labels.
  final bool compact;
  final bool enabled;

  /// The width from which the spectrum's own scale has its room.
  static const double axisFrom = 420;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _EqGeometry(
        size,
        dbRange: response == null && span == null ? null : dbRange,
        compact: compact,
        levels: spectrum != null && !compact && size.width >= axisFrom,
      );
      final painter = _EqPainter(geo: geo, g: this, palette: Tokens.palette);
      final paint = CustomPaint(size: size, painter: painter);
      final drag = onNode;
      if (drag == null || (nodes.isEmpty && onAdd == null)) return paint;
      final add = onAdd;
      return HandleArea(
        handles: [for (final n in nodes) geo.at(n, response)],
        // The only node comes to the pointer wherever it is pressed.
        far: add == null,
        jump: add == null && nodes.length == 1,
        onDrag: (i, p) => drag(i, geo.hzAt(p.dx), geo.dbAt(p.dy)),
        onEnd: onNodeEnd,
        onSelect: onSelect,
        onWheel: onWheel,
        onAdd: add == null ? null : (p) => add(geo.hzAt(p.dx), geo.dbAt(p.dy)),
        onRemove: onRemove,
        child: paint,
      );
    },
  );
}

class _EqGeometry {
  _EqGeometry(
    this.size, {
    required this.dbRange,
    required this.compact,
    required this.levels,
  });

  final Size size;

  /// The gain axis, plus and minus; null without a curve.
  final double? dbRange;
  final bool compact;

  /// Whether the spectrum's scale is at the right.
  final bool levels;

  double get _range => dbRange ?? 12;

  double get left => compact ? 26 : (dbRange == null ? 10 : 34);
  double get right => size.width - (compact ? 6 : (levels ? 32 : 8));
  double get top => compact ? 8 : 10;
  double get bottom => size.height - (compact ? 18 : 20);
  double get w => right - left;
  double get h => bottom - top;
  Rect get plot => Rect.fromLTRB(left, top, right, bottom);

  double x(double hz) => left + w * _logT(hz);
  double y(double db) => top + h * (0.5 - db / (2 * _range));

  /// A spectrum level down the plot, in dBFS.
  double ys(double dbfs) =>
      bottom -
      h *
          ((dbfs - kSpectrumFloorDb) / (kSpectrumCeilingDb - kSpectrumFloorDb))
              .clamp(0.0, 1.0);

  double hzAt(double px) => _freqAtT((px - left) / w);
  double dbAt(double py) =>
      ((0.5 - (py - top) / h) * 2 * _range).clamp(-_range, _range);

  /// Where [n] sits: at its gain, or on the curve; always in the plot.
  Offset at(StageNode n, double Function(double)? response) => Offset(
    x(n.hz.clamp(_fMin, _fMax)),
    y(n.db ?? response?.call(n.hz) ?? 0).clamp(top, bottom),
  );
}

/// Hertz beside a node: 440 Hz, 1.25 kHz, 12.5 kHz.
String nodeHz(double hz) {
  if (hz < 1000) return '${hz.round()} Hz';
  final k = hz / 1000;
  var s = k.toStringAsFixed(hz >= 10000 ? 1 : 2);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith('.')) s = '${s}0';
  return '$s kHz';
}

/// A gain beside a node: +4.5 dB.
String nodeDb(double db) {
  final s = db.abs().toStringAsFixed(1);
  return '${s == '0.0'
      ? ''
      : db > 0
      ? '+'
      : '−'}$s dB';
}

class _EqPainter extends CustomPainter {
  _EqPainter({required this.geo, required this.g, required this.palette});

  final _EqGeometry geo;
  final BoardEqGraph g;
  final Palette palette;

  static const _hz = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000];

  Path _line(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    return p;
  }

  List<Offset>? _spectrumPoints(Float32List? bands) {
    final spec = g.spectrum;
    if (bands == null || bands.length < 2 || spec == null) return null;
    final n = bands.length;
    final lo = spec.bandLowHz, hi = spec.bandHighHz;
    return [
      for (var i = 0; i < n; i++)
        Offset(
          geo.x(lo * math.pow(hi / lo, (i + 0.5) / n).toDouble()),
          geo.ys(
            kSpectrumFloorDb +
                bands[i].clamp(0.0, 1.0) *
                    (kSpectrumCeilingDb - kSpectrumFloorDb),
          ),
        ),
    ];
  }

  /// [f] sampled across the plot, held just outside it.
  List<Offset> _curve(double Function(double) f) {
    // Every two pixels: a notch is a few of them wide.
    final n = math.max(80, (geo.w / 2).round());
    final edge = (geo.dbRange ?? 12) * 1.2;
    return [
      for (var i = 0; i <= n; i++)
        Offset(
          geo.left + geo.w * i / n,
          geo.y(f(_freqAtT(i / n)).clamp(-edge, edge)),
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.w <= 0 || geo.h <= 0) return;
    final grid = Paint()..color = palette.line;
    final labels = !geo.compact || size.height > 60;
    final labelSize = geo.compact ? 9.0 : 10.0;
    for (final f in _hz) {
      final x = geo.x(f.toDouble());
      grid.strokeWidth = (f == 100 || f == 1000 || f == 10000) ? 1.2 : 1;
      canvas.drawLine(Offset(x, geo.top), Offset(x, geo.bottom), grid);
      // 10k gives way where it would touch 20k at the edge.
      final room = f != 10000 || geo.right - x > labelSize * 3.4;
      if (labels && room) {
        paintMark(
          canvas,
          f >= 1000 ? '${f ~/ 1000}k' : '$f',
          Offset(x, size.height - 5),
          align: f == 20
              ? TextAlign.left
              : f == 20000
              ? TextAlign.right
              : TextAlign.center,
          size: labelSize,
          color: palette.fgFaint,
        );
      }
    }
    if (geo.dbRange case final range?) {
      final step = range <= 12 ? 6 : 12;
      for (var d = -range; d <= range; d += step) {
        final y = geo.y(d);
        canvas.drawLine(
          Offset(geo.left, y),
          Offset(geo.right, y),
          Paint()
            ..color = d == 0
                ? palette.lineRef.withValues(alpha: 0.55)
                : palette.line
            ..strokeWidth = 1,
        );
        if (labels) {
          paintMark(
            canvas,
            d > 0
                ? '+${d.round()}'
                : d == 0
                ? '0'
                : '−${(-d).round()}',
            Offset(geo.left - 6, y + 3.5),
            align: TextAlign.right,
            size: labelSize,
            color: palette.fgFaint,
          );
        }
      }
    }
    if (geo.levels) {
      // The spectrum's own scale, in dBFS.
      for (final d in const [0, -20, -40, -60, -80]) {
        final y = geo.ys(d.toDouble());
        if (geo.dbRange == null) {
          canvas.drawLine(
            Offset(geo.left, y),
            Offset(geo.right, y),
            Paint()
              ..color = palette.line
              ..strokeWidth = 1,
          );
        }
        paintMark(
          canvas,
          d == 0 ? '0' : '−${-d}',
          Offset(geo.right + 6, y + 3.5),
          align: TextAlign.left,
          color: palette.fgFaint,
        );
      }
    }
    canvas.save();
    canvas.clipRect(geo.plot);
    // The output as a faint fill, the input as a dashed line.
    if (_spectrumPoints(g.post) case final pts?) {
      final line = _line(pts);
      canvas.drawPath(
        Path.from(line)
          ..lineTo(geo.right, geo.bottom)
          ..lineTo(geo.left, geo.bottom)
          ..close(),
        Paint()..color = palette.fg.withValues(alpha: 0.06),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = palette.fg.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    if (_spectrumPoints(g.pre) case final pts?) {
      paintDashedLine(
        canvas,
        pts,
        Paint()
          ..color = palette.fgFaint.withValues(alpha: 0.7)
          ..strokeWidth = 1,
        3,
        3,
      );
    }
    final accent = g.enabled ? palette.accent : palette.fgFaint;
    if (g.span case (final rest, final most)) {
      // Where the curve can be: from rest to the most the stage does.
      final a = _curve(rest), b = _curve(most);
      canvas
        ..drawPath(
          _line([...a, ...b.reversed])..close(),
          Paint()
            ..color = palette.accent.withValues(alpha: g.enabled ? 0.16 : 0.05),
        )
        ..drawPath(
          _line(b),
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
    }
    if (g.second case final f?) {
      final pts = _curve(f);
      final p = Paint()
        ..color = accent.withValues(alpha: 0.75)
        ..strokeWidth = 1.8;
      var run = 0.0;
      for (var i = 1; i < pts.length; i++) {
        if (run % 9 < 5) canvas.drawLine(pts[i - 1], pts[i], p);
        run += (pts[i] - pts[i - 1]).distance;
      }
    }
    if (g.response case final f?) {
      // The curve over a wash from 0 dB.
      final line = _line(_curve(f));
      final zero = geo.y(0);
      canvas.drawPath(
        Path.from(line)
          ..lineTo(geo.right, zero)
          ..lineTo(geo.left, zero)
          ..close(),
        Paint()
          ..color = palette.accent.withValues(alpha: g.enabled ? 0.12 : 0.05),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = geo.compact ? 1.8 : 2.2,
      );
    }
    canvas.restore();
    if (g.nodes.isEmpty) return;
    final held = g.selected.clamp(0, g.nodes.length - 1);
    final curve = g.response ?? g.span?.$2;
    for (final (i, n) in g.nodes.indexed) {
      if (i == held) continue;
      paintHandle(
        canvas,
        geo.at(n, curve),
        name: n.name,
        held: false,
        enabled: g.enabled,
      );
    }
    final n = g.nodes[held];
    final p = geo.at(n, curve);
    paintDashes(
      canvas,
      Offset(p.dx, geo.top),
      Offset(p.dx, geo.bottom),
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..strokeWidth = 1,
      3,
      3,
    );
    paintHandle(canvas, p, name: n.name, enabled: g.enabled);
    paintReading(canvas, geo.plot, p, [
      nodeHz(n.hz),
      if (n.db case final db?) nodeDb(db),
    ]);
  }

  @override
  bool shouldRepaint(_EqPainter old) => true;
}

/// The board's vertical meter: bars from −60 to 0 dBFS on a dim track,
/// the held peak as a line, a red cap once clipped; the scale beside the
/// last bar when [labels].
class BoardVMeter extends StatelessWidget {
  const BoardVMeter({
    super.key,
    required this.levels,
    this.peaks,
    this.clips,
    this.labels = true,
    this.barWidth = 10,
    this.gap = 3,
  });

  final List<double> levels;
  final List<double>? peaks;
  final List<bool>? clips;
  final bool labels;
  final double barWidth, gap;

  double get width =>
      levels.length * barWidth + (levels.length - 1) * gap + (labels ? 26 : 0);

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
    // 5 above and below for the clip cap and the labels.
    final h = size.height - 10;
    double y(double db) => 5 + h * ppmShareFromTop(db);
    final hot = y(kMeterHot);
    for (final (i, lv) in m.levels.indexed) {
      final x = i * (m.barWidth + m.gap);
      final track = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 5, m.barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(
        track,
        Paint()..color = palette.surface4.withValues(alpha: 0.55),
      );
      final top = y(lv);
      if (lv > -60) {
        canvas.save();
        canvas.clipRRect(track);
        canvas.drawRect(
          Rect.fromLTRB(x, math.max(top, hot), x + m.barWidth, 5 + h),
          Paint()..color = palette.fg.withValues(alpha: 0.86),
        );
        if (top < hot) {
          canvas.drawRect(
            Rect.fromLTRB(x, top, x + m.barWidth, hot),
            Paint()..color = palette.amber,
          );
        }
        canvas.restore();
      }
      if (m.peaks case final p? when i < p.length && p[i] > -60) {
        // A gap under the held line keeps it apart from a bar that
        // reaches it.
        canvas.drawRect(
          Rect.fromLTWH(x, y(p[i]) + 2, m.barWidth, 1),
          Paint()..color = palette.surface,
        );
        canvas.drawRect(
          Rect.fromLTWH(x, y(p[i]), m.barWidth, 2),
          Paint()..color = palette.fg,
        );
      }
      if (m.clips case final c? when i < c.length && c[i]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 0, m.barWidth, 3),
            const Radius.circular(1.5),
          ),
          Paint()..color = palette.red,
        );
      }
    }
    if (!m.labels) return;
    final lx = m.levels.length * m.barWidth + (m.levels.length - 1) * m.gap + 4;
    for (final db in const [0, -6, -12, -24, -40, -60]) {
      final tp = TextPainter(
        text: TextSpan(
          text: db == 0 ? '0' : '−${-db}',
          style: Tokens.numeric.copyWith(fontSize: 9.5, color: palette.fgFaint),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(lx, y(db.toDouble()) - tp.height / 2));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(_VMeterPainter old) => true;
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
  bool shouldRepaint(_GrPainter old) => true;
}

/// How far down a gain reduction meter [db] is, 0 to 1: the first 6 dB
/// take its first half, down to −24.
double grShare(double db) {
  final d = -db.clamp(-24.0, 0.0);
  return d <= 6 ? d / 12 : 0.5 + math.log(d / 6) / math.ln2 / 4;
}

/// The last seconds of a stage that holds the level down: the peaks that
/// went in from the foot, what it took off from the top in amber, and the
/// level it holds them under.
class BoardGrHistory extends StatelessWidget {
  const BoardGrHistory({
    super.key,
    required this.history,
    required this.length,
    this.ceiling,
  });

  /// Peak in and reduction, in dB, oldest first.
  final List<(double, double)> history;

  /// How many of them fill the width.
  final int length;

  /// In dBFS, at the input.
  final double? ceiling;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _HistoryPainter(this, Tokens.palette),
  );
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter(this.g, this.palette);

  final BoardGrHistory g;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(4, 12, size.width - 30, size.height - 22);
    if (plot.width <= 0 || plot.height <= 0) return;
    // One scale for both: 0 at the top to −36 dB.
    double y(double db) =>
        plot.top + plot.height * (-db.clamp(-36.0, 0.0) / 36);
    for (var d = 0; d >= -36; d -= 6) {
      canvas.drawLine(
        Offset(plot.left, y(d.toDouble())),
        Offset(plot.right, y(d.toDouble())),
        Paint()
          ..color = palette.line
          ..strokeWidth = d % 12 == 0 ? 1.2 : 0.8,
      );
      if (d % 12 == 0) {
        paintMark(
          canvas,
          d == 0 ? '0' : '−${-d}',
          Offset(plot.right + 6, y(d.toDouble()) + 3.5),
          align: TextAlign.left,
          color: palette.fgFaint,
        );
      }
    }
    final n = g.history.length;
    double x(int i) => plot.right - plot.width * (n - 1 - i) / (g.length - 1);
    if (n > 1) {
      final level = Path()..moveTo(x(0), plot.bottom);
      final cut = Path()..moveTo(x(0), plot.top);
      final edge = Path();
      for (final (i, (peak, gr)) in g.history.indexed) {
        level.lineTo(x(i), y(peak));
        cut.lineTo(x(i), y(gr));
        i == 0 ? edge.moveTo(x(i), y(gr)) : edge.lineTo(x(i), y(gr));
      }
      level
        ..lineTo(plot.right, plot.bottom)
        ..close();
      cut
        ..lineTo(plot.right, plot.top)
        ..close();
      canvas
        ..save()
        ..clipRect(plot)
        ..drawPath(level, Paint()..color = palette.fg.withValues(alpha: 0.16))
        ..drawPath(cut, Paint()..color = palette.amber.withValues(alpha: 0.28))
        ..drawPath(
          edge,
          Paint()
            ..color = palette.amber
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        )
        ..restore();
    }
    if (g.ceiling case final c? when c > -36) {
      paintDashes(
        canvas,
        Offset(plot.left, y(c)),
        Offset(plot.right, y(c)),
        Paint()
          ..color = palette.accent
          ..strokeWidth = 1.4,
        5,
        3,
      );
    }
    paintMark(
      canvas,
      'peaks in, gain taken off',
      Offset(plot.left, size.height - 6),
      align: TextAlign.left,
      size: 10.5,
      sans: true,
      color: palette.fgFaint,
    );
  }

  @override
  bool shouldRepaint(_HistoryPainter old) => true;
}
