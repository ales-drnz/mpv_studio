import 'package:flutter/material.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../focus_ring.dart';
import 'board_restart_tag.dart';
import 'board_scope.dart';
import 'phone_setting_row.dart';

/// The board row: the dot, the title and help, the reset, the controls.
class BoardSettingRow extends StatefulWidget {
  const BoardSettingRow({
    super.key,
    required this.title,
    required this.controls,
    this.description,
    this.enabled = true,
    this.onTap,
    this.toggled,
    this.below,
    this.wash,
    this.titleColor,
    this.footer,
    this.phoneValue,
    this.phoneBody,
    this.phoneMenu = false,
  });

  /// On a phone: the value on the right, and what the row opens to
  /// ([phoneMenu]: choices); without a body the [controls] show.
  final String? phoneValue;
  final Widget? phoneBody;
  final bool phoneMenu;

  /// The row's ground while it asks for something (red for an armed
  /// reset): it takes the hover's place.
  final Color? wash;
  final Color? titleColor;

  /// Under the row, from the title to the right edge (a notice).
  final Widget? footer;

  final String title;
  final String? description;
  final Widget controls;

  /// Under the controls, right-aligned (the text field's hint).
  final Widget? below;
  final bool enabled;
  final VoidCallback? onTap;
  final bool? toggled;

  @override
  State<BoardSettingRow> createState() => _BoardSettingRowState();
}

class _BoardSettingRowState extends State<BoardSettingRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.maybeOf(context)!;
    if (board.phone) {
      return PhoneSettingRow(
        title: widget.title,
        description: widget.description,
        value: widget.phoneValue,
        body: widget.phoneBody,
        menu: widget.phoneMenu,
        trailing: widget.phoneBody == null ? widget.controls : null,
        onTap: widget.onTap,
        toggled: widget.toggled,
        enabled: widget.enabled,
        wash: widget.wash,
        titleColor: widget.titleColor,
        footer: widget.footer,
      );
    }
    final row = SettingRowId.maybeOf(context);
    final id = row?.id;
    if (id != null && !board.visible(id)) return const SizedBox.shrink();
    final modified = id != null && board.modified(id);
    final restart = id != null && board.needsRestart(id);
    final first =
        SettingFirstRow.of(context) ||
        (row != null && board.firstVisible(row.section) == id);
    final reset = id == null || !modified ? null : board.reset(id);
    final lit = _hover || widget.wash != null;
    final content = _RowContent(
      row: widget,
      modified: modified,
      text: _RowText(
        title: widget.title,
        description: row?.description ?? widget.description,
        query: board.query,
        restart: restart,
        enabled: widget.enabled,
        color: widget.titleColor,
      ),
      reset: reset == null
          ? null
          : _ResetButton(
              lit: lit,
              tooltip: board.defaultText(id!) == null
                  ? 'Reset to default'
                  : 'Reset to default: ${board.defaultText(id)}',
              onTap: reset,
            ),
    );
    final lineOn = !first && !lit;
    Widget body = Stack(
      children: [
        if (lit)
          Positioned.fill(
            left: 4,
            right: 4,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: widget.wash ?? Tokens.accentWash,
                shape: Tokens.shape(Tokens.rSm),
              ),
            ),
          ),
        if (lineOn)
          Positioned(
            left: 36,
            right: 16,
            top: 0,
            height: 1,
            child: ColoredBox(color: Tokens.line),
          ),
        content,
      ],
    );
    if (widget.onTap != null) {
      body = Semantics(
        button: widget.toggled == null,
        toggled: widget.toggled,
        enabled: widget.enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onTap : null,
          child: body,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: body,
    );
  }
}

class _ResetButton extends StatelessWidget {
  const _ResetButton({
    required this.lit,
    required this.tooltip,
    required this.onTap,
  });

  final bool lit;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: lit ? Tokens.surface3 : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: GlyphIcon(
                  Glyphs.reset,
                  size: 17,
                  color: lit ? Tokens.fg : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The title, with what the search found marked in it, and the help.
class _RowText extends StatelessWidget {
  const _RowText({
    required this.title,
    required this.description,
    required this.query,
    required this.restart,
    required this.enabled,
    required this.color,
  });

  final String title;
  final String? description;
  final String query;

  /// Whether the setting waits for a restart of the player.
  final bool restart;
  final bool enabled;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = !enabled ? Tokens.fgFaint : color ?? Tokens.fg;
    final titleStyle = Tokens.body.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: fg,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: 8,
          children: [
            Flexible(
              child: Text.rich(
                _marked(title, query, titleStyle),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (restart) const BoardRestartTag(),
          ],
        ),
        if (description case final text? when text.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            text,
            style: Tokens.body.copyWith(
              fontSize: 12.5,
              height: 1.4,
              color: enabled ? Tokens.fgDim : Tokens.fgFaint,
            ),
          ),
        ],
      ],
    );
  }

  static TextSpan _marked(String text, String query, TextStyle style) {
    final q = query.trim().toLowerCase();
    final at = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    if (at < 0) return TextSpan(text: text, style: style);
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: text.substring(at, at + q.length),
          style: TextStyle(
            background: Paint()..color = Tokens.amber.withValues(alpha: 0.32),
          ),
        ),
        TextSpan(text: text.substring(at + q.length)),
      ],
    );
  }
}

/// The amber dot of a setting that is not at its default.
class _ChangedDot extends StatelessWidget {
  const _ChangedDot();

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Changed',
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
    ),
  );
}

/// The parts of a row in their columns: the dot, the [text], the [reset]
/// and the controls, with the footer under them.
class _RowContent extends StatelessWidget {
  const _RowContent({
    required this.row,
    required this.modified,
    required this.text,
    required this.reset,
  });

  final BoardSettingRow row;
  final bool modified;
  final Widget text;
  final Widget? reset;

  @override
  Widget build(BuildContext context) {
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(alignment: Alignment.centerRight, child: row.controls),
        if (row.below != null) ...[
          const SizedBox(height: 5),
          Align(alignment: Alignment.centerRight, child: row.below),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        // The board's row is 880 wide; in a narrower panel the controls
        // go under the text instead of crushing it.
        final narrow = c.maxWidth < 600;
        final head = Row(
          children: [
            SizedBox(
              width: 20,
              child: modified ? const Center(child: _ChangedDot()) : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 36,
              child: reset == null ? null : Center(child: reset),
            ),
            if (!narrow) ...[
              const SizedBox(width: 8),
              SizedBox(width: 320, child: controls),
            ],
          ],
        );
        final footer = row.footer;
        return Container(
          constraints: BoxConstraints(minHeight: row.below == null ? 56 : 76),
          padding: footer == null
              ? const EdgeInsets.fromLTRB(8, 8, 16, 8)
              : const EdgeInsets.fromLTRB(8, 8, 16, 10),
          child: footer != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    Padding(
                      padding: const EdgeInsets.only(left: 28, top: 10),
                      child: footer,
                    ),
                  ],
                )
              : narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    head,
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: SizedBox(width: 320, child: controls),
                      ),
                    ),
                  ],
                )
              : head,
        );
      },
    );
  }
}
