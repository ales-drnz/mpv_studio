import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../util/save_text.dart';
import '../queue_edits.dart' show QueueBulk;
import 'queue_menus.dart';

/// What can be done to the picked entries, floating over the list. With
/// no room for the names the buttons are their icons, named by their
/// tooltips.
class QueuePickBar extends StatelessWidget {
  const QueuePickBar({
    super.key,
    required this.count,
    required this.onClear,
    required this.onSelectAll,
    required this.onBulk,
  });

  /// How many entries are picked.
  final int count;
  final VoidCallback onClear;
  final VoidCallback onSelectAll;
  final ValueChanged<QueueBulk> onBulk;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final touch = context.layout.isTouch;
      final compact = box.maxWidth < 760;
      final side = touch ? 40.0 : 32.0;
      final fg = Tokens.onAccent;
      Widget action(Glyph g, String label, QueueBulk a, {bool danger = false}) {
        final color = danger ? Tokens.onAccentRed : fg;
        return _BarButton(
          glyph: g,
          label: label,
          color: color,
          compact: compact,
          onTap: () => onBulk(a),
        );
      }

      return FloatingToolbar(
        vibrant: true,
        semanticLabel: 'Selected tracks',
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: compact ? 0 : 6,
              right: compact ? 10 : 14,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Semantics(
                  button: true,
                  label: 'Clear the selection',
                  excludeSemantics: true,
                  onTap: onClear,
                  child: Tooltip(
                    message: touch
                        ? 'Clear the selection'
                        : 'Clear the selection (Esc)',
                    child: InkWell(
                      onTap: onClear,
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: side,
                        height: side,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Tokens.onAccentWash,
                          shape: BoxShape.circle,
                        ),
                        child: GlyphIcon(Glyphs.close, size: 18, color: fg),
                      ),
                    ),
                  ),
                ),
                Text(
                  semanticsLabel: '$count selected',
                  compact ? '$count' : '$count selected',
                  style: Tokens.label.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: fg.withValues(alpha: 0.2),
          ),
          // A finger has no Ctrl+A.
          if (touch)
            _BarButton(
              glyph: Glyphs.stack,
              label: 'Select all',
              compact: compact,
              color: fg,
              onTap: onSelectAll,
            ),
          action(Glyphs.playnext, 'Play next', QueueBulk.playNext),
          Builder(
            builder: (context) => _BarButton(
              glyph: Glyphs.move,
              label: 'Move',
              compact: compact,
              trailing: Glyphs.chevronDown,
              color: fg,
              onTap: () async {
                final at = menuAnchor(context);
                final picked = await showQueueMoveMenu(context, at);
                if (picked != null) onBulk(picked);
              },
            ),
          ),
          action(
            Glyphs.playlistSave,
            savesToFile ? 'Save as playlist' : 'Copy as playlist',
            QueueBulk.savePlaylist,
          ),
          action(Glyphs.trash, 'Remove', QueueBulk.remove, danger: true),
        ],
      );
    },
  );
}

/// The bar of a narrow window with a pointer: how many are picked, and
/// Remove.
class QueueRemoveBar extends StatelessWidget {
  const QueueRemoveBar({
    super.key,
    required this.count,
    required this.onClear,
    required this.onRemove,
  });

  final int count;
  final VoidCallback onClear;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onAccent;
    return FloatingToolbar(
      vibrant: true,
      semanticLabel: 'Selected tracks',
      children: [
        IconButton(
          tooltip: 'Clear the selection',
          color: fg,
          icon: const StudioIcon(Icons.close_rounded),
          onPressed: onClear,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
          child: Text(count == 1 ? '1 selected' : '$count selected'),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: fg),
          onPressed: onRemove,
          icon: const StudioIcon(Icons.delete_outline_rounded),
          label: const Text('Remove'),
        ),
      ],
    );
  }
}

/// A button of the selection's toolbar: its icon, its label, maybe a
/// chevron, in [color] on the accent.
class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.glyph,
    required this.label,
    required this.color,
    required this.onTap,
    this.trailing,
    this.compact = false,
  });

  /// The icon alone.
  final bool compact;

  final Glyph glyph;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final Glyph? trailing;

  @override
  Widget build(BuildContext context) => _tip(
    Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        customBorder: Tokens.pill,
        child: Container(
          height: 40,
          constraints: const BoxConstraints(minWidth: 40),
          padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              GlyphIcon(glyph, size: 18, color: color),
              if (!compact)
                Text(
                  label,
                  style: Tokens.label.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              if (!compact && trailing != null)
                GlyphIcon(trailing!, size: 16, color: color),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tip(Widget child) =>
      compact ? Tooltip(message: label, child: child) : child;
}
