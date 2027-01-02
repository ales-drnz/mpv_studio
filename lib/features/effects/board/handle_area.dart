import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// The part of a graph that takes the pointer: it picks the handle under
/// it, drags it, turns the wheel over it, and adds or removes one with a
/// double click. A press beside every handle takes [far]'s, if any.
class HandleArea extends StatefulWidget {
  const HandleArea({
    super.key,
    required this.handles,
    required this.onDrag,
    this.distance,
    this.far = false,
    this.jump = false,
    this.onEnd,
    this.onSelect,
    this.onWheel,
    this.onAdd,
    this.onRemove,
    required this.child,
  });

  /// Where the handles are.
  final List<Offset> handles;
  final void Function(int i, Offset at) onDrag;

  /// How far [at] is from handle [i], where it is not a dot (a line).
  final double Function(int i, Offset at)? distance;

  /// Whether a press far from every handle takes the nearest.
  final bool far;

  /// Whether a press moves the handle there at once, before any drag.
  final bool jump;

  final VoidCallback? onEnd;
  final ValueChanged<int>? onSelect;
  final void Function(int i, int turn)? onWheel;
  final ValueChanged<Offset>? onAdd;
  final ValueChanged<int>? onRemove;
  final Widget child;

  /// How near a press must be to take a handle.
  static const double reach = 26;

  @override
  State<HandleArea> createState() => _HandleAreaState();
}

class _HandleAreaState extends State<HandleArea> {
  int? _held;

  /// The one last held, which the wheel turns away from any handle.
  int _last = 0;
  bool _moved = false;
  Offset _down = Offset.zero, _grip = Offset.zero;
  Duration _tapAt = const Duration(days: -1);
  Offset _tap = Offset.infinite;

  double _far(int i, Offset p) =>
      widget.distance?.call(i, p) ?? (widget.handles[i] - p).distance;

  int? _pick(Offset p, {required bool far}) {
    int? best;
    var least = far ? double.infinity : HandleArea.reach;
    for (var i = 0; i < widget.handles.length; i++) {
      final d = _far(i, p);
      if (d < least) {
        least = d;
        best = i;
      }
    }
    return best;
  }

  void _onDown(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;
    final p = e.localPosition;
    final twice =
        e.timeStamp - _tapAt < kDoubleTapTimeout && (p - _tap).distance < 14;
    _tapAt = e.timeStamp;
    _tap = p;
    final near = _pick(p, far: false);
    if (twice) {
      _tapAt = const Duration(days: -1);
      if (near != null && widget.onRemove != null) {
        widget.onRemove!(near);
        return;
      }
      if (near == null && widget.onAdd != null) {
        widget.onAdd!(p);
        return;
      }
    }
    final i = near ?? _pick(p, far: widget.far);
    _held = i;
    if (i == null) return;
    _last = i;
    _moved = false;
    _down = p;
    widget.onSelect?.call(i);
    // Held by where it was taken, so that it does not jump.
    final off = widget.handles[i] - p;
    _grip = !widget.jump && off.distance < 16 ? off : Offset.zero;
    if (widget.jump) {
      _moved = true;
      widget.onDrag(i, p);
    }
  }

  void _onMove(PointerMoveEvent e) {
    final i = _held;
    if (i == null || i >= widget.handles.length) return;
    final p = e.localPosition;
    if (!_moved && (p - _down).distance < 3) return;
    _moved = true;
    widget.onDrag(i, p + _grip);
  }

  void _onUp(PointerEvent _) {
    final moved = _held != null && _moved;
    _held = null;
    if (moved) widget.onEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    // The plot claims a touch at once: on a phone's page a pan was lost to
    // the page's scroll (vertical) or the stages' swipe (sideways), so a
    // handle only ever moved by a tap.
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: (e) {
          final turn = widget.onWheel;
          if (e is! PointerScrollEvent || turn == null) return;
          if (widget.handles.isEmpty) return;
          GestureBinding.instance.pointerSignalResolver.register(e, (_) {
            final i =
                _pick(e.localPosition, far: false) ??
                _last.clamp(0, widget.handles.length - 1);
            turn(i, e.scrollDelta.dy < 0 ? 1 : -1);
          });
        },
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
        child: MouseRegion(
          cursor: SystemMouseCursors.precise,
          child: widget.child,
        ),
      ),
    );
  }
}
