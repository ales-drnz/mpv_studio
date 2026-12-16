import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show SpectrumSettings;

import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart' show MetaRule;

/// The frequency axis of the board's graphs: 20 Hz to 20 kHz, log.
const double _fMin = 20, _fMax = 20000;

double _logT(double f) => math.log(f / _fMin) / math.log(_fMax / _fMin);

double _freqAtT(double t) =>
    _fMin * math.pow(_fMax / _fMin, t.clamp(0.0, 1.0)).toDouble();

/// The board's EQ display: a grid of Hz and dB, the stage's input spectrum
/// as a dashed line and its output as a faint fill, the curve in the
/// accent over a wash from 0 dB, and the stage's node, which drags (across
/// for the frequency, up and down for the gain; the wheel for the width)
/// with its reading beside it.
class BoardEqGraph extends StatelessWidget {
  const BoardEqGraph({
    super.key,
    required this.response,
    this.dbRange = 12,
    this.node,
    this.onNode,
    this.onNodeEnd,
    this.onWheel,
    this.pre,
    this.post,
    this.spectrum,
    this.compact = false,
    this.enabled = true,
  });

  final double Function(double hz) response;
  final double dbRange;

  /// The node: its frequency and gain.
  final (double, double)? node;
  final void Function(double hz, double db)? onNode;
  final VoidCallback? onNodeEnd;

  /// A wheel turn over the node: up is positive.
  final ValueChanged<int>? onWheel;

  /// The spectra before and after the stage, and how their bands map.
  final Float32List? pre, post;
  final SpectrumSettings? spectrum;

  /// The small graph of the rack's foot: tighter margins, smaller labels.
  final bool compact;
  final bool enabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _EqGeometry(size, dbRange: dbRange, compact: compact);
      final painter = _EqPainter(
        geo: geo,
        response: response,
        node: node,
        pre: pre,
        post: post,
        spectrum: spectrum,
        palette: Tokens.palette,
        enabled: enabled,
      );
      final drag = onNode;
      if (drag == null) {
        return CustomPaint(size: size, painter: painter);
      }
      void at(Offset p) => drag(geo.hzAt(p.dx), geo.dbAt(p.dy));
      // The plot claims a touch at once: on a phone's page a pan lost to
      // the page's scroll (vertical) or the stages' swipe (sideways), so
      // the node only ever moved by a tap.
      return RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (e) {
            if (e is PointerScrollEvent && onWheel != null) {
              onWheel!(e.scrollDelta.dy < 0 ? 1 : -1);
            }
          },
          onPointerDown: (e) {
            if (e.buttons == kPrimaryButton) at(e.localPosition);
          },
          onPointerMove: (e) {
            if (e.buttons == kPrimaryButton) at(e.localPosition);
          },
          onPointerUp: (_) => onNodeEnd?.call(),
          onPointerCancel: (_) => onNodeEnd?.call(),
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: CustomPaint(size: size, painter: painter),
          ),
        ),
      );
    },
  );
}

class _EqGeometry {
  _EqGeometry(this.size, {required this.dbRange, required this.compact});

  final Size size;
  final double dbRange;
  final bool compact;

  double get left => compact ? 26 : 34;
  double get right => size.width - (compact ? 6 : 8);
  double get top => compact ? 8 : 10;
  double get bottom => size.height - (compact ? 18 : 20);
  double get w => right - left;
  double get h => bottom - top;

  double x(double hz) => left + w * _logT(hz);
  double y(double db) => top + h * (0.5 - db / (2 * dbRange));

  /// A spectrum level (dBFS, -100 to +4) down the plot.
  double ys(double dbfs) => bottom - h * ((dbfs + 100) / 104);

  double hzAt(double px) => _freqAtT((px - left) / w);
  double dbAt(double py) =>
      ((0.5 - (py - top) / h) * 2 * dbRange).clamp(-dbRange, dbRange);
}

class _EqPainter extends CustomPainter {
  _EqPainter({
    required this.geo,
    required this.response,
    required this.palette,
    required this.enabled,
    this.node,
    this.pre,
    this.post,
    this.spectrum,
  });

  final _EqGeometry geo;
  final double Function(double) response;
  final (double, double)? node;
  final Float32List? pre, post;
  final SpectrumSettings? spectrum;
  final Palette palette;
  final bool enabled;

