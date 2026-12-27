import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';

import 'waveform_viewport.dart';

/// Two fingers on the waveform: they zoom around the point between them
/// and carry the view along. One seeks, as a pointer does.
class WaveformPinch {
  /// The fingers down, by pointer.
  final _fingers = <int, Offset>{};

  /// Whether a pinch is on, until its last finger lifts: a seek waits.
  bool get active => _active;
  bool _active = false;

  /// How far apart the two are, and the point between them.
  (double, double) get _span {
    final [a, b, ...] = _fingers.values.toList();
    return ((a.dx - b.dx).abs(), (a.dx + b.dx) / 2);
  }

  void down(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length == 2) _active = true;
  }

  /// The [view] of a [width] wide meter after the move [e]; null when the
  /// move does not change it.
  WaveformViewport? move(
    PointerMoveEvent e,
    WaveformViewport view,
    double width,
  ) {
    if (!_fingers.containsKey(e.pointer)) return null;
    if (_fingers.length != 2) {
      _fingers[e.pointer] = e.localPosition;
      return null;
    }
    final (spreadBefore, middleBefore) = _span;
    _fingers[e.pointer] = e.localPosition;
    if (width <= 0) return null;
    final (spread, middle) = _span;
    // Fingers one over the other have no width to compare.
    final factor = math.max(spreadBefore, 24) / math.max(spread, 24);
    if (!view.live) {
      return view.showing(
        view.visibleSecs * factor,
        at: view.secsAtX(middleBefore, width),
        share: middle / width,
      );
    }
    final at = view.timeAtX(middleBefore, width);
    final next = view.zoomBy(factor, around: at);
    return middleBefore == middle
        ? next
        : next.scrollByPixels(middleBefore - middle, width);
  }

  void up(PointerEvent e) {
    _fingers.remove(e.pointer);
    // The last finger of a pinch does not seek as it lifts.
    if (_fingers.isEmpty) scheduleMicrotask(() => _active = false);
  }
}
