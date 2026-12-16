import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../widgets/featured_editors.dart';
import '../widgets/impulse_editors.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_text.dart';

/// A preset of a stage: a name and the stage it makes.
typedef StagePreset = ({String name, AudioEffect Function(AudioEffect) apply});

/// The presets the board offers for a stage of [filter]: the filter's
/// own (for the advanced filters), then the tone shapes.
List<StagePreset> stagePresetsOf(AudioEffect e) {
  final d = descriptorOf(e.filter);
  return [
    ...switch (e) {
      BassEffect() => [
        (name: 'Warm lift', apply: _bass(3, 120)),
        (name: 'Deep', apply: _bass(6, 60)),
        (name: 'Thin out', apply: _bass(-4, 150)),
      ],
      AcompressorEffect() => [
        (name: 'Gentle glue', apply: _comp(-18, 2, 20, 250)),
        (name: 'Vocal level', apply: _comp(-24, 3, 10, 150)),
        (name: 'Peak catcher', apply: _comp(-10, 8, 1, 80)),
      ],
      TrebleEffect() => [
        (name: 'Air', apply: _treble(3, 10000)),
        (name: 'Presence', apply: _treble(2, 5000)),
        (name: 'Soften', apply: _treble(-3, 6000)),
      ],
      _ => const <StagePreset>[],
    },
    for (final p in d?.presets ?? const <FilterPreset>[])
      (
        name: p.name,
        apply: (AudioEffect from) {
          var e = from;
          for (final s in d!.params.whereType<StringParam>()) {
            final v = p.values[s.name];
            if (v != null) e = s.set(e, v);
          }
          return e;
        },
      ),
  ];
}

AudioEffect Function(AudioEffect) _bass(double gain, double f) =>
    (e) => (e as BassEffect).copyWith(gain: gain, frequency: f);

AudioEffect Function(AudioEffect) _comp(
  double thresholdDb,
  double ratio,
  double attack,
  double release,
) =>
    (e) => (e as AcompressorEffect).copyWith(
      threshold: math.pow(10, thresholdDb / 20).toDouble(),
      ratio: ratio,
      attack: attack,
      release: release,
      makeup: 1,
    );

AudioEffect Function(AudioEffect) _treble(double gain, double f) =>
    (e) => (e as TrebleEffect).copyWith(gain: gain, frequency: f);

/// The stage being edited, at the board's middle: its header (badge,
/// title, wire name and place; the preset with its "changed" dot, A/B,
/// power, more), the display (the curve with its node for a tone stage,
/// the stage's own graphic otherwise, the IN and OUT bars at its edge),
/// the legend and the display's range, the first six parameters as
/// cells and the rest under "Advanced".
class StageInspector extends StatefulWidget {
  const StageInspector({
    super.key,
    required this.effect,
    required this.index,
    required this.count,
    required this.levels,
    required this.spectrum,
    required this.onChange,
    required this.onEnd,
    required this.onPower,
    required this.onMenu,
    required this.preset,
    required this.onPreset,
    required this.slot,
    required this.onSlot,
    this.loudness,
    this.tapInstance = 0,
    this.onError,
    this.phone = false,
    this.previous,
    this.next,
  });

  /// The phone's page, as the design board draws it: no header (the page
  /// holds it, still while the stages swipe), the display the width with
  /// its bars under it, the neighbours, the parameters two a row.
  final bool phone;

  /// The stages either side on the phone ("01 Bass"), and the way there.
  final (String, VoidCallback)? previous, next;

  final AudioEffect effect;

  /// Its place among the stages, from 1, and how many there are.
  final int index, count;
  final StageLevels? levels;
  final SpectrumSettings spectrum;
  final void Function(AudioEffect next, {bool live}) onChange;
  final VoidCallback onEnd;
  final VoidCallback onPower;
  final void Function(Offset at) onMenu;

  /// The preset the stage came from, if any.
  final String? preset;
  final ValueChanged<StagePreset> onPreset;

  /// A or B, and the switch between them.
  final int slot;
  final ValueChanged<int> onSlot;
  final Stream<Loudness>? loudness;
  final int tapInstance;

