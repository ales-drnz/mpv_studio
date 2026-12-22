import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../ui/tokens.dart';
import '../../../../util/duration_format.dart';
import 'waveform_envelope.dart';
import 'waveform_marks.dart';
import 'waveform_viewport.dart';

/// The times, in seconds, of the ruler's ticks in a view from [viewStart]
/// to [viewEnd]: every multiple of [step] inside both the view and the
/// timeline ([start] to [end]). A tick just before the view is left out,
/// not drawn with its label pushed in from the edge over the next one.
List<double> rulerTicks({
  required double viewStart,
  required double viewEnd,
  required double step,
  required double start,
  required double end,
}) {
  if (step <= 0 || !viewStart.isFinite || !viewEnd.isFinite) return const [];
  // A hair of tolerance, so a tick on an edge survives rounding.
  const eps = 1e-6;
  final from = viewStart < start ? start : viewStart;
  final to = viewEnd > end ? end : viewEnd;
  return [
    for (
      var t = ((from - eps) / step).ceilToDouble() * step;
      t <= to + eps;
      t += step
    )
      t,
  ];
}

/// Paints the waveform meter: the time ruler, the envelope (one physical
/// pixel column at a time, each with its own min and max; played part in
/// the accent, the rest in the secondary tone, each a solid RMS body in a
/// lighter step of its peaks), the chapter and A-B loop marks, the hover
/// cursor and the playhead, all in [palette].
class WaveformPainter extends CustomPainter {
  WaveformPainter({
    required this.view,
    required this.position,
    required this.rulerHeight,
    required this.palette,
    this.hoverX,
    this.abA,
    this.abB,
    this.chapters = const [],
    this.currentChapter,
    this.cached = const [],
    this.scaler = TextScaler.noScaling,
    this.dpr = 1,
    WaveEnvelopeCache? cache,
  }) : cache = cache ?? WaveEnvelopeCache();

  final WaveformViewport view;
  final Duration position;
  final double rulerHeight;
  final Palette palette;

  /// The pointer's x over the meter, for the preview cursor.
  final double? hoverX;

  /// The A-B loop points, in absolute media time.
  final Duration? abA;
  final Duration? abB;

  final List<Chapter> chapters;
  final int? currentChapter;

  /// What the engine holds in its cache, marked along the ruler's foot;
  /// empty for a source that is all there (a local file).
  final List<CacheRange> cached;

  /// The text scale of the ruler's labels.
  final TextScaler scaler;

  /// Physical pixels to the logical one: the envelope has a column for
  /// each.
  final double dpr;

  /// Where the envelope's paths are kept between frames.
  final WaveEnvelopeCache cache;

  /// Full scale sits this far inside the lane.
  static const double margin = 3;

  /// The height of the cache band along the ruler's foot.
  static const double cacheBand = 3;

  /// Half the playhead pip's width.
  static const double _pipHalf = 5;

  /// A round step between ruler labels about every 120 px of [width].
  static double _niceStep(double visibleSecs, double width) {
    const steps = <double>[1, 2, 5, 10, 15, 20, 30, 60, 120, 300, 600];
    final target = visibleSecs * 120 / math.max(width, 120);
    for (final s in steps) {
      if (s >= target) return s;
    }
    return steps.last;
  }

