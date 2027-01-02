import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../impulse_stages.dart';
import 'fx_parts.dart';

/// The ways to the stages no filter of the catalogue makes: one for each
/// kind of impulse stage, and the raw entry.
List<Widget> browserLinks({
  required ValueChanged<String>? onImpulse,
  required VoidCallback onRaw,
}) => [
  if (onImpulse != null)
    for (final k in kImpulseKinds)
      _TextButton(label: '${k.title}…', onTap: () => onImpulse(k.kind)),
  _TextButton(label: 'Raw lavfi…', onTap: onRaw),
];

/// [title] with what [query] finds in it marked.
TextSpan matchedTitle(String title, String query) {
  final at = query.isEmpty ? -1 : title.toLowerCase().indexOf(query);
  if (at < 0) return TextSpan(children: [TextSpan(text: title)]);
  return TextSpan(
    children: [
      TextSpan(text: title.substring(0, at)),
      TextSpan(
        text: title.substring(at, at + query.length),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationThickness: 1.5,
          decorationColor: Tokens.fg,
        ),
      ),
      TextSpan(text: title.substring(at + query.length)),
    ],
  );
}

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Text(label, style: fxCap()),
    ),
  );
}
