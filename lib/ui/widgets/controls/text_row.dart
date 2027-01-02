import 'package:material_ui/material_ui.dart';

import 'board_rows.dart';
import 'setting_tile.dart';

/// A row of Settings holding text: a field beside the name on a desktop,
/// opened in place in one column. Reports edits through [onChanged] and
/// the Enter key through [onSubmitted] (give either or both).
class TextRow extends StatelessWidget {
  final String label;
  final String? description;
  final String value;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  /// Called with the text when the user presses Enter.
  final ValueChanged<String>? onSubmitted;

  /// Monospace text, for URLs, paths and option values.
  final bool monospace;

  /// A trailing widget inside the field (a "Choose" or "Apply" button).
  final Widget? action;

  const TextRow({
    super.key,
    required this.label,
    required this.value,
    this.onChanged,
    this.description,
    this.hint,
    this.enabled = true,
    this.onSubmitted,
    this.monospace = true,
    this.action,
    this.emptyText = 'None',
  });

  /// What a phone row shows on the right while the field is empty.
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final field = BoardTextField(
      value: value,
      label: label,
      hint: hint,
      monospace: monospace,
      enabled: enabled,
      onSubmitted: onSubmitted,
      onChanged: onSubmitted == null ? onChanged : null,
    );
    return SettingTile(
      title: label,
      description: description,
      enabled: enabled,
      phoneValue: value.isEmpty ? emptyText : value,
      phoneBody: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 12, 6),
        child: field,
      ),
      trailing: field,
    );
  }
}
