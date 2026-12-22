import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/level_follower.dart';
import '../../../audio/pcm_analysis.dart';
import '../../../audio/spectrum.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../rack_environment.dart';

/// A stage's before and after view: the input spectrum as a faint line,
/// the output spectrum filled over it, and the input and output levels
/// with their difference, the way a plugin's analyzer overlays them.
///
/// It listens to `stream.tap(filter, instance:, side:)` only while
/// [active], which the rack grants to a few open stages, since libmpv
/// taps eight stages at a time.
class StageMeters extends StatefulWidget {
  final AudioFilter filter;
  final int instance;
  final bool active;

  /// Why there is nothing to show while not [active].
  final String idleText;

  const StageMeters({
    super.key,
    required this.filter,
    required this.instance,
    required this.active,
    this.idleText = 'Meters off',
  });

  @override
  State<StageMeters> createState() => _StageMetersState();
}

class _Side {
  SpectrumAnalyzer? analyzer;
  Duration at = Duration.zero;
  Float32List? shown;
  double peakDb = _floor;
  double rmsDb = _floor;
  StreamSubscription<PcmFrame>? sub;

  void reset() {
    shown = null;
    peakDb = _floor;
    rmsDb = _floor;
  }
}

const double _floor = -60;

class _StageMetersState extends State<StageMeters> {
  final _pre = _Side();
  final _post = _Side();
  final _tick = ValueNotifier<int>(0);
  TapSource? _taps;
  SpectrumSettings? _spectrum;
  SpectrumView _view = const SpectrumView();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final env = RackEnvironment.maybeOf(context);
    final view = env?.view ?? const SpectrumView();
    if (env?.taps != _taps || env?.spectrum != _spectrum || view != _view) {
      _view = view;
      _taps = env?.taps;
      _spectrum = env?.spectrum;
      _resubscribe();
    }
  }

  @override
  void didUpdateWidget(StageMeters old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter ||
        old.instance != widget.instance ||
        old.active != widget.active) {
      _resubscribe();
    }
  }

  void _resubscribe() {
    _cancel();
    final taps = _taps;
    if (!widget.active || taps == null) return;
    for (final (side, s) in [(TapSide.pre, _pre), (TapSide.post, _post)]) {
      s.analyzer = _spectrum == null
          ? null
          : SpectrumAnalyzer(_spectrum!, view: _view, points: 512);
      s.sub = taps(widget.filter, widget.instance, side).listen((pcm) {
        _onFrame(s, pcm);
      });
    }
  }

  void _onFrame(_Side s, PcmFrame pcm) {
    if (!mounted) return;
    final peak = amplitudeToDb(framePeak(pcm), floorDb: _floor);
    final rms = amplitudeToDb(frameRms(pcm), floorDb: _floor);
    var dt = (pcm.timestamp - s.at).inMicroseconds / 1e6;
    s.at = pcm.timestamp;
    // A seek or a new track turns the clock back.
    if (dt <= 0 || dt > 1) dt = 0.033;
    // The peak up at once, down as a meter falls; the RMS over 0.1 s.
    s.peakDb = math.max(peak, math.max(s.peakDb - kMeterFall * dt, _floor));
    s.rmsDb = emaTowardsTau(s.rmsDb, rms, dt, 0.115);
    if (s.analyzer?.push(pcm) case final bands?) s.shown = bands;
    _tick.value++;
  }

  void _cancel() {
    for (final s in [_pre, _post]) {
      s.sub?.cancel();
      s.sub = null;
      s.reset();
    }
    _tick.value++;
  }

  @override
  void dispose() {
    _cancel();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Stage meters, before and after',
      value: widget.active ? null : widget.idleText,
      child: Container(
        // At rest one line, a control tall: an empty band took the top of
        // every card.
        height: widget.active
            ? (context.layout.isShort ? 52 : 72)
            : Tokens.controlH,
        decoration: ShapeDecoration(
          color: Tokens.inset,
          shape: Tokens.shape(Tokens.rSm),
        ),
        child: widget.active
            ? RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _MetersPainter(
                    scaler: chartTextScaler(context),
                    _pre,
                    _post,
                    _tick,
                  ),
                ),
              )
            : Center(
                child: ExcludeSemantics(
                  child: Text(widget.idleText, style: Tokens.caption),
                ),
              ),
      ),
    );
  }
}

class _MetersPainter extends CustomPainter {
  final TextScaler scaler;

  final _Side pre;
  final _Side post;
  _MetersPainter(
    this.pre,
    this.post,
    Listenable tick, {
    this.scaler = TextScaler.noScaling,
  }) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final inDb = pre.rmsDb;
    final outDb = post.rmsDb;
    // No signal yet: one line in the middle, as the meters-off state
    // reads, rather than empty readouts crowded in a corner.
    if (inDb <= _floor + 1 && outDb <= _floor + 1) {
      paintChartLabel(
        canvas,
        'no signal',
        size.center(Offset.zero),
        Tokens.fgFaint,
        scaler: scaler,
        center: true,
        middle: true,
      );
      return;
    }
    // The readout column fits its widest line at the reader's size.
    final readoutW =
        chartLabelWidth('OUT  -00.0', scaler: scaler, weight: FontWeight.w700) +
        Tokens.s16;
    final plot = Rect.fromLTRB(6, 6, size.width - readoutW, size.height - 6);
    if (plot.width > 8) {
      _bands(canvas, plot, pre.shown, fill: false);
      _bands(canvas, plot, post.shown, fill: true);
    }
    // Readouts: IN, OUT and the change, three lines centred in the
    // height with equal gaps.
    final x = size.width - readoutW + Tokens.s8;
    final lh = chartLabelHeight(scaler: scaler);
    final gap = math.max(2.0, (size.height - 3 * lh) / 4);
    double row(int i) => gap + i * (lh + gap);
    paintChartLabel(
      canvas,
      'IN  ${_db(inDb)}',
      Offset(x, row(0)),
      Tokens.fgDim,
      scaler: scaler,
    );
    // OUT is the reading that matters: bolder, so it reads apart from
    // IN in light, where the two colours are close.
    paintChartLabel(
      canvas,
      'OUT ${_db(outDb)}',
      Offset(x, row(1)),
      Tokens.accent,
      scaler: scaler,
      weight: FontWeight.w700,
    );
    final delta = outDb - inDb;
    paintChartLabel(
      canvas,
      '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} dB',
      Offset(x, row(2)),
      delta.abs() < 0.5
          ? Tokens.fgDim
          : (delta > 0 ? Tokens.amber : Tokens.green),
      scaler: scaler,
    );
  }

  static String _db(double db) =>
      db <= _floor + 0.5 ? '  -inf' : db.toStringAsFixed(1).padLeft(6);

  void _bands(Canvas canvas, Rect r, Float32List? bands, {required bool fill}) {
    if (bands == null || bands.length < 2) return;
    final n = bands.length;
    final path = Path();
    for (var i = 0; i < n; i++) {
      final x = r.left + r.width * i / (n - 1);
      final y = r.bottom - r.height * bands[i].clamp(0.0, 1.0);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    if (fill) {
      final area = Path.from(path)
        ..lineTo(r.right, r.bottom)
        ..lineTo(r.left, r.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()..color = Tokens.accent.withValues(alpha: 0.18),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Tokens.accent,
      );
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Tokens.fgDim.withValues(alpha: 0.7),
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_MetersPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_MetersPainter old) =>
      old.pre != pre || old.post != post || old.scaler != scaler;
}
