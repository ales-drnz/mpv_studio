import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/knob.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../param_names.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_text.dart';

/// One parameter as a cell: its name, the dot when it is off its
/// default, its value (typed in place), then its track or its options.
class ParamCell extends StatefulWidget {
  const ParamCell({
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
  State<ParamCell> createState() => _ParamCellState();
}

class _ParamCellState extends State<ParamCell> {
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
        final (lo, hi) = intRange(i, e);
        final range = (hi - lo).toDouble();
        final at = range == 0 ? 0.0 : ((i.get(e) - lo) / range).clamp(0.0, 1.0);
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
          defaultAt: range == 0 ? null : (i.def - lo) / range,
          step: range == 0 ? 1 : 1 / range,
          height: trackHeight,
          spoken: (t) => '${(lo + t * range).round()}',
          onReset: () {
            onChange(i.set(e, i.def));
            onEnd();
          },
          onChanged: (t) =>
              onChange(i.set(e, (lo + t * range).round()), live: true),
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
      final picked = await showStudioMenu<Object>(
        context,
        position: menuAnchor(context),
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
