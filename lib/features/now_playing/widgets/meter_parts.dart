import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/info_pill.dart';
import '../../../ui/widgets/meta_line.dart';

/// The heading of a meter: 28 high, 12 semibold in the dim tone, then
/// whatever follows it.
class MeterHead extends StatelessWidget {
  const MeterHead(this.title, {super.key, this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final name = MetaLine.text(
      title,
      overflow: TextOverflow.clip,
      style: Tokens.label.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Tokens.fgDim,
      ),
    );
    return SizedBox(
      height: 28,
      child: trailing.isEmpty
          // On its own it scales down to its column in a large text.
          ? Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: FittedBox(fit: BoxFit.scaleDown, child: name),
            )
          : Row(spacing: 8, children: [name, ...trailing]),
    );
  }
}

/// Values read off a meter, in a pill: one cell each, of a fixed width, so
/// that it stands still while they change.
class MeterReadout extends StatelessWidget {
  const MeterReadout(this.text, {super.key});

  /// The values, parted by [metaSeparator].
  final String text;

  @override
  Widget build(BuildContext context) => InfoPill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, value) in text.split(metaSeparator).indexed) ...[
          if (i > 0)
            Container(
              width: 1,
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: Tokens.lineRef,
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56),
            child: Text(
              value,
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              style: InfoPill.figures,
            ),
          ),
        ],
      ],
    ),
  );
}

/// The boxes of a column of readings, sharing its height: the columns
/// beside each other line up, on a phone as on a wide window.
class MeterBoxes extends StatelessWidget {
  const MeterBoxes(this.boxes, {super.key, this.across = false});

  final List<Widget> boxes;

  /// Side by side, where there is no room for a column.
  final bool across;

  @override
  Widget build(BuildContext context) => Flex(
    direction: across ? Axis.horizontal : Axis.vertical,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      for (final box in boxes)
        Expanded(flex: box is AddMeter ? 2 : 1, child: box),
    ],
  );
}

/// A reading of a meter in a box: its name over its figures, in the
/// middle of the height it is given, larger in a taller box and scaled
/// down where they do not fit.
class MeterBox extends StatelessWidget {
  const MeterBox({
    super.key,
    required this.label,
    required this.reading,
    this.tone,
  });

  final String label;

  /// The tone the reading has on the bar.
  final Color? tone;
  final Widget Function(double size) reading;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = (c.maxHeight * 0.28).clamp(14.0, 20.0);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: ShapeDecoration(
          color: _boxTone,
          shape: Tokens.shape(Tokens.rSm),
        ),
        // A large text scales down to the box.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: math.max(0, c.maxWidth - 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: Tokens.label.copyWith(
                          fontSize: 11,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                    if (tone != null)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: ShapeDecoration(
                          color: tone,
                          shape: Tokens.shape(1.5),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 1),
                reading(size),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The tone of a [MeterBox].
Color get _boxTone => Tokens.palette.isDark ? Tokens.surface2 : Tokens.inset;

/// In place of the two live readings when the chain has no meter: adds
/// it. Takes their room.
class AddMeter extends StatelessWidget {
  const AddMeter({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Turn on the live loudness meter',
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: 'Adds the loudness meter to the effect chain',
      child: FocusRing(
        shape: Tokens.shape(Tokens.rSm),
        child: Material(
          color: Tokens.tonal,
          shape: Tokens.shape(Tokens.rSm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                child: Text(
                  'Turn on live meter',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: Tokens.label.copyWith(
                    fontSize: 11.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onTonal,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
