import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';

/// Brings a live stream back to its newest audio.
class GoLiveButton extends StatelessWidget {
  const GoLiveButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Follow the live end',
    child: Semantics(
      button: true,
      label: 'Go live',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.surface3,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              child: Text(
                'Go live',
                style: Tokens.label.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Tokens.fg,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