  static const _hz = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000];

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.center,
    double size = 10,
    Color? color,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: Tokens.numeric.copyWith(
          fontSize: size,
          color: color ?? palette.fgFaint,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.left || TextAlign.start => at.dx,
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      _ => at.dx - tp.width / 2,
    };
    final baseline = tp.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    tp.paint(canvas, Offset(dx, at.dy - baseline));
    tp.dispose();
  }

  Path _line(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    return p;
  }

  List<Offset>? _spectrumPoints(Float32List? bands) {
    final spec = spectrum;
    if (bands == null || bands.length < 2 || spec == null) return null;
    final n = bands.length;
    final lo = spec.bandLowHz, hi = spec.bandHighHz;
    return [
      for (var i = 0; i < n; i++)
        Offset(
          geo.x(lo * math.pow(hi / lo, (i + 0.5) / n).toDouble()),
          geo
              .ys(
                spec.minDb +
                    bands[i].clamp(0.0, 1.0) * (spec.maxDb - spec.minDb),
              )
              .clamp(geo.top, geo.bottom),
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
      if (labels) {
        _text(
          canvas,
          f >= 1000 ? '${f ~/ 1000}k' : '$f',
          Offset(x, size.height - 5),
          align: f == 20
              ? TextAlign.left
              : f == 20000
              ? TextAlign.right
              : TextAlign.center,
          size: labelSize,
        );
      }
    }
    final step = geo.dbRange <= 12 ? 6 : 12;
    for (var d = -geo.dbRange; d <= geo.dbRange; d += step) {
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
        _text(
          canvas,
          d > 0
              ? '+${d.round()}'
              : d == 0
              ? '0'
              : '−${(-d).round()}',
          Offset(geo.left - 6, y + 3.5),
          align: TextAlign.right,
          size: labelSize,
        );
      }
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(geo.left, geo.top, geo.right, geo.bottom));
    // The output as a faint fill, the input as a dashed line.
    if (_spectrumPoints(post) case final pts?) {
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
    if (_spectrumPoints(pre) case final pts?) {
      final dash = Paint()
        ..color = palette.fgFaint.withValues(alpha: 0.5)
        ..strokeWidth = 1;
      for (var i = 0; i < pts.length - 1; i += 2) {
        canvas.drawLine(pts[i], pts[i + 1], dash);
      }
    }
    // The curve over a wash from 0 dB.
    const n = 160;
    final curve = [
      for (var i = 0; i < n; i++)
        Offset(
          geo.left + geo.w * i / (n - 1),
          geo.y(
            response(
              _freqAtT(i / (n - 1)),
            ).clamp(-geo.dbRange * 2, geo.dbRange * 2),
          ),
        ),
    ];
    final line = _line(curve);
    final zero = geo.y(0);
    canvas.drawPath(
      Path.from(line)
        ..lineTo(geo.right, zero)
        ..lineTo(geo.left, zero)
        ..close(),
      Paint()..color = palette.accent.withValues(alpha: enabled ? 0.12 : 0.05),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = enabled ? palette.accent : palette.fgFaint
        ..style = PaintingStyle.stroke
        ..strokeWidth = geo.compact ? 1.8 : 2.2,
    );
    canvas.restore();
    final nd = node;
    if (nd == null) return;
    final (hz, db) = nd;
    final p = Offset(geo.x(hz), geo.y(db));
    final dash = Paint()
      ..color = palette.accent.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var y = geo.top; y < geo.bottom; y += 6) {
      canvas.drawLine(
        Offset(p.dx, y),
        Offset(p.dx, math.min(y + 3, geo.bottom)),
        dash,
      );
    }
    canvas.drawCircle(
      p,
      14,
      Paint()..color = palette.accent.withValues(alpha: 0.14),
    );
    canvas.drawCircle(p, 7 + 1.25, Paint()..color = palette.surface);
    canvas.drawCircle(p, 7 - 1.25, Paint()..color = palette.accent);
    final freq = hz >= 1000
        ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)} kHz'
        : '${hz.round()} Hz';
    final gain =
        '${db > 0
            ? '+'
            : db < 0
            ? '−'
            : ''}${db.abs().toStringAsFixed(1)} dB';
    // The two read apart, a hairline between, as a MetaLine sets them.
    double width(String s) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: Tokens.numeric.copyWith(fontSize: 11)),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    final freqW = width(freq);
    const gap = MetaRule.space;
    final lw = 9 + freqW + width(gain) + 2 * gap + 1;
    final lx = math.min(p.dx + 18, geo.right - lw - 4);
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(lx, p.dy - 30, lw, 22),
      const Radius.circular(6),
    );
    canvas.drawRRect(r, Paint()..color = palette.surface2);
    canvas.drawRRect(
      r.deflate(0.5),
      Paint()
        ..color = palette.line2
        ..style = PaintingStyle.stroke,
    );
    _text(
      canvas,
      freq,
      Offset(lx + 4.5, p.dy - 15),
      align: TextAlign.left,
      size: 11,
      color: palette.fg,
    );
    final rx = lx + 4.5 + freqW + gap;
    canvas.drawRect(
      Rect.fromLTWH(rx, p.dy - 19 - 4, 1, 8),
      Paint()..color = palette.fg.withValues(alpha: 0.35),
    );
    _text(
      canvas,
      gain,
      Offset(rx + 1 + gap, p.dy - 15),
      align: TextAlign.left,
      size: 11,
      color: palette.fg,
    );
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
    double y(double db) => 5 + h * (db.clamp(-60.0, 0.0) / -60);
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
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x, top, x + m.barWidth, 5 + h),
            const Radius.circular(2),
          ),
          Paint()..color = palette.fg.withValues(alpha: 0.86),
        );
      }
      if (m.peaks case final p? when i < p.length && p[i] > -60) {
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
    for (final db in const [0, -6, -12, -24, -36, -60]) {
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

/// The output level of a compressor at input [x] (all dB): threshold
/// [t], ratio [r], knee width [w], makeup [m], with a soft knee.
double compressorOut(double x, double t, double r, double w, [double m = 0]) {
  final double y;
  if (2 * (x - t) < -w) {
    y = x;
  } else if (2 * (x - t).abs() <= w) {
    y = x + (1 / r - 1) * math.pow(x - t + w / 2, 2) / (2 * w);
  } else {
    y = t + (x - t) / r;
  }
  return y + m;
}

/// The board's compressor display: the transfer curve from −60 to 0 dB
/// with the unity line dashed, the curve without the makeup dotted, the
/// gain reduction as an amber wedge, the knee as a band, the threshold
/// as a dashed line with its handle (dragged across) and the ratio as a
/// diamond on the slope (dragged up and down; the wheel sets the knee),
/// with their readings, and the input now as an amber dot.
class BoardCompGraph extends StatelessWidget {
  const BoardCompGraph({
    super.key,
    required this.threshold,
    required this.ratio,
    required this.knee,
    required this.makeup,
    this.input,
    this.onThreshold,
    this.onRatio,
    this.onKnee,
    this.onEnd,
    this.enabled = true,
  });

  /// In dB, as the curve draws them.
  final double threshold, ratio, knee, makeup;

  /// The level coming in now, in dBFS.
  final double? input;
  final ValueChanged<double>? onThreshold, onRatio;

  /// A wheel turn: up is positive.
  final ValueChanged<int>? onKnee;
  final VoidCallback? onEnd;
  final bool enabled;

  /// Where the ratio's handle sits along the input axis.
  static const double ratioAt = -6;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final geo = _CompGeometry(size);
      final painter = _CompPainter(this, geo, Tokens.palette);
      if (onThreshold == null && onRatio == null) {
        return CustomPaint(size: size, painter: painter);
      }
      var ratioDrag = false;
      void at(Offset p) {
        if (ratioDrag) {
          final y = geo.dbAtY(p.dy) - makeup;
          final below = y - threshold;
          if (below > 0.05) {
            onRatio?.call(((ratioAt - threshold) / below).clamp(1.0, 20.0));
          } else {
            onRatio?.call(20);
          }
        } else {
          onThreshold?.call(geo.dbAtX(p.dx).clamp(-60.0, 0.0));
        }
      }

      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && onKnee != null) {
            onKnee!(e.scrollDelta.dy < 0 ? 1 : -1);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) {
            final p = d.localPosition;
            final diamond = Offset(
              geo.x(ratioAt),
              geo.y(compressorOut(ratioAt, threshold, ratio, knee, makeup)),
            );
            ratioDrag =
                (p - diamond).distance < (p.dx - geo.x(threshold)).abs();
            at(p);
          },
          onPanUpdate: (d) => at(d.localPosition),
          onPanEnd: (_) => onEnd?.call(),
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: CustomPaint(size: size, painter: painter),
          ),
        ),
      );
    },
  );
}

