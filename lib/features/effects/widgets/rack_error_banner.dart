import 'package:material_ui/material_ui.dart';

import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../rack_controller.dart';

/// The last refused chain or failure next to it, until dismissed.
class RackErrorBanner extends StatelessWidget {
  final RackController rack;
  const RackErrorBanner({super.key, required this.rack});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('rack-error'),
        margin: const EdgeInsets.only(bottom: Tokens.s8),
        padding: const EdgeInsets.fromLTRB(
          Tokens.s12,
          Tokens.s4,
          Tokens.s4,
          Tokens.s4,
        ),
        decoration: ShapeDecoration(
          color: Tokens.red.withValues(alpha: Tokens.semanticWash),
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: Row(
          children: [
            StudioIcon(
              Icons.error_outline_rounded,
              size: 16,
              color: Tokens.red,
            ),
            const SizedBox(width: Tokens.s8),
            Expanded(child: Text(rack.error!, style: Tokens.label)),
            RoundIconButton(
              icon: Icons.close_rounded,
              size: 18,
              tooltip: 'Dismiss',
              onTap: rack.clearError,
            ),
          ],
        ),
      ),
    );
  }
}
