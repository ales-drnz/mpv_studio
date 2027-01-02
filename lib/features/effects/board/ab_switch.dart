import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';

/// A and B of a stage, to compare two settings.
class AbSwitch extends StatelessWidget {
  const AbSwitch({
    super.key,
    required this.slot,
    required this.onSlot,
    this.height = 36,
  });

  final double height;

  final int slot;
  final ValueChanged<int> onSlot;

  @override
  Widget build(BuildContext context) {
    Widget part(int i, String label) {
      final on = slot == i;
      final shape = on
          ? Tokens.shape(Tokens.rSm)
          : connectedSegmentShape(first: i == 0, last: i == 1, outer: 18);
      return Semantics(
        button: true,
        selected: on,
        label: 'Compare: setting $label',
        excludeSemantics: true,
        onTap: () => onSlot(i),
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: () => onSlot(i),
              customBorder: shape,
              child: SizedBox(
                width: 34,
                height: height,
                child: Center(
                  child: Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: on ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [part(0, 'A'), part(1, 'B')],
    );
  }
}
