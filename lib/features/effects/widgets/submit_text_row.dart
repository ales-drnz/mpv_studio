import 'package:material_ui/material_ui.dart';

import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/round_icon_button.dart';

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
