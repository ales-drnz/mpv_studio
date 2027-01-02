import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../rack_edits.dart' show placeText;
import 'chain_wire.dart';
import 'fx_parts.dart';
import 'stage_levels.dart';
import 'stage_meters.dart';
import 'stage_text.dart';

/// A stage on the wire: its place, its title over its live line, its
/// micro meter, power, and the menu under the pointer.
class StageTile extends StatefulWidget {
  const StageTile({
    super.key,
    required this.index,
    required this.of,
    required this.effect,
    required this.selected,
    required this.levels,
    required this.onTap,
    required this.onPower,
    required this.onMenu,
    this.phone = false,
  });

  /// Power and the menu at the finger's size, the menu always there.
  final bool phone;

  final int index, of;
  final AudioEffect effect;
  final bool selected;
  final StageLevels? levels;
  final VoidCallback onTap, onPower;
  final void Function(Rect at) onMenu;

  @override
  State<StageTile> createState() => _StageTileState();
}

class _StageTileState extends State<StageTile> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.effect;
    final on = e.enabled;
    final title = stageTitle(e);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
    );
    final color = widget.selected ? Tokens.selected : Tokens.inset;
    final faint = on
        ? null
        : widget.selected
        ? Tokens.fgDim
        : Tokens.fgFaint;
    final quiet = widget.selected ? Tokens.fg : Tokens.fgDim;
    final levels = widget.levels;
    final more = widget.phone || widget.selected || _hover || _focus;
    final row = Row(
      children: [
        SizedBox(
          width: 16,
          child: Text(
            placeText(widget.index),
            style: Tokens.numeric.copyWith(
              fontSize: 11,
              color: widget.selected ? quiet : Tokens.fgFaint,
            ),
          ),
        ),
        const SizedBox(width: 8),
        GlyphIcon(stageGlyph(e), size: 20, color: faint ?? Tokens.fg),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tokens.body.copyWith(
                  fontSize: 13.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: faint ?? Tokens.fg,
                ),
              ),
              levels == null
                  ? MetaLine.text(
                      stageLine(e),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.numeric.copyWith(
                        fontSize: 11,
                        height: 1.35,
                        color: faint ?? quiet,
                      ),
                    )
                  : ListenableBuilder(
                      listenable: levels,
                      builder: (context, _) => MetaLine.text(
                        stageLine(e, levels: levels),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          height: 1.35,
                          color: faint ?? quiet,
                        ),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _MicroMeter(
          levels: on ? levels : null,
          reduction: stageTransfer(e)?.reduces ?? false,
        ),
        const SizedBox(width: 8),
        FxIconButton(
          glyph: Glyphs.power,
          tooltip: on ? 'Switch $title off' : 'Switch $title on',
          selected: on,
          size: widget.phone ? 40 : 28,
          iconSize: widget.phone ? 20 : 18,
          color: on ? Tokens.accent : Tokens.fgFaint,
          onTap: widget.onPower,
        ),
        if (more) ...[
          SizedBox(width: widget.phone ? 0 : 4),
          Builder(
            builder: (context) => FxIconButton(
              glyph: Glyphs.moreV,
              tooltip: 'More for $title',
              size: widget.phone ? 32 : 28,
              iconSize: 18,
              color: quiet,
              onTap: () => widget.onMenu(menuAnchor(context)),
            ),
          ),
        ],
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (f) => setState(() => _focus = f),
        child: SizedBox(
          height: 52,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              WireNode(
                size: 10,
                child: on
                    ? WireDot(fill: Tokens.accent)
                    : WireDot(
                        fill: Tokens.surface,
                        ring: Tokens.lineRef,
                        ringWidth: 2,
                      ),
              ),
              Positioned.fill(
                child: Semantics(
                  button: true,
                  selected: widget.selected,
                  label:
                      'Stage ${widget.index} of ${widget.of}: $title, '
                      '${metaSpoken(stageLine(e, levels: levels))}',
                  onTap: widget.onTap,
                  child: FocusRing(
                    shape: shape,
                    child: Material(
                      color: color,
                      shape: shape,
                      child: InkWell(
                        onTap: widget.onTap,
                        onSecondaryTapUp: (d) =>
                            widget.onMenu(d.globalPosition & Size.zero),
                        customBorder: shape,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10, right: 6),
                          child: row,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tile's meter after the stage: two 3 px bars, 24 high; for a
/// compressor, the gain it takes off, in amber from the top.
class _MicroMeter extends StatelessWidget {
  const _MicroMeter({required this.levels, required this.reduction});

  final StageLevels? levels;
  final bool reduction;

  @override
  Widget build(BuildContext context) {
    final l = levels;
    Widget bars() {
      double fill(double db) => ((db + 60) / 60).clamp(0.0, 1.0);
      final List<double> v;
      if (l == null) {
        v = const [0, 0];
      } else if (reduction) {
        final f = grShare(l.reduction ?? 0);
        v = [f, f];
      } else {
        v = [fill(l.post.left), fill(l.post.right)];
      }
      return Row(
        spacing: 2,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final f in v)
            Container(
              width: 3,
              height: 24,
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                color: Tokens.palette.isDark
                    ? Tokens.surface4
                    : Tokens.surface3,
                shape: Tokens.shape(1.5),
              ),
              alignment: reduction
                  ? Alignment.topCenter
                  : Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: f,
                widthFactor: 1,
                child: ColoredBox(
                  color: reduction
                      ? Tokens.amber
                      : Tokens.fg.withValues(alpha: 0.8),
                ),
              ),
            ),
        ],
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: 8,
        height: 24,
        child: l == null
            ? bars()
            : RepaintBoundary(
                child: ListenableBuilder(
                  listenable: l,
                  builder: (context, _) => bars(),
                ),
              ),
      ),
    );
  }
}
