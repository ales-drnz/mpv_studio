import 'package:material_ui/material_ui.dart';

import '../../glyphs.dart';
import '../../tokens.dart';

class BoardRestartTag extends StatelessWidget {
  const BoardRestartTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 20,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: ShapeDecoration(
      color: Tokens.amber.withValues(alpha: 0.16),
      shape: Tokens.shape(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        GlyphIcon(
          Glyphs.restart,
          size: 12,
          strokeWidth: 2.4,
          color: Tokens.amber,
        ),
        Text(
          'Restart',
          style: Tokens.label.copyWith(
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: Tokens.amber,
          ),
        ),
      ],
    ),
  );
}
