import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// The two registers of the design language. [stage] is the expressive
/// one (Now Playing, the first run, navigation): springs that overshoot a
/// little, large shapes. [workbench] is the dense one (the rack, the
/// queue, settings, the console): springs that settle without a bounce.
enum StudioRegister { stage, workbench }

/// How far a spring moves things: [fast] for small parts (a handle, a
/// chip), [normal] for a component, [slow] for a panel or a page.
enum SpringSpeed { fast, normal, slow }

/// The Material 3 Expressive motion scheme as springs.
///
/// Spatial springs move, resize and reshape things; the expressive
/// scheme ([StudioRegister.stage]) overshoots, the standard one
/// ([StudioRegister.workbench]) does not. Effects springs animate
/// colour and opacity and never overshoot. Values follow the M3
/// motion tokens (stiffness, damping ratio, unit mass).
class StudioSprings {
  StudioSprings._();

  static SpringDescription _spring(double stiffness, double ratio) =>
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: ratio,
      );

  /// A spring that moves or reshapes something in [register].
  static SpringDescription spatial(
    StudioRegister register, [
    SpringSpeed speed = SpringSpeed.normal,
  ]) => switch ((register, speed)) {
    (StudioRegister.stage, SpringSpeed.fast) => _spring(800, 0.6),
    (StudioRegister.stage, SpringSpeed.normal) => _spring(380, 0.8),
    (StudioRegister.stage, SpringSpeed.slow) => _spring(200, 0.8),
    (StudioRegister.workbench, SpringSpeed.fast) => _spring(1400, 0.9),
    (StudioRegister.workbench, SpringSpeed.normal) => _spring(700, 0.9),
    (StudioRegister.workbench, SpringSpeed.slow) => _spring(300, 0.9),
  };

  /// The spring of the whole of Now Playing, open and closed: it arrives
  /// without a bounce.
  static const SpringDescription surface = SpringDescription(
    mass: 1,
    stiffness: 300,
    damping: 35,
  );

  /// A spring for colour and opacity: critically damped, so it never
  /// overshoots, in either register.
  static SpringDescription effects([SpringSpeed speed = SpringSpeed.normal]) =>
      switch (speed) {
        SpringSpeed.fast => _spring(3800, 1),
        SpringSpeed.normal => _spring(1600, 1),
        SpringSpeed.slow => _spring(800, 1),
      };

  /// Drives [controller] to [target] along [spring], or jumps there when
  /// the platform asks for reduced motion. A stage spring overshoots its
  /// target: give it an `AnimationController.unbounded`, or the default
  /// 0 to 1 bounds clip the overshoot. The returned future completes
  /// when the controller settles. [velocity] is the one it starts at, a
  /// finger's; by default the one it has.
  static TickerFuture animate(
    BuildContext context,
    AnimationController controller,
    double target,
    SpringDescription spring, {
    double? velocity,
  }) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      controller.value = target;
      return TickerFuture.complete();
    }
    return controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity ?? controller.velocity,
        // Exactly there, not a hair short.
        snapToEnd: true,
        tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
      ),
    );
  }
}
