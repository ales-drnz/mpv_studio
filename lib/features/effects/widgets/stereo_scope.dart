import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../../../audio/stereo_field.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';
import '../rack_environment.dart';
import 'graphic_height.dart';

/// A stereo vectorscope (goniometer): the live picture of the stereo
/// image. Each L/R sample pair is rotated into mid/side and scattered in
/// the plane: a vertical pencil means mono, a wide cloud means a broad
/// stereo field, and a horizontal smear means the channels are drifting
/// out of phase. A phase-correlation bar underneath puts a number on it
/// (+1 mono → −1 inverted).
///
/// Fed by what comes out of the stage itself (its tap after [filter]), so
/// that no later stage shows in it. Its circle is full scale: a mono
/// sound at 0 dBFS reaches its rim.
class StereoScope extends StatefulWidget {
  final bool enabled;

  /// The stage: its filter, and which of its kind it is.
  final AudioFilter? filter;
  final int instance;

  const StereoScope({
    super.key,
    required this.enabled,
    this.filter,
    this.instance = 0,
  });

  @override
  State<StereoScope> createState() => _StereoScopeState();
}

class _StereoScopeState extends State<StereoScope> {
  static const int _capacity = 900;
  final Float32List _xs = Float32List(_capacity);
  final Float32List _ys = Float32List(_capacity);
  int _count = 0;
  int _head = 0;

  /// The correlation over the last 600 ms; null in silence.
  final _field = StereoField();
  final _corr = ValueNotifier<double?>(null);
  final _tick = ValueNotifier<int>(0);

  Object? _source;
  StreamSubscription<PcmFrame>? _sub;

