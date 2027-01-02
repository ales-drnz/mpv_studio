import 'package:material_ui/material_ui.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../rack_edits.dart' show placeText;
import 'chain_wire.dart';
import 'fx_parts.dart';
import 'stage_preview.dart' show PreviewTag;
import 'stage_text.dart';

/// The slot between two tiles: a dashed line with "+" on the wire.
class InsertSlot extends StatelessWidget {
  const InsertSlot({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Insert a stage here',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: SizedBox(
          height: 22,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              WireNode(
                size: 24,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Tokens.accent,
                    shape: const CircleBorder(),
                    shadows: [
                      BoxShadow(color: Tokens.surface, spreadRadius: 3),
                    ],
                  ),
                  child: Center(
                    child: GlyphIcon(
                      Glyphs.fxPlus,
                      size: 16,
                      strokeWidth: 2.6,
                      color: Tokens.onAccent,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(
                      child: CustomPaint(
                        size: const Size.fromHeight(2),
                        painter: _Dashes(Tokens.accentDim),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Insert stage here',
                        style: Tokens.label.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: Tokens.fg,
                        ),
                      ),
                    ),
                    const FxKey('/'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Dashes extends CustomPainter {
  _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 12) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset((x + 6).clamp(0, size.width), size.height / 2),
        p,
      );
    }
  }

  @override
  bool shouldRebuildSemantics(_Dashes oldDelegate) => false;

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// The way to the stage browser, at the foot of the chain.
class AddStageField extends StatelessWidget {
  const AddStageField({super.key, required this.onTap, this.phone = false});

  final VoidCallback onTap;

  /// The phone's: 48 high, no key to show.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: true,
      label: 'Add stage',
      hint: 'Slash',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.inset,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: phone ? 48 : 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 10,
                children: [
                  GlyphIcon(
                    phone ? Glyphs.fxPlus : Glyphs.fxSearch,
                    size: 18,
                    color: Tokens.fgFaint,
                  ),
                  Expanded(
                    child: Text(
                      'Add stage…',
                      style: Tokens.body.copyWith(color: Tokens.fgFaint),
                    ),
                  ),
                  if (!phone) const FxKey('/'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a stage was just removed: a hatched row with its undo, for a
/// few seconds.
class GoneStage extends StatelessWidget {
  const GoneStage({super.key, required this.text, required this.onUndo});

  final String text;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Container(
    height: 26,
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(
      color: Tokens.inset,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: CustomPaint(
      painter: _Hatch(Tokens.line),
      child: Padding(
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fxCap(),
              ),
            ),
            Semantics(
              button: true,
              label: 'Undo: put it back',
              excludeSemantics: true,
              onTap: onUndo,
              child: InkWell(
                onTap: onUndo,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    'Undo',
                    style: Tokens.label.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: Tokens.fg,
                      decoration: TextDecoration.underline,
                      decorationColor: Tokens.fg,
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

/// Thin lines at 135°, 7 apart: the board's hatching.
class _Hatch extends CustomPainter {
  _Hatch(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width + 10; x += 7 * 1.414) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRebuildSemantics(_Hatch oldDelegate) => false;

  @override
  bool shouldRepaint(_Hatch old) => old.color != color;
}

/// The stage focused in the browser, where it would go: a ghost tile
/// with a hollow node on the wire.
class GhostStage extends StatelessWidget {
  const GhostStage({
    super.key,
    required this.d,
    required this.place,
    this.after,
  });

  final FilterDescriptor d;
  final int place;
  final String? after;

  @override
  Widget build(BuildContext context) {
    final at = placeText(place);
    final e = d.create();
    return Semantics(
      container: true,
      label:
          'Preview: ${stageTitle(e)} at $at${after == null ? '' : ', after $after'}',
      excludeSemantics: true,
      child: SizedBox(
        height: 52,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            WireNode(
              size: 12,
              child: WireDot(
                fill: Tokens.surface,
                ring: Tokens.accent,
                ringWidth: 2.5,
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: Tokens.accentWash,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Tokens.rSm),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 16,
                        child: Text(at, style: fxCap(mono: true)),
                      ),
                      GlyphIcon(stageGlyph(e), size: 20, color: Tokens.fg),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stageTitle(e),
                              style: Tokens.body.copyWith(
                                fontSize: 13.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            MetaLine(
                              ['at $at', if (after != null) 'after $after'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.numeric.copyWith(
                                fontSize: 11,
                                height: 1.35,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PreviewTag(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chain after the slot, folded into a line while the browser shows.
class MoreBelow extends StatelessWidget {
  const MoreBelow({
    super.key,
    required this.count,
    required this.names,
    required this.onTap,
  });

  final int count;
  final List<String> names;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    return Semantics(
      button: true,
      label: '$count more below: ${names.join(', ')}. Close the browser.',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Tokens.inset,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(Glyphs.fxDown, size: 16, color: Tokens.fgDim),
                Text(
                  '$count more below',
                  style: Tokens.body.copyWith(
                    fontSize: 12,
                    color: Tokens.fgDim,
                  ),
                ),
                Expanded(
                  child: MetaLine(
                    names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: fxCap(mono: true),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The browser in place in the phone's chain, at its slot: a card with a
/// hollow node on the wire.
class InlineBrowser extends StatelessWidget {
  const InlineBrowser({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: ShapeDecoration(
          // The board's list on the page tone.
          color: Tokens.bg,
          shape: Tokens.shape(Tokens.rMd),
        ),
        child: child,
      ),
      Positioned(
        left: -24,
        top: 24,
        width: 12,
        height: 12,
        child: WireDot(
          fill: Tokens.surface,
          ring: Tokens.accent,
          ringWidth: 2.5,
        ),
      ),
    ],
  );
}
