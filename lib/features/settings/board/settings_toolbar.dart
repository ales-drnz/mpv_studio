import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart';
import '../../../ui/widgets/focus_ring.dart';

/// The toolbar of Settings on a desktop: undo, redo and the ⋯ menu.
class SettingsToolbar extends StatelessWidget {
  const SettingsToolbar({
    super.key,
    required this.history,
    required this.onMore,
  });

  final UndoStack history;

  /// Opens the menu, from where its button is.
  final ValueChanged<Rect> onMore;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: history,
    builder: (context, _) => SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 24, right: 12),
        child: Row(
          spacing: 4,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Settings',
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            SettingsIconButton(
              glyph: Glyphs.undoFx,
              tooltip: history.latest == null
                  ? 'Undo'
                  : 'Undo: ${history.latest!.label}',
              onTap: history.canUndo ? history.undo : null,
            ),
            SettingsIconButton(
              glyph: Glyphs.redo,
              tooltip: history.nextRedo == null
                  ? 'Redo'
                  : 'Redo: ${history.nextRedo!.label}',
              onTap: history.canRedo ? history.redo : null,
            ),
            Builder(
              builder: (context) => SettingsIconButton(
                glyph: Glyphs.moreV,
                tooltip: 'More',
                onTap: () => onMore(menuAnchor(context)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SettingsIconButton extends StatelessWidget {
  const SettingsIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: FocusRing(
          shape: const CircleBorder(),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 36,
                child: Center(
                  child: GlyphIcon(glyph, size: 18, color: Tokens.fgDim),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
