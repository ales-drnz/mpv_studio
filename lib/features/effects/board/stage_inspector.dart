import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../band_zone.dart';
import '../rack_catalog.dart';
import '../stage_items.dart';
import '../stage_presets.dart';
import '../widgets/impulse_editors.dart';
import '../widgets/model_file_picker.dart';
import '../widgets/submit_text_row.dart';
import 'advanced_row.dart';
import 'fx_parts.dart';
import 'inspector_header.dart';
import 'item_editor.dart';
import 'listen_button.dart';
import 'param_grid.dart';
import 'stage_display.dart';
import 'stage_graph.dart';
import 'stage_legend.dart';
import 'stage_levels.dart';
import 'stage_preset_button.dart';
import 'stage_text.dart';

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
    this.matched,
    this.listening = false,
    this.onListen,
    this.onItem,
  });

  /// How much A and B are lowered to play at one level.
  final (double?, double?)? matched;

  /// The band in hand plays alone; [onListen] plays it so, for the filter
  /// that lets it through, and all again for null.
  final bool listening;
  final ValueChanged<BandZone?>? onListen;

  /// The band, point or repeat taken in hand.
  final ValueChanged<int>? onItem;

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
  final void Function(Rect at) onMenu;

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

  BandZone? get _zone =>
      bandZone(e, item: _item, fs: widget.levels?.rate ?? kCurveRate);

  void _take(int i) {
    if (i < 0 || i == _item) return;
    setState(() => _item = i);
    widget.onItem?.call(i);
    if (widget.listening) widget.onListen?.call(_zone);
  }

  StageItems? get _items =>
      stageItems(e, channels: widget.levels?.channels ?? 2);

  @override
  void didUpdateWidget(StageInspector old) {
    super.didUpdateWidget(old);
    if (old.effect.filter != e.filter) {
      _range = null;
      _item = 0;
    }
    // The band moves while it is listened to: its zone goes with it.
    if (widget.listening && old.effect != e) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.listening) widget.onListen?.call(_zone);
      });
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
    if (widget.phone) return _phone(main, rest);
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
    final graphic = _graph();
    final display = graphic == null
        ? null
        : StageDisplay(graphic: graphic, effect: e, levels: widget.levels);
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
            if (display != null && StageLegend.explains(e)) ...[
              const SizedBox(height: 10),
              StageLegend(
                effect: e,
                levels: widget.levels,
                range: _range,
                onRange: (v) => setState(() => _range = v),
                listening: widget.listening,
                onListen: widget.onListen == null || _zone == null
                    ? null
                    : (on) => widget.onListen!(on ? _zone : null),
              ),
            ],
            if (_items case final items?) ...[
              const SizedBox(height: 10),
              _itemEditor(items),
            ],
            ?_modelPicker(),
            if (_waitingNote() case final note?) ...[
              const SizedBox(height: 10),
              note,
            ],
            if (display != null &&
                main.isEmpty &&
                rest.isEmpty &&
                e is! SuperequalizerEffect)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: const _NothingToSet(),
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
                  Expanded(child: Center(child: const _NothingToSet())),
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

  Widget _header() => InspectorHeader(
    effect: e,
    index: widget.index,
    count: widget.count,
    preset: widget.preset,
    onPreset: widget.onPreset,
    slot: widget.slot,
    onSlot: widget.onSlot,
    onPower: widget.onPower,
    onMenu: widget.onMenu,
    levels: widget.matched,
  );

  /// What an off stage waits for: the settings it cannot run without.
  Widget? _waitingNote() {
    final names = missingOptions(e);
    if (names.isEmpty) return null;
    return Text(
      'Off until ${names.join(' and ')} '
      '${names.length == 1 ? 'is' : 'are'} filled in.',
      style: Tokens.caption,
    );
  }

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

  Widget _phone(List<ParamSpec> main, List<ParamSpec> rest) {
    final graphic = _graph();
    final display = graphic == null
        ? null
        : PhoneStageDisplay(graphic: graphic, effect: e, levels: widget.levels);
    final own = _ownEditor();
    final controls = <Widget>[
      if (widget.listening)
        SizedBox(
          height: 28,
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Text(
                ListenButton.hint,
                style: Tokens.caption.copyWith(color: Tokens.amber),
              ),
            ),
          ),
        )
      else if (widget.previous != null || widget.next != null)
        _Neighbours(previous: widget.previous, next: widget.next),
      ?own,
      if (_items case final items?) _itemEditor(items),
      ?_modelPicker(),
      ?_waitingNote(),
      if (own == null &&
          main.isEmpty &&
          rest.isEmpty &&
          e is! SuperequalizerEffect)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Tokens.s24),
          child: const _NothingToSet(),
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
      onSelect: _take,
      zone: widget.listening ? _zone : null,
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

  Widget _itemEditor(StageItems items) => ItemEditor(
    effect: e,
    items: items,
    selected: _item,
    onSelect: _take,
    onEdit: (next) {
      widget.onChange(next);
      widget.onEnd();
    },
    params: (params) =>
        _grid(params, columns: widget.phone ? 2 : (params.length == 4 ? 4 : 3)),
  );

  Widget _advancedRow(List<ParamSpec> rest) => AdvancedRow(
    params: rest,
    effect: e,
    open: _advanced,
    onToggle: () => setState(() => _advanced = !_advanced),
  );

  Widget _grid(List<ParamSpec> params, {int columns = 3, bool knobs = false}) =>
      ParamGrid(
        params: params,
        effect: e,
        columns: columns,
        knobs: knobs,
        editing: _editing,
        onEditing: (name, on) => setState(() {
          if (on) {
            _editing = name;
          } else if (_editing == name) {
            _editing = null;
          }
        }),
        levels: widget.levels,
        onStart: widget.onStart,
        onChange: widget.onChange,
        onEnd: widget.onEnd,
      );
}

/// What a stage with no settings says in place of its controls.
class _NothingToSet extends StatelessWidget {
  const _NothingToSet();

  @override
  Widget build(BuildContext context) => Text(
    'This stage has no settings: it runs as it is.',
    textAlign: TextAlign.center,
    style: Tokens.body.copyWith(color: Tokens.fgDim),
  );
}

/// The stages either side of the phone's, by name, a tap away.
class _Neighbours extends StatelessWidget {
  const _Neighbours({required this.previous, required this.next});

  final (String, VoidCallback)? previous, next;

  @override
  Widget build(BuildContext context) {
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

    return SizedBox(
      height: 28,
      child: Row(
        children: [
          neighbour(previous, before: true),
          const Spacer(),
          ExcludeSemantics(child: Text('swipe', style: fxCap())),
          const Spacer(),
          neighbour(next, before: false),
        ],
      ),
    );
  }
}
