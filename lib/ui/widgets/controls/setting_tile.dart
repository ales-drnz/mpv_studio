import 'package:material_ui/material_ui.dart';

import '../../layout/layout_scope.dart';
import '../../tokens.dart';
import '../focus_ring.dart';
import 'board_rows.dart';

/// The uniform settings row: a title, an optional description, and then the
/// interaction. Compact controls (switch, value readout, button) sit at the
/// trailing edge of the header; wide controls (slider, selector, dropdown)
/// sit on their own line beneath it. Every settings control is built on
/// this so the whole panel reads with one rhythm.
///
/// The row is at least one tap target tall (`context.layout.minTap`).
class SettingTile extends StatelessWidget {
  final String title;
  final String? description;

  /// Compact control aligned to the trailing edge of the header row.
  final Widget? trailing;

  /// Wide control rendered full-width under the header.
  final Widget? below;

  final bool enabled;

  /// Makes the whole row tappable (used by switch rows).
  final VoidCallback? onTap;

  /// What the row announces when it is tappable, merged with its title
  /// (a switch's on or off state, for one).
  final bool? toggled;

  /// The design board's phone rows: the value on the right, and what the
  /// row opens to in place ([phoneMenu]: a list of choices).
  final String? phoneValue;
  final Widget? phoneBody;
  final bool phoneMenu;

  const SettingTile({
    super.key,
    required this.title,
    this.description,
    this.trailing,
    this.below,
    this.enabled = true,
    this.onTap,
    this.toggled,
    this.phoneValue,
    this.phoneBody,
    this.phoneMenu = false,
  });

  @override
  Widget build(BuildContext context) {
    if (SettingsBoardRows.maybeOf(context)?.phone ?? false) {
      // A wide control the row has no phone form for opens in place.
      return BoardSettingRow(
        title: title,
        description: description,
        enabled: enabled,
        onTap: onTap,
        toggled: toggled,
        phoneValue: phoneValue,
        phoneBody:
            phoneBody ??
            (below == null
                ? null
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 12, 6),
                    child: below,
                  )),
        phoneMenu: phoneMenu,
        controls: trailing ?? const SizedBox.shrink(),
      );
    }
    if (boardRows(context)) {
      return BoardSettingRow(
        title: title,
        description: description,
        enabled: enabled,
        onTap: onTap,
        toggled: toggled,
        phoneValue: phoneValue,
        phoneBody: phoneBody,
        phoneMenu: phoneMenu,
        controls: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [?trailing, ?below],
        ),
      );
    }
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontWeight: FontWeight.w500,
                  color: enabled ? Tokens.fg : Tokens.fgFaint,
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: Tokens.s4),
                Text(
                  description!,
                  // Dim rather than faint: it stays legible on the light
                  // palette. Faint with the title when the row is off, or
                  // the row would read as active.
                  style: Tokens.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: enabled ? Tokens.fgDim : Tokens.fgFaint,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: Tokens.s16), trailing!],
      ],
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (below != null)
          Padding(
            padding: const EdgeInsets.only(top: Tokens.s8),
            child: below,
          ),
      ],
    );

    final padded = ConstrainedBox(
      constraints: BoxConstraints(minHeight: context.layout.minTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Tokens.s16),
        child: Align(alignment: Alignment.centerLeft, child: content),
      ),
    );

    if (onTap == null) return padded;
    return Semantics(
      button: toggled == null,
      toggled: toggled,
      enabled: enabled,
      // Inside: the settings card clips 4 px from the row.
      child: FocusRing(
        shape: Tokens.shape(Tokens.rMd),
        inside: true,
        child: InkWell(
          onTap: enabled ? onTap : null,
          customBorder: Tokens.shape(Tokens.rMd),
          child: padded,
        ),
      ),
    );
  }
}
