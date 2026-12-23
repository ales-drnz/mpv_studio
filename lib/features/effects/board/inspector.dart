import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/controls/knob.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../param_names.dart';
import '../rack_catalog.dart';
import '../stage_items.dart';
import '../widgets/impulse_editors.dart';
import '../widgets/model_file_picker.dart';
import '../widgets/submit_text_row.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_graph.dart';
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
    this.onStart,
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

  /// A control is taken, and let go.
  final VoidCallback? onStart;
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
  /// The gain axis as picked; the filter's own until then.
  double? _range;
  bool _advanced = false;

  /// The band, point or repeat in hand.
  int _item = 0;

  /// The cell whose value is being typed.
  String? _editing;

  AudioEffect get e => widget.effect;

  StageItems? get _items =>
      stageItems(e, channels: widget.levels?.channels ?? 2);

  @override
  void didUpdateWidget(StageInspector old) {
    super.didUpdateWidget(old);
    if (old.effect.filter != e.filter) {
      _range = null;
      _item = 0;
    }
  }

  /// The editor of a raw, convolution or headphone stage, else `null`.
  Widget? _ownEditor() {
    if (e case final RawAudioEffect raw) {
      return SubmitTextRow(
        label: 'lavfi entry',
        description: 'Inserted as written. Enter or the check applies it.',
        value: raw.entry,
        hint: 'lavfi-aecho=0.8:0.9:500:0.3',
        maxLines: 3,
        onSubmit: (v) {
          widget.onChange(rawEntrySubmitted(raw, v));
          widget.onEnd();
        },
      );
    }
    return impulseEditorOf(
      e,
      onChange: widget.onChange,
      onEnd: widget.onEnd,
      onError: widget.onError ?? (_) {},
    );
  }

  /// The user's own model, for a stage that runs one; the bundled models
  /// are its presets.
  Widget? _modelPicker() {
    final d = descriptorOf(e.filter);
    if (d == null || !d.fileBacked) return null;
    return ModelFilePicker(
      d: d,
      e: e,
      onPick: (v) {
        widget.onChange(v);
        widget.onEnd();
      },
      onError: widget.onError ?? (_) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = descriptorOf(e.filter);
    final (main, rest) = d == null
        ? (const <ParamSpec>[], const <ParamSpec>[])
        : boardParams(d, e: e, phone: widget.phone, items: _items != null);
    if (widget.phone) return _phonePage(main, rest);
    final own = _ownEditor();
    if (own != null) {
      // The card's right 16 is the scroll view's, where its bar runs.
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 0, 16),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(right: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_header(), const SizedBox(height: 10), own],
          ),
        ),
      );
    }
    final display = _display();
    // The card's right 16 is the scroll view's, where its bar runs; the
    // layouts that do not scroll keep it.
    const right = EdgeInsets.only(right: 16);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 0, 16),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final below = <Widget>[
            if (_tools() case final tools? when display != null) ...[
              const SizedBox(height: 10),
              tools,
            ],
            if (_items case final items?) ...[
              const SizedBox(height: 10),
              _itemEditor(items),
            ],
            ?_modelPicker(),
            if (_waiting() case final note?) ...[
              const SizedBox(height: 10),
              note,
            ],
            if (display != null &&
                main.isEmpty &&
                rest.isEmpty &&
                e is! SuperequalizerEffect)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _nothingToSet,
                  textAlign: TextAlign.center,
                  style: Tokens.body.copyWith(color: Tokens.fgDim),
                ),
              ),
            if (main.isNotEmpty) ...[
              const SizedBox(height: 10),
              _grid(main, knobs: true),
            ],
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
          if (_advanced || display == null || c.maxHeight < _tall(main)) {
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

  /// What an off stage waits for: the settings it cannot run without.
  Widget? _waiting() {
    final names = [
      for (final p
          in descriptorOf(e.filter)?.params.whereType<StringParam>() ??
              const <StringParam>[])
        if (p.required && p.get(e).trim().isEmpty) p.name,
    ];
    if (names.isEmpty) return null;
    return Text(
      'Off until ${names.join(' and ')} '
      '${names.length == 1 ? 'is' : 'are'} filled in.',
      style: Tokens.caption,
    );
  }

  bool get _isTone => e is BassEffect || e is TrebleEffect;

  /// The height under which the panel scrolls, for its display to keep
  /// a size it can be read and dragged at.
  double _tall(List<ParamSpec> main) {
    final rows = (main.length / 3).ceil();
    return 44 +
        10 +
        180 +
        38 +
        rows * 86 +
        (_items == null ? 0 : 124) +
        (_modelPicker() == null ? 0 : 72) +
        50;
  }

  /// What a stage with no settings says in place of its controls.
  static const _nothingToSet = 'This stage has no settings: it runs as it is.';

  Widget _phonePage(List<ParamSpec> main, List<ParamSpec> rest) {
    final display = _phoneDisplay();
    final own = _ownEditor();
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

    final controls = <Widget>[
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
      ?own,
      if (_items case final items?) _itemEditor(items),
      ?_modelPicker(),
      ?_waiting(),
      if (own == null &&
          main.isEmpty &&
          rest.isEmpty &&
          e is! SuperequalizerEffect)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Tokens.s24),
          child: Text(
            _nothingToSet,
            textAlign: TextAlign.center,
            style: Tokens.body.copyWith(color: Tokens.fgDim),
          ),
        ),
      if (main.isNotEmpty) _grid(main, columns: 2),
      if (rest.isNotEmpty) ...[
        _advancedRow(rest),
        if (_advanced) _grid(rest, columns: 2),
      ],
    ];
    return LayoutBuilder(
      builder: (context, box) {
        Widget column(List<Widget> children, EdgeInsets padding) =>
            SingleChildScrollView(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: children,
              ),
            );
        final end = PageEnd.of(context);
        // A low window: the controls beside the graphic, not under it.
        if (display != null &&
            box.maxWidth >= 620 &&
            box.maxHeight < box.maxWidth * 0.6) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: column([display], EdgeInsets.fromLTRB(16, 12, 8, end)),
              ),
              Expanded(
                child: column(controls, EdgeInsets.fromLTRB(8, 12, 16, end)),
              ),
            ],
          );
        }
        return column([
          ?display,
          ...controls,
        ], EdgeInsets.fromLTRB(16, 12, 16, end));
      },
    );
  }

  /// The phone's display: the stage's graphic the width, then its gain
  /// reduction (a compressor) or input, and its output, as bars.
  Widget? _phoneDisplay() {
    final l = widget.levels;
    final graphic = _graph();
    if (graphic == null) return null;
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
      final gr = l?.reduction;
      final first = _reduces
          ? bar('GR', grShare(gr ?? 0), db(gr), Tokens.amber)
          : bar(
              'IN',
              ((l?.pre.level ?? SideLevels.floor) + 60) / 60,
              db(l?.pre.level),
              Tokens.fg.withValues(alpha: 0.85),
            );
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
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        // Two lines: they grow with the text.
        height: math.max(44, MediaQuery.textScalerOf(context).scale(39)),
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
                named: box.maxWidth >= 420,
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
      ),
    );
  }

  /// The display: the stage's graphic and the IN and OUT bars.
  Widget? _display() {
    final l = widget.levels;
    final graphic = _graph();
    if (graphic == null) return null;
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
    final comp = _reduces;
    Widget meters() => Padding(
      padding: EdgeInsets.only(top: comp ? 12 : 6),
      child: Row(
        spacing: comp ? 12 : 8,
        children: [
          if (comp)
            Padding(
              padding: EdgeInsets.zero,
              child: Column(
                spacing: 4,
                children: [
                  Expanded(
                    child: BoardGrMeter(
                      reduction: l?.reduction ?? 0,
                      hold: l?.drop,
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
                : RepaintBoundary(
                    child: ListenableBuilder(
                      listenable: l,
                      builder: (context, _) => meters(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// Whether the stage has a gain reduction to show.
  bool get _reduces => stageTransfer(e)?.reduces ?? false;

  /// The stage's own graphic; null for one the engine has no tap for.
  Widget? _graph() {
    final view = stageView(e);
    if (view == null) return null;
    final graph = StageGraph(
      effect: e,
      levels: widget.levels,
      spectrum: widget.spectrum,
      range: _range,
      onChange: widget.onChange,
      onEnd: widget.onEnd,
      selected: _item,
      onSelect: (i) {
        if (i >= 0 && i != _item) setState(() => _item = i);
      },
      loudness: widget.loudness,
      tapInstance: widget.tapInstance,
    );
    return switch (view) {
      StageView.bands || StageView.stereo || StageView.loudness => Padding(
        padding: widget.phone
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Center(child: graph),
      ),
      _ => graph,
    };
  }

  /// The legend of the display, and what it can be set to.
  Widget? _tools() {
    final l = widget.levels;
    Widget line() => Container(width: 14, height: 2, color: Tokens.accent);
    Widget dashes() => SizedBox(
      width: 14,
      height: 2,
      child: CustomPaint(painter: _DashLine(Tokens.fgFaint)),
    );
    Widget row(List<Widget> legend, [Widget? end]) => SizedBox(
      height: 28,
      child: Row(
        children: [
          // The legend gives way in a narrow panel, the control stays.
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Row(mainAxisSize: MainAxisSize.min, children: legend),
              ),
            ),
          ),
          ?end,
        ],
      ),
    );
    switch (stageView(e)) {
      case StageView.response:
        final second = stageSecond(e);
        final curve = stageResponse(e) != null || canAddNodes(e);
        return row([
          if (curve) _Legend(label: second?.first ?? 'curve', mark: line()),
          if (second != null) _Legend(label: second.second, mark: dashes()),
          if (stageSpan(e) != null)
            _Legend(
              label: 'moves between',
              mark: Container(
                width: 14,
                height: 8,
                decoration: ShapeDecoration(
                  color: Tokens.accentWash,
                  shape: Tokens.shape(2),
                ),
              ),
            ),
          ..._spectrumLegend(),
        ], _rangePick());
      case StageView.spectrum:
        return row(_spectrumLegend());
      case StageView.transfer:
        final t = stageTransfer(e)!;
        Widget reading() {
          final gr = l?.reduction;
          return Text(
            gr == null ? '${Tokens.noValue} GR' : '${signed(gr, 1)} dB GR',
            style: Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.amber),
          );
        }
        return row(
          [
            _Legend(label: 'transfer', mark: line()),
            if (t.bare != null)
              _Legend(label: 'without makeup', mark: dashes()),
            if (e is! McompandEffect)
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
          ],
          !t.reduces
              ? null
              : l == null
              ? reading()
              : ListenableBuilder(
                  listenable: l,
                  builder: (context, _) => reading(),
                ),
        );
      case _:
        return null;
    }
  }

  List<Widget> _spectrumLegend() => [
    _Legend(
      label: 'spectrum in',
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
      label: 'out',
      mark: Container(
        width: 14,
        height: 1.5,
        color: Tokens.fg.withValues(alpha: 0.6),
      ),
    ),
  ];

  Widget _rangePick() => FxSegments<double>(
    label: 'Display range',
    mono: true,
    options: const [(6, '±6'), (12, '±12'), (24, '±24')],
    selected: _range ?? stageRange(e),
    onSelect: (v) => setState(() => _range = v),
  );

  /// The stage's bands, points, repeats or voices: which one is in hand,
  /// one more, one less, and the parameters of the one in hand.
  Widget _itemEditor(StageItems items) {
    final n = items.count;
    final at = n == 0 ? 0 : _item.clamp(0, n - 1);
    final noun = items.noun.toLowerCase();
    void put(AudioEffect next) {
      widget.onChange(next);
      widget.onEnd();
    }

    final size = context.layout.isTouch ? 40.0 : 28.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SizedBox(
          height: size,
          child: Row(
            spacing: 8,
            children: [
              Text(items.noun, style: fxLabel(Tokens.fg)),
              Expanded(
                child: n == 0
                    ? Text(
                        'None yet: add one here, or double click the graph.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: fxCap(),
                      )
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: FxSegments<int>(
                          label: items.noun,
                          mono: true,
                          options: [
                            for (var i = 0; i < n; i++) (i, '${i + 1}'),
                          ],
                          selected: at,
                          onSelect: (i) => setState(() => _item = i),
                        ),
                      ),
              ),
              if (items.locked)
                Text('by hand, edited as text', style: fxCap())
              else ...[
                FxIconButton(
                  glyph: Glyphs.fxPlus,
                  tooltip: 'Add a $noun',
                  size: size,
                  iconSize: 18,
                  onTap: () {
                    final next = items.add();
                    final taken = _nodeKeys(e);
                    final fresh = _nodeKeys(
                      next,
                    ).indexWhere((k) => !taken.contains(k));
                    setState(() => _item = fresh < 0 ? n : fresh);
                    put(next);
                  },
                ),
                FxIconButton(
                  glyph: Glyphs.minus,
                  tooltip: n == 0
                      ? 'No $noun to remove'
                      : 'Remove $noun ${at + 1}',
                  size: size,
                  iconSize: 18,
                  onTap: n <= items.least
                      ? null
                      : () {
                          setState(() => _item = math.max(0, at - 1));
                          put(items.remove(at));
                        },
                ),
              ],
            ],
          ),
        ),
        if (n > 0 && !items.locked)
          _grid(
            items.params(at),
            columns: widget.phone ? 2 : (items.params(at).length == 4 ? 4 : 3),
          ),
      ],
    );
  }

  /// What tells a stage's items apart, in their order: where each sits.
  static List<Object> _nodeKeys(AudioEffect e) => switch (e) {
    CompandEffect c => [for (final p in c.transferPoints) p.inDb],
    McompandEffect m => [for (final b in m.bands) b.crossoverHz],
    _ => [for (final n in stageNodes(e)) n.hz],
  };

  /// [knobs] draws the values set by ear as knobs, where there is a
  /// pointer to turn them with and the cells have the room.
  Widget _grid(
    List<ParamSpec> params, {
    int columns = 3,
    double height = 76,
    bool knobs = false,
  }) => _cells(params, columns, height, knobs);

  Widget _cells(
    List<ParamSpec> params,
    int most,
    double height,
    bool knobs,
  ) => LayoutBuilder(
    builder: (context, c) {
      // Three in a narrow inspector cut the names and the choices.
      final columns = c.maxWidth < MediaQuery.textScalerOf(context).scale(420)
          ? math.min(2, most)
          : most;
      // A hair less than the share, or rounding wraps the last one.
      final w = (c.maxWidth - 8 * (columns - 1)) / columns - 0.01;
      final turned = [
        if (knobs &&
            !context.layout.isTouch &&
            MediaQuery.textScalerOf(context).scale(10) <= 13 &&
            stageTurns(e, params))
          for (final p in params)
            if (turnsParam(p)) p,
      ];
      final cells = [
        for (final p in params)
          if (!turned.contains(p)) p,
      ];
      // Under the panel what is left shares the row: no hole at its end.
      final wide = turned.isEmpty || cells.length >= columns
          ? w
          : (c.maxWidth - 8 * (cells.length - 1)) / math.max(1, cells.length) -
                0.01;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (turned.isNotEmpty) _panel(turned, c.maxWidth),
          if (cells.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in cells)
                  SizedBox(
                    // A line of text has the row to itself.
                    width: p is StringParam ? c.maxWidth : wide,
                    child: _cell(p, height: height),
                  ),
              ],
            ),
        ],
      );
    },
  );

  Widget _cell(ParamSpec p, {double height = 76, KnobSize? knob}) => _ParamCell(
    key: ValueKey(p.name),
    param: p,
    effect: e,
    height: height,
    editing: _editing == p.name,
    onEditing: (on) => setState(
      () => _editing = on ? p.name : (_editing == p.name ? null : _editing),
    ),
    knob: knob,
    levels: widget.levels,
    onStart: widget.onStart,
    onChange: widget.onChange,
    onEnd: widget.onEnd,
  );

  /// The knobs side by side on one surface, up to six in a row and the
  /// rows about as long, so the hand goes from one to the next.
  Widget _panel(List<ParamSpec> params, double width) {
    const inset = 8.0, least = 78.0;
    final room = width - inset * 2;
    final fit = (room / least).floor().clamp(1, 6);
    final rows = (params.length / fit).ceil();
    final across = (params.length / rows).ceil();
    // Few knobs keep to the hand's reach on a wide window.
    final each = math.min(room / across, 168.0);
    final size = each >= 140 && MediaQuery.heightOf(context) >= 900
        ? KnobSize.extra
        : each >= 104
        ? KnobSize.large
        : KnobSize.medium;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: inset, vertical: 10),
      decoration: ShapeDecoration(
        color: Tokens.inset,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Column(
        spacing: 12,
        children: [
          for (var i = 0; i < params.length; i += across)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final p in params.skip(i).take(across))
                  SizedBox(
                    width: each - 0.01,
                    child: _cell(p, knob: size),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _advancedRow(List<ParamSpec> rest) {
    final changed = rest.where((p) => paramChanged(p, e)).length;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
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
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: toggle,
            customBorder: shape,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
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
                      [
                        for (final p in rest)
                          paramLabel(p.name, e.filter).toLowerCase(),
                      ],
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
  bool shouldRebuildSemantics(_DashLine oldDelegate) => false;

  @override
  bool shouldRepaint(_DashLine old) => old.color != color;
}

/// One parameter as a cell: its name, the dot when it is off its
/// default, its value (typed in place), then its track or its options.
class _ParamCell extends StatefulWidget {
  const _ParamCell({
    super.key,
    this.height = 76,
    required this.param,
    required this.effect,
    required this.editing,
    required this.onEditing,
    this.knob,
    this.levels,
    this.onStart,
    required this.onChange,
    required this.onEnd,
  });

  final double height;
  final ParamSpec param;
  final AudioEffect effect;
  final bool editing;
  final ValueChanged<bool> onEditing;
  final void Function(AudioEffect next, {bool live}) onChange;
  final VoidCallback? onStart;
  final VoidCallback onEnd;

  /// The knob a number is turned with; a track without it.
  final KnobSize? knob;

  /// What goes into the stage, shown on the knob of its threshold.
  final StageLevels? levels;

  @override
  State<_ParamCell> createState() => _ParamCellState();
}

class _ParamCellState extends State<_ParamCell> {
  ParamSpec get param => widget.param;
  AudioEffect get effect => widget.effect;
  double get height => widget.height;
  bool get editing => widget.editing;
  ValueChanged<bool> get onEditing => widget.onEditing;
  void Function(AudioEffect next, {bool live}) get onChange => widget.onChange;

  /// Opens the value's field, asked by the knob.
  final _type = _Opener();

  /// How long the wheel and the keys rest before a run of steps is over:
  /// a filter that restarts for a change restarts once.
  static const Duration _rest = Duration(milliseconds: 400);
  Timer? _settle;

  /// The value before the drag, for Escape.
  AudioEffect? _before;

  void onEnd() {
    _settle?.cancel();
    _settle = null;
    widget.onEnd();
  }

  void _take() {
    _settle?.cancel();
    _settle = null;
    _before = effect;
    widget.onStart?.call();
  }

  void _step(DoubleParam d, int direction, {bool fine = false, int times = 1}) {
    if (_settle == null) widget.onStart?.call();
    _settle?.cancel();
    _settle = Timer(_rest, onEnd);
    final next = paramNudge(d, effect, direction, fine: fine, times: times);
    onChange(d.set(effect, next), live: true);
  }

  @override
  void dispose() {
    if (_settle != null) {
      _settle!.cancel();
      // Gone before the run came to rest: it is over now.
      Future.microtask(widget.onEnd);
    }
    _type.dispose();
    super.dispose();
  }

  static const double _top = 8, _nameHeight = 26, _foot = 10;

  static bool _wordy(EnumParam p, AudioEffect e) {
    final names = [
      for (final o in choicesOf(p, p.get(e))) optionLabel(p, o.label, e.filter),
    ];
    return names.length > 5 ||
        names.fold<int>(0, (n, s) => n + s.length + 3) > 30;
  }

  @override
  Widget build(BuildContext context) {
    final p = param;
    final e = effect;
    final label = paramLabel(p.name, e.filter);
    final unit = paramUnit(p, e);
    final trackHeight = height - _top - _nameHeight - _foot;
    Widget? value;
    Widget? below;
    switch (p) {
      case DoubleParam d:
        final at = paramAt(d, e, d.get(e));
        final neutral = paramCenter(d, e);
        final center = neutral == null ? null : paramAt(d, e, neutral);
        final defaultAt = paramAt(d, e, d.def);
        void reset() {
          onChange(d.set(e, d.def));
          onEnd();
        }

        value = EditableValue(
          text: paramText(p, e),
          unit: unit,
          label: widget.knob == null ? label : '$label, type a value',
          opener: _type,
          onEditing: onEditing,
          onSubmit: (t) {
            final v = paramParse(d, e, t);
            if (v == null) return false;
            onChange(d.set(e, v));
            onEnd();
            return true;
          },
          onStep: (dir, {fine = false}) => _step(d, dir, fine: fine),
        );
        if (widget.knob case final size?) {
          return _turned(
            size,
            label,
            value,
            StudioKnob(
              size: size,
              label: label,
              value: at,
              center: center,
              defaultAt: defaultAt,
              scale: paramScale(d, e),
              ends: paramEnds(d, e),
              levels: _threshold ? widget.levels : null,
              level: _threshold ? _level : null,
              warns: e is AcompressorEffect,
              spoken: [paramText(p, e), ?unit].join(' '),
              stepped: (dir) => [
                paramText(p, d.set(e, paramNudge(d, e, dir))),
                ?unit,
              ].join(' '),
              onStart: _take,
              onChanged: (t) =>
                  onChange(d.set(effect, paramFrom(d, effect, t)), live: true),
              onStep: (dir, {fine = false, times = 1}) =>
                  _step(d, dir, fine: fine, times: times),
              onCancel: () {
                if (_before case final b?) {
                  onChange(d.set(effect, d.get(b)), live: true);
                }
              },
              onEnd: onEnd,
              onReset: reset,
              onType: _type.open,
            ),
          );
        }
        below = FxTrack(
          label: label,
          value: at,
          center: center,
          defaultAt: center == null || (defaultAt - center).abs() > 0.005
              ? defaultAt
              : null,
          height: trackHeight,
          spoken: (t) =>
              [paramText(p, d.set(e, paramFrom(d, e, t))), ?unit].join(' '),
          onReset: reset,
          onStart: _take,
          onChanged: (t) => onChange(d.set(e, paramFrom(d, e, t)), live: true),
          onStep: (dir, {fine = false}) => _step(d, dir, fine: fine),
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
          height: trackHeight,
          spoken: (t) => '${(i.min + t * range).round()}',
          onReset: () {
            onChange(i.set(e, i.def));
            onEnd();
          },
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
      // Segments while they fit the cell at their own size, else a menu.
      case EnumParam en when _wordy(en, e):
        below = _PickButton(
          label: label,
          mono: monoOptions(p),
          options: [
            for (final o in choicesOf(en, en.get(e)))
              (o.value, optionLabel(p, o.label, e.filter)),
          ],
          selected: en.get(e),
          onSelect: (v) {
            onChange(en.set(e, v));
            onEnd();
          },
        );
      case EnumParam en:
        // A little smaller when the cell is narrow, every choice in view:
        // a sideways scroll cut the last one at the cell's edge ("kH").
        below = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.bottomStart,
          child: FxSegments<Object>(
            label: label,
            mono: monoOptions(p),
            options: [
              for (final o in choicesOf(en, en.get(e)))
                (o.value, optionLabel(p, o.label, e.filter)),
            ],
            selected: en.get(e),
            onSelect: (v) => onChange(en.set(e, v)),
          ),
        );
      case StringParam s:
        below = EditableValue(
          text: s.get(e),
          label: label,
          free: true,
          onEditing: onEditing,
          onSubmit: (t) {
            onChange(s.set(e, t));
            onEnd();
            return true;
          },
        );
    }
    // Typing on touch keeps the track: there is no keys' hint to show.
    final track = below is FxTrack && (!editing || context.layout.isTouch);
    // The options stand 12 off the foot as they do off the side; a track
    // runs on the same line, with all of the rest to take it by.
    return _frame(
      EdgeInsets.fromLTRB(12, _top, 12, track ? _foot : 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _nameHeight,
            child: Row(
              spacing: 6,
              children: [
                // The name gives way to the value in a narrow cell.
                Expanded(child: _name(label)),
                // Its own padding hangs out, so the figures end as far
                // from the side as the name starts.
                // Always there, or the field would lose its state.
                if (value != null)
                  Transform.translate(
                    offset: Offset(editing ? 0 : 8, 0),
                    child: value,
                  ),
              ],
            ),
          ),
          if (!track) const Spacer(),
          // The keys' hint, where there are keys.
          if (editing && p is! StringParam && !context.layout.isTouch)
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
          else if (p is StringParam)
            below
          else
            Align(alignment: Alignment.centerLeft, child: below),
        ],
      ),
    );
  }

  Widget _name(String label) => Row(
    mainAxisSize: widget.knob == null ? MainAxisSize.max : MainAxisSize.min,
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
      if (paramChanged(param, effect)) const ModDot(),
    ],
  );

  Widget _frame(EdgeInsets padding, Widget child) => Container(
    height: height,
    padding: padding,
    decoration: ShapeDecoration(
      color: Tokens.inset,
      shape: Tokens.shape(Tokens.rSm),
    ),
    child: child,
  );

  /// The knobs that have the stage's own detector beside them.
  bool get _threshold =>
      param.name == 'threshold' &&
      (effect is AcompressorEffect || effect is AgateEffect);

  /// Where the level the detector reads is on the threshold's scale.
  double? _level() {
    final db = widget.levels?.detected;
    if (db == null) return null;
    final d = param as DoubleParam;
    final (lo, hi, _) = paramRange(d, effect);
    return ((db - lo) / (hi - lo)).clamp(0.0, 1.0);
  }

  /// A knob with its name over it and its value under it, on its axis.
  Widget _turned(KnobSize size, String label, Widget value, Widget knob) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Flexible(child: _name(label))],
          ),
          const SizedBox(height: 4),
          knob,
          FittedBox(fit: BoxFit.scaleDown, child: value),
        ],
      );
}