  /// Says what went wrong with a change that could not be made (a
  /// response file that cannot be read).
  final ValueChanged<String>? onError;

  @override
  State<StageInspector> createState() => _StageInspectorState();
}

class _StageInspectorState extends State<StageInspector> {
  double _range = 12;
  bool _advanced = false;

  /// The cell whose value is being typed.
  String? _editing;

  AudioEffect get e => widget.effect;

  /// The editor of a convolution or headphone stage, else `null`.
  Widget? _impulse() => impulseEditorOf(
    e,
    onChange: widget.onChange,
    onEnd: widget.onEnd,
    onError: widget.onError ?? (_) {},
  );

  @override
  Widget build(BuildContext context) {
    final d = descriptorOf(e.filter);
    final (main, rest) = d == null
        ? (const <ParamSpec>[], const <ParamSpec>[])
        : boardParams(d, phone: widget.phone);
    if (widget.phone) return _phonePage(main, rest);
    final impulse = _impulse();
    if (impulse != null) {
      // The card's right 16 is the scroll view's, where its bar runs.
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 0, 16),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(right: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_header(), const SizedBox(height: 10), impulse],
          ),
        ),
      );
    }
    final display = _display();
    // The card's right 16 is the scroll view's, where its bar runs; the
    // layouts that do not scroll keep it.
    const right = EdgeInsets.only(right: 16);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 0, 16),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final below = <Widget>[
            if (display != null && (_isTone || e is AcompressorEffect)) ...[
              const SizedBox(height: 10),
              _tools(),
            ],
            if (main.isNotEmpty) ...[const SizedBox(height: 10), _grid(main)],
            if (rest.isNotEmpty) ...[
              const SizedBox(height: 10),
              _advancedRow(rest),
              if (_advanced) ...[const SizedBox(height: 10), _grid(rest)],
            ],
          ];
          final head = _header();
          // A stage with nothing to set or draw (earwax): a note in the
          // middle of the panel, not a bare header over a blank.
          if (display == null && main.isEmpty && rest.isEmpty) {
            return Padding(
              padding: right,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  Expanded(
                    child: Center(
                      child: Text(
                        _nothingToSet,
                        textAlign: TextAlign.center,
                        style: Tokens.body.copyWith(color: Tokens.fgDim),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          // With "Advanced" open the page scrolls, the display a fixed
          // height; closed, the display takes what is left.
          if (_advanced || display == null) {
            return SingleChildScrollView(
              padding: right,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  if (display != null) ...[
                    const SizedBox(height: 10),
                    SizedBox(height: 260, child: display),
                  ],
                  ...below,
                ],
              ),
            );
          }
          return Padding(
            padding: right,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                head,
                const SizedBox(height: 10),
                Expanded(child: display),
                ...below,
              ],
            ),
          );
        },
      ),
    );
  }

  bool get _isTone => e is BassEffect || e is TrebleEffect;

  /// What a stage with no settings says in place of its controls.
  static const _nothingToSet = 'This stage has no settings: it runs as it is.';

  Widget _phonePage(List<ParamSpec> main, List<ParamSpec> rest) {
    final display = _phoneDisplay();
    final impulse = _impulse();
    final link = Tokens.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      color: Tokens.fgDim,
    );
    Widget neighbour((String, VoidCallback)? n, {required bool before}) {
      if (n == null) return const SizedBox.shrink();
      final (name, go) = n;
      return Semantics(
        button: true,
        label: before ? 'Previous stage: $name' : 'Next stage: $name',
        excludeSemantics: true,
        onTap: go,
        child: InkWell(
          onTap: go,
          customBorder: Tokens.pill,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                if (before)
                  GlyphIcon(Glyphs.fxLeft, size: 16, color: Tokens.fgDim),
                Text(name, style: link),
                if (!before)
                  GlyphIcon(Glyphs.fxRight, size: 16, color: Tokens.fgDim),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, PageEnd.of(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          ?display,
          if (widget.previous != null || widget.next != null)
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  neighbour(widget.previous, before: true),
                  const Spacer(),
                  ExcludeSemantics(child: Text('swipe', style: fxCap())),
                  const Spacer(),
                  neighbour(widget.next, before: false),
                ],
              ),
            ),
          ?impulse,
          if (display == null &&
              impulse == null &&
              main.isEmpty &&
              rest.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Tokens.s24),
              child: Text(
                _nothingToSet,
                textAlign: TextAlign.center,
                style: Tokens.body.copyWith(color: Tokens.fgDim),
              ),
            ),
          if (main.isNotEmpty) _grid(main, columns: 2, height: 72),
          if (rest.isNotEmpty) ...[
            _advancedRow(rest),
            if (_advanced) _grid(rest, columns: 2, height: 72),
          ],
        ],
      ),
    );
  }

  /// The phone's display: the stage's graphic the width, then its gain
  /// reduction (a compressor) or input, and its output, as bars.
  Widget? _phoneDisplay() {
    final Widget graphic;
    final l = widget.levels;
    switch (e) {
      case BassEffect b:
        graphic = _toneGraph(
          b.frequency,
          b.gain,
          (f, g) => b.copyWith(frequency: f, gain: g),
          (w) => b.copyWith(width: (b.width + w * 0.05).clamp(0.1, 10.0)),
          b.enabled,
        );
      case TrebleEffect t:
        graphic = _toneGraph(
          t.frequency,
          t.gain,
          (f, g) => t.copyWith(frequency: f, gain: g),
          (w) => t.copyWith(width: (t.width + w * 0.05).clamp(0.1, 10.0)),
          t.enabled,
        );
      case AcompressorEffect c:
        graphic = _compGraph(c);
      default:
        final featured = FeaturedEditor.of(
          e,
          onChange: widget.onChange,
          onEnd: widget.onEnd,
          tapInstance: widget.tapInstance,
          live: l != null,
          loudness: widget.loudness,
        );
        if (featured == null) return null;
        graphic = Center(child: featured.graphic);
    }
    Widget bar(String label, double fill, String value, Color color) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 6, 0),
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              label,
              style: Tokens.label.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: Tokens.fgFaint,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 8,
              alignment: Alignment.centerLeft,
              decoration: ShapeDecoration(
                color: Tokens.surface4,
                shape: Tokens.shape(4),
              ),
              child: FractionallySizedBox(
                widthFactor: fill.clamp(0.0, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color,
                    shape: Tokens.shape(4),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 60,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              textAlign: TextAlign.end,
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: color == Tokens.amber ? Tokens.amber : Tokens.fgDim,
              ),
            ),
          ),
        ],
      ),
    );
    String db(double? v) => v == null || v <= SideLevels.floor
        ? Tokens.noValue
        : '${signed(v, 1, plus: false)} dB';
    Widget bars() {
      final first = switch (e) {
        AcompressorEffect c => () {
          final gr = gainReduction(l, makeupDb: makeupDb(c));
          return bar('GR', -(gr ?? 0) / 12, db(gr), Tokens.amber);
        }(),
        _ => bar(
          'IN',
          ((l?.pre.level ?? SideLevels.floor) + 60) / 60,
          db(l?.pre.level),
          Tokens.fg.withValues(alpha: 0.85),
        ),
      };
      return ExcludeSemantics(
        child: Column(
          spacing: 10,
          children: [
            first,
            bar(
              'OUT',
              ((l?.post.level ?? SideLevels.floor) + 60) / 60,
              db(l?.post.level),
              Tokens.fg.withValues(alpha: 0.85),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(0, 6, 6, 10),
      decoration: ShapeDecoration(
        color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          SizedBox(height: 200, child: graphic),
          if (l == null)
            bars()
          else
            ListenableBuilder(listenable: l, builder: (context, _) => bars()),
        ],
      ),
    );
  }

  Widget _header() {
    final d = descriptorOf(e.filter);
    final title = stageTitle(e);
    final kind = (kFeaturedSubtitles[e.filter] ?? d?.category ?? '')
        .toLowerCase();
    final sub = [
      d?.wire ?? e.filterName,
      if (kind.isNotEmpty && _isTone) kind,
      '${widget.index.toString().padLeft(2, '0')} / '
          '${widget.count.toString().padLeft(2, '0')}',
    ];
    final presets = stagePresetsOf(e);
    final on = e.enabled;
    return SizedBox(
      height: 44,
      child: Row(
        spacing: 10,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: ShapeDecoration(
              color: Tokens.tonal,
              shape: Tokens.shape(Tokens.rSm),
            ),
            alignment: Alignment.center,
            child: GlyphIcon(stageGlyph(e), size: 22, color: Tokens.onTonal),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.heading.copyWith(height: 1.35),
                  ),
                ),
                const SizedBox(height: 2),
                MetaLine(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.numeric.copyWith(
                    fontSize: 11,
                    color: Tokens.fgFaint,
                  ),
                ),
              ],
            ),
          ),
          if (presets.isNotEmpty)
            StagePresetButton(
              presets: presets,
              effect: e,
              from: widget.preset,
              onPick: widget.onPreset,
            ),
          AbSwitch(slot: widget.slot, onSlot: widget.onSlot),
          FxIconButton(
            glyph: Glyphs.power,
            tooltip: on ? 'Switch $title off' : 'Switch $title on',
            selected: on,
            size: 32,
            iconSize: 18,
            fill: on ? Tokens.accent : Tokens.tonal,
            color: on ? Tokens.onAccent : Tokens.onTonal,
            onTap: widget.onPower,
          ),
          Builder(
            builder: (context) => FxIconButton(
              glyph: Glyphs.moreV,
              tooltip: 'More for $title',
              size: 32,
              onTap: () {
                final box = context.findRenderObject() as RenderBox?;
                widget.onMenu(
                  box?.localToGlobal(box.size.center(Offset.zero)) ??
                      Offset.zero,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// The display: the stage's graphic and the IN and OUT bars.
  Widget? _display() {
    final Widget graphic;
    final l = widget.levels;
    switch (e) {
      case BassEffect b:
        graphic = _toneGraph(
          b.frequency,
          b.gain,
          (f, g) => b.copyWith(frequency: f, gain: g),
          (w) => b.copyWith(width: (b.width + w * 0.05).clamp(0.1, 10.0)),
          b.enabled,
        );
      case TrebleEffect t:
        graphic = _toneGraph(
          t.frequency,
          t.gain,
          (f, g) => t.copyWith(frequency: f, gain: g),
          (w) => t.copyWith(width: (t.width + w * 0.05).clamp(0.1, 10.0)),
          t.enabled,
        );
      case AcompressorEffect c:
        graphic = _compGraph(c);
      default:
        final featured = FeaturedEditor.of(
          e,
          onChange: widget.onChange,
          onEnd: widget.onEnd,
          tapInstance: widget.tapInstance,
          live: l != null,
          loudness: widget.loudness,
        );
        if (featured == null) return null;
        graphic = Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Center(child: featured.graphic),
        );
    }
    Widget bars(String label, SideLevels? side) => Column(
      spacing: 4,
      children: [
        Expanded(
          child: BoardVMeter(
            levels: [side?.left ?? -60, side?.right ?? -60],
            peaks: side == null ? null : [side.holdLeft, side.holdRight],
            labels: false,
            barWidth: 5,
            gap: 2,
          ),
        ),
        Text(
          label,
          style: Tokens.label.copyWith(
            fontSize: 9.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: Tokens.fgFaint,
          ),
        ),
      ],
    );
    final comp = e is AcompressorEffect;
    Widget meters() => Padding(
      padding: EdgeInsets.only(top: comp ? 12 : 6),
      child: Row(
        spacing: comp ? 12 : 8,
        children: [
          if (e case final AcompressorEffect c)
            Padding(
              padding: EdgeInsets.zero,
              child: Column(
                spacing: 4,
                children: [
                  Expanded(
                    child: BoardGrMeter(
                      reduction: gainReduction(l, makeupDb: makeupDb(c)) ?? 0,
                      hold: l == null
                          ? null
                          : math.min(0, l.drop - makeupDb(c)),
                    ),
                  ),
                  Text(
                    'GR',
                    style: Tokens.label.copyWith(
                      fontSize: 9.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                      color: Tokens.fgFaint,
                    ),
                  ),
                ],
              ),
            ),
          bars('IN', l?.pre),
          bars('OUT', l?.post),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 6),
      decoration: ShapeDecoration(
        color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Expanded(child: graphic),
          ExcludeSemantics(
            child: l == null
                ? meters()
                : ListenableBuilder(
                    listenable: l,
                    builder: (context, _) => meters(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toneGraph(
    double f,
    double g,
    AudioEffect Function(double f, double g) set,
    AudioEffect Function(int wheel) widen,
    bool enabled,
  ) {
    final l = widget.levels;
    final d = descriptorOf(e.filter)!;
    final fp = d.params.whereType<DoubleParam>().firstWhere(
      (p) => p.name == 'frequency',
    );
    final gp = d.params.whereType<DoubleParam>().firstWhere(
      (p) => p.name == 'gain',
    );
    Widget graph() => Semantics(
      container: true,
      label: 'Frequency response',
      value: '${signed(g, 1)} dB at ${hz(f)}',
      child: BoardEqGraph(
        response: stageResponse(e.enabled ? e : withEnabled(e, true))!,
        dbRange: _range,
        node: (f, g),
        enabled: enabled,
        pre: l?.pre.bands,
        post: l?.post.bands,
        spectrum: widget.spectrum,
        onNode: (nf, ng) {
          widget.onChange(
            set(
              nf.clamp(fp.min, fp.max).roundToDouble(),
              ((ng * 10).round() / 10).clamp(gp.min, gp.max),
            ),
            live: true,
          );
        },
        onNodeEnd: widget.onEnd,
        onWheel: (w) {
          widget.onChange(widen(w));
          widget.onEnd();
        },
      ),
    );
    return l == null
        ? graph()
        : ListenableBuilder(listenable: l, builder: (context, _) => graph());
  }

  Widget _compGraph(AcompressorEffect c) {
    final l = widget.levels;
    double db(double v) => 20 * math.log(v) / math.ln10;
    double lin(double v) => math.pow(10, v / 20).toDouble();
    Widget graph() => Semantics(
      label: 'Transfer curve',
      value:
          '${signed(db(c.threshold), 1, plus: false)} dB threshold, '
          '${c.ratio.toStringAsFixed(1)} to 1',
      child: BoardCompGraph(
        threshold: db(c.threshold),
        ratio: c.ratio,
        knee: db(c.knee),
        makeup: makeupDb(c),
        input: c.enabled ? l?.pre.level : null,
        enabled: c.enabled,
        onThreshold: (t) => widget.onChange(
          c.copyWith(
            threshold: lin((t * 10).round() / 10).clamp(
              AcompressorEffect.thresholdMin,
              AcompressorEffect.thresholdMax,
            ),
          ),
          live: true,
        ),
        onRatio: (r) => widget.onChange(
          c.copyWith(ratio: (r * 10).round() / 10),
          live: true,
        ),
        onKnee: (w) {
          widget.onChange(
            c.copyWith(
              knee: lin(
                db(c.knee) + w * 0.5,
              ).clamp(AcompressorEffect.kneeMin, AcompressorEffect.kneeMax),
            ),
          );
          widget.onEnd();
        },
        onEnd: widget.onEnd,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(left: 0),
      child: l == null
          ? graph()
          : ListenableBuilder(listenable: l, builder: (context, _) => graph()),
    );
  }

  Widget _compTools(AcompressorEffect c) {
    final l = widget.levels;
    Widget reading() {
      final gr = gainReduction(l, makeupDb: makeupDb(c));
      return Text(
        gr == null ? '${Tokens.noValue} GR' : '${signed(gr, 1)} dB GR',
        style: Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.amber),
      );
    }

    return SizedBox(
      height: 28,
      child: Row(
        children: [
          _Legend(
            label: 'transfer',
            mark: Container(width: 14, height: 2, color: Tokens.accent),
          ),
          _Legend(
            label: 'without makeup',
            mark: SizedBox(
              width: 14,
              height: 2,
              child: CustomPaint(painter: _DashLine(Tokens.fgFaint)),
            ),
          ),
          _Legend(
            label: 'input now',
            mark: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: Tokens.amber,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const Spacer(),
          if (l == null)
            reading()
          else
            ListenableBuilder(
              listenable: l,
              builder: (context, _) => reading(),
            ),
        ],
      ),
    );
  }

  Widget _tools() => e is AcompressorEffect
      ? _compTools(e as AcompressorEffect)
      : _toneTools();

  Widget _toneTools() => SizedBox(
    height: 28,
    child: Row(
      children: [
        _Legend(
          label: 'curve',
          mark: Container(width: 14, height: 2, color: Tokens.accent),
        ),
        _Legend(
          label: 'spectrum out',
          mark: Container(
            width: 14,
            height: 8,
            decoration: ShapeDecoration(
              color: Tokens.fg.withValues(alpha: 0.22),
              shape: Tokens.shape(2),
            ),
          ),
        ),
        _Legend(
          label: 'in',
          mark: SizedBox(
            width: 14,
            height: 2,
            child: CustomPaint(painter: _DashLine(Tokens.fgFaint)),
          ),
        ),
        const Spacer(),
        FxSegments<double>(
          label: 'Display range',
          mono: true,
          options: const [(6, '±6'), (12, '±12'), (24, '±24')],
          selected: _range,
          onSelect: (v) => setState(() => _range = v),
        ),
      ],
    ),
  );

  Widget _grid(List<ParamSpec> params, {int columns = 3, double height = 76}) =>
      LayoutBuilder(
        builder: (context, c) {
          final w = (c.maxWidth - 8 * (columns - 1)) / columns;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in params)
                SizedBox(
                  width: w,
                  child: _ParamCell(
                    param: p,
                    effect: e,
                    height: height,
                    editing: _editing == p.name,
                    onEditing: (on) => setState(
                      () => _editing = on
                          ? p.name
                          : (_editing == p.name ? null : _editing),
                    ),
                    onChange: widget.onChange,
                    onEnd: widget.onEnd,
                  ),
                ),
            ],
          );
        },
      );

  Widget _advancedRow(List<ParamSpec> rest) {
    final changed = rest.where((p) => paramChanged(p, e)).length;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
      side: BorderSide(
        color: Tokens.line,
        strokeAlign: BorderSide.strokeAlignInside,
      ),
    );
    void toggle() => setState(() => _advanced = !_advanced);
    return Semantics(
      button: true,
      expanded: _advanced,
      label: 'Advanced',
      excludeSemantics: true,
      onTap: toggle,
      child: FocusRing(
        shape: shape,
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: toggle,
            customBorder: shape,
            child: Container(
              height: 40,
              padding: const EdgeInsets.only(left: 10, right: 8),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(
                    _advanced ? Glyphs.fxDown : Glyphs.fxRight,
                    size: 16,
                    color: Tokens.fgDim,
                  ),
                  Text('Advanced', style: fxLabel(Tokens.fg)),
                  Expanded(
                    child: MetaLine(
                      [for (final p in rest) paramLabel(p.name).toLowerCase()],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fxCap(),
                    ),
                  ),
                  FxTag(
                    changed == 0
                        ? 'all default'
                        : changed == 1
                        ? '1 changed'
                        : '$changed changed',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.label, required this.mark});

  final String label;
  final Widget mark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        mark,
        Text(label, style: fxCap()),
      ],
    ),
  );
}

class _DashLine extends CustomPainter {
  _DashLine(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(x + 3, size.height / 2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_DashLine old) => old.color != color;
}

/// One parameter as a cell: its name, the dot when it is off its
/// default, its value (typed in place), then its track or its options.
class _ParamCell extends StatelessWidget {
  const _ParamCell({
    this.height = 76,
    required this.param,
    required this.effect,
    required this.editing,
    required this.onEditing,
    required this.onChange,
    required this.onEnd,
  });

  final double height;
  final ParamSpec param;
  final AudioEffect effect;
  final bool editing;
  final ValueChanged<bool> onEditing;
  final void Function(AudioEffect next, {bool live}) onChange;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final p = param;
    final e = effect;
    final label = paramLabel(p.name);
    Widget? value;
    Widget? below;
    switch (p) {
      case DoubleParam d:
        final at = paramAt(d, e, d.get(e));
        final (lo, hi, _) = paramRange(d, e);
        final bipolar = lo < 0 && hi > 0 && p.name == 'gain';
        value = EditableValue(
          text: paramText(p, e),
          unit: paramUnit(p, e),
          label: label,
          onEditing: onEditing,
          onSubmit: (t) {
            final v = paramParse(d, e, t);
            if (v == null) return false;
            onChange(d.set(e, v));
            onEnd();
            return true;
          },
          onStep: (dir, {fine = false}) {
            final t = (at + dir * (fine ? 0.001 : 0.01)).clamp(0.0, 1.0);
            onChange(d.set(e, paramFrom(d, e, t)));
            onEnd();
          },
        );
        below = FxTrack(
          label: label,
          value: at,
          center: bipolar ? paramAt(d, e, 0) : null,
          defaultAt: bipolar ? null : paramAt(d, e, d.def),
          onChanged: (t) => onChange(d.set(e, paramFrom(d, e, t)), live: true),
          onEnd: onEnd,
        );
      case IntParam i when i.max - i.min <= 5:
        below = FxSegments<int>(
          label: label,
          mono: true,
          options: [for (var v = i.min; v <= i.max; v++) (v, '$v')],
          selected: i.get(e),
          onSelect: (v) {
            onChange(i.set(e, v));
            onEnd();
          },
        );
      case IntParam i:
        final range = (i.max - i.min).toDouble();
        final at = range == 0 ? 0.0 : (i.get(e) - i.min) / range;
        value = EditableValue(
          text: paramText(p, e),
          label: label,
          onEditing: onEditing,
          onSubmit: (t) {
            final v = int.tryParse(t);
            if (v == null) return false;
            onChange(i.set(e, v.clamp(i.min, i.max)));
            onEnd();
            return true;
          },
          onStep: (dir, {fine = false}) {
            onChange(i.set(e, (i.get(e) + dir).clamp(i.min, i.max)));
            onEnd();
          },
        );
        below = FxTrack(
          label: label,
          value: at,
          defaultAt: range == 0 ? null : (i.def - i.min) / range,
          step: range == 0 ? 1 : 1 / range,
          onChanged: (t) =>
              onChange(i.set(e, (i.min + t * range).round()), live: true),
          onEnd: onEnd,
        );
      case BoolParam b:
        below = FxSegments<bool>(
          label: label,
          options: const [(false, 'off'), (true, 'on')],
          selected: b.get(e),
          onSelect: (v) => onChange(b.set(e, v)),
        );
      case EnumParam en:
        // A little smaller when the cell is narrow, every choice in view:
        // a sideways scroll cut the last one at the cell's edge ("kH").
        below = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: FxSegments<Object>(
            label: label,
            mono: monoOptions(p),
            options: [
              for (final o in en.options) (o.value, optionLabel(p, o.label)),
            ],
            selected: en.get(e),
            onSelect: (v) => onChange(en.set(e, v)),
          ),
        );
      case StringParam s:
        // At the cell's end, as the numbers of the cells beside it.
        value = Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            // Its own width: the value fills what it is given.
            child: IntrinsicWidth(
              child: EditableValue(
                text: s.get(e).isEmpty ? Tokens.noValue : s.get(e),
                label: label,
                onEditing: onEditing,
                onSubmit: (t) {
                  onChange(s.set(e, t));
                  return true;
                },
              ),
            ),
          ),
        );
    }
    final track = below is FxTrack && !editing;
    return Container(
      height: height,
      // A track sits 12 under the name; options and the hint 8, into the
      // padding below, as the board's negative margin has them.
      // A shorter cell (the phone's 72) takes it from under the track.
      padding: EdgeInsets.fromLTRB(
        12,
        10,
        12,
        math.max(0, (track ? 12 : 4) - (76 - height)),
      ),
      decoration: ShapeDecoration(
        color: Tokens.inset,
        shape: Tokens.shape(Tokens.rSm),
      ),
      // Always there, so the value keeps its field as the ring comes.
      foregroundDecoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rSm),
          side: BorderSide(
            color: editing ? Tokens.line2 : Colors.transparent,
            strokeAlign: BorderSide.strokeAlignInside,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 26,
            child: Row(
              spacing: 6,
              children: [
                // The name gives way to the value in a narrow cell.
                Expanded(
                  child: Row(
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: fxLabel(Tokens.fg),
                        ),
                      ),
                      if (paramChanged(p, e)) const ModDot(),
                    ],
                  ),
                ),
                ?value,
              ],
            ),
          ),
          SizedBox(height: track ? 12 : 8),
          // The keys' hint, where there are keys.
          if (editing && !context.layout.isTouch)
            monoText(
              '↵ apply${metaSeparator}Esc cancel',
              style: Tokens.numeric.copyWith(
                fontSize: 10.5,
                color: Tokens.fgFaint,
              ),
            )
          else if (below is FxTrack)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: below,
            )
          else if (below != null)
            Align(alignment: Alignment.centerLeft, child: below),
        ],
      ),
    );
  }
}

