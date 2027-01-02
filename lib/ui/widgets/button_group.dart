import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../layout/layout_scope.dart';
import '../studio_icon.dart';
import '../tokens.dart';
import 'focus_ring.dart';

/// The inner corner of a connected group's segments: tight, so the
/// segments read as one control, against the pill of its outer ends.
const double _innerRadius = Tokens.rXs;

/// The space between two connected segments.
const double _segmentGap = 2;

/// The outline of one segment of a connected group laid out by hand:
/// [outer] on the group's outside ends ([first] on the left, [last] on
/// the right), [inner] where it meets its neighbours.
ShapeBorder connectedSegmentShape({
  required bool first,
  required bool last,
  double outer = 16,
  double inner = 6,
}) => _segmentShape(first ? outer : inner, last ? outer : inner);

/// The outline of a part that meets another above or below it: [top]
/// and [bottom] are the radii of its two ends (a segment opening into the
/// panel under it, the panel it opens).
ShapeBorder stackedSegmentShape({
  required double top,
  required double bottom,
}) => RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(
    top: Radius.circular(top),
    bottom: Radius.circular(bottom),
  ),
);

/// One segment of a [ConnectedButtonGroup].
class ButtonGroupItem {
  const ButtonGroupItem({
    this.icon,
    this.label,
    this.tooltip,
    this.selected = false,
    required this.onPressed,
  }) : assert(icon != null || label != null);

  final IconData? icon;
  final String? label;

  /// The tooltip, and the screen reader name of an icon-only segment.
  final String? tooltip;

  /// Selected: the segment fills with the accent and rounds into a full
  /// pill, the Material 3 Expressive shape change.
  final bool selected;
  final VoidCallback? onPressed;
}

/// The Material 3 Expressive connected button group: segments 2 apart,
/// pill ends outside, tight corners inside, a selected segment in the
/// accent that morphs into a pill. It replaces a segmented control for a
/// set of modes (repeat and shuffle, views, A and B) and lines up
/// related actions (a toolbar's undo and redo).
///
/// Its height is [Tokens.controlH] with a pointer and the tap target on
/// touch.
class ConnectedButtonGroup extends StatelessWidget {
  const ConnectedButtonGroup({super.key, required this.items});

  final List<ButtonGroupItem> items;

  @override
  Widget build(BuildContext context) {
    final height = math.max(Tokens.controlH, context.layout.minTap);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: _segmentGap),
          _Segment(
            item: items[i],
            height: height,
            first: i == 0,
            last: i == items.length - 1,
          ),
        ],
      ],
    );
  }
}

/// The outline of a segment: [start] and [end] are the radii of its two
/// sides.
ShapeBorder _segmentShape(double start, double end) => RoundedRectangleBorder(
  borderRadius: BorderRadius.horizontal(
    left: Radius.circular(start),
    right: Radius.circular(end),
  ),
);

class _Segment extends StatelessWidget {
  const _Segment({
    required this.item,
    required this.height,
    required this.first,
    required this.last,
  });

  final ButtonGroupItem item;
  final double height;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final enabled = item.onPressed != null;
    final pill = height / 2;
    final textDir = Directionality.of(context);
    final (lead, trail) = textDir == TextDirection.ltr
        ? (first, last)
        : (last, first);
    final fill = item.selected ? Tokens.accent : Tokens.tonal;
    final fg = !enabled
        ? Tokens.fgFaint
        : item.selected
        ? Tokens.onAccent
        : Tokens.onTonal;
    final label = item.label;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.icon != null)
          StudioIcon(item.icon, size: Tokens.iconMd, color: fg),
        if (item.icon != null && label != null)
          const SizedBox(width: Tokens.s8),
        if (label != null)
          Text(label, style: Tokens.labelLg.copyWith(color: fg)),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      selected: item.selected,
      label: label ?? item.tooltip,
      excludeSemantics: true,
      onTap: item.onPressed,
      child: _MaybeTooltip(
        message: item.tooltip,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: item.selected ? 1 : 0),
          duration: Tokens.motion(context, Tokens.motionMedium),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) {
            final start = lead
                ? pill
                : _innerRadius + (pill - _innerRadius) * t;
            final end = trail ? pill : _innerRadius + (pill - _innerRadius) * t;
            final shape = _segmentShape(start, end);
            return FocusRing(
              shape: shape,
              child: Material(
                color: fill,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: item.onPressed,
                  customBorder: shape,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: height,
                      minWidth: height,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: label == null ? Tokens.s8 : Tokens.s16,
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: content,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The Material 3 Expressive floating toolbar: a pill that floats over
/// the content with the actions of a mode (a multiple selection, a waveform
/// edit). [vibrant] draws it in the accent, which says "a mode is on";
/// the standard one is a raised tonal surface. Children get the matching
/// icon and text colours.
class FloatingToolbar extends StatelessWidget {
  const FloatingToolbar({
    super.key,
    required this.children,
    this.vibrant = false,
    this.semanticLabel,
  });

  final List<Widget> children;
  final bool vibrant;
  final String? semanticLabel;

  /// The toolbar's height with a pointer; touch adds the tap target.
  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final fg = vibrant ? Tokens.onAccent : Tokens.fg;
    final h = math.max(height, context.layout.minTap + Tokens.s8);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: Material(
        color: vibrant ? Tokens.accent : Tokens.surface3,
        shape: Tokens.pill,
        clipBehavior: Clip.antiAlias,
        child: IconTheme.merge(
          data: IconThemeData(color: fg, size: Tokens.iconMd),
          child: DefaultTextStyle.merge(
            style: Tokens.labelLg.copyWith(color: fg),
            child: SizedBox(
              height: h,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MaybeTooltip extends StatelessWidget {
  const _MaybeTooltip({required this.message, required this.child});

  final String? message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = message;
    return m == null || m.isEmpty ? child : Tooltip(message: m, child: child);
  }
}
