import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../settings_filter.dart';

/// The Modified and Needs restart filters, each with how many it keeps.
List<Widget> settingsFilterChips(SettingsFilter filter) => [
  SettingsFilterChip(
    label: 'Modified',
    count: filter.changed,
    on: filter.modifiedOnly,
    lead: const AmberDot(7),
    onTap: filter.toggleModified,
  ),
  SettingsFilterChip(
    label: 'Needs restart',
    count: filter.pending().length,
    on: filter.restartOnly,
    lead: GlyphIcon(
      Glyphs.restart,
      size: 14,
      color: filter.restartOnly ? Tokens.onAccentContainer : Tokens.fgDim,
    ),
    onTap: filter.toggleRestart,
  ),
];

class SettingsFilterChip extends StatelessWidget {
  const SettingsFilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.on,
    required this.lead,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool on;
  final Widget lead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rXs),
    );
    final fg = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 30,
              padding: const EdgeInsets.only(left: 10, right: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  lead,
                  // The count in mono on the label's baseline, as text
                  // runs on, not centred on its own box.
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: 6,
                    children: [
                      Text(
                        label,
                        style: Tokens.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                      Text(
                        '$count',
                        style: Tokens.numeric.copyWith(
                          fontSize: 11.5,
                          color: on ? Tokens.onAccentContainer : Tokens.fg,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Marks what is away from its default.
class AmberDot extends StatelessWidget {
  const AmberDot(this.size, {super.key});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
  );
}
