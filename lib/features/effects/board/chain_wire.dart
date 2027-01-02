import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import 'fx_parts.dart';

/// The chain's wire, from Input to Output, down the left of [children]:
/// each draws its own node on it.
class ChainWire extends StatelessWidget {
  const ChainWire({super.key, required this.children, this.foot = 17});

  final List<Widget> children;

  /// How far over the foot the wire ends, at the last node.
  final double foot;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: 9,
        width: 2,
        top: 17,
        bottom: foot,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: Tokens.lineRef,
            shape: Tokens.shape(1),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );
}

/// A node on the wire, centred 18 left of the item, on its middle.
class WireNode extends StatelessWidget {
  const WireNode({super.key, required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: -18 - size / 2,
    top: 0,
    bottom: 0,
    child: Center(
      child: SizedBox.square(dimension: size, child: child),
    ),
  );
}

/// A dot with a ring of the rack's surface around it, so the wire stops
/// short of it.
class WireDot extends StatelessWidget {
  const WireDot({super.key, required this.fill, this.ring, this.ringWidth = 0});

  final Color fill;
  final Color? ring;
  final double ringWidth;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: fill,
      shape: CircleBorder(
        side: ring == null
            ? BorderSide.none
            : BorderSide(
                color: ring!,
                width: ringWidth,
                strokeAlign: BorderSide.strokeAlignInside,
              ),
      ),
      shadows: [BoxShadow(color: Tokens.surface, spreadRadius: 3)],
    ),
  );
}

/// An end of the wire, Input or Output, with what comes in or where it
/// goes.
class WirePort extends StatelessWidget {
  const WirePort({
    super.key,
    required this.label,
    required this.chip,
    this.trailing,
  });

  final String label, chip;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label:
        '$label: $chip${trailing == null ? '' : ', ${metaSpoken(trailing!)}'}',
    excludeSemantics: true,
    child: SizedBox(
      height: 34,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          WireNode(
            size: 14,
            child: WireDot(
              fill: Tokens.surface,
              ring: Tokens.accent,
              ringWidth: 2.5,
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(left: 2, right: 4),
              child: Row(
                spacing: 8,
                children: [
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (trailing == null)
                    Flexible(child: FxTag(chip, mono: true))
                  else ...[
                    FxTag(chip, mono: true),
                    Expanded(
                      child: MetaLine.text(
                        trailing!,
                        overflow: TextOverflow.clip,
                        textAlign: TextAlign.right,
                        style: fxCap(mono: true),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
