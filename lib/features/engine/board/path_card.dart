import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../effects/board/fx_parts.dart';
import '../signal_path.dart';
import 'engine_parts.dart';

class PathCard extends StatelessWidget {
  const PathCard({
    super.key,
    required this.path,
    this.narrow = false,
    this.onSetting,
    this.onLink,
  });

  final SignalPath path;

  /// The space between two steps, the link's.
  static const double gap = 16;

  /// Two rows of steps, three in each.
  final bool narrow;
  final ValueChanged<String>? onSetting;
  final ValueChanged<EngineLink>? onLink;

  @override
  Widget build(BuildContext context) {
    Widget legend(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        EngineDot(c),
        Text(
          t,
          style: Tokens.body.copyWith(fontSize: 11.5, color: Tokens.fgDim),
        ),
      ],
    );
    final nodes = path.nodes;
    final half = (nodes.length + 1) ~/ 2;
    final rows = narrow && nodes.length > 3
        ? [nodes.sublist(0, half), nodes.sublist(half)]
        : [nodes];
    return EngineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 10,
              children: [
                engineHeading('Signal path'),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tooltip(
                      message: path.verdict,
                      child: EngineTag(
                        path.verdict,
                        path.perfect ? Tokens.green : Tokens.amber,
                      ),
                    ),
                  ),
                ),
                if (!narrow) ...[
                  legend(Tokens.green, 'lossless / bit-exact'),
                  legend(Tokens.amber, 'altered'),
                  legend(Tokens.red, 'lossy / clipping'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final (r, row) in rows.indexed) ...[
            if (r > 0) const SizedBox(height: Tokens.s8),
            SizedBox(
              // Taller with larger text, so the lines of a step still fit.
              height: MediaQuery.textScalerOf(context).scale(138),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, n) in row.indexed) ...[
                    // A line from the step before, box to box, at the
                    // icons' height.
                    if (i > 0)
                      SizedBox(
                        width: PathCard.gap,
                        child: CustomPaint(painter: _Link(Tokens.line2)),
                      ),
                    Expanded(
                      child: _Node(
                        node: n,
                        onTap: n.setting != null
                            ? () => onSetting?.call(n.setting!)
                            : n.link != null
                            ? () => onLink?.call(n.link!)
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The link between two steps: a plain line across the gap, box to box,
/// at the height of the icons (the middle of a card's header).
class _Link extends CustomPainter {
  _Link(this.color);

  final Color color;

  /// The middle of a card's header: its top padding and half its row.
  static const double y = 10 + 24 / 2;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, y - 1, size.width, 2),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRebuildSemantics(_Link oldDelegate) => false;

  @override
  bool shouldRepaint(_Link old) => old.color != color;
}

class _Node extends StatelessWidget {
  const _Node({required this.node, this.onTap});

  final PathNode node;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = node;
    final qc = n.grade.color;
    final mono = Tokens.numeric.copyWith(
      fontSize: 11,
      height: 1.35,
      color: Tokens.fgFaint,
    );
    final link = n.link != null;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${n.name}: ${metaSpoken(n.main)}, '
          '${n.lines.map(metaSpoken).join(', ')}. ${metaSpoken(n.quality)}.',
      child: Container(
        decoration: ShapeDecoration(
          color: Tokens.inset,
          shape: Tokens.shape(Tokens.rSm),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 24,
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(n.glyph, size: 16, color: Tokens.fgDim),
                        Expanded(
                          child: ExcludeSemantics(
                            child: Text(
                              n.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.label.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ),
                        ),
                        if (onTap != null)
                          FxIconButton(
                            glyph: link ? Glyphs.link : Glyphs.gear,
                            tooltip: link
                                ? 'Open ${n.name == 'Source' ? 'the library' : 'Effects'}'
                                : '${n.name} settings',
                            size: 26,
                            iconSize: 15,
                            color: Tokens.fgDim,
                            onTap: onTap,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: monoText(
                      n.main,
                      maxLines: 1,
                      style: Tokens.numeric.copyWith(
                        fontSize: 15,
                        height: 1.35,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  for (final l in n.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: SizedBox(
                        width: double.infinity,
                        child: ExcludeSemantics(
                          child: ClipRect(
                            child: monoText(
                              l.isEmpty ? ' ' : l,
                              maxLines: 1,
                              style: mono,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  // What the step leaves the sound, as a pill in its
                  // colour: the badge above says it at a glance.
                  ExcludeSemantics(
                    child: Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: ShapeDecoration(
                        color: qc.withValues(alpha: Tokens.semanticWash),
                        shape: Tokens.pill,
                      ),
                      child: MetaLine.text(
                        n.quality,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          height: 22 / 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: qc,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
