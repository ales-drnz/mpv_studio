import 'package:material_ui/material_ui.dart';

import '../../tokens.dart';

/// The board's switch: 44 by 24, the knob 18.
class BoardSwitch extends StatelessWidget {
  const BoardSwitch({super.key, required this.value, this.enabled = true});

  final bool value;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: enabled ? 1 : 0.5,
      child: AnimatedContainer(
        duration: Tokens.motion(context, Tokens.motionShort),
        width: 44,
        height: 24,
        padding: const EdgeInsets.all(3),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: ShapeDecoration(
          color: value ? Tokens.accent : Tokens.surface4,
          shape: Tokens.pill,
        ),
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: value ? Tokens.onAccent : Tokens.fgDim,
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}
