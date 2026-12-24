import 'package:flutter/animation.dart';

import 'player_sheet.dart';

/// How far up the phone's Now Playing is, under a finger or on its own,
/// and which way it goes when the finger leaves.
class PlayerRise implements PlayerDrag {
  PlayerRise(
    this.progress, {
    required this.open,
    required this.close,
    required this.settle,
    required this.changed,
  });

  /// 0 in the mini-player, 1 full screen.
  final AnimationController progress;

  /// Called when a finger takes it: the page has to be there to rise.
  final VoidCallback open;

  /// Closes it, which brings it down; null where nothing can.
  final VoidCallback? Function() close;

  /// Sends it on to the end it belongs at, from this velocity.
  final void Function(double velocity) settle;

  /// Called when it leaves one of its ends or reaches it, under a finger.
  final VoidCallback changed;

  /// The pixels it goes through, from the mini-player to the top.
  double travel = 1;

  /// Let go faster than this (openings a second), it goes where the finger
  /// was going.
  static const double _flick = 0.3;

  /// Moved past a tap's jitter, in pixels, it goes on to the other end.
  static const double _commit = 4;

  bool _held = false;

  /// Where it was when the finger took it.
  double _heldAt = 0;

  /// The finger's, for the way down.
  double _velocity = 0;

  /// Whether a finger holds it.
  bool get held => _held;

  bool get _moving => progress.value > 0 && progress.value < 1;

  /// The velocity the finger left it with, once.
  double takeVelocity() {
    final v = _velocity;
    _velocity = 0;
    return v;
  }

  @override
  void dragBy(double dy) {
    if (!_held) {
      _held = true;
      _heldAt = progress.value;
      open();
    }
    final before = _moving;
    progress.value -= dy / travel;
    if (before != _moving) changed();
  }

  @override
  void release(double velocity) {
    if (!_held) return;
    _held = false;
    _velocity = -velocity / travel;
    final moved = progress.value - _heldAt;
    final down = _velocity.abs() > _flick
        ? _velocity < 0
        : moved.abs() * travel > _commit
        ? moved < 0
        : _heldAt < 0.5;
    final close = this.close();
    if (down && close != null) {
      // The section it goes back to brings it down.
      close();
    } else {
      settle(takeVelocity());
    }
  }
}
