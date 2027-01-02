import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// A small filled pill for something read, not pressed: [height] high,
/// no outline, its content centred.
class InfoPill extends StatelessWidget {
  const InfoPill({super.key, required this.child});

  final Widget child;

  static const double height = 22;

  /// Figures in a pill, on the middle of its height.
  static TextStyle get figures => Tokens.numeric.copyWith(
    fontSize: 11.5,
    height: 1,
    leadingDistribution: TextLeadingDistribution.even,
    color: Tokens.fg,
  );

  /// Words in a pill.
  static TextStyle get words => Tokens.label.copyWith(
    fontSize: 11.5,
    height: 1,
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w600,
    color: Tokens.fgDim,
  );

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: height),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: ShapeDecoration(color: Tokens.accentWash, shape: Tokens.pill),
    child: Align(widthFactor: 1, heightFactor: 1, child: child),
  );
}
