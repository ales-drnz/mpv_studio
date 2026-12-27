import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../../../../ui/tokens.dart';
import '../../../../util/duration_format.dart';
import '../../../stream/library/grouped_count.dart';
import 'waveform_detail.dart';
import 'waveform_envelope.dart';
import 'waveform_ruler.dart';
import 'waveform_samples.dart';
import 'waveform_viewport.dart';

/// The waveform as the design board draws it: the true envelope, one
/// physical pixel column at a time (each column's own min and max, so an
/// asymmetric signal shows as it is, and the RMS as a fuller body inside
/// the peaks) or, zoomed in, the curve through the samples; the played part
/// in the accent and the rest in the faint tone, over the grid of the
/// ruler's labels; the A-B loop washed between two labelled handles; the
/// playhead, its head up in the ruler; the pointer as a dashed line with the
/// time and the level beside it.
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
    this.samples,
    WaveEnvelopeCache? cache,
  }) : cache = cache ?? WaveEnvelopeCache(),
       _revision = samples?.revision ?? 0,
       super(repaint: samples);

  final WaveformViewport view;
  final Duration position;
  final Palette palette;
  final double? hoverX;
  final Duration? abA;
  final Duration? abB;

  /// Room above the envelope.
  final double top;

  /// Physical pixels to the logical one: the envelope has a column for
  /// each.
  final double dpr;

  /// The samples of the track, drawn once the bins of the overview are wider
  /// than a pixel.
  final WaveformSamples? samples;
  final int _revision;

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

  WaveDetail? _detail(double width, double height) {
    final samples = this.samples;
    if (samples == null) return null;
    final detail = cache.detailOf(samples);
    return detail.resolve(
          view,
          width: width,
          top: top,
          height: height,
          dpr: dpr,
          margin: margin,
        )
        ? detail
        : null;
  }

  /// What the label of the pointer at second [t] says: the time and the
  /// level, or of a [sample] its own time, number and value.
  String _pointed(
    double t,
    double pxPerSec,
    WaveDetail? detail,
    ({int number, double value, Offset at})? sample,
  ) {
    String level(double v) {
      final db = 20 * math.log(v) / math.ln10;
      return '${db < 0 ? '−' : ''}${db.abs().toStringAsFixed(1)}';
    }

    Duration at(double secs) => Duration(microseconds: (secs * 1e6).round());
    if (sample != null) {
      final value = sample.value.abs();
      final from = samples!.originSecs;
      return [
        formatDurationMs(at(from + sample.number / samples!.rate), decimals: 6),
        'sample ${groupedCount(sample.number)}',
        '${value > 0 ? level(value) : '−∞'} dBFS',
      ].join('   ');
    }
    final t0 = t - 0.5 / pxPerSec, t1 = t + 0.5 / pxPerSec;
    final peak = detail?.peakBetween(t0, t1) ?? peakBetween(t0, t1);
    return [
      formatDurationMs(
        at(t),
        decimals: detail == null ? 3 : decimalsAt(pxPerSec),
      ),
      if (peak != null && peak > 0) '${level(peak)} dB mono peak',
    ].join('   ');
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

    // The ruler's labelled times go on down through the lane.
    if (RulerFrame.of(view, w) case final frame?) {
      final grid = Paint()..color = palette.line;
      for (final (t, rank) in frame.marks) {
        if (rank != RulerRank.major) continue;
        final x = frame.x(t);
        if (x < 0 || x > w) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            view.live ? x : (x * dpr).roundToDouble() / dpr,
            0,
            1,
            h,
          ),
          grid,
        );
      }
    }

    // The loop region, under the bars. Between samples its ends can be
    // millions of pixels away.
    if (xa != null && xb != null) {
      canvas.drawRect(
        Rect.fromLTRB(xa.clamp(0, w), top, xb.clamp(0, w), h),
        Paint()..color = palette.accentWash,
      );
    }

    final playedX = view.headX(position, w);
    final wv = view.wave;
    final played = (
      body: palette.accent,
      peaks: palette.accent.withValues(alpha: 0.45),
    );
    final rest = (
      body: palette.fgFaint.withValues(alpha: 0.5),
      peaks: palette.fgFaint.withValues(alpha: 0.22),
    );
    final detail = _detail(w, waveH);
    if (detail != null) {
      detail.paint(
        canvas,
        playedX: playedX,
        played: played,
        rest: rest,
        baseline: palette.line,
      );
    } else if (wv != null) {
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
      paintWaveEnvelope(
        canvas,
        env,
        bounds: Rect.fromLTRB(0, top, w, h),
        playedX: playedX,
        dpr: dpr,
        played: played,
        rest: rest,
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
      // One at the very end of the track stays whole.
      if (x <= w) x = math.min(x, w - 2);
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

    // The playhead: a 2 wide line under its head, which stands on the
    // ruler's foot, below the labels.
    if (playedX >= -headWidth / 2 && playedX <= w + headWidth / 2) {
      final ph = Paint()..color = palette.accent;
      final line = (playedX - 1).clamp(0.0, math.max<double>(0, w - 2));
      canvas
        ..drawRect(Rect.fromLTWH(line, -1, 2, h + 1), ph)
        ..drawPath(playheadHead(playedX, w), ph);
    }

    // The pointer: a dashed line and, at its foot, the time and the level.
    final hx = hoverX;
    if (hx != null && hx >= 0 && hx <= w) {
      final dash = Paint()..color = palette.fgDim;
      for (var y = top; y < h; y += 6) {
        canvas.drawRect(Rect.fromLTWH(hx, y, 1, math.min(3, h - y)), dash);
      }
      final sample = detail?.sampleAt(hx);
      if (sample != null) {
        canvas.drawCircle(
          sample.at,
          detail!.ringRadius,
          Paint()
            ..color = palette.fg
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
      final label = _pointed(tLeft + hx / pxPerSec, pxPerSec, detail, sample);
      final tp = _text(
        label,
        Tokens.numeric.copyWith(fontSize: 11, color: palette.fg),
      );
      final bw = tp.width + 12, bh = tp.height + 4;
      var bx = hx + 6;
      if (bx + bw > w) bx = hx - 6 - bw;
      // Where neither side has the room for it, whole over the line.
      if (bx < 0) bx = math.max(0, w - bw - 2);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(bx, h - 4 - bh - 2, bw + 2, bh + 2),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = palette.popover);
      tp
        ..paint(canvas, Offset(bx + 7, h - 4 - bh + 1))
        ..dispose();
    }
  }

  /// The size of the playhead's head.
  static const double headWidth = 11, headHeight = 10;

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
      old.samples != samples ||
      old._revision != _revision ||
      old.dpr != dpr;
}

/// The head of a playhead at [x], over a lane [width] wide: at either end it
/// leans inwards, whole, with its tip still on the line.
Path playheadHead(double x, double width) {
  const w = BoardWavePainter.headWidth, h = BoardWavePainter.headHeight;
  final left = (x - w / 2).clamp(0.0, math.max<double>(0, width - w));
  return Path()
    ..moveTo(left, -h)
    ..lineTo(left + w, -h)
    ..lineTo(left + w, -h + 4)
    ..lineTo(x.clamp(0.0, width), 0)
    ..lineTo(left, -h + 4)
    ..close();
}

/// [d] as m:ss.mmm, or h:mm:ss.mmm from an hour on, with up to 6 [decimals].
String formatDurationMs(Duration d, {int decimals = 3}) {
  if (d.isNegative) d = Duration.zero;
  final us = d.inMicroseconds.remainder(1000000).toString().padLeft(6, '0');
  return '${formatDuration(d)}.${us.substring(0, decimals)}';
}

/// The decimals of a second that tell two pixels apart, with [pxPerSec] of
/// them to a second: 3 to 6.
int decimalsAt(double pxPerSec) =>
    (math.log(pxPerSec) / math.ln10).ceil().clamp(3, 6);
