import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../ui/tokens.dart';
import '../../../../util/duration_format.dart';
import 'waveform_envelope.dart';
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

/// The waveform as the design board draws it: the true envelope, one
/// physical pixel column at a time (each column's own min and max, so an
/// asymmetric signal shows as it is, and the RMS as a fuller body inside
/// the peaks), the played part in the accent and the rest in the faint
/// tone; the A-B loop washed between two labelled handles; the playhead
/// with its triangle; the pointer as a dashed line with the time and the
/// level beside it.
class BoardWavePainter extends CustomPainter {
  BoardWavePainter({
    required this.view,
    required this.position,
    required this.palette,
    this.hoverX,
    this.abA,
    this.abB,
    this.top = 4,
    this.dpr = 1,
    WaveEnvelopeCache? cache,
  }) : cache = cache ?? WaveEnvelopeCache();

  final WaveformViewport view;
  final Duration position;
  final Palette palette;
  final double? hoverX;
  final Duration? abA;
  final Duration? abB;

  /// Room above the envelope for the playhead's triangle.
  final double top;

  /// Physical pixels to the logical one: the envelope has a column for
  /// each.
  final double dpr;

  /// Where the envelope's paths are kept between frames.
  final WaveEnvelopeCache cache;

  /// Full scale sits this far inside the lane.
  static const double margin = 2;

  /// The loudest peak, 0 to 1, of the envelope between [t0] and [t1]
  /// (absolute seconds); null where nothing is known yet.
  double? peakBetween(double t0, double t1) {
    final wv = view.wave;
    if (wv == null || wv.bins == 0 || wv.duration <= Duration.zero) {
      return null;
    }
    final start = wv.start.inMicroseconds / 1e6;
    final binSecs = wv.duration.inMicroseconds / 1e6 / wv.bins;
    // Rounded edges: a bar as wide as a bin takes that one bin, not a
    // sliver of its neighbours.
    var i0 = ((t0 - start) / binSecs).round();
    var i1 = ((t1 - start) / binSecs).round();
    i0 = i0.clamp(0, wv.bins - 1);
    i1 = i1.clamp(i0 + 1, wv.bins);
    double? peak;
    for (var i = i0; i < i1; i++) {
      if (i < wv.filled.length && wv.filled[i] == 0) continue;
      final p = math.max(wv.max[i].abs(), wv.min[i].abs());
      peak = peak == null ? p : math.max(peak, p);
    }
    return peak;
  }

  TextPainter _text(String text, TextStyle style) => TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(text: text, style: style),
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final waveH = h - top;
    if (w <= 0 || waveH <= 0 || view.visibleSecs <= 0) return;
    final tLeft = view.viewStartAbs;
    final pxPerSec = w / view.visibleSecs;
    final mid = top + waveH / 2;
    final xa = abA == null ? null : view.xOf(abA!, w);
    final xb = abB == null ? null : view.xOf(abB!, w);

    // The loop region, under the bars.
    if (xa != null && xb != null) {
      canvas.drawRect(
        Rect.fromLTRB(xa, top, xb, h),
        Paint()..color = palette.accentWash,
      );
    }

    final playedX = view.xOf(position, w);
    final wv = view.wave;
    if (wv != null) {
      final env = cache.resolve(
        wv,
        viewStart: envelopeStart(view, w, dpr),
        visibleSecs: view.visibleSecs,
        width: w,
        top: top,
        height: waveH,
        dpr: dpr,
        margin: margin,
      );
      // Past the newest audio of a live stream: the line it will land on.
      final edge = view.live ? view.xOf(wv.end, w) : w;
      if (edge < w) {
        canvas.drawRect(
          Rect.fromLTRB(math.max(0, edge), mid - 0.5, w, mid + 0.5),
          Paint()..color = palette.line2,
        );
      }
      final rest = palette.fgFaint;
      paintWaveEnvelope(
        canvas,
        env,
        bounds: Rect.fromLTRB(0, top, w, h),
        playedX: playedX,
        dpr: dpr,
        playedBody: Paint()..color = palette.accent,
        playedPeaks: Paint()..color = palette.accent.withValues(alpha: 0.45),
        restBody: Paint()..color = rest.withValues(alpha: 0.5),
        restPeaks: Paint()..color = rest.withValues(alpha: 0.22),
        unknown: Paint()..color = palette.line,
      );
    } else {
      canvas.drawRect(
        Rect.fromLTWH(0, mid - 0.5, w, 1),
        Paint()..color = palette.line,
      );
    }

