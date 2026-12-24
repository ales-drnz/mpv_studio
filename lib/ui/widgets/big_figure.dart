import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// A large figure with its unit beside it. With nothing to read, the dash
/// takes the unit's size and tone, on the figure's own line: as large as a
/// figure it would look like a stray line.
class BigFigure extends StatelessWidget {
  const BigFigure(
    this.value, {
    super.key,
    required this.style,
    required this.unitStyle,
    this.unit,
    this.spacing = 4,
  });

  /// The figure, or [Tokens.noValue].
  final String value;
  final String? unit;
  final TextStyle style, unitStyle;
  final double spacing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    spacing: spacing,
    children: [
      Text(
        value,
        style: value == Tokens.noValue ? unitStyle : style,
        // The line is as high with a figure as without.
        strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
      ),
      if (unit case final unit?) Text(unit, style: unitStyle),
    ],
  );
}
