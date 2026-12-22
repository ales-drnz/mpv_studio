import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart';
import '../../../ui/chart_text.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../util/reactive.dart';
import '../playback_scope.dart';
import 'spectrum_levels.dart';

/// Flat real-time spectrum drawn as a line (not bars). One
/// continuous accent line over a faint fill, from [SpectrumFeed].
///
/// The curve runs edge to edge and its baseline sits on the bottom edge,
/// so the Playback page lays it full bleed, out to the edges of the page:
/// silent, the line rests whole on the edge, and the fill under it meets
/// the edge. When there is room it names itself, marks 100 Hz, 1 kHz and
/// 10 kHz along its foot, and offers its settings; [inset] keeps those
/// inside the page when the curve bleeds past it. Paused, it dims.
class SpectrumCurve extends StatefulWidget {
  /// Fixed height, or null to fill the parent (e.g. inside an [Expanded]).
  final double? height;

  /// How far past the page the curve bleeds on each side.
  final double inset;
  const SpectrumCurve({super.key, this.height, this.inset = 0});

  /// The least height that shows the title, the marks and the settings.
  static const double labelledHeight = 96;

  /// The marks along the foot, in Hz.
  static const List<double> marks = [100, 1000, 10000];

  @override
  State<SpectrumCurve> createState() => _SpectrumCurveState();
}

class _SpectrumCurveState extends State<SpectrumCurve> {
  double get inset => widget.inset;
  double? get height => widget.height;

