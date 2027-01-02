import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'widgets/section_switcher.dart';

/// How a page comes over the app where the platform has no way of its own
/// (a desktop, the web): the same short fade and slide as a detail in its
/// section. Phones keep the system's, with its back gesture.
class StudioPageTransition extends PageTransitionsBuilder {
  const StudioPageTransition();

  @override
  Duration get transitionDuration => Tokens.motionLong;

  @override
  Duration get reverseTransitionDuration => Tokens.motionMedium;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => MediaQuery.disableAnimationsOf(context)
      ? child
      : navTransition(
          animation.drive(CurveTween(curve: Curves.easeOutCubic)),
          child,
        );
}
