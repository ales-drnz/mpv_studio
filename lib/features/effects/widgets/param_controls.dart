import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../board/stage_text.dart';
import '../param_names.dart';
import '../runtime_params.dart';

/// Writes a new value of a stage. `live` marks a control that moves
/// continuously (a slider drag), which the rack throttles.
typedef StageChange = void Function(AudioEffect next, {bool live});

/// The app control for one [ParamSpec] of [stage]: the single place that
/// maps a logical parameter to a widget, for any filter.
///
/// Sliders write live while dragged and [onEnd] on release; switches and
/// menus write at once; text writes on submit, since a half typed value
/// would only make mpv refuse the chain.
Widget buildParamControl(
  ParamSpec p,
  AudioEffect stage, {
  required StageChange onChange,
  required VoidCallback onEnd,
  bool enabled = true,
}) {
  switch (p) {
    case DoubleParam d:
      final tag = liveTagOf(stage, d.name);
      // In the unit the board shows it in, on the same track.
      final view = paramView(d, stage);
      final (min, max, log) = paramRange(d, stage);
      final unit = paramUnit(d, stage);
      return SliderRow(
        label: paramLabel(d.name, stage.filter),
        scale: log ? SliderScale.log : SliderScale.linear,
        tag: tag.$1,
        tagTooltip: tag.$2,
        value: view.show(d.get(stage)).clamp(min, max),
        min: min,
        max: max,
        resetTo: view.show(d.def).clamp(min, max),
        enabled: enabled,
        format: (v) {
          // Its own value as it is, past the track's end or a hair off.
          final s = view.show(d.get(stage)).clamp(min, max) == v
              ? d.get(stage)
              : view.store(v);
          return [view.text(s), ?unit].join(' ');
        },
        onChanged: (v) => onChange(
          d.set(stage, view.store(v).clamp(d.min, d.max)),
          live: true,
        ),
        onChangeEnd: (_) => onEnd(),
      );
    case IntParam d:
      final tag = liveTagOf(stage, d.name);
      return SliderRow(
        label: paramLabel(d.name, stage.filter),
        tag: tag.$1,
        tagTooltip: tag.$2,
        value: d
            .get(stage)
            .toDouble()
            .clamp(d.min.toDouble(), d.max.toDouble()),
        min: d.min.toDouble(),
        max: d.max.toDouble(),
        divisions: (d.max - d.min) > 0 && (d.max - d.min) <= 64
            ? d.max - d.min
            : null,
        resetTo: d.def.toDouble(),
        enabled: enabled,
        format: (v) => v.round().toString(),
        onChanged: (v) {
          final n = v.round();
          if (n != d.get(stage)) onChange(d.set(stage, n), live: true);
        },
        onChangeEnd: (_) => onEnd(),
      );
    case BoolParam b:
      return SwitchRow(
        label: paramLabel(b.name, stage.filter),
        value: b.get(stage),
        enabled: enabled,
        onChanged: (v) => onChange(b.set(stage, v)),
      );
    case EnumParam en:
      return DropdownRow<Object>(
        label: paramLabel(en.name, stage.filter),
        value: en.get(stage),
        hint: 'default',
        items: [
          for (final o in choicesOf(en, en.get(stage)))
            DropdownMenuItem<Object>(
              value: o.value,
              child: Text(optionLabel(en, o.label, stage.filter)),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChange(en.set(stage, v));
        },
      );
    case StringParam s:
      return SubmitTextRow(
        label: paramLabel(s.name, stage.filter),
        value: s.get(stage),
        enabled: enabled,
        onSubmit: (v) => onChange(s.set(stage, v)),
      );
  }
}

/// A monospace text field that writes on Enter or with its Apply button,
/// for values mpv parses as a whole: a filter option or a lavfi entry.
class SubmitTextRow extends StatefulWidget {
  final String label;
  final String? description;
  final String value;
  final String? hint;
  final bool enabled;
  final int maxLines;
  final ValueChanged<String> onSubmit;

  const SubmitTextRow({
    super.key,
    required this.label,
    required this.value,
    required this.onSubmit,
    this.description,
    this.hint,
    this.enabled = true,
    this.maxLines = 1,
  });

  @override
  State<SubmitTextRow> createState() => _SubmitTextRowState();
}

class _SubmitTextRowState extends State<SubmitTextRow> {
  late final TextEditingController _text = TextEditingController(
    text: widget.value,
  );

  bool get _dirty => _text.text != widget.value;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(SubmitTextRow old) {
    super.didUpdateWidget(old);
    // Follow the stage (a rollback, a preset) unless the user is editing.
    if (old.value != widget.value && _text.text == old.value) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (_dirty) widget.onSubmit(_text.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    // A pill for one line; a several-line entry keeps round corners.
    final field = AppTextField(
      controller: _text,
      label: widget.label,
      enabled: widget.enabled,
      minLines: 1,
      maxLines: widget.maxLines,
      monospace: true,
      autocorrect: false,
      enableSuggestions: false,
      hint: widget.hint,
      onSubmitted: (_) => _submit(),
      action: RoundIconButton(
        icon: Icons.check_rounded,
        size: 20,
        tooltip: 'Apply',
        onTap: widget.enabled && _dirty ? _submit : null,
      ),
    );
    return SettingTile(
      title: widget.label,
      description: widget.description,
      enabled: widget.enabled,
      below: field,
    );
  }
}
