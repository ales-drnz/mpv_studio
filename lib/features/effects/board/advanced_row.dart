import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import 'fx_parts.dart';
import 'stage_text.dart';

/// "Advanced", the row that opens a stage's other parameters: their names
/// and how many are off their default.
class AdvancedRow extends StatelessWidget {
  const AdvancedRow({
    super.key,
    required this.params,
    required this.effect,
    required this.open,
    required this.onToggle,
  });

  final List<ParamSpec> params;
  final AudioEffect effect;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final changed = params.where((p) => paramChanged(p, effect)).length;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
    );
    return Semantics(
      button: true,
      expanded: open,
      label: 'Advanced',
      excludeSemantics: true,
      onTap: onToggle,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: onToggle,
            customBorder: shape,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(
                    open ? Glyphs.fxDown : Glyphs.fxRight,
                    size: 16,
                    color: Tokens.fgDim,
                  ),
                  Text('Advanced', style: fxLabel(Tokens.fg)),
                  Expanded(
                    child: MetaLine(
                      [
                        for (final p in params)
                          paramLabel(p.name, effect.filter).toLowerCase(),
                      ],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fxCap(),
                    ),
                  ),
                  FxTag(
                    changed == 0
                        ? 'all default'
                        : changed == 1
                        ? '1 changed'
                        : '$changed changed',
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
