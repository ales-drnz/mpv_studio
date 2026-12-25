import 'dart:math' as math;

import '../../../../util/duration_format.dart';
import 'waveform_playhead.dart';
import 'waveform_viewport.dart';

/// What the waveform shows and where its playhead is: the view and how it
/// moves with the playback, a scroll, a zoom, a drag and a seek. The meter
/// asks it at every build and tells it what happens.
///
/// A live stream's view follows the playhead: after a seek it slides to
/// its new place ([glideOn]) instead of jumping there.
class WaveformMotion {
  WaveformMotion(Stopwatch clock) : playhead = WaveformPlayhead(clock);

  final WaveformPlayhead playhead;

  /// The whole track at first; a zoom narrows it.
  WaveformViewport view = const WaveformViewport();

  /// The envelope's width at the last layout.
  double width = 0;

  /// Live only: how far the view still has to slide after a seek, in
  /// seconds, and where a drag holds it.
  double _glide = 0;
  double? _held;

  /// A seek of a live stream not carried out yet: the positions that
  /// still come from before it are left out, [_early] of them at most.
  Duration? _sought;
  int _early = 0;

  /// Live only: whether the user went back in what is cached.
  bool _behind = false;

  /// Live only: the audio always there past the playhead.
  final _lead = LiveLead();

  /// Whether the user scrolled a track's view off its playhead, and whether
  /// the scrollbar is held: the view stays where it is put.
  bool _left = false;
  bool _scrolling = false;

  bool get dragging => _dragging;
  bool _dragging = false;
  Duration _dragPos = Duration.zero;

  /// The smooth playhead, between position events.
  Duration get position => playhead.at(view.duration);

  /// The playhead as drawn: where a drag holds it, else [position].
  Duration get shown => _dragging ? _dragPos : position;

  /// The playhead's pixel, a little out of the view at the furthest.
  double get playheadX => view.xOf(position, width).clamp(-20, width + 20);

  /// Whether a live view slides on its own.
  bool get glides => view.live && _glide != 0 && _held == null;

  /// Whether anything moves without the user.
  bool get moves => playhead.moves || _glide != 0;

  /// Whether a live stream shows or plays something older.
  bool get awayFromLive => view.live && (!view.followsLive || _behind);

  /// How many pixels the playhead moves in a second.
  double get speed => width * playhead.rate / view.visibleSecs;

  /// The least move worth a frame: a quarter of a pixel of a screen with
  /// [dpr] of them to a logical one, or 12 ms of a playhead that is
  /// faster: a screen of 120 or 144 Hz shows every other frame of it.
  double step(double dpr) =>
      math.max(0.25 / dpr, speed.isFinite ? speed * 0.012 : 0);

  /// The rest of a slide [seconds] on, most of it gone in a quarter of a
  /// second.
  void glideOn(double seconds) {
    if (_glide == 0 || seconds <= 0) return;
    _glide *= math.exp(-seconds / 0.09);
    if (_glide.abs() * width / view.visibleSecs < 0.25) _glide = 0;
  }

  /// Puts a live view under the playhead; [still] says whether motion is
  /// reduced, and the view jumps.
  void place({required bool Function() still}) {
    if (!view.live) return _lead.reset();
    final head = shown.inMicroseconds / 1e6;
    final before = view.viewStartAbs;
    final jumped = (head - view.head).abs() > 0.3 && view.head > 0;
    final ahead = _dragging
        ? view.ahead
        : _lead.update(head, view.wave!.end.inMicroseconds / 1e6);
    var next = view.withHead(head, glide: _glide, ahead: ahead);
    if (next.followsLive && width > 0) {
      final place = next.originSecs + next.followRel;
      if (_held case final held?) {
        _glide = held - place;
      } else if (jumped) {
        _glide = still() || (before - place).abs() > next.visibleSecs
            ? 0
            : before - place;
      }
      next = next.withHead(head, glide: _glide);
    }
    view = next;
  }

  bool get _headInView {
    final x = view.xOf(position, width);
    return x >= 0 && x <= width;
  }

