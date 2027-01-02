import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../tokens.dart';
import '../focus_ring.dart';

/// How large a [StudioKnob] is: six in a narrow panel, in one with room,
/// and on a large window.
enum KnobSize {
  medium(
    box: 60,
    tick: 29,
    ring: 24,
    stroke: 4,
    body: 17,
    pointer: 2.5,
    from: 5.5,
    drop: 3,
  ),
  large(
    box: 76,
    tick: 37,
    ring: 31,
    stroke: 5,
    body: 22.5,
    pointer: 3,
    from: 7.5,
    drop: 4,
  ),
  extra(
    box: 100,
    tick: 49,
    ring: 42,
    stroke: 6,
    body: 32,
    pointer: 3.5,
    from: 11,
    drop: 5,
  );

  const KnobSize({
    required this.box,
    required this.tick,
    required this.ring,
    required this.stroke,
    required this.body,
    required this.pointer,
    required this.from,
    required this.drop,
  });

  /// The side of the box, all of which takes the pointer; a scale with
  /// its ends read goes 8 lower.
  final double box;

  /// The outer radius of the scale's ticks.
  final double tick;

  /// The ring's outer radius and its stroke, and the body's radius.
  final double ring, stroke, body;

  /// The pointer's width, and the radius it starts at: it runs to the
  /// edge of the body.
  final double pointer, from;

  /// How far under the box's middle the centre is: the open foot of the
  /// ring weighs nothing.
  final double drop;
}

/// A rotary control over 0 to 1, for a value set by ear.
///
/// It turns with a vertical drag, up for more, relative to where it was: a
/// press never moves it. Shift is ten times finer at any point of the drag.
/// A double click, a Ctrl (Command) click or Delete goes back to the
/// default, Enter or F2 types a value, and the wheel, the arrows, Page Up
/// and Page Down step it. Escape during a drag puts the value back.
class StudioKnob extends StatefulWidget {
  const StudioKnob({
    super.key,
    required this.value,
    required this.label,
    this.spoken,
    this.stepped,
    this.center,
    this.defaultAt,
    this.size = KnobSize.medium,
    this.scale = const [],
    this.ends,
    this.levels,
    this.level,
    this.warns = false,
    this.onStart,
    this.onChanged,
    this.onStep,
    this.onEnd,
    this.onCancel,
    this.onReset,
    this.onType,
  });

  /// Where the value is, 0 to 1.
  final double value;

  /// Where the scale has its ticks, 0 to 1, and what its two ends read.
  final List<double> scale;
  final (String, String)? ends;

  /// A level to compare the value with, 0 to 1 on the same scale, as a
  /// thin arc inside the ring: read again each time [levels] tells. What
  /// is past the value is amber when that [warns].
  final Listenable? levels;
  final double? Function()? level;
  final bool warns;

  /// Its name, for screen readers.
  final String label;

  /// The value in words, and what a step up (+1) or down (−1) makes it.
  final String? spoken;
  final String Function(int direction)? stepped;

  /// A bipolar value's neutral point, which the ring fills from.
  final double? center;

  /// Where the default is.
  final double? defaultAt;
  final KnobSize size;

  /// A drag begins and is over: once each.
  final VoidCallback? onStart, onEnd;

  /// The drag, live. Null disables the knob.
  final ValueChanged<double>? onChanged;

  /// A step of the wheel or the keys: a tenth of one when fine, [times]
  /// of them at once.
  final void Function(int direction, {bool fine, int times})? onStep;

  /// Escape during a drag: the value from before it.
  final VoidCallback? onCancel;
  final VoidCallback? onReset;

  /// Opens the value's field.
  final VoidCallback? onType;

  /// The drag from one end to the other, with a mouse and with a finger.
  static const double travel = 200, touchTravel = 300;

  /// A wheel's notch, in the pixels a precise one adds up to.
  static const double notch = 20;

  /// Where [at] points, in radians clockwise from three o'clock.
  static double angle(double at) => math.pi * (0.75 + 1.5 * at);

  @override
  State<StudioKnob> createState() => _StudioKnobState();
}

class _StudioKnobState extends State<StudioKnob> {
  final _focus = FocusNode(debugLabel: 'knob');

  /// The pointer that turns it, and where the last move left it.
  int? _pointer;
  double _y = 0;

  /// The place of the drag in full, finer than the value it stores.
  double _at = 0;
  bool _dragging = false, _over = false, _focused = false;

  /// Whether the focus came with the pointer: the body tells it then, and
  /// the ring waits for a key.
  bool _pressed = false;

  /// The last press that did not move, for the double click.
  Duration _tapAt = const Duration(days: -1);
  Offset _tap = Offset.infinite;

  /// The wheel turns it only once the mouse has moved over it: a page
  /// scrolled under a still pointer changes nothing.
  bool _aimed = false;
  double _wheel = 0;
  Duration _wheelAt = Duration.zero;

