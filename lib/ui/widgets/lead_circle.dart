import 'package:material_ui/material_ui.dart';

import '../studio_icon.dart';
import '../tokens.dart';

/// The icon in a circle that leads a [LeadTile] or a header (a sign-in
/// form): [Tokens.leadSize] across by default, the field tone with the
/// icon in [Tokens.fg], inverted on a selection fill.
class LeadCircle extends StatelessWidget {
  const LeadCircle({
    super.key,
    required this.icon,
    this.size = Tokens.leadSize,
    this.selected = false,
  });

  final IconData icon;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: selected ? Tokens.onAccentContainer : Tokens.surface3,
          shape: const CircleBorder(),
        ),
        child: StudioIcon(
          icon,
          size: size > Tokens.leadSize ? Tokens.iconLg : Tokens.iconMd,
          color: selected ? Tokens.accentContainer : Tokens.fg,
        ),
      ),
    );
  }
}
