import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// The room a menu keeps from the window's edges.
const double _margin = Tokens.s8;

/// Where a menu of size [menu] goes for [anchor] inside [bounds]: under it
/// and from its left edge on, so a click (an [anchor] with no size) has the
/// menu's corner at the pointer. With no room on the right it ends at the
/// anchor's right edge; with no room below it goes above. Only a menu that
/// fits on neither side slides, by as little as it takes.
Offset menuOffset({
  required Rect anchor,
  required Size menu,
  required Rect bounds,
}) {
  double place(
    double after,
    double before,
    double extent,
    double lo,
    double hi,
  ) {
    if (after + extent <= hi && after >= lo) return after;
    if (before - extent >= lo && before <= hi) return before - extent;
    return after.clamp(lo, math.max(lo, hi - extent));
  }

  return Offset(
    place(anchor.left, anchor.right, menu.width, bounds.left, bounds.right),
    place(anchor.bottom, anchor.top, menu.height, bounds.top, bounds.bottom),
  );
}

/// Opens [items] as a menu at [anchor], in the root navigator's
/// coordinates, and returns the value picked. A
/// field's menu gives its [width]. Flutter's own `showMenu`
/// opens leftwards from the right half of the window even with room on the
/// right, and near the foot slides the menu up over the pointer, far from
/// where it was asked for.
Future<T?> showAnchoredMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<PopupMenuEntry<T>> items,
  required EdgeInsets padding,
  double? width,
  double radius = Tokens.rLg,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final words = MaterialLocalizations.of(context);
  return navigator.push(
    _MenuRoute<T>(
      anchor: anchor,
      items: items,
      padding: padding,
      width: width,
      radius: radius,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      duration: Tokens.motion(context, Tokens.motionShort),
      barrierLabel: words.menuDismissLabel,
      semanticLabel: words.popupMenuLabel,
    ),
  );
}

class _MenuRoute<T> extends PopupRoute<T> {
  _MenuRoute({
    required this.anchor,
    required this.items,
    required this.padding,
    required this.width,
    required this.radius,
    required this.themes,
    required this.duration,
    required this.barrierLabel,
    required this.semanticLabel,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final Rect anchor;
  final List<PopupMenuEntry<T>> items;
  final EdgeInsets padding;
  final double? width;
  final double radius;
  final CapturedThemes themes;
  final Duration duration;
  final String semanticLabel;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => duration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
    child: child,
  );

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    return CustomSingleChildLayout(
      delegate: _MenuLayout(
        anchor,
        media.padding +
            EdgeInsets.only(bottom: media.viewInsets.bottom) +
            const EdgeInsets.all(_margin),
        DisplayFeatureSubScreen.avoidBounds(media).toList(),
      ),
      child: themes.wrap(
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: width ?? 112,
            maxWidth: width ?? 280,
          ),
          child: IntrinsicWidth(
            stepWidth: width == null ? 56 : null,
            child: Semantics(
              role: SemanticsRole.menu,
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: semanticLabel,
              child: Material(
                // The tonal step: it stands off the rows and cards under it
                // in both themes, and its own text (onTonal) reads 8.5:1 or
                // more.
                color: Tokens.tonal,
                shape: Tokens.shape(radius),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: padding,
                  child: ListBody(children: items),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout(this.anchor, this.insets, this.hinges);

  final Rect anchor;
  final EdgeInsets insets;

  /// What splits a folding screen: a menu stays on the anchor's side.
  final List<Rect> hinges;

  Rect _bounds(Size size) {
    final window = Offset.zero & size;
    Rect side = window;
    var nearest = double.infinity;
    for (final s in DisplayFeatureSubScreen.subScreensInBounds(
      window,
      hinges,
    )) {
      final d = (s.center - anchor.center).distanceSquared;
      if (s.contains(anchor.center) || d < nearest) {
        side = s;
        nearest = s.contains(anchor.center) ? -1 : d;
      }
    }
    return side.intersect(insets.deflateRect(window));
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(_bounds(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      menuOffset(anchor: anchor, menu: childSize, bounds: _bounds(size));

  @override
  bool shouldRelayout(_MenuLayout old) =>
      old.anchor != anchor || old.insets != insets || old.hinges != hinges;
}
