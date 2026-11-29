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
  /// when the controller settles.
  static TickerFuture animate(
    BuildContext context,
    AnimationController controller,
    double target,
    SpringDescription spring,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      controller.value = target;
      return TickerFuture.complete();
    }
    return controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        controller.velocity,
        tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
      ),
    );
  }
}

/// How tightly lists, tables and toolbars pack their rows.
///
/// [compact] only applies with a pointer: on touch it reads as
/// [standard], so every target stays at least 48 high.
enum StudioDensity {
  comfortable,
  standard,
  compact;

  /// The height of a single line row (a queue row, a settings row, a log
  /// line group) at this density.
  double rowHeight({required bool touch}) => switch (_effective(touch)) {
    StudioDensity.comfortable => 56,
    StudioDensity.standard => 48,
    StudioDensity.compact => 36,
  };

  /// The height of a page or panel toolbar at this density.
  double toolbarHeight({required bool touch}) =>
      _effective(touch) == StudioDensity.comfortable ? 64 : 56;

  StudioDensity _effective(bool touch) =>
      touch && this == StudioDensity.compact ? StudioDensity.standard : this;
}

/// Hands a [StudioDensity] down the tree; [of] reads
/// [StudioDensity.standard] where none is set.
class DensityScope extends InheritedWidget {
  const DensityScope({super.key, required this.density, required super.child});

  final StudioDensity density;

  static StudioDensity of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DensityScope>()?.density ??
      StudioDensity.standard;

  @override
  bool updateShouldNotify(DensityScope oldWidget) =>
      density != oldWidget.density;
}
