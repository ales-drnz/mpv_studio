import 'package:material_ui/material_ui.dart';

import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';

/// A round icon of the bar: [strong] in the foreground tone (the skips),
/// else dim, or the foreground when [on].
class BarIcon extends StatelessWidget {
  const BarIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 36,
    this.iconSize = 20,
    this.on = false,
    this.strong = false,
    this.label,
    this.value,
  });

  /// What a screen reader calls it ("Repeat") when the tooltip says more.
  final String? label;

  /// The state it reads after the name ("the queue").
  final String? value;

  final Glyph icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool on;
  final bool strong;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label ?? tooltip,
    value: value,
    toggled: strong || value != null ? null : on,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: on ? Tokens.accentWash : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(
                  icon,
                  size: iconSize,
                  color: strong || on ? Tokens.fg : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A chip of the bar's right side: 32 high, corner 10, a hairline, its
/// icon and label; washed when [on], filled in the accent when [open]
/// (its popover shows).
class BarChip extends StatelessWidget {
  const BarChip({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.on = false,
    this.open = false,
    this.mono = false,
    this.alert = false,
  });

  /// Something out of the ordinary plays: in amber.
  final bool alert;

  final Glyph icon;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool on;
  final bool open;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final fg = alert
        ? Tokens.bg
        : open
        ? Tokens.onAccent
        : on
        ? Tokens.onAccentContainer
        : Tokens.onTonal;
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      label: tooltip,
      value: label,
      toggled: on,
      expanded: open ? true : null,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: FocusRing(
          shape: Tokens.shape(10),
          child: Material(
            color: alert
                ? Tokens.amber
                : open
                ? Tokens.accent
                : on
                ? Tokens.accentContainer
                : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                height: 32,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlyphIcon(icon, size: 16, color: fg),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: mono
                            ? Tokens.numeric.copyWith(fontSize: 12.5, color: fg)
                            : Tokens.labelLg.copyWith(
                                fontSize: 12.5,
                                color: fg,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