/// The stage's preset: its name (Custom for none), a dot while the
/// stage differs from it, a menu of the others.
class StagePresetButton extends StatelessWidget {
  const StagePresetButton({
    super.key,
    required this.presets,
    required this.effect,
    required this.from,
    required this.onPick,
    this.height = 36,
  });

  final double height;

  final List<StagePreset> presets;
  final AudioEffect effect;
  final String? from;
  final ValueChanged<StagePreset> onPick;

  @override
  Widget build(BuildContext context) {
    final exact = presets
        .where((p) => p.apply(effect) == effect)
        .map((p) => p.name)
        .firstOrNull;
    final name = exact ?? from ?? 'Custom';
    final changed = exact == null && from != null;
    final shape = Tokens.shape(Tokens.rSm);
    Future<void> open() async {
      final box = context.findRenderObject() as RenderBox?;
      final at =
          box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ?? Offset.zero;
      final picked = await showStudioMenu<StagePreset>(
        context,
        position: at,
        items: [
          for (final p in presets) StudioMenuItem(value: p, label: p.name),
        ],
      );
      if (picked != null) onPick(picked);
    }

    return Semantics(
      button: true,
      label: 'Stage preset: $name${changed ? ', changed' : ''}',
      excludeSemantics: true,
      onTap: open,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: open,
            customBorder: shape,
            child: Container(
              height: height,
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(Glyphs.starFx, size: 15, color: Tokens.fg),
                  // The name gives way in a narrow row (the phone's).
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                  if (changed) const ModDot(tooltip: 'Changed from the preset'),
                  GlyphIcon(Glyphs.fxDown, size: 16, color: Tokens.fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A and B of a stage, to compare two settings.
class AbSwitch extends StatelessWidget {
  const AbSwitch({
    super.key,
    required this.slot,
    required this.onSlot,
    this.height = 36,
  });

  final double height;

  final int slot;
  final ValueChanged<int> onSlot;

  @override
  Widget build(BuildContext context) {
    Widget part(int i, String label) {
      final on = slot == i;
      final shape = on
          ? Tokens.shape(Tokens.rSm)
          : connectedSegmentShape(first: i == 0, last: i == 1, outer: 18);
      return Semantics(
        button: true,
        selected: on,
        label: 'Compare: setting $label',
        excludeSemantics: true,
        onTap: () => onSlot(i),
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: () => onSlot(i),
              customBorder: shape,
              child: SizedBox(
                width: 34,
                height: height,
                child: Center(
                  child: Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: on ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [part(0, 'A'), part(1, 'B')],
    );
  }
}