    // The loop handles: a 2 wide line in the foreground, its letter on a
    // tab at the top, A's to the right of it and B's to the left.
    final tab = Tokens.numeric.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: palette.bg,
      height: 18 / 11,
    );
    void handle(double x, String letter, {required bool left}) {
      if (x < -20 || x > w + 20) return;
      final ink = Paint()..color = palette.fg;
      canvas.drawRect(Rect.fromLTWH(x, top, 2, waveH), ink);
      final tp = _text(letter, tab);
      final tw = tp.width + 12;
      final r = left
          ? Rect.fromLTWH(x + 1 - tw, top, tw, 18)
          : Rect.fromLTWH(x + 1, top, tw, 18);
      canvas.drawRRect(
        left
            ? RRect.fromRectAndCorners(
                r,
                topLeft: const Radius.circular(6),
                bottomLeft: const Radius.circular(6),
              )
            : RRect.fromRectAndCorners(
                r,
                topRight: const Radius.circular(6),
                bottomRight: const Radius.circular(6),
              ),
        ink,
      );
      tp.paint(canvas, Offset(r.left + 6, r.top + (18 - tp.height) / 2));
      tp.dispose();
    }

    if (xa != null) handle(xa, 'A', left: false);
    if (xb != null) handle(xb, 'B', left: true);

    // The pointer: a dashed line and, at its foot, the time and the level.
    final hx = hoverX;
    if (hx != null && hx >= 0 && hx <= w) {
      final dash = Paint()..color = palette.fgDim;
      for (var y = top; y < h; y += 6) {
        canvas.drawRect(Rect.fromLTWH(hx, y, 1, math.min(3, h - y)), dash);
      }
      final t = tLeft + hx / pxPerSec;
      final peak = peakBetween(t - 0.5 / pxPerSec, t + 0.5 / pxPerSec);
      final at = Duration(microseconds: (t * 1e6).round());
      final db = peak == null || peak <= 0
          ? null
          : 20 * math.log(peak) / math.ln10;
      final label = [
        formatDurationMs(at),
        if (db != null)
          '${db < 0 ? '−' : ''}${db.abs().toStringAsFixed(1)} dB mono peak',
      ].join('   ');
      final tp = _text(
        label,
        Tokens.numeric.copyWith(fontSize: 11, color: palette.fg),
      );
      final bw = tp.width + 12, bh = tp.height + 4;
      var bx = hx + 6;
      if (bx + bw > w) bx = hx - 6 - bw;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(bx, h - 4 - bh - 2, bw + 2, bh + 2),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = palette.popover);
      tp
        ..paint(canvas, Offset(bx + 7, h - 4 - bh + 1))
        ..dispose();
    }

    // The playhead: a 2 wide line from above the bars, under a triangle.
    if (playedX >= -6 && playedX <= w + 6) {
      final ph = Paint()..color = palette.accent;
      canvas.drawRect(Rect.fromLTWH(playedX - 1, top - 6, 2, h - top + 6), ph);
      canvas.drawPath(
        Path()
          ..moveTo(playedX - 6, top - 6)
          ..lineTo(playedX + 6, top - 6)
          ..lineTo(playedX, top + 1)
          ..close(),
        ph,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(BoardWavePainter oldDelegate) => false;

  @override
  bool shouldRepaint(BoardWavePainter old) =>
      old.view != view ||
      old.position != position ||
      old.palette != palette ||
      old.hoverX != hoverX ||
      old.abA != abA ||
      old.abB != abB ||
      old.top != top ||
      old.dpr != dpr;
}

/// The board's time ruler: 18 high over a hairline, a label every round
/// step at least 60 px apart, each with a short line at its left.
class BoardRulerPainter extends CustomPainter {
  BoardRulerPainter({
    required this.view,
    required this.palette,
    this.cached = const [],
  });

  final WaveformViewport view;
  final Palette palette;

  /// What the engine holds in its cache, as a band along the ruler's
  /// foot; empty for a source that is all there (a local file).
  final List<CacheRange> cached;

  static const height = 18.0;

  static double step(double visibleSecs, double width) {
    const steps = <double>[1, 2, 5, 10, 15, 20, 30, 60, 120, 300, 600, 1800];
    for (final s in steps) {
      if (s * width / visibleSecs >= 60) return s;
    }
    return steps.last;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (w <= 0 || view.visibleSecs <= 0) return;
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, w, 1),
      Paint()..color = palette.line,
    );
    final band = Paint()..color = palette.accentDim;
    for (final r in cached) {
      final x0 = view.xOf(r.start, w).clamp(0.0, w);
      final x1 = view.xOf(r.end, w).clamp(0.0, w);
      if (x1 - x0 < 1) continue;
      canvas.drawRect(
        Rect.fromLTRB(x0, size.height - 3, x1, size.height),
        band,
      );
    }
    final tLeft = view.viewStartAbs;
    final pxPerSec = w / view.visibleSecs;
    final mark = Paint()..color = palette.line2;
    final style = Tokens.numeric.copyWith(
      fontSize: 10,
      color: palette.fgFaint,
      height: 16 / 10,
    );
    // A live ruler runs with the waveform: its labels leave and enter
    // through the edges, not all at once.
    final live = view.live;
    final each = step(view.visibleSecs, w);
    if (live) {
      canvas
        ..save()
        ..clipRect(Offset.zero & size);
    }
    for (final t in rulerTicks(
      viewStart: live ? tLeft - each : tLeft,
      viewEnd: tLeft + view.visibleSecs,
      step: each,
      start: live ? math.min(view.originSecs, tLeft - each) : view.originSecs,
      end: view.axisEnd,
    )) {
      if (t < 0) continue;
      final at = (t - tLeft) * pxPerSec;
      final x = live ? at : at.roundToDouble();
      canvas.drawRect(Rect.fromLTWH(x, 1, 1, 16), mark);
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: formatDuration(Duration(microseconds: (t * 1e6).round())),
          style: style,
        ),
      )..layout();
      if (live || x + 5 + tp.width <= w) tp.paint(canvas, Offset(x + 5, 1));
      tp.dispose();
    }
    if (live) canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(BoardRulerPainter oldDelegate) => false;

  @override
  bool shouldRepaint(BoardRulerPainter old) =>
      old.view != view ||
      old.palette != palette ||
      !listEquals(old.cached, cached);
}

/// [d] as m:ss.mmm, or h:mm:ss.mmm from an hour on.
String formatDurationMs(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final ms = d.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
  return '${formatDuration(d)}.$ms';
}