/// Asks a field to open.
class _Opener extends ChangeNotifier {
  void open() => notifyListeners();
}

/// A choice among many: the one picked, and a menu of the others.
class _PickButton extends StatelessWidget {
  const _PickButton({
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelect,
    required this.mono,
  });

  final String label;
  final List<(Object, String)> options;
  final Object? selected;
  final ValueChanged<Object> onSelect;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final name =
        options.where((o) => o.$1 == selected).firstOrNull?.$2 ?? 'default';
    final shape = Tokens.shape(8);
    Future<void> open() async {
      final box = context.findRenderObject() as RenderBox?;
      final picked = await showStudioMenu<Object>(
        context,
        position:
            box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ?? Offset.zero,
        items: [
          for (final (v, text) in options)
            StudioMenuItem(value: v, label: text),
        ],
      );
      if (picked != null) onSelect(picked);
    }

    return Semantics(
      button: true,
      label: '$label: $name',
      excludeSemantics: true,
      onTap: open,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.surface4,
          shape: shape,
          child: InkWell(
            onTap: open,
            customBorder: shape,
            child: Container(
              height: 28,
              padding: const EdgeInsets.only(left: 10, right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (mono ? Tokens.numeric : Tokens.label).copyWith(
                        fontSize: 12,
                        height: 1,
                        fontWeight: mono ? null : FontWeight.w600,
                        letterSpacing: 0,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                  GlyphIcon(Glyphs.fxDown, size: 16, color: Tokens.fgDim),
                ],
              ),
            ),
          ),
        ),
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
    this.named = true,
  });

  final double height;

  /// Whether the preset's name shows (a narrow header has its star only).
  final bool named;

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
                  if (named)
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
