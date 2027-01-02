import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../layout/layout.dart';
import '../../tokens.dart';
import '../button_group.dart';

/// Connected segments as the board draws them (`group sm`): 32 high, the
/// one picked in the accent.
///
/// The Console's level row is the same control with more on it: a [lead]
/// mark before each label, a [count] after it, the options [excluded]
/// on a fainter fill, and an Alt-click ([onAlt]) beside the click.
class BoardSegments<T> extends StatelessWidget {
  const BoardSegments({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onPick,
    this.enabled = true,
    this.lead,
    this.count,
    this.excluded,
    this.onAlt,
    this.compact = false,
    this.height = 32,
  });

  final String label;
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T> onPick;
  final bool enabled;

  /// A mark before the label, drawn for the segment picked or not.
  final Widget Function(T value, bool on)? lead;

  /// A figure after the label, or none.
  final String? Function(T value)? count;

  /// The options left out: a fainter fill and text.
  final bool Function(T value)? excluded;

  /// An Alt-click on an option, or a long press under touch.
  final ValueChanged<T>? onAlt;

  /// With a [lead], the names left to it, a tooltip and the screen
  /// reader: a narrow page's row.
  final bool compact;

  /// The segments' height.
  final double height;

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final n = options.length;
    final rich = lead != null || count != null;
    return Semantics(
      container: true,
      label: label,
      child: FittedBox(
        // Squeezed, the segments shrink rather than overflow.
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            for (final (i, (v, text)) in options.indexed)
              Builder(
                builder: (context) {
                  final on = v == selected;
                  final out = !on && (excluded?.call(v) ?? false);
                  final shape = on
                      ? Tokens.pill
                      : connectedSegmentShape(
                          first: i == 0,
                          last: i == n - 1,
                          outer: height / 2,
                        );
                  void tap() {
                    if (onAlt != null &&
                        HardwareKeyboard.instance.isAltPressed) {
                      onAlt!(v);
                    } else {
                      onPick(v);
                    }
                  }

                  final figure = count?.call(v);
                  final segment = Semantics(
                    container: true,
                    button: true,
                    selected: on,
                    label: figure == null ? text : '$text, $figure',
                    excludeSemantics: true,
                    onTap: enabled ? tap : null,
                    child: Material(
                      color: on
                          ? Tokens.accent
                          : out
                          ? Tokens.inset
                          : Tokens.tonal,
                      shape: shape,
                      child: InkWell(
                        onTap: enabled ? tap : null,
                        onLongPress: enabled && touch && onAlt != null
                            ? () => onAlt!(v)
                            : null,
                        customBorder: shape,
                        child: Container(
                          height: height,
                          padding: rich
                              ? EdgeInsets.only(
                                  left: i == 0 ? 12 : 9,
                                  right: i == n - 1 ? 12 : 9,
                                )
                              : const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              ?lead?.call(v, on),
                              if (!(compact && lead != null))
                                Text(
                                  text,
                                  style: Tokens.body.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: on
                                        ? Tokens.onAccent
                                        : out
                                        ? Tokens.fgFaint
                                        : Tokens.onTonal,
                                  ),
                                ),
                              if (figure != null)
                                Text(
                                  figure,
                                  style: Tokens.numeric.copyWith(
                                    fontSize: 11.5,
                                    color: on
                                        ? Tokens.onAccent.withValues(
                                            alpha: 0.75,
                                          )
                                        : Tokens.fgDim,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  return compact && lead != null
                      ? Tooltip(message: text, child: segment)
                      : segment;
                },
              ),
          ],
        ),
      ),
    );
  }
}
