import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../effects/board/fx_parts.dart';
import '../engine_diagnostics.dart';
import '../engine_frame.dart';
import '../engine_status.dart';
import 'engine_parts.dart';

/// The board's toolbar: the engine's state and builds, Freeze, Copy
/// diagnostics and the ⋯ menu.
class EngineToolbar extends StatelessWidget {
  const EngineToolbar({
    super.key,
    required this.frame,
    required this.frozen,
    required this.onFreeze,
    required this.onCopy,
    required this.onMore,
  });

  final EngineFrame frame;
  final bool frozen;
  final VoidCallback onFreeze, onCopy;

  /// Opens the menu, from where its button is.
  final ValueChanged<Rect> onMore;

  @override
  Widget build(BuildContext context) {
    final f = frame;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 24, right: 16),
        child: Row(
          spacing: 10,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Semantics(
                header: true,
                child: Text(
                  'Engine',
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Tooltip(
              message: engineStateNote(f.state, f.phase) ?? '',
              child: EngineStatePill(f.phase),
            ),
            // All the room left, so the buttons stand at the edge.
            Expanded(
              child: MetaLine.text(
                engineBuilds(f),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(mono: true),
              ),
            ),
            _FreezeButton(on: frozen, onTap: onFreeze),
            _TonalButton(
              glyph: Glyphs.copy,
              label: 'Copy diagnostics',
              onTap: onCopy,
            ),
            Builder(
              builder: (context) => FxIconButton(
                glyph: Glyphs.moreV,
                tooltip: 'More',
                onTap: () => onMore(menuAnchor(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FreezeButton extends StatelessWidget {
  const _FreezeButton({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder();
    final fg = on ? Tokens.onAccent : Tokens.fg;
    return Semantics(
      button: true,
      toggled: on,
      label: 'Freeze',
      hint: 'F',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: on ? 'Follow the engine again' : 'Hold the figures to read',
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: 36,
                padding: const EdgeInsets.only(left: 12, right: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    GlyphIcon(Glyphs.freeze, size: 17, color: fg),
                    Text(
                      on ? 'Frozen' : 'Freeze',
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: fg,
                      ),
                    ),
                    const FxKey('F'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TonalButton extends StatelessWidget {
  const _TonalButton({
    required this.glyph,
    required this.label,
    required this.onTap,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      child: Material(
        color: Tokens.tonal,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                GlyphIcon(glyph, size: 16, color: Tokens.onTonal),
                Text(
                  label,
                  style: Tokens.label.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    color: Tokens.onTonal,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
