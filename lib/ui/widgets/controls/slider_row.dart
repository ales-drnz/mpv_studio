import 'package:material_ui/material_ui.dart';

import '../../tokens.dart';
import 'app_slider.dart';
import 'board_rows.dart';
import 'phone_rows.dart';
import 'setting_tile.dart';
import 'slider_track.dart';
import 'value_badge.dart';

export 'app_slider.dart';
export 'slider_track.dart';

/// Title (+ description) with a full-width custom [AppSlider] beneath and a
/// numeric readout in the header. Double-tap the slider to reset to
/// [resetTo] when provided.
class SliderRow extends StatelessWidget {
  final String label;
  final String? description;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final SliderScale scale;
  final double? step;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String Function(double value)? format;
  final double? resetTo;
  final bool enabled;

  /// A short word before the value ("live", "rebuild"), with [tagTooltip]
  /// on hover; null for none.
  final String? tag;
  final String? tagTooltip;

  const SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.description,
    this.onChangeEnd,
    this.divisions,
    this.scale = SliderScale.linear,
    this.step,
    this.format,
    this.resetTo,
    this.enabled = true,
    this.tag,
    this.tagTooltip,
  });

  String _fmt(double v) => format?.call(v) ?? v.toStringAsFixed(1);

  SliderTrack get _track => SliderTrack(
    min: min,
    max: max,
    scale: scale,
    divisions: divisions,
    step: step,
  );

  Widget _board(BuildContext context) {
    final clamped = value.clamp(min, max).toDouble();
    final shown = _fmt(clamped);
    final m = RegExp(r'^([−+\-]?[\d.,:]+)\s*(.*)$').firstMatch(shown.trim());
    final number = m?.group(1) ?? shown;
    final unit = (m?.group(2) ?? '').isEmpty ? null : m!.group(2);
    final track = _track;
    final at = track.at(clamped);
    final board = SettingsBoardRows.maybeOf(context);
    final id = SettingRowId.maybeOf(context)?.id;
    String bare(double v) {
      final t = _fmt(v);
      return RegExp(r'^([−+\-]?[\d.,:]+)').firstMatch(t.trim())?.group(1) ?? t;
    }

    void stepBy(int direction) {
      final next = track.rowStepped(clamped, direction);
      onChanged(next);
      onChangeEnd?.call(next);
    }

    return SettingTile(
      title: label,
      description: description,
      enabled: enabled,
      phoneValue: shown,
      phoneBody: PhoneNumber(
        label: label,
        text: shown,
        at: at,
        enabled: enabled,
        onAt: (t) => onChanged(track.rowValueAt(t)),
        onEnd: onChangeEnd == null ? null : () => onChangeEnd!(value),
        onStep: stepBy,
        minText: bare(min),
        maxText: bare(max),
        defaultText: id == null ? null : board?.defaultText(id),
        onReset: id == null ? null : board?.reset(id),
      ),
      trailing: BoardNumber(
        label: label,
        at: at,
        text: number,
        unit: unit,
        enabled: enabled,
        onAt: (t) => onChanged(track.rowValueAt(t)),
        onEnd: onChangeEnd == null ? null : () => onChangeEnd!(value),
        onStep: (direction, {fine = false}) =>
            onChanged(track.rowStepped(clamped, direction, fine: fine)),
        onTyped: (text) {
          final v = double.tryParse(
            text.replaceAll('−', '-').replaceAll(RegExp(r'[^0-9.\-]'), ''),
          );
          if (v == null) return false;
          onChanged(v.clamp(min, max).toDouble());
          onChangeEnd?.call(v.clamp(min, max).toDouble());
          return true;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (boardRows(context)) return _board(context);
    final clamped = value.clamp(min, max).toDouble();
    Widget slider = AppSlider(
      value: clamped,
      min: min,
      max: max,
      divisions: divisions,
      scale: scale,
      step: step,
      enabled: enabled,
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
      semanticLabel: label,
      semanticValue: _fmt,
    );
    if (resetTo != null) {
      slider = Tooltip(
        message: 'Double-tap to reset to ${_fmt(resetTo!)}',
        waitDuration: const Duration(milliseconds: 800),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: enabled ? () => onChanged(resetTo!) : null,
          child: slider,
        ),
      );
    }
    return SettingTile(
      title: label,
      description: description,
      enabled: enabled,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The tag is for the eye; the explanation is the tooltip's.
          if (tag case final tag?) ...[
            ExcludeSemantics(
              child: tagTooltip == null
                  ? Text(tag, style: Tokens.caption)
                  : Tooltip(
                      message: tagTooltip!,
                      child: Text(tag, style: Tokens.caption),
                    ),
            ),
            const SizedBox(width: Tokens.s8),
          ],
          ExcludeSemantics(
            child: ValueBadge(
              _fmt(clamped),
              color: enabled ? Tokens.accent : Tokens.fgFaint,
            ),
          ),
        ],
      ),
      below: slider,
    );
  }
}