  /// Pages a zoomed view of a track on once the playhead left it. One that
  /// the user scrolled off the playhead stays, until the playhead is in it
  /// again. A live view follows the playhead on its own.
  void pageOn() {
    if (view.live || !view.canScroll || _dragging || width <= 0) return;
    if (_headInView) {
      _left = false;
      return;
    }
    if (_scrolling) _left = true;
    if (_left) return;
    final at = position.inMicroseconds / 1e6 - view.originSecs;
    view = view.scrollTo(at - view.visibleSecs * 0.1);
  }

  /// The scrollbar is held, or let go.
  void holdScroll(bool held) => _scrolling = held;

  /// Lets the view go to the playhead again, wherever a scroll left it.
  void rejoin() => _left = false;

  /// The user moved the view.
  void _moved(WaveformViewport to) {
    view = to;
    _left = !view.live && width > 0 && !_headInView;
  }

  /// The engine told the position; false when it is one from before a
  /// seek, and left out.
  bool heard(Duration at) {
    if (view.live) {
      final to = _sought;
      if (to != null &&
          (at - to).abs() > const Duration(seconds: 1) &&
          _early++ < 20) {
        return false;
      }
      _sought = null;
    }
    playhead.heard(at, live: view.live, length: view.duration);
    return true;
  }

  /// A seek arrived [at], or a new track started.
  void seekDone(Duration at) {
    _sought = null;
    _left = false;
    if (view.live) _wentTo(at);
    playhead.jumpTo(at);
  }

  /// Goes to [target] at once, the engine still to follow.
  void seekTo(Duration target) {
    _left = false;
    if (view.live) {
      _wentTo(target);
      _sought = target;
      _early = 0;
    }
    _dragPos = target;
    playhead.jumpTo(target);
  }

  /// Notes a jump of a live stream: back into what is cached, or on to
  /// its newest audio.
  void _wentTo(Duration to) {
    final wave = view.wave;
    if (wave == null) return;
    if (wave.end - to < const Duration(seconds: 2)) {
      _behind = false;
    } else if (to < position - const Duration(milliseconds: 500)) {
      _behind = true;
    }
  }

  void startDrag() {
    _held = view.live ? view.viewStartAbs : null;
    _dragPos = position;
    _dragging = true;
  }

  void endDrag() {
    _held = null;
    _dragging = false;
  }

  /// Scrolls the view by [pixels]; false when it could not move.
  bool panBy(double pixels) {
    final next = view.scrollByPixels(pixels, width);
    _glide = 0;
    if (next.leftRel == view.leftRel && next.followsLive == view.followsLive) {
      return false;
    }
    _moved(next);
    return true;
  }

  void scrollTo(double rel) {
    _glide = 0;
    _moved(view.scrollTo(rel));
  }

  /// Shows [next], where two fingers put it.
  void pinchTo(WaveformViewport next) => _moved(next);

  /// Zooms around the playhead while it is in view.
  void zoom(double factor) => view = view.zoomBy(factor, around: position);

  /// Shows the whole track.
  void fit() {
    for (var i = 0; i < 64 && view.canZoomOut; i++) {
      view = view.zoomBy(1 / WaveformViewport.zoomStep);
    }
  }

  /// Back to the newest audio of a live stream: the view follows it
  /// again. Returns where the playback has to go, a second short of the
  /// edge; null when it is there already and only the view had moved.
  Duration? goLive() {
    view = view.toLive();
    _behind = false;
    final wave = view.wave;
    if (wave == null) return null;
    final end = wave.start + wave.duration - const Duration(seconds: 1);
    if (end <= position + const Duration(seconds: 2)) return null;
    return end > Duration.zero ? end : null;
  }

  /// The time [d] for a screen reader. A live stream has no length: the
  /// time it has played, and that it is live.
  String inWords(Duration d) {
    final from = d < Duration.zero ? Duration.zero : d;
    if (view.live) return '${formatDuration(from)}, live';
    final length = view.duration;
    return '${formatDuration(from > length ? length : from)} '
        'of ${formatDuration(length)}';
  }
}
