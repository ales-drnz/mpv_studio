import 'dart:math' as math;

import 'package:mpv_audio_kit/mpv_audio_kit.dart' show WaveformData;

import '../../../../util/duration_format.dart';
import 'waveform_playhead.dart';
import 'waveform_samples.dart';
import 'waveform_scope.dart';
import 'waveform_viewport.dart';
import 'waveform_zoom.dart';

/// What the waveform shows and where its playhead is: the view and how it
/// moves with the playback, a scroll, a zoom, a drag and a seek. The meter
/// asks it at every build and tells it what happens.
///
/// A live stream's view follows the playhead: after a seek it slides to
/// its new place ([glideOn]) instead of jumping there.
///
/// A track's view follows in one of three ways, by the time it shows. From
/// [near] seconds on the playhead crosses it and it pages on. Closer in the
/// playhead stands in the middle and the sound runs under it, at the pace of
/// the frames ([_runOn]). Under [scopeWindow] that would be another picture
/// at each frame: there it is an oscilloscope, and [WaveformScope] chooses
/// the moment beside the playhead that looks like the last.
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

  /// Under this many seconds across, a view runs with the playhead.
  static const double near = WaveformViewport.minWindow;

  /// The window under which a running view is an oscilloscope, and the one
  /// above which it no longer is: a zoom that rests between the two does not
  /// flicker from one to the other.
  static const double scopeWindow = 0.2, scopeEnd = 0.24;

  /// The most often the oscilloscope draws, in seconds: a screen of 120 Hz
  /// shows each of its pictures twice.
  static const double _scopePace = 0.0115;

  /// How long it shows the last moment while samples are missing, in seconds
  /// of the track, before it goes to the playhead without them.
  static const double _patience = 0.1;

  /// The samples of the track, for the oscilloscope and for exact times.
  WaveformSamples? samples;

  /// The A-B loop, in seconds, while both ends are set.
  (double, double)? loop;

  /// Whether the view goes along with the playhead, as the user set it.
  bool follow = false;

  /// Whether the view runs with the playhead now.
  bool get runs => _runs;
  bool _runs = false;

  /// The playhead of a view that runs, in seconds. It moves by the time
  /// between frames, not by when each happens to be built, and meets the
  /// engine's clock little by little: neither shows as a tremble.
  double _run = double.nan;
  double _lastTarget = double.nan;

  /// The frames for which the engine's clock has stood.
  int _stood = 0;

  /// The user went somewhere: [_run] goes there, however near it is.
  bool _jumped = false;

  /// How far from the middle the playhead still is, in shares of the width:
  /// it slides there. [_settles] says a view that does not run does so too.
  double _lean = 0;
  bool _settles = false;

  final _scope = WaveformScope();
  double _shown = double.nan;
  double _sinceScope = 0;
  bool _scoped = false;

  ZoomGlide? _zoom;

  /// Whether [_zoom] may leave the playhead out of the view: around the
  /// pointer, until a seek or Follow goes to the playhead.
  bool _zoomsAway = false;

  /// The samples were asked for before they could be read.
  bool _wantsSamples = false;

  /// When a view with motion reduced last paged.
  double _pagedAt = double.negativeInfinity;

  bool get _isNear =>
      !view.live && width > 0 && view.canScroll && view.visibleSecs < near;

  bool get dragging => _dragging;
  bool _dragging = false;
  Duration _dragPos = Duration.zero;

  /// The smooth playhead, between position events.
  Duration get position => playhead.at(view.duration);

  /// The playhead as drawn: where a drag holds it, else [position].
  /// A view that runs has its own.
  Duration get shown => _dragging
      ? _dragPos
      : _runs
      ? Duration(microseconds: (_head * 1e6).round())
      : position;

  /// [d] in seconds; where it is a sample as near as a [Duration] can say,
  /// that sample to the last digit.
  double _exact(Duration d) {
    final secs = d.inMicroseconds / 1e6;
    final s = samples;
    if (s == null || s.rate <= 0 || view.live) return secs;
    final n = ((secs - s.originSecs) * s.rate).round();
    final at = s.originSecs + n / s.rate;
    return (at - secs).abs() <= 0.6e-6 ? at : secs;
  }

  /// The playhead of the view, in seconds.
  double get _head => _runs
      ? (_scoped ? _shown : _run)
      : _exact(_dragging ? _dragPos : position);

  /// The playhead in seconds, as the engine tells it: what is played next
  /// comes after it.
  double get head => _runs ? _run : _head;

  /// The playhead's place in the view, in shares of the width.
  double get _share => (_head - view.viewStartAbs) / view.visibleSecs;

  /// Whether a zoom shows each sample by itself.
  bool get _showsSamples {
    final rate = samples?.rate ?? 0;
    return rate > 0 && !view.live && width >= view.visibleSecs * rate;
  }

  /// The time at pixel [x], at a sample where each is by itself.
  Duration timeAt(double x) {
    final at = view.timeAtX(x, width);
    if (!_showsSamples) return at;
    final s = samples!;
    final n = ((view.secsAtX(x, width) - s.originSecs) * s.rate).round();
    final d = Duration(
      microseconds: ((s.originSecs + n / s.rate) * 1e6).round(),
    );
    if (d < Duration.zero) return Duration.zero;
    return d > view.duration ? view.duration : d;
  }

  /// The playhead's pixel, a little out of the view at the furthest.
  double get playheadX => view.xOf(position, width).clamp(-20, width + 20);

  /// Whether a live view slides on its own.
  bool get glides => view.live && _glide != 0 && _held == null;

  /// Whether anything moves without the user. At the end of the track
  /// nothing does, played or not.
  bool get moves => _plays || _glide != 0 || _slides;
  bool get _plays =>
      playhead.moves &&
      (view.live || view.duration == Duration.zero || position < view.duration);
  bool get _slides => _zoom != null || _settles;

  /// Whether the view itself moves, and asks for each frame.
  bool get viewMoves => _runs || _slides;

  /// Whether the view holds where the user put it, off the playhead.
  bool get holds => !view.live && _left && view.canScroll;

  /// The seconds until the playhead gets into the view, when it is out of it;
  /// infinite when it has passed.
  double? get untilSeen {
    if (view.live || width <= 0 || view.visibleSecs <= 0) return null;
    final x = view.xOf(position, width);
    if (x >= -20 && x <= width + 20) return null;
    return x < 0 ? (-20 - x) / speed : double.infinity;
  }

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
    // A scope stands up to 20 ms beside it, which can be many widths.
    if (_runs) return true;
    final x = view.xOf(position, width);
    return x >= 0 && x <= width;
  }

  /// A frame [seconds] after the last: whatever moves on its own moves on.
  /// Returns whether the view shows something new.
  bool frame(double seconds) {
    glideOn(seconds);
    if (view.live) return false;
    if (_runs) _runOn(seconds);
    var fresh = _slides || _lean != 0;
    if (_lean != 0) {
      _lean *= math.exp(-seconds / 0.09);
      if (_lean.abs() * width < 0.25) _lean = 0;
    }
    if (_runs && _trace(seconds)) fresh = true;
    _zoomOn(seconds);
    if (_lean == 0) _settles = false;
    return fresh;
  }

  /// The zoom goes on for [seconds], and the view with it.
  void _zoomOn(double seconds) {
    if (_zoom case final zoom?) {
      zoom.pass(seconds);
      view = view.showing(zoom.window, at: zoom.at ?? _head, share: zoom.share);
      if (zoom.done) _zoom = null;
      if (_zoomsAway) _left = _left && playhead.moves || !_headInView;
    }
    if (_runs || _settles) _putView();
  }

  /// Where the engine is, in seconds, as far as is known: the time run since
  /// the last position does not pass the end of a loop.
  double get _target {
    final at = position.inMicroseconds / 1e6;
    if (loop case (final a, final b)?) {
      final from = playhead.anchor.inMicroseconds / 1e6;
      if (b > a && from < b && at > b) return b;
    }
    return at;
  }

  void _runOn(double seconds) {
    final target = _target, ahead = seconds * playhead.rate;
    // Back to the start of a loop is not an error to make up for.
    var most = 0.15;
    if (loop case (final a, final b)? when b > a) {
      most = math.min(most, (b - a) / 2);
    }
    // A browser's clock may give the same time to two frames.
    _stood = target == _lastTarget ? _stood + 1 : 0;
    if (_jumped) {
      _run = target;
      if (_scoped) _shown = target;
      _lean = _leanTo(target);
    } else if (!_run.isFinite ||
        _stood > 1 ||
        (target - _run - ahead).abs() > most) {
      _run = target;
    } else {
      _run += ahead;
      _run += (target - _run) * (1 - math.exp(-seconds / 0.4));
    }
    _jumped = false;
    _lastTarget = target;
    _run = math.min(_run, view.duration.inMicroseconds / 1e6);
    if (loop case (final a, final b)? when b > a && target <= b) {
      _run = math.min(_run, b);
    }
  }

  /// The [_lean] that leaves the view as it is with the playhead at [head]:
  /// none when that is too far away to slide from.
  double _leanTo(double head) {
    final lean = _offMiddle(head);
    return lean.abs() <= 1 ? lean : 0;
  }

  double _offMiddle(double head) =>
      (head - view.viewStartAbs) / view.visibleSecs - 0.5;

  /// Chooses the moment an oscilloscope shows; false while it stays.
  bool _trace(double seconds) {
    final s = samples, window = view.visibleSecs;
    final length = view.duration.inMicroseconds / 1e6;
    if (s == null ||
        s.rate <= 0 ||
        window >= (_scoped ? scopeEnd : scopeWindow) ||
        // At either end of the track the view stands and the playhead moves.
        _run < window / 2 ||
        _run > length - window / 2) {
      _scoped = false;
      return true;
    }
    _sinceScope += seconds;
    if (_scoped && _sinceScope < _scopePace) return false;
    _sinceScope = 0;
    final at = _scope.next(
      (_run - s.originSecs) * s.rate,
      rate: s.rate,
      copy: s.copy,
      window: window,
    );
    if (at != null) {
      _shown = s.originSecs + at / s.rate;
    } else if (!_scoped || (_shown - _run).abs() > _patience) {
      _shown = _run;
    }
    _scoped = true;
    return true;
  }

  /// Puts the view where the playhead is in the middle, or as far from it as
  /// it has still to slide.
  void _putView() {
    final at = _head - view.originSecs - (0.5 + _lean) * view.visibleSecs;
    final to = at.clamp(0, view.maxStart).toDouble();
    if (to != view.leftRel) view = view.scrollTo(to);
  }

  /// Decides how the view goes along with the playhead, for this build:
  /// [still] with motion reduced, [now] in seconds of any clock.
  void arrange({required bool follow, bool still = false, double now = 0}) {
    this.follow = follow;
    if (view.live) {
      _stopRunning();
      _zoom = null;
      _settles = false;
      return;
    }
    // All of it shows: there is nowhere to be left, and no scrollbar to hold.
    if (!view.canScroll) _left = _scrolling = false;
    if (still) _finishSlides();
    final along = follow && !_dragging && !_left && !_scrolling && _isNear;
    final run = along && _plays && !still;
    if (run && !_runs) {
      // From wherever the playhead is in the view.
      _lean = _leanTo(_head);
      _run = _lastTarget = _target;
      _jumped = false;
      _runs = true;
      _sinceScope = _scopePace;
    } else if (!run && _runs) {
      _stopRunning();
      if (along) _settle();
    }
    if (_runs) {
      _putView();
    } else if (along) {
      if (_plays) {
        // With motion reduced it pages, not more than twice a second.
        if (!_headInView && now - _pagedAt >= 0.5) {
          _pagedAt = now;
          view = view.scrollTo(_head - view.originSecs - view.visibleSecs / 10);
        }
      } else {
        if (!_settles && !_headInView && _zoom == null) {
          _lean = still ? 0 : _leanTo(_head);
          _settles = true;
        }
        if (_settles) {
          if (still) _lean = 0;
          _putView();
          if (_lean == 0) _settles = false;
        }
      }
    } else {
      _settles = false;
      // A zoom to the playhead brings the view there on its own.
      if (follow && _zoom == null) pageOn();
    }
    view = view.marked(_isNear ? _share : null, scope: _runs && _scoped);
  }

  void _stopRunning() {
    _runs = _scoped = false;
    _lean = 0;
  }

  /// The playback stopped: the view eases to where the playhead stands. Over
  /// more than a view there is nothing to follow with the eye, and only the
  /// end of the way is shown.
  void _settle() {
    _lean = _offMiddle(_head).clamp(-1, 1).toDouble();
    _settles = true;
  }

  void _finishSlides() {
    if (_zoom case final zoom?) {
      zoom.pass(double.infinity);
      _zoomOn(0);
    }
    _lean = 0;
  }

  /// Another track plays, or this one again from its file.
  void restart() {
    _left = _wantsSamples = _settles = false;
    _zoom = null;
    _sought = null;
    _stopRunning();
    _run = _shown = double.nan;
    _scope.forget();
  }

  /// Notes a new length or envelope. A track of another length shows whole,
  /// unless it is this one that [grows].
  void source({Duration? duration, WaveformData? wave, bool grows = false}) {
    if (!grows && duration != null && duration != view.duration) restart();
    view = view.withSource(duration: duration, wave: wave, grows: grows);
  }

  /// The narrowest window, which the samples of the track allow or not.
  void allow(double narrowest) {
    if (narrowest == view.narrowest) return;
    view = view.withNarrowest(narrowest);
    if (view.live) return;
    if (_wantsSamples && narrowest < near) {
      toSamples();
    } else if (view.visibleSecs < view.least) {
      _zoom = null;
      view = view.showing(view.least, at: _head);
    }
  }

  /// The rate the playback goes on at, from where it is now.
  void setRate(double rate) {
    playhead
      ..jumpTo(position)
      ..rate = rate;
  }

  /// Pages a zoomed view of a track on once the playhead left it. One that
  /// the user scrolled off the playhead stays, until the playhead is in it
  /// again. A live view follows the playhead on its own.
  void pageOn() {
    if (view.live || !view.canScroll || _dragging || width <= 0) return;
    if (_headInView) {
      // Closer in the playhead goes by in a blink: a view put elsewhere is
      // not taken along by it.
      if (!_isNear) _left = false;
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
  void rejoin() => _left = _zoomsAway = false;

  /// The user moved the view.
  void _moved(WaveformViewport to) {
    view = to;
    _zoom = null;
    _wantsSamples = _settles = false;
    _left =
        !view.live &&
        width > 0 &&
        (!_headInView || follow && _isNear && _plays);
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
    } else if (_sought != null) {
      // From before the seek: close in, going back for it would be seen.
      if ((at - position).abs() > const Duration(milliseconds: 250) &&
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
    rejoin();
    if (view.live) _wentTo(at);
    _jumped = true;
    playhead.jumpTo(at);
  }

  /// Goes to [target] at once, the engine still to follow.
  void seekTo(Duration target) {
    rejoin();
    if (view.live) _wentTo(target);
    if (view.live || _isNear) {
      _sought = target;
      _early = 0;
    }
    _jumped = true;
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

  /// Shows [next], where two fingers put it. A view that runs with the
  /// playhead stays with it, and only its zoom changes.
  void pinchTo(WaveformViewport next) {
    if (!_runs) return _moved(next);
    _zoom = null;
    _wantsSamples = false;
    view = view.showing(next.visibleSecs, at: _head);
  }

  /// Whether the view goes along with a playhead in it. One held up by a seek
  /// or an empty cache counts too: it goes on in a moment, and would run out
  /// of a view that closed in on the pointer.
  bool get withHead =>
      follow &&
      (_plays || playhead.playing && playhead.stalled) &&
      !_left &&
      _headInView;

  /// Zooms by [factor] (below 1 zooms in): around the pointer at [x], if
  /// there is one and the view does not go along with the playhead; else
  /// around the playhead while it is in view. With [glide] it gets there in
  /// a moment, and the next call goes on from where this one ends.
  void zoom(double factor, {double? x, bool glide = false}) {
    _wantsSamples = false;
    if (view.live) {
      view = view.zoomBy(factor, around: position);
      return;
    }
    final to = ((_zoom?.to ?? view.visibleSecs) * factor)
        .clamp(view.least, view.timelineSecs)
        .toDouble();
    final pointer = x != null && width > 0 && !withHead;
    if (pointer) {
      final share = x / width;
      _zoomTo(to, at: view.secsAtX(x, width), from: share, shareTo: share);
    } else if (_headInView || width <= 0) {
      final share = _share;
      _zoomTo(to, from: share, shareTo: x == null ? 0.5 : share);
    } else {
      final middle = view.viewStartAbs + view.visibleSecs / 2;
      _zoomTo(to, at: middle, from: 0.5, shareTo: 0.5);
    }
    _start(glide);
  }

  void _zoomTo(
    double window, {
    double? at,
    required double from,
    required double shareTo,
  }) {
    _settles = false;
    _zoomsAway = at != null;
    _zoom = ZoomGlide(
      from: view.visibleSecs,
      to: window,
      at: at,
      shareFrom: from,
      shareTo: shareTo,
    );
  }

  /// Starts the zoom set: its first frame at once, so that a press is
  /// answered by the next one, or all of it.
  void _start(bool glide) => _zoomOn(glide ? 1 / 60 : double.infinity);

  /// Shows the whole track.
  void fit({bool glide = false}) {
    _wantsSamples = false;
    if (view.live) {
      for (var i = 0; i < 64 && view.canZoomOut; i++) {
        view = view.zoomBy(1 / WaveformViewport.zoomStep);
      }
      return;
    }
    if (!view.canZoomOut) return;
    final share = _headInView ? _share : 0.5;
    _zoomTo(
      view.timelineSecs,
      at: _headInView ? null : view.viewStartAbs + view.visibleSecs / 2,
      from: share,
      shareTo: share,
    );
    _start(glide);
  }

  /// Closes in on the playhead down to its samples, or as near as can be
  /// until those are there.
  void toSamples({bool glide = true}) {
    if (view.live || width <= 0) return;
    _left = false;
    _wantsSamples = view.narrowest >= near;
    if (view.visibleSecs <= view.least) return;
    _zoomTo(view.least, from: _share, shareTo: 0.5);
    _start(glide);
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
