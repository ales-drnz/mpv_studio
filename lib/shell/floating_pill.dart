import 'package:material_ui/material_ui.dart';

import '../ui/tokens.dart';

/// A pill that floats over a phone's page: the mini-player and the bar of
/// the sections. No shadow and no outline: the tone of the menus sets it off
/// the cards that scroll behind it.
class FloatingPill extends StatelessWidget {
  const FloatingPill({
    super.key,
    this.padding = Tokens.s8,
    required this.child,
  });

  static const double height = 64;

  final double padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Tokens.tonal,
      shape: Tokens.shape(Tokens.rXl),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      ),
    );
  }
}
