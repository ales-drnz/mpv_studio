import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// The transition shape of going into something and back out of it: a
/// gentle fade plus a short horizontal slide. [SectionSwitcher] uses it (a
/// list to detail swap, as in `TwoPane`), and the pages over the app.
const Duration kNavTransition = Tokens.motionMedium;
const Offset kNavSlideOffset = Offset(0.04, 0);

/// [child] on its way in, or out as [animation] goes back.
Widget navTransition(Animation<double> animation, Widget child) {
  return FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: kNavSlideOffset,
        end: Offset.zero,
      ).animate(animation),
      child: child,
    ),
  );
}

/// Animates the in-page swap between a list and a detail drawn over it
/// (`TwoPane` on narrow windows) so the detail doesn't just snap in: the
/// flat equivalent of a push transition, without leaving the section's
/// shell.
///
/// The [child] must change its key when the view changes (e.g.
/// `KeyedSubtree(key: ValueKey(pushedIndex), …)`), otherwise there's
/// nothing for the switcher to cross-fade between.
class SectionSwitcher extends StatelessWidget {
  final Widget child;
  const SectionSwitcher({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Tokens.motion(context, kNavTransition),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => navTransition(animation, child),
      // Full-bleed section bodies: let each child fill the stage instead of
      // the default centred layout, and keep the outgoing one beneath.
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topLeft,
        children: [
          for (final c in previousChildren) Positioned.fill(child: c),
          ?currentChild,
        ],
      ),
      child: child,
    );
  }
}
