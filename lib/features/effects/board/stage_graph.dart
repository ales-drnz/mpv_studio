import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart' show amplitudeToDb;
import '../../../util/reactive.dart';
import '../band_zone.dart';
import '../rack_catalog.dart';
import '../widgets/equalizer.dart';
import '../widgets/loudness_gauge.dart';
import '../widgets/stereo_scope.dart';
import 'board_eq_graph.dart';
import 'board_gr_history.dart';
import 'board_transfer_graph.dart';
import 'fx_parts.dart' show signed;
import 'stage_levels.dart';
import 'stage_plot.dart';
import 'stage_text.dart';

/// What a stage's display is.
enum StageView {
  /// 18 bands to shape by hand.
  bands,

  /// The level each frequency comes out at.
  response,

  /// What comes out for each level going in.
  transfer,

  /// One period, the repeats, the wave's shape.
  plot,

  /// The stereo picture that comes out.
  stereo,

  /// The loudness against its target.
  loudness,

  /// The spectrum in and out: nothing else to draw.
  spectrum,
}

/// The filters whose work is the stereo picture.
const _stereo = {
  AudioFilter.extrastereo,
  AudioFilter.stereotools,
  AudioFilter.stereowiden,
  AudioFilter.haas,
  AudioFilter.earwax,
  AudioFilter.adecorrelate,
};

/// The display of [e]; null for one the engine has no tap for.
StageView? stageView(AudioEffect e) {
  if (e.filter == null || isMeterStage(e)) return null;
  if (e is SuperequalizerEffect) return StageView.bands;
  if (e is LoudnormEffect) return StageView.loudness;
  if (_stereo.contains(e.filter)) return StageView.stereo;
  if (stageTransfer(e) != null) return StageView.transfer;
  if (stageResponse(e) != null ||
      stageSpan(e) != null ||
      stageNodes(e).isNotEmpty ||
      canAddNodes(e)) {
    return StageView.response;
  }
  if (stagePlot(e) != null) return StageView.plot;
  return StageView.spectrum;
}

/// The gain axis a stage's response opens with.
double stageRange(AudioEffect e) => switch (e) {
  LowpassEffect() ||
  HighpassEffect() ||
  BandpassEffect() ||
  BandrejectEffect() ||
  AsubcutEffect() ||
  AsupercutEffect() ||
  AsuperpassEffect() ||
  AsuperstopEffect() ||
  CrossfeedEffect() ||
  CrystalizerEffect() ||
  AemphasisEffect() ||
  AdynamicequalizerEffect() => 24,
  _ => 12,
};

/// The display of a stage: its curve, its transfer, its oscillator or
/// its spectrum, drawn from the filter's own formulas at the rate the
/// sound has, with its handles to drag and the level going through it.
class StageGraph extends StatelessWidget {
  const StageGraph({
    super.key,
    required this.effect,
    required this.levels,
    required this.spectrum,
    required this.onChange,
    required this.onEnd,
    this.range,
    this.selected = 0,
    this.onSelect,
    this.loudness,
    this.tapInstance = 0,
    this.zone,
  });

  /// The zone of the band listened to alone, if any.
  final BandZone? zone;

  final AudioEffect effect;
  final StageLevels? levels;
  final SpectrumSettings spectrum;
  final void Function(AudioEffect next, {bool live}) onChange;
  final VoidCallback onEnd;

  /// The gain axis, plus and minus; [stageRange] by default.
  final double? range;

  /// The band, point or repeat in hand.
  final int selected;
  final ValueChanged<int>? onSelect;
  final Stream<Loudness>? loudness;
  final int tapInstance;

  @override
  Widget build(BuildContext context) {
    final l = levels;
    Widget? graph() => switch (stageView(effect)) {
      StageView.response || StageView.spectrum => _response(),
      StageView.transfer => _transfer(),
      StageView.plot => _plot(),
      _ => null,
    };
    switch (stageView(effect)) {
      case null:
        return const SizedBox.shrink();
      case StageView.bands:
        return _bands(effect as SuperequalizerEffect);
      case StageView.stereo:
        return StereoScope(
          enabled: effect.enabled,
          filter: effect.filter,
          instance: tapInstance,
        );
      case StageView.loudness:
        final n = effect as LoudnormEffect;
        return Live<Loudness?>(
          stream: loudness ?? const Stream.empty(),
          initial: null,
          builder: (context, reading) => LoudnessGauge(
            reading: reading,
            target: n.i,
            range: n.lra,
            truePeak: n.tp,
            enabled: n.enabled,
          ),
        );
      default:
        return l == null
            ? graph()!
            : ListenableBuilder(
                // A response changes with the rate; its spectra repaint on
                // their own.
                listenable: switch (stageView(effect)) {
                  StageView.response || StageView.spectrum => l.format,
                  _ => l,
                },
                builder: (context, _) => graph()!,
              );
    }
  }

  void _edit(AudioEffect next) => onChange(next, live: true);

  void _once(AudioEffect next) {
    onChange(next);
    onEnd();
  }

