import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// The part of the timeline the waveform meter shows: the zoom level and
/// where the view starts. Immutable; the meter swaps it on every zoom,
/// scroll and new track.
///
/// A normal track spans `[0, duration]`. A live stream (the envelope is a
/// rolling window over the demuxer cache, `wave.live`) spans the cached
/// window instead. Its audio arrives in bursts, so the view never hangs
/// from the newest end: it follows the playhead ([followsLive]), which
/// stands still while the audio runs under it. To its right is the audio
/// received [ahead], which reaches the edge: the playhead stands as far
/// from there as [LiveLead] says, at [pin] at the furthest. Scrolled away, the
/// view is anchored in absolute media time so it holds still while the
/// window slides, and scrolled back to the playhead (or [toLive]) it
/// follows again. A track's view moves when the user scrolls, or when
/// [WaveformMotion] lets it run with the playhead.
@immutable
class WaveformViewport {
  const WaveformViewport({
    this.duration = Duration.zero,
    this.wave,
    this.windowSeconds = double.infinity,
    this.viewStart = 0,
    this.viewLeftAbs = 0,
    this.followsLive = true,
    this.head = 0,
    this.glide = 0,
    this.ahead = double.infinity,
    this.narrowest = minWindow,
    this.headAt,
    this.scope = false,
  });

  /// The furthest from the right edge the playhead of a live stream stands,
  /// as a share of the width.
  static const double pin = 0.75;

  /// Live only: the playhead, in absolute media seconds.
  final double head;

  /// Live only: how far the view still is from its place under the
  /// playhead, in seconds: after a seek it slides there.
  final double glide;

  /// Live only: the seconds of audio always there past the playhead, which
  /// the view shows up to its right edge.
  final double ahead;

  /// The narrowest zoom the overview is good for, in seconds across the full
  /// width.
  static const double minWindow = 5;

  /// The narrowest zoom of this track: [minWindow], or a few samples once
  /// they can be read. A live stream has the overview alone.
  final double narrowest;

  /// Where the playhead of a track stands, in shares of the width, when the
  /// view knows it better than a [Duration] can say: at a few samples across,
  /// a microsecond is several pixels. See [headX].
  final double? headAt;

  /// Whether the view is a running oscilloscope: each frame shows another
  /// moment near the playhead, so times stand still only counted from there.
  final bool scope;

  /// The timeline length shown with nothing loaded, so the ruler is never
  /// empty.
  static const double placeholderSecs = 300;

  /// The zoom step of the zoom buttons.
  static const double zoomStep = 0.6;

  /// The window of a live stream before the user zooms.
  static const double liveWindow = 30;

  /// The track length (zero for live or nothing loaded).
  final Duration duration;

  /// The envelope from `stream.waveform`, null before the first one.
  final WaveformData? wave;

  /// Seconds visible across the full width: the zoom level. Infinite (the
  /// default) fits the whole track, or [liveWindow] of a live stream.
  final double windowSeconds;

  /// [windowSeconds] made finite.
  double get _window {
    if (windowSeconds.isFinite) return windowSeconds;
    return live ? liveWindow : timelineSecs;
  }

  /// First visible second of a normal track.
  final double viewStart;

  /// Live only: the view's left edge in absolute media time, while it
  /// does not follow the newest end.
  final double viewLeftAbs;

  /// Live only: whether the view follows the playhead.
  final bool followsLive;

  /// How close to the end a scroll counts as the end, in seconds.
  static const double _liveSlack = 0.5;

  /// Whether the envelope is a live rolling window.
  bool get live => wave?.live ?? false;

  double get _durSecs => duration.inMicroseconds / 1e6;

  /// Absolute media time of the timeline's left origin: the start of the
  /// cached window for a live stream, else 0.
  double get originSecs => live ? wave!.start.inMicroseconds / 1e6 : 0;

  /// The timeline length for the ruler and the scroll range.
  double get timelineSecs {
    if (live) {
      final span = wave!.duration.inMicroseconds / 1e6;
      return span > minWindow ? span : minWindow;
    }
    if (_durSecs > 0) return _durSecs;
    // Between two tracks the length may be gone a moment before the envelope:
    // what still shows keeps its scale.
    final known = (wave?.duration.inMicroseconds ?? 0) / 1e6;
    return known > 0 ? known : placeholderSecs;
  }

  /// The furthest the view can start, relative to [originSecs].
  double get maxStart {
    final m = (timelineSecs - _window).clamp(0, timelineSecs).toDouble();
    return live ? math.max(m, followRel) : m;
  }

  /// Live only: where the view that follows the playhead starts, relative
  /// to [originSecs]. Below 0 once the cache has dropped what it shows.
  double get followRel =>
      head + ahead.clamp(0, (1 - pin) * _window) - _window - originSecs;

  /// The length the scrollbar runs over: the timeline, and the room a
  /// live view keeps ahead of the newest audio.
  double get scrollSecs => math.max(timelineSecs, maxStart + visibleSecs);