  @override
  Widget build(BuildContext context) {
    final player = PlaybackScope.of(context).player;
    final scaler = chartTextScaler(context);
    final curve = SpectrumFeed(
      builder: (context, spec, view, levels) => Semantics(
        image: true,
        label:
            'Output spectrum, ${spectrumHz(spec.bandLowHz)} to '
            '${spectrumHz(spec.bandHighHz)}',
        excludeSemantics: true,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _CurvePainter(
              levels,
              Tokens.palette,
              low: spec.bandLowHz,
              high: spec.bandHighHz,
              inset: inset,
              scaler: scaler,
            ),
          ),
        ),
      ),
    );
    final paint = Stack(
      children: [
        Positioned.fill(
          child: Live<bool>(
            stream: player.stream.playWhenReady,
            initial: player.state.playback.playWhenReady,
            builder: (context, playing) => AnimatedOpacity(
              opacity: playing ? 1 : 0.4,
              duration: Tokens.motion(context, Tokens.motionMedium),
              child: curve,
            ),
          ),
        ),
        Positioned.fill(
          child: _ShowFrom(
            height: SpectrumCurve.labelledHeight,
            child: Padding(
              padding: EdgeInsets.only(
                left: inset + Tokens.s16,
                right: inset + Tokens.s8,
                top: Tokens.s8,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Output spectrum',
                        style: Tokens.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _SettingsButton(player: player),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (height == null) return SizedBox.expand(child: paint);
    return SizedBox(height: height, width: double.infinity, child: paint);
  }
}

/// Where [frequency] falls across a curve [width] wide: [bands] log-spaced
/// bands from [low] to [high], band i drawn at i / (bands - 1) of the
/// width and centred on its geometric edges.
double spectrumMarkX(
  double frequency, {
  required double low,
  required double high,
  required int bands,
  required double width,
}) {
  final t = math.log(frequency / low) / math.log(high / low);
  if (bands < 2) return t * width;
  return (bands * t - 0.5) / (bands - 1) * width;
}

/// The spectrum's look, in a popover beside the spectrum: how fast the
/// bands rise and fall, and the dB range they span. The window, the FFT
/// size and the band count stay in Settings.
class _SettingsButton extends StatefulWidget {
  const _SettingsButton({required this.player});

  final PlayerApi player;

  @override
  State<_SettingsButton> createState() => _SettingsButtonState();
}

class _SettingsButtonState extends State<_SettingsButton> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return StudioPopover(
      controller: _popover,
      preferAbove: true,
      maxWidth: 400,
      semanticLabel: 'Spectrum settings',
      builder: (_) => SpectrumSettingsPanel(
        player: player,
        view: PlaybackScope.of(context).spectrumView,
      ),
      child: ListenableBuilder(
        listenable: _popover,
        builder: (context, _) => RoundIconButton(
          icon: Icons.tune_rounded,
          tooltip: 'Spectrum settings',
          size: Tokens.iconMd,
          selected: _popover.isOpen,
          onTap: _popover.toggle,
        ),
      ),
    );
  }
}

/// The spectrum's rise, fall, floor and ceiling.
class SpectrumSettingsPanel extends StatelessWidget {
  const SpectrumSettingsPanel({super.key, required this.player, this.view});

  final PlayerApi player;

  /// The channels and the detail, where the app keeps them.
  final ValueNotifier<SpectrumView>? view;

  @override
  Widget build(BuildContext context) => Live<SpectrumSettings>(
    stream: player.stream.spectrum,
    initial: player.state.settings.spectrum,
    builder: (context, spec) {
      String db(double v) => '${v.round()} dB';
      String share(double v) => v.toStringAsFixed(2);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (view case final view?)
            ValueListenableBuilder(
              valueListenable: view,
              builder: (context, v, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SettingTile(
                    title: 'Channels',
                    description: 'All shows the loudest at each frequency',
                    below: SegmentedControl<SpectrumChannels>(
                      selected: v.channels,
                      onSelect: (c) => view.value = v.copyWith(channels: c),
                      options: [
                        for (final c in SpectrumChannels.values)
                          SegmentOption(c, c.label),
                      ],
                    ),
                  ),
                  SettingTile(
                    title: 'Detail',
                    description: 'Every point, or fractions of an octave',
                    below: SegmentedControl<SpectrumDetail>(
                      selected: v.detail,
                      onSelect: (d) => view.value = v.copyWith(detail: d),
                      options: [
                        for (final d in SpectrumDetail.values)
                          SegmentOption(d, d.label),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SliderRow(
            label: 'Rise',
            description: 'How fast a band climbs to a louder value',
            value: spec.attackSmoothing,
            min: 0.05,
            max: 1,
            format: share,
            resetTo: const SpectrumSettings().attackSmoothing,
            onChanged: (v) =>
                player.setSpectrum(spec.copyWith(attackSmoothing: v)),
          ),
          SliderRow(
            label: 'Fall',
            description: 'How fast it sinks back; low leaves an afterglow',
            value: spec.releaseSmoothing,
            min: 0.02,
            max: 1,
            format: share,
            resetTo: const SpectrumSettings().releaseSmoothing,
            onChanged: (v) =>
                player.setSpectrum(spec.copyWith(releaseSmoothing: v)),
          ),
          SliderRow(
            label: 'Floor',
            description: 'The level drawn as silence',
            value: spec.minDb,
            min: -120,
            // A range set elsewhere (the Console) can leave no room:
            // the track always keeps one.
            max: math.max(spec.maxDb - 10, -119),
            step: 1,
            format: db,
            resetTo: kSpectrumFloorDb,
            onChanged: (v) => player.setSpectrum(spec.copyWith(minDb: v)),
          ),
          SliderRow(
            label: 'Ceiling',
            description: 'The level drawn at the top',
            value: spec.maxDb,
            min: math.min(spec.minDb + 10, -1),
            max: 0,
            step: 1,
            format: db,
            resetTo: kSpectrumCeilingDb,
            onChanged: (v) => player.setSpectrum(spec.copyWith(maxDb: v)),
          ),
        ],
      );
    },
  );
}

class _CurvePainter extends CustomPainter {
  final SpectrumLevels levels;
  final Palette palette;
  final double low;
  final double high;
  final double inset;
  final TextScaler scaler;
  _CurvePainter(
    this.levels,
    this.palette, {
    required this.low,
    required this.high,
    required this.inset,
    required this.scaler,
  }) : super(repaint: levels);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final b = levels.bands;
    final n = b?.length ?? 0;

    // Baseline always drawn so the visualizer reads even when silent: a
    // hairline lying on the bottom edge.
    final baseline = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, h - 0.5), Offset(w, h - 0.5), baseline);

    // The frequency marks: a short tick and its label just above the
    // foot, where the bands are log-spaced from [low] to [high].
    if (h >= SpectrumCurve.labelledHeight && high > low && low > 0) {
      final tick = Paint()
        ..color = palette.lineRef
        ..strokeWidth = 1;
      final labelH = chartLabelHeight(scaler: scaler);
      for (final f in SpectrumCurve.marks) {
        if (f <= low || f >= high) continue;
        final x = spectrumMarkX(
          f,
          low: low,
          high: high,
          bands: b?.length ?? 1024,
          width: w,
        );
        if (x < inset + Tokens.s16 || x > w - inset - Tokens.s16) continue;
        canvas.drawLine(Offset(x, h - Tokens.s8), Offset(x, h), tick);
        paintChartLabel(
          canvas,
          f >= 1000 ? '${(f / 1000).round()}k' : '${f.round()}',
          Offset(x, h - Tokens.s8 - labelH - Tokens.s4),
          palette.fgFaint,
          scaler: scaler,
          center: true,
        );
      }
    }

    if (b == null || n < 2) return;

    // Silence puts the 2 px line whole on the bottom edge, its centre
    // one pixel above it; full scale keeps it whole under the top.
    double yOf(int i) => h - 1 - b[i].clamp(0.0, 1.0) * (h - 2);
    double xOf(int i) => n == 1 ? w / 2 : (i / (n - 1)) * w;

    final top = Path()..moveTo(xOf(0), yOf(0));
    for (var i = 1; i < n; i++) {
      // Straight between the bands: a curve would shave their peaks.
      top.lineTo(xOf(i), yOf(i));
    }

    final fill = Path.from(top)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(fill, Paint()..color = palette.accentWash);

    canvas.drawPath(
      top,
      Paint()
        ..color = palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.levels != levels ||
      old.palette != palette ||
      old.low != low ||
      old.high != high ||
      old.inset != inset ||
      old.scaler != scaler;

  @override
  bool shouldRebuildSemantics(_CurvePainter oldDelegate) => false;
}

/// Shows [child] only when it gets at least [height]; in a shorter slot
/// (the spectrum strip under a phone's transport) it takes no room,
/// paints nothing and keeps the keyboard out of it. Reports no intrinsic
/// size, so the slot is sized by the curve, not by what sits on it.
class _ShowFrom extends StatefulWidget {
  const _ShowFrom({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  State<_ShowFrom> createState() => _ShowFromState();
}

class _ShowFromState extends State<_ShowFrom> {
  /// Whether the last layout showed the child; it decides focus on the
  /// next frame (a layout cannot rebuild).
  bool _shown = false;

  void _onShown(bool shown) {
    if (mounted && shown != _shown) setState(() => _shown = shown);
  }

  @override
  Widget build(BuildContext context) => _ShowFromBox(
    height: widget.height,
    onShown: _onShown,
    child: ExcludeFocus(excluding: !_shown, child: widget.child),
  );
}

class _ShowFromBox extends SingleChildRenderObjectWidget {
  const _ShowFromBox({
    required this.height,
    required this.onShown,
    super.child,
  });

  final double height;
  final ValueChanged<bool> onShown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShowFrom(height, onShown);

  @override
  void updateRenderObject(BuildContext context, _RenderShowFrom renderObject) {
    renderObject
      ..height = height
      ..onShown = onShown;
  }
}

class _RenderShowFrom extends RenderProxyBox {
  _RenderShowFrom(this._height, this.onShown);

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  ValueChanged<bool> onShown;
  bool _shown = false;
  bool? _reported;
  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;
  @override
  double computeMinIntrinsicHeight(double width) => 0;
  @override
  double computeMaxIntrinsicHeight(double width) => 0;

  @override
  void performLayout() {
    _shown = constraints.maxHeight >= _height;
    if (_reported != _shown) {
      final shown = _reported = _shown;
      SchedulerBinding.instance.addPostFrameCallback((_) => onShown(shown));
    }
    final child = this.child;
    if (child != null) child.layout(constraints, parentUsesSize: true);
    size = _shown && child != null ? child.size : constraints.smallest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown) super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown && super.hitTestChildren(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_shown) super.visitChildrenForSemantics(visitor);
  }
}
