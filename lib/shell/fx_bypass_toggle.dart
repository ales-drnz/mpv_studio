import 'package:material_ui/material_ui.dart';

import '../features/effects/rack_controller.dart';
import '../ui/glyphs.dart';
import '../ui/layout/layout.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';

/// The before and after switch: the rack's global bypass, the same one
/// as on the Effects page. Disabled when no stage but the meter is
/// switched on and nothing is bypassed.
class FxBypassToggle extends StatelessWidget {
  final RackController rack;
  final bool compact;

  const FxBypassToggle({super.key, required this.rack, this.compact = false});

  void _toggle() => rack.setBypass(!rack.bypass);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rack,
      builder: (context, _) {
        final on = rack.bypass;
        final enabled = rack.canBypass;
        final tip = on
            ? 'FX bypassed. Tap to restore the chain'
            : enabled
            ? 'Bypass FX to compare before and after'
            : 'No effects to bypass';
        final color = on
            ? Tokens.amber
            : (enabled ? Tokens.fgDim : Tokens.fgFaint);
        return Semantics(
          button: true,
          toggled: on,
          enabled: enabled,
          label: 'Bypass FX',
          excludeSemantics: true,
          onTap: enabled ? _toggle : null,
          child: Tooltip(
            message: tip,
            child: FocusRing(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: enabled ? _toggle : null,
                  customBorder: Tokens.pill,
                  // The pill stays small; the tap area grows to a full target.
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: context.layout.minTap,
                      minHeight: context.layout.minTap,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: AnimatedContainer(
                        duration: Tokens.motion(context, Tokens.motionShort),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? Tokens.s8 : Tokens.s12,
                          vertical: Tokens.s8,
                        ),
                        decoration: ShapeDecoration(
                          color: on
                              ? Tokens.amber.withValues(alpha: 0.18)
                              : (compact ? Colors.transparent : Tokens.tonal),
                          shape: Tokens.pill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlyphIcon(
                              on ? Glyphs.bypass : Glyphs.effects,
                              size: compact ? 20 : 18,
                              color: color,
                            ),
                            if (!compact) ...[
                              const SizedBox(width: Tokens.s8),
                              Text(
                                on ? 'Dry' : 'FX',
                                style: Tokens.label.copyWith(
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