  /// The last moment of the time axis: a live one runs to the view's
  /// edge, past the newest audio.
  double get axisEnd {
    final end = originSecs + timelineSecs;
    return live ? math.max(end, viewStartAbs + visibleSecs) : end;
  }

  /// Whether there is timeline off screen to scroll to.
  bool get canScroll => maxStart > 0;

  /// Seconds across the full width. A live view keeps the zoom window
  /// fixed so the envelope grows into it; a track that fits shows whole.
  double get visibleSecs {
    if (live) return _window;
    return canScroll ? _window : timelineSecs;
  }

  /// The view's left edge relative to [originSecs].
  double get leftRel {
    if (live) {
      if (followsLive) return followRel + glide;
      return (viewLeftAbs - originSecs).clamp(0, maxStart).toDouble();
    }
    return viewStart.clamp(0, maxStart).toDouble();
  }

  /// Absolute media time at the left edge of the view.
  double get viewStartAbs => originSecs + leftRel;

  /// The narrowest window there is to zoom to.
  double get least => math.min(live ? minWindow : narrowest, timelineSecs);

  bool get canZoomIn => _window > (live ? minWindow : narrowest);
  bool get canZoomOut => _window < timelineSecs;

  /// Absolute media time at pixel [x] of a [width] wide meter, clamped to
  /// what can be sought: the cached window when live, else the track.
  Duration timeAtX(double x, double width) {
    final floorUs = live ? wave!.start.inMicroseconds : 0;
    // A zero width (first layout pass, a collapsed pane) would divide by
    // zero and throw on the conversion below.
    if (width <= 0 || !visibleSecs.isFinite || visibleSecs <= 0) {
      return Duration(microseconds: floorUs);
    }
    final t = viewStartAbs + x * visibleSecs / width;
    if (!t.isFinite) return Duration(microseconds: floorUs);
    final ceilUs = live ? wave!.end.inMicroseconds : duration.inMicroseconds;
    return Duration(
      microseconds: (t * 1e6).round().clamp(floorUs, ceilUs).toInt(),
    );
  }

  /// Absolute media time, in seconds, at pixel [x] of a [width] wide meter:
  /// finer than [timeAtX], and not clamped.
  double secsAtX(double x, double width) =>
      width > 0 ? viewStartAbs + x * visibleSecs / width : viewStartAbs;

  /// The pixel of the playhead, which is at [position], in a [width] wide
  /// meter.
  double headX(Duration position, double width) {
    final at = headAt;
    return at == null ? xOf(position, width) : at * width;
  }

  /// The pixel of absolute media time [t] in a [width] wide meter.
  double xOf(Duration t, double width) =>
      (t.inMicroseconds / 1e6 - viewStartAbs) * width / visibleSecs;

  /// The view of a new [duration] and [wave]. A new track (another
  /// duration) starts whole again; one that only [grows] stays as it is.
  WaveformViewport withSource({
    Duration? duration,
    WaveformData? wave,
    bool grows = false,
  }) {
    final d = duration ?? this.duration;
    // A live window only slides forward: one that starts earlier is
    // another stream, which follows its own end.
    final old = this.wave;
    final restarted =
        wave != null &&
        wave.live &&
        old != null &&
        old.live &&
        wave.start < old.start;
    final reset = d != this.duration && !grows || restarted;
    return WaveformViewport(
      head: head,
      glide: reset ? 0 : glide,
      ahead: ahead,
      narrowest: narrowest,
      duration: d,
      wave: wave ?? this.wave,
      windowSeconds: reset ? double.infinity : windowSeconds,
      viewStart: reset ? 0 : viewStart,
      viewLeftAbs: reset ? 0 : viewLeftAbs,
      followsLive: reset || followsLive,
    );
  }

  /// The view with no envelope (the stream went back to null).
  WaveformViewport withoutWave() => WaveformViewport(
    head: head,
    narrowest: narrowest,
    duration: duration,
    windowSeconds: windowSeconds,
    viewStart: viewStart,
    viewLeftAbs: viewLeftAbs,
    followsLive: followsLive,
  );

  /// Zoomed by [factor] (below 1 zooms in) around [around] (a media time
  /// in view, such as the playhead), else around the view's centre.
  WaveformViewport zoomBy(double factor, {Duration? around}) {
    final clamped = (_window * factor).clamp(least, timelineSecs).toDouble();
    // All of a track in view: fit it, so the view follows its length.
    final window = !live && clamped >= timelineSecs ? double.infinity : clamped;
    if (live) {
      // The anchor holds; it is clamped again on read. A view that now
      // comes to its place under the playhead follows it again.
      final zoomed = _copy(windowSeconds: window, glide: 0);
      return zoomed.followsLive ||
              (zoomed.leftRel - zoomed.followRel).abs() > _liveSlack
          ? zoomed
          : zoomed._copy(followsLive: true);
    }
    final at = around == null ? null : around.inMicroseconds / 1e6;
    final inView =
        at != null && at >= viewStartAbs && at <= viewStartAbs + visibleSecs;
    final centre = inView ? at - originSecs : viewStart + visibleSecs / 2;
    final zoomed = _copy(windowSeconds: window);
    return zoomed._copy(
      viewStart: (centre - zoomed.visibleSecs / 2)
          .clamp(0, zoomed.maxStart)
          .toDouble(),
    );
  }