class _CompGeometry {
  _CompGeometry(this.size);

  final Size size;

  double get left => 34;
  double get right => size.width - 12;
  double get top => 12;
  double get bottom => size.height - 22;

  double x(double db) => left + (right - left) * (db + 60) / 60;
  double y(double db) => bottom - (bottom - top) * (db + 60) / 60;
  double dbAtX(double px) => (px - left) / (right - left) * 60 - 60;
  double dbAtY(double py) => (bottom - py) / (bottom - top) * 60 - 60;
}

class _CompPainter extends CustomPainter {
  _CompPainter(this.g, this.geo, this.palette);

  final BoardCompGraph g;
  final _CompGeometry geo;
  final Palette palette;

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.center,
    double size = 10,
    Color? color,
    bool sans = false,
  }) {
    final style = sans
        ? Tokens.label.copyWith(
            fontSize: size,
            fontWeight: FontWeight.w400,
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

  void _dashed(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint p,
    double on,
    double off,
  ) {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final u = d / len;
    for (var t = 0.0; t < len; t += on + off) {
      canvas.drawLine(a + u * t, a + u * math.min(t + on, len), p);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (geo.right <= geo.left || geo.bottom <= geo.top) return;
    final t = g.threshold, r = g.ratio, w = g.knee, m = g.makeup;
    for (var d = -60; d <= 0; d += 6) {
      final major = d % 12 == 0;
      final p = Paint()
        ..color = palette.line
        ..strokeWidth = major ? 1.2 : 0.8;
      canvas
        ..drawLine(
          Offset(geo.x(d.toDouble()), geo.top),
          Offset(geo.x(d.toDouble()), geo.bottom),
          p,
        )
        ..drawLine(
          Offset(geo.left, geo.y(d.toDouble())),
          Offset(geo.right, geo.y(d.toDouble())),
          p,
        );
      if (major) {
        final s = d == 0 ? '0' : '−${-d}';
        _text(
          canvas,
          s,
          Offset(geo.x(d.toDouble()), size.height - 6),
          align: d == -60
              ? TextAlign.left
              : d == 0
              ? TextAlign.right
              : TextAlign.center,
        );
        _text(
          canvas,
          s,
          Offset(geo.left - 6, geo.y(d.toDouble()) + 3.5),
          align: TextAlign.right,
        );
      }
    }
    _text(
      canvas,
      'input dB',
      Offset(geo.right - 2, geo.bottom - 6),
      align: TextAlign.right,
      size: 10.5,
      sans: true,
    );
    _text(
      canvas,
      'output dB',
      Offset(geo.left + 6, geo.top + 12),
      align: TextAlign.left,
      size: 10.5,
      sans: true,
    );
    _dashed(
      canvas,
      Offset(geo.x(-60), geo.y(-60)),
      Offset(geo.x(0), geo.y(0)),
      Paint()
        ..color = palette.lineRef.withValues(alpha: 0.7)
        ..strokeWidth = 1,
      4,
      4,
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(geo.left, geo.top, geo.right, geo.bottom));
    final xs = [for (var i = 0; i <= 240; i++) -60 + i * 0.25];
    // The reduction: between unity and the curve without makeup.
    final from = t - w / 2;
    final wedge = Path();
    var first = true;
    for (final x in xs.where((x) => x >= from)) {
      final o = Offset(geo.x(x), geo.y(x));
      first ? wedge.moveTo(o.dx, o.dy) : wedge.lineTo(o.dx, o.dy);
      first = false;
    }
    for (final x in xs.reversed.where((x) => x >= from)) {
      wedge.lineTo(geo.x(x), geo.y(compressorOut(x, t, r, w)));
    }
    wedge.close();
    canvas.drawPath(
      wedge,
      Paint()..color = palette.amber.withValues(alpha: 0.16),
    );
    final dots = Paint()
      ..color = palette.fgFaint
      ..strokeWidth = 1.2;
    Offset? last;
    var run = 0.0;
    for (final x in xs) {
      final o = Offset(geo.x(x), geo.y(compressorOut(x, t, r, w)));
      if (last != null) {
        // 2 on, 3 off along the curve.
        final seg = (o - last).distance;
        if (run % 5 < 2) canvas.drawLine(last, o, dots);
        run += seg;
      }
      last = o;
    }
    final curve = Path();
    for (final (i, x) in xs.indexed) {
      final o = Offset(
        geo.x(x),
        geo.y(math.min(compressorOut(x, t, r, w, m), 0)),
      );
      i == 0 ? curve.moveTo(o.dx, o.dy) : curve.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      curve,
      Paint()
        ..color = g.enabled ? palette.accent : palette.fgFaint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawRect(
      Rect.fromLTRB(geo.x(t - w / 2), geo.top, geo.x(t + w / 2), geo.bottom),
      Paint()..color = palette.fg.withValues(alpha: 0.04),
    );
    canvas.restore();
    final tx = geo.x(t);
    _dashed(
      canvas,
      Offset(tx, geo.top),
      Offset(tx, geo.bottom),
      Paint()
        ..color = palette.accent
        ..strokeWidth = 1.4,
      5,
      3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(tx - 9, geo.top - 2, 18, 14),
        const Radius.circular(5),
      ),
      Paint()..color = palette.accent,
    );
    final tick = Paint()
      ..color = palette.onAccent
      ..strokeWidth = 1.6;
    canvas
      ..drawLine(Offset(tx - 4, geo.top + 5), Offset(tx - 6, geo.top + 5), tick)
      ..drawLine(
        Offset(tx + 4, geo.top + 5),
        Offset(tx + 6, geo.top + 5),
        tick,
      );
    final knee = Offset(tx, geo.y(compressorOut(t, t, r, w, m)));
    canvas
      ..drawCircle(knee, 6.5 + 1.25, Paint()..color = palette.surface2)
      ..drawCircle(knee, 6.5 - 1.25, Paint()..color = palette.accent);
    // The ratio's diamond on the slope.
    const rx = BoardCompGraph.ratioAt;
    final rp = Offset(geo.x(rx), geo.y(compressorOut(rx, t, r, w, m)));
    canvas.drawCircle(
      rp,
      13,
      Paint()..color = palette.accent.withValues(alpha: 0.14),
    );
    final diamond = Path()
      ..moveTo(rp.dx, rp.dy - 9.2)
      ..lineTo(rp.dx + 9.2, rp.dy)
      ..lineTo(rp.dx, rp.dy + 9.2)
      ..lineTo(rp.dx - 9.2, rp.dy)
      ..close();
    canvas
      ..drawPath(diamond, Paint()..color = palette.surface2)
      ..drawPath(
        Path()
          ..moveTo(rp.dx, rp.dy - 6.4)
          ..lineTo(rp.dx + 6.4, rp.dy)
          ..lineTo(rp.dx, rp.dy + 6.4)
          ..lineTo(rp.dx - 6.4, rp.dy)
          ..close(),
        Paint()..color = palette.accent,
      );
    void label(Rect box, String s) {
      final rr = RRect.fromRectAndRadius(box, const Radius.circular(6));
      canvas
        ..drawRRect(rr, Paint()..color = palette.surface2)
        ..drawRRect(
          rr.deflate(0.5),
          Paint()
            ..color = palette.line2
            ..style = PaintingStyle.stroke,
        );
      _text(
        canvas,
        s,
        Offset(box.center.dx, box.top + 15),
        size: 11,
        color: palette.fg,
      );
    }

    label(
      Rect.fromLTWH(rp.dx - 60, rp.dy + 12, 48, 22),
      '${r.toStringAsFixed(1)}:1',
    );
    label(
      Rect.fromLTWH(tx + 8, geo.top + 16, 74, 22),
      '${t < 0 ? '−' : ''}${t.abs().toStringAsFixed(1)} dB',
    );
    if (g.input case final i? when i > -60) {
      final ly = compressorOut(i, t, r, w, m);
      final p = Offset(geo.x(i), geo.y(math.min(ly, 0)));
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

  @override
  bool shouldRepaint(_CompPainter old) => true;
}

/// The compressor's gain reduction meter: 0 at the top to −12, amber
/// from the top, the held reduction as a line, the scale beside it.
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
    double y(double d) => 5 + h * (-d.clamp(-12.0, 0.0) / 12);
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
    for (final d in const [0, -3, -6, -9, -12]) {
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