  bool get _on => widget.onChanged != null;
  static bool get _fine => HardwareKeyboard.instance.isShiftPressed;
  static bool get _resets => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.iOS => HardwareKeyboard.instance.isMetaPressed,
    _ => HardwareKeyboard.instance.isControlPressed,
  };

  @override
  void dispose() {
    // Taken away in the middle of a drag: it is over all the same.
    if (_dragging) {
      final end = widget.onEnd;
      if (end != null) Future.microtask(end);
    }
    _focus.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (!_on || _pointer != null) return;
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton) {
      return;
    }
    if (e.kind != PointerDeviceKind.touch) {
      setState(() => _pressed = true);
      _focus.requestFocus();
    }
    if (_resets) {
      widget.onReset?.call();
      return;
    }
    _pointer = e.pointer;
    _y = e.position.dy;
    _at = widget.value;
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final touch = e.kind == PointerDeviceKind.touch;
    final y = e.position.dy;
    if (!_dragging) {
      if ((y - _y).abs() < (touch ? 8 : 2)) return;
      setState(() => _dragging = true);
      _tapAt = const Duration(days: -1);
      widget.onStart?.call();
      // A mouse's two pixels count; a finger's slop does not.
      if (touch) _y = y;
    }
    final range = touch ? StudioKnob.touchTravel : StudioKnob.travel;
    final next = (_at - (y - _y) / (range * (_fine ? 10 : 1))).clamp(0.0, 1.0);
    _y = y;
    if (next == _at) return;
    _at = next;
    widget.onChanged?.call(next);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_dragging) return _finish();
    if (e is! PointerUpEvent) return;
    final twice =
        e.timeStamp - _tapAt < kDoubleTapTimeout &&
        (e.position - _tap).distance < 14;
    _tapAt = twice ? const Duration(days: -1) : e.timeStamp;
    _tap = e.position;
    if (twice) widget.onReset?.call();
  }

  void _finish() {
    setState(() => _dragging = false);
    widget.onEnd?.call();
  }

  void _signal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_on || !_aimed || _dragging) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      // Shift turns some wheels sideways.
      final d = e.scrollDelta.dy.abs() >= e.scrollDelta.dx.abs()
          ? e.scrollDelta.dy
          : e.scrollDelta.dx;
      if (d == 0) return;
      if (e.timeStamp - _wheelAt > const Duration(milliseconds: 200) ||
          d.sign != _wheel.sign) {
        _wheel = 0;
      }
      _wheelAt = e.timeStamp;
      if (d.abs() < StudioKnob.notch) {
        _wheel += d;
        if (_wheel.abs() < StudioKnob.notch) return;
      }
      _wheel = 0;
      widget.onStep?.call(d < 0 ? 1 : -1, fine: _fine);
    });
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (!_on || e is KeyUpEvent) return KeyEventResult.ignored;
    if (_pressed && !_dragging) setState(() => _pressed = false);
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (!_dragging) return KeyEventResult.ignored;
      _pointer = null;
      widget.onCancel?.call();
      _finish();
      return KeyEventResult.handled;
    }
    void step(int direction, [int times = 1]) =>
        widget.onStep?.call(direction, fine: _fine, times: times);
    switch (k) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowRight:
        step(1);
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowLeft:
        step(-1);
      case LogicalKeyboardKey.pageUp:
        step(1, 10);
      case LogicalKeyboardKey.pageDown:
        step(-1, 10);
      case LogicalKeyboardKey.home:
        widget.onChanged?.call(0);
        widget.onEnd?.call();
      case LogicalKeyboardKey.end:
        widget.onChanged?.call(1);
        widget.onEnd?.call();
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        widget.onReset?.call();
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.f2:
        if (widget.onType == null) return KeyEventResult.ignored;
        widget.onType!();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final step = _on ? widget.onStep : null;
    return Semantics(
      container: true,
      slider: true,
      enabled: _on,
      label: widget.label,
      value: widget.spoken ?? '${(widget.value * 100).round()}%',
      increasedValue: step == null ? null : widget.stepped?.call(1) ?? '',
      decreasedValue: step == null ? null : widget.stepped?.call(-1) ?? '',
      onIncrease: step == null ? null : () => step(1),
      onDecrease: step == null ? null : () => step(-1),
      child: FocusRing(
        enabled: !_pressed,
        shape: Tokens.shape(Tokens.rSm),
        child: Focus(
          focusNode: _focus,
          canRequestFocus: _on,
          onKeyEvent: _key,
          onFocusChange: (on) => setState(() {
            _focused = on;
            if (!on) _pressed = false;
          }),
          child: MouseRegion(
            cursor: _on ? SystemMouseCursors.resizeUpDown : MouseCursor.defer,
            onEnter: (_) => setState(() => _over = true),
            onHover: (_) => _aimed = true,
            onExit: (_) => setState(() => _over = _aimed = false),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerUp: _up,
              onPointerCancel: _up,
              onPointerSignal: _signal,
              // Takes the press at once, or a page would scroll with it.
              child: RawGestureDetector(
                gestures: {
                  if (_on)
                    EagerGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          EagerGestureRecognizer
                        >(
                          () => EagerGestureRecognizer(
                            allowedButtonsFilter: (b) => b == kPrimaryButton,
                          ),
                          (_) {},
                        ),
                },
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<Color?>(
                    duration: Tokens.motion(context, Tokens.motionShort),
                    tween: ColorTween(
                      end: _on && (_over || _focused || _dragging)
                          ? Tokens.selected
                          : Tokens.surface4,
                    ),
                    builder: (context, body, _) => CustomPaint(
                      size: Size(
                        size.box,
                        size.box + (widget.ends == null ? 0 : 8),
                      ),
                      painter: KnobPainter(
                        value: widget.value.clamp(0, 1),
                        center: widget.center,
                        defaultAt: widget.defaultAt,
                        size: size,
                        body: body ?? Tokens.surface4,
                        track: Tokens.trackOff,
                        mark: Tokens.fgFaint,
                        fill: _on ? Tokens.accent : Tokens.fgFaint,
                        scale: widget.scale,
                        ends: widget.ends,
                        levels: _on ? widget.levels : null,
                        level: _on ? widget.level : null,
                        warn: widget.warns ? Tokens.amber : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a [StudioKnob]: the ticks of its scale with the two ends read,
/// the ring open at the foot, the part of it the value fills, the level
/// that is compared with it, and the body with its pointer.
class KnobPainter extends CustomPainter {
  KnobPainter({
    required this.value,
    required this.size,
    required this.body,
    required this.track,
    required this.mark,
    required this.fill,
    this.center,
    this.defaultAt,
    this.scale = const [],
    this.ends,
    this.levels,
    this.level,
    this.warn,
  }) : super(repaint: levels);

  final double value;
  final double? center, defaultAt;
  final KnobSize size;
  final Color body, track, mark, fill;
  final List<double> scale;
  final (String, String)? ends;
  final Listenable? levels;
  final double? Function()? level;

  /// The colour of the level past the value; null for the level's own.
  final Color? warn;

  static const double _turn = math.pi * 1.5;

  /// The filled part of the ring: where it starts and how far it runs.
  (double, double) get arc {
    final from = center ?? 0;
    return (math.min(from, value), (value - from).abs());
  }

  /// Whether the default has a mark of its own, off the neutral point.
  bool get marksDefault =>
      defaultAt != null &&
      (center == null || (defaultAt! - center!).abs() > 0.005);

  @override
  void paint(Canvas canvas, Size box) {
    final k = size;
    final c = Offset(box.width / 2, k.box / 2 + k.drop);
    Offset at(double t, double r) =>
        c + Offset.fromDirection(StudioKnob.angle(t), r);
    Paint line(Color color, double width, {bool round = true}) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
      ..strokeWidth = width;
    void sweep(double r, double from, double to, Paint paint) {
      if (to - from < 0.0001) return;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        StudioKnob.angle(from),
        _turn * (to - from),
        false,
        paint,
      );
    }

    // The scale: a tick where each round value is, a longer one at the
    // neutral point and at the default.
    final foot = k.ring + 2;
    for (final t in scale) {
      canvas.drawLine(
        at(t, foot),
        at(t, k.tick - 1),
        line(mark.withValues(alpha: mark.a * 0.7), 1, round: false),
      );
    }
    for (final t in [?center, if (marksDefault) defaultAt!]) {
      canvas.drawLine(at(t, foot), at(t, k.tick + 0.5), line(mark, 2));
    }
    if (ends case (final low, final high)) {
      for (final (text, t) in [(low, 0.0), (high, 1.0)]) {
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: Tokens.numeric.copyWith(
              fontSize: 9,
              height: 1,
              fontWeight: FontWeight.w400,
              letterSpacing: 0,
              color: mark,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final p = at(t, k.tick + 1);
        tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy + 1));
        tp.dispose();
      }
    }
    final ring = k.ring - k.stroke / 2;
    sweep(ring, 0, 1, line(track, k.stroke));
    final (from, length) = arc;
    sweep(ring, from, from + length, line(fill, k.stroke));
    if (level?.call() case final l?) {
      // Midway between the ring and the body.
      final r = (k.ring - k.stroke + k.body) / 2;
      final now = l.clamp(0.0, 1.0);
      final thin = line(mark, 1.5, round: false);
      sweep(r, 0, warn == null ? now : math.min(now, value), thin);
      if (warn case final w?) {
        sweep(r, value, now, line(w, 1.5, round: false));
      }
    }
    canvas.drawCircle(c, k.body, Paint()..color = body);
    canvas.drawLine(
      at(value, k.from),
      at(value, k.body - k.pointer),
      line(fill, k.pointer),
    );
  }

  @override
  bool shouldRepaint(KnobPainter old) =>
      old.value != value ||
      old.center != center ||
      old.defaultAt != defaultAt ||
      old.size != size ||
      old.body != body ||
      old.track != track ||
      old.mark != mark ||
      old.fill != fill ||
      old.ends != ends ||
      old.levels != levels ||
      old.level != level ||
      old.warn != warn ||
      !listEquals(old.scale, scale);
}