  /// A track's view [window] seconds wide with the moment [at] (seconds) at
  /// [share] of its width, as near as the ends of the track allow.
  WaveformViewport showing(double window, {required double at, double? share}) {
    final w = window.clamp(least, timelineSecs).toDouble();
    final next = _copy(windowSeconds: w >= timelineSecs ? double.infinity : w);
    return next._copy(
      viewStart: (at - originSecs - (share ?? 0.5) * next.visibleSecs)
          .clamp(0, next.maxStart)
          .toDouble(),
    );
  }

  /// The view of a track that can be zoomed to [narrowest].
  WaveformViewport withNarrowest(double narrowest) =>
      _copy(narrowest: narrowest);

  /// The view with the playhead at [headAt] of the width, and whether it runs
  /// as an oscilloscope.
  WaveformViewport marked(double? headAt, {bool scope = false}) =>
      headAt == this.headAt && scope == this.scope
      ? this
      : _copy(headAt: headAt, scope: scope);

  /// Scrolled so the view starts [rel] seconds after [originSecs].
  WaveformViewport scrollTo(double rel) {
    final v = rel.clamp(0, maxStart).toDouble();
    if (!live) return _copy(viewStart: v);
    // Near its place it follows again, but only on the way there: a slow
    // scroll away starts with a step as small.
    final off = (v - followRel).abs();
    return _copy(
      viewLeftAbs: originSecs + v,
      glide: 0,
      followsLive:
          off <= _liveSlack && (off == 0 || off < (leftRel - followRel).abs()),
    );
  }

  /// A live view back on the playhead, following it.
  WaveformViewport toLive() => _copy(followsLive: true, glide: 0);

  /// The view with the playhead at [head] (absolute seconds), [glide]
  /// short of its place.
  WaveformViewport withHead(double head, {double glide = 0, double? ahead}) =>
      _copy(head: head, glide: glide, ahead: ahead);

  /// Scrolled by [pixels] of a [width] wide meter.
  WaveformViewport scrollByPixels(double pixels, double width) {
    if (width <= 0 || visibleSecs <= 0) return this;
    return scrollTo(leftRel + pixels * visibleSecs / width);
  }

  /// The view with what is given changed. Where the playhead stands is only
  /// known for the view it was worked out for.
  WaveformViewport _copy({
    double? windowSeconds,
    double? viewStart,
    double? viewLeftAbs,
    bool? followsLive,
    double? head,
    double? glide,
    double? ahead,
    double? narrowest,
    double? headAt,
    bool scope = false,
  }) => WaveformViewport(
    headAt: headAt,
    scope: scope,
    narrowest: narrowest ?? this.narrowest,
    head: head ?? this.head,
    glide: glide ?? this.glide,
    ahead: ahead ?? this.ahead,
    duration: duration,
    wave: wave,
    windowSeconds: windowSeconds ?? this.windowSeconds,
    viewStart: viewStart ?? this.viewStart,
    viewLeftAbs: viewLeftAbs ?? this.viewLeftAbs,
    followsLive: followsLive ?? this.followsLive,
  );
}

/// How much audio a live stream always has past the playhead.
///
/// What is received grows in bursts and shrinks as it plays. A view that
/// ends at the newest audio jumps with every burst, and one that ends
/// further shows a gap; this is the least of the last [memory] seconds,
/// so the view's edge has audio at every moment and the bursts land past
/// it. It shrinks at once, in step with the playback, and grows slowly.
class LiveLead {
  /// The seconds of playback the least is taken over: longer than the
  /// segments a stream comes in.
  static const int memory = 30;

  /// The seconds of playback most of a growth takes.
  static const double _rise = 2;

  final Map<int, double> _least = {};
  double? _head, _ahead;

  /// Forgets the stream.
  void reset() {
    _least.clear();
    _head = _ahead = null;
  }

  /// The audio to count on with the playhead at [head] and the newest
  /// audio at [end], in seconds.
  double update(double head, double end) {
    final lead = math.max(0.0, end - head);
    final last = _head;
    // Another place in the stream has another lead.
    if (last != null && (head - last).abs() > 1) reset();
    final passed = _head == null ? 0.0 : math.max(0.0, head - _head!);
    _head = head;
    final second = head.floor();
    _least.removeWhere((s, _) => s <= second - memory);
    _least[second] = math.min(_least[second] ?? lead, lead);
    final least = _least.values.reduce(math.min);
    final now = _ahead ?? least;
    return _ahead = least <= now
        ? least
        : now + (least - now) * (1 - math.exp(-passed / _rise));
  }
}
