import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show SpectrumSettings;

import '../../../audio/spectrum.dart';
import '../../../ui/tokens.dart';
import '../band_zone.dart';
import '../stage_curve.dart';
import 'chart_marks.dart';
import 'handle_area.dart';
import 'stage_levels.dart';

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
    this.levels,
    this.spectrum,
    this.compact = false,
    this.enabled = true,
    this.zone,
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

  /// The spectra before and after the stage, and how they are set.
  final StageLevels? levels;
  final SpectrumSettings? spectrum;

  /// The small graph of the rack's foot: tighter margins, smaller labels.
  final bool compact;
  final bool enabled;

  /// The zone listened to alone: lit, the rest veiled.
  final BandZone? zone;

  /// The width from which the spectrum's own scale has its room.
  static const double axisFrom = 420;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final levels = this.levels, spectrum = this.spectrum;
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _EqGeometry(
        size,
        dbRange: response == null && span == null ? null : dbRange,
        compact: compact,
        levels: spectrum != null && !compact && size.width >= axisFrom,
        floorDb: spectrum?.minDb ?? kSpectrumFloorDb,
        ceilingDb: spectrum?.maxDb ?? kSpectrumCeilingDb,
      );
      final palette = Tokens.palette;
      final curve = _EqPainter(geo: geo, g: this, palette: palette);
      final paint = RepaintBoundary(
        child: CustomPaint(
          size: size,
          painter: _GridPainter(geo: geo, palette: palette),
          foregroundPainter: curve,
          // The spectra move with the sound, alone on a layer of their own.
          child: levels == null || spectrum == null
              ? null
              : RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: _SpectraPainter(
                      geo: geo,
                      levels: levels,
                      spectrum: spectrum,
                      palette: palette,
                    ),
                  ),
                ),
        ),
      );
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
    required this.floorDb,
    required this.ceilingDb,
  });

  final Size size;

  /// The gain axis, plus and minus; null without a curve.
  final double? dbRange;
  final bool compact;

  /// Whether the spectrum's scale is at the right.
  final bool levels;

  /// The spectrum's own range, foot to top.
  final double floorDb, ceilingDb;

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
      bottom - h * ((dbfs - floorDb) / (ceilingDb - floorDb)).clamp(0.0, 1.0);

  /// The levels to mark in that range.
  List<int> get marks {
    final step = ceilingDb - floorDb > 50 ? 20 : 10;
    return [
      for (
        var d = (ceilingDb / step).floor() * step;
        // The foot's own mark would run into the frequencies.
        d > floorDb + (ceilingDb - floorDb) * 0.06;
        d -= step
      )
        d,
    ];
  }

  bool sameAs(_EqGeometry o) =>
      size == o.size &&
      dbRange == o.dbRange &&
      compact == o.compact &&
      levels == o.levels &&
      floorDb == o.floorDb &&
      ceilingDb == o.ceilingDb;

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

Path _line(List<Offset> pts) {
  final p = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final o in pts.skip(1)) {
    p.lineTo(o.dx, o.dy);
  }
  return p;
}

/// The grid of Hz and dB, and the spectrum's own scale.
class _GridPainter extends CustomPainter {
  _GridPainter({required this.geo, required this.palette});

  final _EqGeometry geo;
  final Palette palette;

  static const _hz = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000];

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.w <= 0 || geo.h <= 0) return;
    final labels = !geo.compact || size.height > 60;
    final labelSize = geo.compact ? 9.0 : 10.0;
    paintLogGrid(
      canvas,
      Rect.fromLTRB(geo.left, geo.top, geo.right, geo.bottom),
      low: 20,
      high: 20000,
      x: geo.x,
      palette: palette,
    );
    for (final f in _hz) {
      final x = geo.x(f.toDouble());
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
      if (!geo.compact) {
        // Halfway between the lines that have a figure.
        final half = Paint()
          ..color = palette.line.withValues(alpha: palette.line.a * 0.5);
        for (var d = -range + step / 2; d < range; d += step) {
          canvas.drawLine(
            Offset(geo.left, geo.y(d)),
            Offset(geo.right, geo.y(d)),
            half,
          );
        }
      }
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
      for (final d in geo.marks) {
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
  }

  @override
  bool shouldRebuildSemantics(_GridPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_GridPainter old) =>
      !old.geo.sameAs(geo) || old.palette != palette;
}

/// What goes into the stage as a soft shape, what comes out as a thin line.
class _SpectraPainter extends CustomPainter {
  _SpectraPainter({
    required this.geo,
    required this.levels,
    required this.spectrum,
    required this.palette,
  }) : super(repaint: levels);

  final _EqGeometry geo;
  final StageLevels levels;
  final SpectrumSettings spectrum;
  final Palette palette;

