import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../effects/board/fx_parts.dart';
import '../signal_path.dart';
import 'engine_parts.dart';

/// The signal path down the page.
class PathColumn extends StatelessWidget {
  const PathColumn({
    super.key,
    required this.path,
    this.onSetting,
    this.onLink,
  });

  final SignalPath path;
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  /// The space between two steps, the link's.
  static const double gap = 8;

  @override
  Widget build(BuildContext context) => EngineCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        engineHeading('Signal path'),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: EngineTag(
            path.verdict,
            path.perfect ? Tokens.green : Tokens.amber,
          ),
        ),
        const SizedBox(height: 12),
        for (final (i, n) in path.nodes.indexed) ...[
          if (i > 0)
            // A line from the step above, under its icon.
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 2,
                height: gap,
                margin: const EdgeInsetsDirectional.only(start: 21),
                color: Tokens.line2,
              ),
            ),
          _StepRow(
            node: n,
            onTap: n.setting != null && onSetting != null
                ? () => onSetting!(n.setting!)
                : n.link != null && onLink != null
                ? () => onLink!(n.link!)
                : null,
          ),
        ],
      ],
    ),
  );
}

/// One step of the path as a row: its name and what comes out of it, its
/// details, and what it leaves the sound as a pill.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.node, this.onTap});

  final PathNode node;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = node;
    final qc = n.grade.color;
    final shape = Tokens.shape(Tokens.rSm);
    final details = n.lines.where((l) => l.isNotEmpty);
    return Semantics(
      container: true,
      button: onTap != null,
      label:
          '${n.name}: ${metaSpoken(n.main)}, '
          '${details.map(metaSpoken).join(', ')}. ${metaSpoken(n.quality)}.',
      onTap: onTap,
      excludeSemantics: true,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  SizedBox(
                    height: 22,
                    child: GlyphIcon(n.glyph, size: 20, color: Tokens.fgDim),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          n.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.label.copyWith(
                            fontSize: 13,
                            height: 22 / 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: Tokens.fgDim,
                          ),
                        ),
                        for (final l in details)
                          monoText(
                            l,
                            maxLines: 2,
                            style: Tokens.numeric.copyWith(
                              fontSize: 11.5,
                              height: 1.35,
                              color: Tokens.fgFaint,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 8,
                    children: [
                      monoText(
                        n.main,
                        maxLines: 1,
                        style: Tokens.numeric.copyWith(
                          fontSize: 14,
                          height: 22 / 14,
                          color: Tokens.fg,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: ShapeDecoration(
                          color: qc.withValues(alpha: Tokens.semanticWash),
                          shape: Tokens.pill,
                        ),
                        child: MetaLine.text(
                          n.quality,
                          maxLines: 1,
                          style: Tokens.label.copyWith(
                            fontSize: 11.5,
                            height: 16 / 11.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: qc,
                          ),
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
