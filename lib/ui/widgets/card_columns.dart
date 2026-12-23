import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Its [children] in two columns of the same width, [gap] apart: each one
/// goes, in order, under the column that is shorter so far, so the two
/// end about level whatever the children hold.
class CardColumns extends MultiChildRenderObjectWidget {
  const CardColumns({super.key, required this.gap, required super.children});

  final double gap;

  @override
  RenderCardColumns createRenderObject(BuildContext context) =>
      RenderCardColumns(gap);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCardColumns renderObject,
  ) => renderObject.gap = gap;
}

class _CardParent extends ContainerBoxParentData<RenderBox> {}

/// Lays out [CardColumns].
class RenderCardColumns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CardParent>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CardParent> {
  RenderCardColumns(this._gap);

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CardParent) child.parentData = _CardParent();
  }

  Size _place(
    BoxConstraints box,
    Size Function(RenderBox, BoxConstraints) measure, {
    bool put = false,
  }) {
    final column = math.max(0.0, (box.maxWidth - _gap) / 2);
    final each = BoxConstraints.tightFor(width: column);
    var left = 0.0, right = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      final h = measure(c, each).height;
      final onLeft = left <= right;
      if (put) {
        (c.parentData! as _CardParent).offset = onLeft
            ? Offset(0, left)
            : Offset(column + _gap, right);
      }
      onLeft ? left += h : right += h;
    }
    return box.constrain(Size(box.maxWidth, math.max(left, right)));
  }

  @override
  void performLayout() => size = _place(constraints, (c, box) {
    c.layout(box, parentUsesSize: true);
    return c.size;
  }, put: true);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _place(constraints, (c, box) => c.getDryLayout(box));

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