  void _listen() {
    final env = RackEnvironment.maybeOf(context);
    final f = widget.filter;
    // A stage switched off is not in the chain: it has no tap.
    final tap = f != null && widget.enabled;
    final source = env == null
        ? null
        : tap
        ? (env.taps, f, widget.instance)
        : f == null
        ? env.pcm
        : null;
    if (source == _source) return;
    _source = source;
    _field.clear();
    _corr.value = null;
    _sub?.cancel();
    _sub = source == null
        ? null
        : (tap ? env!.taps(f, widget.instance, TapSide.post) : env!.pcm).listen(
            _onFrame,
          );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(StereoScope old) {
    super.didUpdateWidget(old);
    _listen();
  }

  void _onFrame(PcmFrame f) {
    if (!mounted) return;
    final s = f.samples;
    final ch = f.channels;
    if (ch < 2 || s.length < 2) {
      // Mono: a single vertical line, the two sides alike.
      _field.add(f);
      _corr.value = _field.correlation;
      return;
    }
    // Decimate to a bounded number of scatter points per frame so dense
    // frames don't blow the ring or the paint cost.
    final pairs = s.length ~/ ch;
    final step = math.max(1, pairs ~/ 220);
    for (var p = 0; p < pairs; p += step) {
      final point = midSide(s[p * ch], s[p * ch + 1]);
      _xs[_head] = point.x;
      _ys[_head] = point.y;
      _head = (_head + 1) % _capacity;
      if (_count < _capacity) _count++;
    }
    _field.add(f);
    _corr.value = _field.correlation;
    _tick.value++;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _corr.dispose();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Stereo vectorscope with phase correlation',
      value: widget.enabled ? null : 'Stage is off',
      // All of a display; in a page, its own height.
      child: LayoutBuilder(
        builder: (context, c) => SizedBox(
          height: c.hasBoundedHeight
              ? c.maxHeight
              : graphicHeight(context, 0, min: 188, max: 188),
          width: double.infinity,
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _ScopePainter(
                scaler: chartTextScaler(context),
                xs: _xs,
                ys: _ys,
                count: () => _count,
                head: () => _head,
                capacity: _capacity,
                corr: _corr,
                tick: _tick,
                enabled: widget.enabled,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScopePainter extends CustomPainter {
  final TextScaler scaler;

  final Float32List xs;
  final Float32List ys;
  final int Function() count;
  final int Function() head;
  final int capacity;
  final ValueListenable<double?> corr;
  final ValueListenable<int> tick;
  final bool enabled;

  _ScopePainter({
    this.scaler = TextScaler.noScaling,
    required this.xs,
    required this.ys,
    required this.count,
    required this.head,
    required this.capacity,
    required this.corr,
    required this.tick,
    required this.enabled,
  }) : super(repaint: Listenable.merge([tick, corr]));

  /// The correlation bar, and its scale under it at the reader's size.
  static const double _bar = 10;

  double get _barH => 3 + _bar + 2 + chartLabelHeight(scaler: scaler);

  @override
  void paint(Canvas canvas, Size size) {
    final scopeH = size.height - _barH;
    final side = math.min(size.width, scopeH);
    final cx = size.width / 2;
    final cy = scopeH / 2;
    // Room outside the circle for the M label above it at the reader's
    // text size; peaks stay inside the circle.
    final radius = math.max(
      8.0,
      side / 2 - chartLabelHeight(scaler: scaler) - 6,
    );
    final accent = enabled ? Tokens.accent : Tokens.fgFaint;

    // Frame: circle + the mono(vertical)/anti-phase(horizontal) crosshair.
    final guide = Paint()
      ..color = Tokens.line2
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(Offset(cx, cy), radius, guide);
    canvas.drawCircle(
      Offset(cx, cy),
      radius * 0.5,
      Paint()
        ..color = Tokens.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final cross = Paint()
      ..color = Tokens.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(cx, cy - radius), Offset(cx, cy + radius), cross);
    canvas.drawLine(Offset(cx - radius, cy), Offset(cx + radius, cy), cross);
    // Diagonal L / R axes (the pure-left and pure-right directions).
    final diag = Paint()
      ..color = Tokens.line
      ..strokeWidth = 1;
    final d = radius * 0.70710678;
    canvas.drawLine(Offset(cx - d, cy - d), Offset(cx + d, cy + d), diag);
    canvas.drawLine(Offset(cx + d, cy - d), Offset(cx - d, cy + d), diag);
    // The axis names sit just off the circle, at the distance their
    // own size asks for.
    final lh = chartLabelHeight(scaler: scaler);
    final off = lh / 2 + 3;
    paintChartLabel(
      canvas,
      'L',
      Offset(cx - d - off, cy - d - off),
      Tokens.fgFaint,
      scaler: scaler,
      center: true,
      middle: true,
    );
    paintChartLabel(
      canvas,
      'R',
      Offset(cx + d + off, cy - d - off),
      Tokens.fgFaint,
      scaler: scaler,
      center: true,
      middle: true,
    );
    paintChartLabel(
      canvas,
      'M',
      Offset(cx, cy - radius - off),
      Tokens.fgFaint,
      scaler: scaler,
      center: true,
      middle: true,
    );

    // Scatter: newest points brightest. Draw as tiny dots.
    final n = count();
    if (enabled && n > 0) {
      final h = head();
      final dot = Paint()..color = accent;
      for (var i = 0; i < n; i++) {
        // age 0 = newest (just before head), age n-1 = oldest.
        final idx = (h - 1 - i + capacity * 2) % capacity;
        final age = i / n;
        // Mid and side are up to √2 with both channels at full scale.
        final px = cx + (xs[idx] * 0.70710678).clamp(-1.0, 1.0) * radius;
        final py = cy - (ys[idx] * 0.70710678).clamp(-1.0, 1.0) * radius;
        dot.color = accent.withValues(alpha: (1 - age) * 0.5 + 0.05);
        canvas.drawCircle(Offset(px, py), 1.1, dot);
      }
    }

    // Phase-correlation bar.
    final barTop = scopeH + 3;
    final barRect = Rect.fromLTWH(2, barTop, size.width - 4, _bar);
    canvas.drawRRect(
      RRect.fromRectAndRadius(barRect, Radius.circular(barRect.height / 2)),
      Paint()..color = Tokens.surface3,
    );
    // Silence reads as no value, not as a green "good" 1.00.
    final value = enabled ? corr.value : null;
    final c = value ?? 0;
    final mid = barRect.center.dx;
    final half = barRect.width / 2;
    // 0 correlation is dead-centre; +1 (mono) to the right, −1 to the left.
    final fillX = mid + c * half;
    final fillColor = c < -0.1
        ? Tokens.red
        : c < 0.35
        ? Tokens.green
        : Tokens.accent;
    final lo = math.min(mid, fillX);
    final hi = math.max(mid, fillX);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(lo, barRect.top, hi, barRect.bottom),
        Radius.circular(barRect.height / 2),
      ),
      Paint()..color = value != null ? fillColor : Tokens.fgFaint,
    );
    canvas.drawLine(
      Offset(mid, barRect.top),
      Offset(mid, barRect.bottom),
      Paint()
        ..color = Tokens.fgFaint
        ..strokeWidth = 1,
    );
    paintChartLabel(
      canvas,
      '−1',
      Offset(4, barTop + _bar + 2),
      Tokens.fgFaint,
      scaler: scaler,
    );
    final reading = value != null;
    paintChartLabel(
      canvas,
      reading
          ? 'correlation ${c < 0 ? '−' : ''}${c.abs().toStringAsFixed(2)}'
          : enabled
          ? Tokens.noValue
          : 'correlation',
      Offset(mid, barTop + _bar + 2),
      reading ? fillColor : Tokens.fgFaint,
      scaler: scaler,
      center: true,
    );
    paintChartLabel(
      canvas,
      '+1',
      Offset(size.width, barTop + _bar + 2),
      Tokens.fgFaint,
      scaler: scaler,
      end: true,
    );
  }

  @override
  bool shouldRebuildSemantics(_ScopePainter oldDelegate) => false;

  @override
  bool shouldRepaint(_ScopePainter old) =>
      old.enabled != enabled || old.scaler != scaler;
}