  List<Offset>? _points(Float32List? bands) {
    if (bands == null || bands.length < 2) return null;
    final n = bands.length;
    final from = _logT(math.max(spectrum.bandLowHz, 1));
    final to = _logT(spectrum.bandHighHz);
    return [
      for (var i = 0; i < n; i++)
        Offset(
          geo.left + geo.w * (from + (to - from) * (i + 0.5) / n),
          geo.bottom - geo.h * bands[i].clamp(0.0, 1.0),
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.w <= 0 || geo.h <= 0) return;
    canvas.save();
    canvas.clipRect(geo.plot);
    // What goes in as a soft shape, what comes out as a thin line over it:
    // where they part is what the stage does.
    if (_points(levels.pre.bands) case final pts?) {
      canvas.drawPath(
        _line(pts)
          ..lineTo(pts.last.dx, geo.bottom)
          ..lineTo(pts.first.dx, geo.bottom)
          ..close(),
        Paint()..color = palette.fg.withValues(alpha: 0.13),
      );
    }
    if (_points(levels.post.bands) case final pts?) {
      canvas.drawPath(
        _line(pts),
        Paint()
          ..color = palette.fg.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(_SpectraPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_SpectraPainter old) =>
      !old.geo.sameAs(geo) ||
      old.levels != levels ||
      old.spectrum != spectrum ||
      old.palette != palette;
}

/// [f] over the width of a graph [width] wide, as (share of the axis, dB):
/// a point a pixel, one at each of [nodes] (in Hz), and the very top or
/// foot of each peak and notch, however narrow; held within [edge].
@visibleForTesting
List<(double, double)> sampleResponse(
  double Function(double hz) f, {
  required double width,
  required double edge,
  List<double> nodes = const [],
}) {
  final n = math.max(80, width.ceil());
  double at(double t) {
    final v = f(_freqAtT(t));
    return v.isNaN ? 0 : v.clamp(-edge, edge);
  }

  final ts = [
    for (var i = 0; i <= n; i++) i / n,
    for (final hz in nodes)
      if (hz > _fMin && hz < _fMax) _logT(hz),
  ]..sort();
  final pts = [for (final t in ts) (t, at(t))];
  final out = <(double, double)>[];
  for (var i = 0; i < pts.length; i++) {
    if (i > 0 && i < pts.length - 1) {
      final (a, m, b) = (pts[i - 1].$2, pts[i].$2, pts[i + 1].$2);
      final sign = m >= a && m >= b ? 1.0 : -1.0;
      final bend = sign * (2 * m - a - b);
      if (sign * (m - a) >= 0 && sign * (m - b) >= 0 && bend > 0.02) {
        // The extreme is between the neighbours: close in on it.
        var lo = pts[i - 1].$1, hi = pts[i + 1].$1;
        for (var k = 0; k < 18; k++) {
          final x = lo + (hi - lo) * 0.382, y = lo + (hi - lo) * 0.618;
          if (sign * at(x) >= sign * at(y)) {
            hi = y;
          } else {
            lo = x;
          }
        }
        final t = (lo + hi) / 2, v = at(t);
        if (sign * (v - m) > 0) {
          if (t < pts[i].$1) {
            out
              ..add((t, v))
              ..add(pts[i]);
          } else {
            out
              ..add(pts[i])
              ..add((t, v));
          }
          continue;
        }
      }
    }
    out.add(pts[i]);
  }
  return out;
}

/// The curve, its nodes and the reading of the one held.
class _EqPainter extends CustomPainter {
  _EqPainter({required this.geo, required this.g, required this.palette});

  final _EqGeometry geo;
  final BoardEqGraph g;
  final Palette palette;

  List<Offset> _curve(double Function(double) f) => [
    for (final (t, db) in sampleResponse(
      f,
      width: geo.w,
      edge: (geo.dbRange ?? 12) * 1.2,
      nodes: [for (final n in g.nodes) n.hz],
    ))
      Offset(geo.left + geo.w * t, geo.y(db)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.w <= 0 || geo.h <= 0) return;
    canvas.save();
    canvas.clipRect(geo.plot);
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
    if (g.zone case final z?) _paintZone(canvas, z);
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
    if (g.zone case final z?) {
      paintReading(canvas, geo.plot, p, [z.label], color: palette.amber);
      return;
    }
    paintReading(canvas, geo.plot, p, [
      nodeHz(n.hz),
      if (n.db case final db?) nodeDb(db),
    ]);
  }

  void _paintZone(Canvas canvas, BandZone z) {
    double x(double? hz, double end) =>
        hz == null ? end : geo.x(hz.clamp(_fMin, _fMax));
    final plot = geo.plot;
    final a = x(z.low, plot.left), b = x(z.high, plot.right);
    // The display's own ground, over all that is not heard.
    final veil = Paint()
      ..color = (palette.isDark ? palette.surface2 : palette.bg).withValues(
        alpha: 0.6,
      );
    canvas
      ..drawRect(Rect.fromLTRB(plot.left, plot.top, a, plot.bottom), veil)
      ..drawRect(Rect.fromLTRB(b, plot.top, plot.right, plot.bottom), veil)
      ..drawRect(
        Rect.fromLTRB(a, plot.top, b, plot.bottom),
        Paint()..color = palette.amber.withValues(alpha: 0.18),
      );
    final edge = Paint()
      ..color = palette.amber
      ..strokeWidth = 1.5;
    for (final (hz, at) in [(z.low, a), (z.high, b)]) {
      if (hz == null || hz < _fMin || hz > _fMax) continue;
      canvas.drawLine(Offset(at, plot.top), Offset(at, plot.bottom), edge);
    }
  }

  @override
  bool shouldRebuildSemantics(_EqPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_EqPainter old) => true;
}
