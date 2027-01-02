import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';

/// The board's middle with no stage to edit: an invitation to add one, or
/// without [onAdd] the browser's search with nothing found.
class EmptyRack extends StatelessWidget {
  const EmptyRack({super.key, required this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => Container(
    decoration: ShapeDecoration(
      color: Tokens.surface,
      shape: Tokens.shape(Tokens.rMd),
    ),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        if (onAdd != null) ...[
          Container(
            width: 72,
            height: 72,
            decoration: ShapeDecoration(
              color: Tokens.surface3,
              shape: Tokens.shape(24),
            ),
            alignment: Alignment.center,
            child: GlyphIcon(Glyphs.effects, size: 30, color: Tokens.fgDim),
          ),
          Semantics(
            header: true,
            child: Text(
              'No effects yet',
              style: Tokens.title.copyWith(fontSize: 22),
            ),
          ),
        ],
        Text(
          onAdd == null
              ? 'No stage matches the search.'
              : 'The audio plays as it is. Add a stage, or open a saved chain.',
          textAlign: TextAlign.center,
          style: Tokens.body.copyWith(color: Tokens.fgDim),
        ),
        if (onAdd != null)
          FilledButton(onPressed: onAdd, child: const Text('Add stage…')),
      ],
    ),
  );
}
