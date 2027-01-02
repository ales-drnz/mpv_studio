import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../layout/layout_scope.dart';
import '../../tokens.dart';
import 'slider_track.dart';

/// A flat custom slider in the Material 3 Expressive form: a thick pill
/// track split by a slim upright handle, with a gap either side of the
/// handle and a stop dot at the end of the inactive part.
/// Tap or drag to set; reports continuously through [onChanged] and once
/// through [onChangeEnd]. Snaps to [divisions] when given.
///
/// It is focusable: the arrow keys step it (a division, the [step], or a
/// round hundredth of the range; Shift for a tenth of that), Page Up and
/// Page Down move ten steps, Home and End jump to the ends. Screen readers see a slider
/// named [semanticLabel] with the value [semanticValue] prints. On touch
/// the hit area is a full tap target tall and the track and handle grow to
/// fit a finger; with a pointer the slider stays dense.
class AppSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;

  /// Where values sit along the track.
  final SliderScale scale;

  /// The value an arrow key moves; null for a round hundredth of the
  /// range (on a [SliderScale.log] track, a hundredth of the track).
  final double? step;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? semanticLabel;
  final String Function(double value)? semanticValue;

  const AppSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.scale = SliderScale.linear,
    this.step,
    this.enabled = true,
    this.onChangeEnd,
    this.semanticLabel,
    this.semanticValue,
  });

  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider> {
  /// The value under the finger during a drag.
  double? _dragged;

  static const double _pointerHeight = 32;
  static const double _gap = 4;

  bool _focused = false;

  SliderTrack get _track => SliderTrack(
    min: widget.min,
    max: widget.max,
    scale: widget.scale,
    divisions: widget.divisions,
    step: widget.step,
  );

  String _describe(double v) =>
      widget.semanticValue?.call(v) ?? v.toStringAsFixed(1);

  void _nudge(double times, {bool fine = false}) {
    final next = _track.stepped(widget.value, times, fine: fine);
    if (next == widget.value) return;
    widget.onChanged(next);
    widget.onChangeEnd?.call(next);
  }

  void _jump(double to) {
    if (to == widget.value) return;
    widget.onChanged(to);
    widget.onChangeEnd?.call(to);
  }

  /// Arrows step (Shift for a tenth of a step), Page Up and Page Down
  /// move ten steps, Home and End jump to the ends.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final fine = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      _nudge(1, fine: fine);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      _nudge(-1, fine: fine);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _nudge(10);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _nudge(-10);
    } else if (key == LogicalKeyboardKey.home) {
      _jump(widget.min);
    } else if (key == LogicalKeyboardKey.end) {
      _jump(widget.max);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final enabled = widget.enabled;
    // On touch the track, the handle and the grab band grow to fit a
    // finger.
    final touch = context.layout.isTouch;
    final bar = touch ? 12.0 : 8.0;
    final thumb = touch ? 6.0 : 4.0;
    final handleH = touch ? 40.0 : 28.0;
    final height = math.max(_pointerHeight, context.layout.minTap);
    final track = _track;
    final up = track.stepped(value, 1), down = track.stepped(value, -1);
    return Semantics(
      slider: true,
      enabled: enabled,
      label: widget.semanticLabel,
      value: _describe(value),
      increasedValue: _describe(up),
      decreasedValue: _describe(down),
      onIncrease: enabled && up != value ? () => _nudge(1) : null,
      onDecrease: enabled && down != value ? () => _nudge(-1) : null,
      child: Focus(
        canRequestFocus: enabled,
        onKeyEvent: _onKey,
        onFocusChange: (f) => setState(() => _focused = f),
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          child: LayoutBuilder(
            builder: (context, c) {
              final span = (c.maxWidth - thumb).clamp(1.0, double.infinity);
              final frac = track.at(value);

              double valueAt(double dx) {
                final t = ((dx - thumb / 2) / span).clamp(0.0, 1.0);
                return track.snap(track.valueAt(t));
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: enabled
                    ? (d) => widget.onChanged(valueAt(d.localPosition.dx))
                    : null,
                onTapUp: enabled && widget.onChangeEnd != null
                    ? (d) => widget.onChangeEnd!(valueAt(d.localPosition.dx))
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (d) {
                        _dragged = valueAt(d.localPosition.dx);
                        widget.onChanged(_dragged!);
                      }
                    : null,
                // The last dragged value: the parent may not have rebuilt
                // with it yet (it updates asynchronously).
                onHorizontalDragEnd: enabled && widget.onChangeEnd != null
                    ? (_) {
                        widget.onChangeEnd!(_dragged ?? widget.value);
                        _dragged = null;
                      }
                    : null,
                child: SizedBox(
                  height: height,
                  width: double.infinity,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Inactive track, after the handle and its gap.
                      Positioned(
                        left: (frac * span + thumb + _gap).clamp(
                          0.0,
                          c.maxWidth,
                        ),
                        right: 0,
                        child: Container(
                          height: bar,
                          alignment: Alignment.centerRight,
                          padding: EdgeInsets.only(right: bar / 2 - 2),
                          decoration: ShapeDecoration(
                            color: enabled ? Tokens.trackOff : Tokens.surface4,
                            shape: Tokens.pill,
                          ),
                          // The stop dot marks the end of the range.
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: ShapeDecoration(
                              color: enabled ? Tokens.accent : Tokens.fgFaint,
                              shape: const CircleBorder(),
                            ),
                          ),
                        ),
                      ),
                      // Active track, up to the handle and its gap.
                      Container(
                        height: bar,
                        width: math.max(0, frac * span - _gap),
                        decoration: ShapeDecoration(
                          color: enabled ? Tokens.accent : Tokens.fgFaint,
                          shape: Tokens.pill,
                        ),
                      ),
                      // The upright handle, ringed while focused.
                      Positioned(
                        left: frac * span,
                        child: Container(
                          width: thumb,
                          height: handleH,
                          decoration: ShapeDecoration(
                            // The keyboard's focus: a tone of its own.
                            color: !enabled
                                ? Tokens.fgFaint
                                : _focused
                                ? Tokens.accentDim
                                : Tokens.accent,
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