  TextPainter _label(String text, Color color) => TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: Tokens.mono,
        fontSize: Tokens.chartLabelSize,
        color: color,
        // One line box per em, as chart_text paints: the labels stay
        // above the notches at the largest chart scale (3 + 15 < 19).
        height: 1.0,
      ),
    ),
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0 || view.visibleSecs <= 0) return;

    final pxPerSec = w / view.visibleSecs;
    final tLeft = view.viewStartAbs;
    final tRight = tLeft + view.visibleSecs;
    final waveH = h - rulerHeight;
    final centreY = rulerHeight + waveH / 2;

    final playheadX = view.xOf(position, w);
    _paintRuler(canvas, w, tLeft, tRight, pxPerSec, playheadX);
    canvas.drawLine(
      Offset(0, centreY),
      Offset(w, centreY),
      Paint()
        ..color = palette.line
        ..strokeWidth = 1,
    );
    _paintEnvelope(canvas, w, h, tLeft, waveH, playheadX);

    if (chapters.isNotEmpty) {
      paintChapterTicks(
        canvas,
        size,
        xs: [for (final c in chapters) view.xOf(c.time, w)],
        current: currentChapter,
        rulerBottom: rulerHeight,
        palette: palette,
      );
    }
    paintAbLoop(
      canvas,
      size,
      xa: abA == null ? null : view.xOf(abA!, w),
      xb: abB == null ? null : view.xOf(abB!, w),
      top: rulerHeight,
      palette: palette,
    );
    _paintHover(canvas, w, h, tLeft, pxPerSec);

    // The playhead: one line through the ruler, capped by a pip.
    if (playheadX >= 0 && playheadX <= w) {
      final ph = Paint()..color = palette.accent;
      canvas.drawRect(Rect.fromLTWH(playheadX - 0.75, 0, 1.5, h), ph);
      final pip = Path()
        ..moveTo(playheadX - _pipHalf, 0)
        ..lineTo(playheadX + _pipHalf, 0)
        ..lineTo(playheadX, 9)
        ..close();
      canvas.drawPath(pip, ph);
    }
  }

  void _paintRuler(
    Canvas canvas,
    double w,
    double tLeft,
    double tRight,
    double pxPerSec,
    double playheadX,
  ) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, rulerHeight),
      Paint()..color = palette.surface3,
    );
    // What the cache holds: a band along the ruler's foot.
    final band = Paint()..color = palette.accentDim;
    for (final r in cached) {
      final x0 = view.xOf(r.start, w).clamp(0.0, w);
      final x1 = view.xOf(r.end, w).clamp(0.0, w);
      if (x1 - x0 < 1) continue;
      canvas.drawRect(
        Rect.fromLTRB(x0, rulerHeight - cacheBand, x1, rulerHeight),
        band,
      );
    }
    final start = view.originSecs;
    final end = start + view.timelineSecs;
    final tick = Paint()
      ..color = palette.fgFaint
      ..strokeWidth = 1;
    final step = _niceStep(view.visibleSecs, w);
    for (final t in rulerTicks(
      viewStart: tLeft,
      viewEnd: tRight,
      step: step,
      start: start,
      end: end,
    )) {
      final x = (t - tLeft) * pxPerSec;
      canvas.drawLine(Offset(x, rulerHeight - 4), Offset(x, rulerHeight), tick);
      final tp = _label(
        formatDuration(Duration(microseconds: (t * 1e6).round())),
        palette.fgDim,
      );
      // Clear of the card's rounded corners at both ends.
      var dx = x - tp.width / 2;
      if (dx + tp.width > w - Tokens.s16) dx = w - Tokens.s16 - tp.width;
      if (dx < Tokens.s16) dx = Tokens.s16;
      // A label the playhead's pip would cover is left out.
      final covered =
          playheadX >= dx - _pipHalf && playheadX <= dx + tp.width + _pipHalf;
      if (!covered) tp.paint(canvas, Offset(dx, 3));
      tp.dispose();
    }
  }

  void _paintEnvelope(
    Canvas canvas,
    double w,
    double h,
    double tLeft,
    double waveH,
    double playheadX,
  ) {
    final wv = view.wave;
    if (wv == null) return;
    final env = cache.resolve(
      wv,
      viewStart: tLeft,
      visibleSecs: view.visibleSecs,
      width: w,
      top: rulerHeight,
      height: waveH,
      dpr: dpr,
      margin: margin,
    );
    // The ring grey sits close to white: in dark it steps down a little
    // further so the played part stands apart (still 4:1 on the card);
    // light's secondary step is already the 3:1 minimum on white. With
    // RMS the RMS is the solid body and the min and max peaks a lighter
    // outline around it, which keeps loud, limited masters readable.
    // Bins not yet covered are a faint baseline, not a flat spike.
    paintWaveEnvelope(
      canvas,
      env,
      bounds: Rect.fromLTRB(0, rulerHeight, w, h),
      playedX: playheadX,
      dpr: dpr,
      playedBody: Paint()..color = palette.accent,
      playedPeaks: Paint()..color = palette.accent.withValues(alpha: 0.45),
      restBody: Paint()
        ..color = palette.accentDim.withValues(alpha: palette.isDark ? 0.7 : 1),
      restPeaks: Paint()..color = palette.accentDim.withValues(alpha: 0.35),
      unknown: Paint()..color = palette.line,
    );
  }

  void _paintHover(
    Canvas canvas,
    double w,
    double h,
    double tLeft,
    double pxPerSec,
  ) {
    final hx = hoverX;
    if (hx == null || hx < 0 || hx > w) return;
    canvas.drawRect(
      Rect.fromLTWH(hx - 0.5, rulerHeight, 1, h - rulerHeight),
      Paint()..color = palette.fg.withValues(alpha: 0.28),
    );
    final t = (tLeft + hx / pxPerSec).clamp(
      view.originSecs,
      view.originSecs + view.timelineSecs,
    );
    final tp = _label(
      formatDuration(Duration(microseconds: (t * 1e6).round())),
      palette.fg,
    );
    // A pill beside the cursor, flipped to its left at the right edge.
    final bw = tp.width + 12;
    var bx = hx + 4;
    if (bx + bw > w) bx = hx - 4 - bw;
    final bubble = Rect.fromLTWH(bx, rulerHeight + 4, bw, tp.height + 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bubble, Radius.circular(bubble.height / 2)),
      Paint()..color = palette.surface3,
    );
    tp
      ..paint(canvas, Offset(bx + 6, rulerHeight + 6))
      ..dispose();
  }

  @override
  bool shouldRebuildSemantics(WaveformPainter oldDelegate) => false;

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.view != view ||
      old.position != position ||
      old.rulerHeight != rulerHeight ||
      old.palette != palette ||
      old.hoverX != hoverX ||
      old.abA != abA ||
      old.abB != abB ||
      !listEquals(old.chapters, chapters) ||
      old.currentChapter != currentChapter ||
      !listEquals(old.cached, cached) ||
      old.scaler != scaler ||
      old.dpr != dpr;
}