  Widget _bands(SuperequalizerEffect eq) => Equalizer(
    bandsDb: {
      for (final b in kEqBands) b.key: eqLinearToDb(eq.params[b.key] ?? 1.0),
    },
    rate: levels?.rate ?? kCurveRate,
    enabled: eq.enabled,
    onChanged: (key, db) {
      final params = Map<String, double>.from(eq.params);
      if (db.abs() < 0.05) {
        params.remove(key);
      } else {
        params[key] = eqDbToLinear(db);
      }
      _edit(eq.copyWith(params: params));
    },
    onChangeEnd: onEnd,
  );

  Widget _response() {
    final l = levels;
    final e = effect;
    final fs = l?.rate ?? kCurveRate;
    final nodes = stageNodes(e);
    final flat = canAddNodes(e) ? (double _) => 0.0 : null;
    final adds = canAddNodes(e);
    final response = stageResponse(e, fs: fs) ?? flat;
    final held = nodes.isEmpty ? 0 : selected.clamp(0, nodes.length - 1);
    return Semantics(
      container: true,
      label: response == null && nodes.isEmpty
          ? 'Spectrum in and out'
          : 'Frequency response',
      value: nodes.isEmpty
          ? null
          : [
              if (nodes[held].db case final g?) '${signed(g, 1)} dB',
              hz(nodes[held].hz),
            ].join(' at '),
      child: BoardEqGraph(
        response: response,
        second: stageSecond(e, fs: fs)?.db,
        span: stageSpan(e, fs: fs),
        dbRange: range ?? stageRange(e),
        nodes: nodes,
        selected: held,
        enabled: e.enabled,
        levels: l,
        spectrum: spectrum,
        zone: zone,
        onSelect: onSelect,
        onNode: nodes.isEmpty && !adds
            ? null
            : (i, f, g) => _edit(nodes[i].move(f, g)),
        onNodeEnd: onEnd,
        onWheel: (i, turn) {
          final widen = nodes[i].widen;
          if (widen != null) _once(widen(turn));
        },
        onAdd: !adds
            ? null
            : (f, g) {
                final next = withNode(e, f, g, channels: l?.channels ?? 2);
                _once(next);
                // The new one in hand: the last band, or where its
                // frequency puts a point.
                onSelect?.call(
                  stageNodes(
                    next,
                  ).lastIndexWhere((n) => (n.hz - f.roundToDouble()).abs() < 1),
                );
              },
        onRemove: !adds ? null : (i) => _once(withoutNode(e, i)),
      ),
    );
  }

  Widget _transfer() {
    final l = levels;
    final e = effect;
    final t = stageTransfer(e, item: selected);
    if (t == null) return const SizedBox.shrink();
    final points = canAddPoints(e);
    final graph = Semantics(
      container: true,
      label: 'Transfer curve',
      value: points
          ? null
          : [for (final h in t.handles) '${h.name} ${h.label}'].join(', '),
      child: BoardTransferGraph(
        transfer: t,
        input: e.enabled && e is! McompandEffect ? l?.detected : null,
        enabled: e.enabled,
        selected: selected,
        onSelect: points ? onSelect : null,
        onHandle: t.handles.isEmpty
            ? null
            : (i, x, y) => _edit(t.handles[i].move(x, y)),
        onEnd: onEnd,
        onKnee: t.widenKnee == null
            ? null
            : (turn) => _once(t.widenKnee!(turn)),
        onAdd: !points
            ? null
            : (x, y) {
                final next = withPoint(e, x, y);
                _once(next);
                onSelect?.call(
                  (stageTransfer(next)?.handles ?? const []).indexWhere(
                    (h) => (h.x - x).abs() < 0.06,
                  ),
                );
              },
        onRemove: !points
            ? null
            : (i) {
                final next = withoutPoint(e, i);
                if (next != e) _once(next);
              },
      ),
    );
    if (e is! AlimiterEffect) return graph;
    // A limiter's curve says little: what it did in the last seconds,
    // beside it where there is room.
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < 460
          ? graph
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Expanded(flex: 4, child: graph),
                Expanded(
                  flex: 5,
                  child: ExcludeSemantics(
                    child: BoardGrHistory(
                      history: l?.history ?? const [],
                      length: StageLevels.historyLength,
                      ceiling:
                          amplitudeToDb(e.limit) - amplitudeToDb(e.levelIn),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _plot() {
    final p = stagePlot(effect)!;
    // The sound itself is the first tap and has no item of its own.
    final held = p.taps.isEmpty
        ? 0
        : (selected + 1).clamp(1, p.taps.length - 1);
    return Semantics(
      container: true,
      label: p.taps.isNotEmpty
          ? 'Repeats over time'
          : p.unity
          ? 'Shape of the wave'
          : 'One turn of the oscillator',
      child: BoardPlot(
        plot: p,
        enabled: effect.enabled,
        selected: held,
        onSelect: (i) {
          if (i > 0) onSelect?.call(i - 1);
        },
        onTap: (i, at, level) {
          final move = p.taps[i].move;
          if (move != null) _edit(move(at, level));
        },
        onEnd: onEnd,
        onAdd: (at, level) {
          _once(p.add!(at, level));
          onSelect?.call(p.taps.length - 1);
        },
        onRemove: (i) {
          final next = p.remove!(i);
          if (next != effect) _once(next);
        },
      ),
    );
  }
}
