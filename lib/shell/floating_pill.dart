import 'package:flutter/material.dart';

import '../ui/tokens.dart';
import 'player_sheet.dart';

/// A pill that floats over a phone's page: the mini-player and the bar of
/// the sections. No shadow, as nowhere in the app: a ring of the page's own
/// tone keeps it off the cards that scroll behind it, until Now Playing
/// grows out from under it.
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
    final pill = Material(
      color: Tokens.surface3,
      shape: Tokens.shape(Tokens.rXl),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      ),
    );
    final sheet = PlayerSheet.maybeOf(context);
    final opening = sheet?.progress;
    return AnimatedBuilder(
      animation: opening ?? kAlwaysDismissedAnimation,
      builder: (context, pill) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: Tokens.shape(Tokens.rXl),
          shadows: [
            if ((opening?.value ?? 0) == 0)
              BoxShadow(
                color: sheet?.ground ?? Tokens.surface2,
                spreadRadius: Tokens.s4,
              ),
          ],
        ),
        child: pill,
      ),
      child: pill,
    );
  }
}
