import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../studio/playback_issues.dart';
import '../../../../ui/layout/layout.dart';
import '../../../../util/reactive.dart';
import '../../../../util/sound_gate.dart';
import '../../../../util/track_length.dart';
import '../../playback_scope.dart';
import '../double_tap_seek.dart';
import 'waveform_controller.dart';
import 'waveform_controls.dart';
import 'waveform_envelope.dart';
import 'waveform_menu.dart';
import 'waveform_motion.dart';
import 'waveform_pan.dart';
import 'waveform_picture.dart';
import 'waveform_pinch.dart';
import 'waveform_ruler.dart';
import 'waveform_samples.dart';
import 'waveform_scope.dart';
import 'waveform_viewport.dart';

export 'waveform_controller.dart';

/// A tape-style meter: a time ruler on top, the track's envelope
/// below with the chapter starts and the A-B loop marked, and a scrollbar
/// at the bottom. It starts on the whole track and closes in down to the
/// samples; [WaveformMotion] says how the view goes along with the playhead.
///
/// Tap or drag, on the bars or on the ruler, to seek; on touch a single
/// tap seeks once a double tap is ruled out, and a double tap on either half
/// skips 10 s. Right-click or long press opens the menu (seek, loop points,
/// chapters). The wheel and the trackpad pan the view; with Ctrl, or two
/// fingers, they zoom it. Fills its parent.
class WaveformMeter extends StatefulWidget {
  const WaveformMeter({super.key, this.controller, this.lane, this.inset = 0});

  /// How far the scrollbar stays from the sides, which the waveform reaches.
  final double inset;

  /// What sits over the ruler, along the same time axis (the chapter
  /// lane).
  final Widget Function(WaveformViewport view)? lane;

  /// Drives the zoom from outside; with it the meter reports its zoom.
  final WaveformController? controller;

  /// The seek step of the accessibility actions.
  static const Duration semanticStep = Duration(seconds: 5);

  /// Makes the stopwatch that runs the playhead on between position
  /// events. Tests that render frames swap in one that stands still, so
  /// the wall clock never shows in a frame.
  @visibleForTesting
  static Stopwatch Function() debugStopwatch = Stopwatch.new;

  @override
  State<WaveformMeter> createState() => _WaveformMeterState();
}

class _WaveformMeterState extends State<WaveformMeter>
    with SingleTickerProviderStateMixin, StreamListenerState<WaveformMeter> {
  late PlayerApi _player;
  late CallGuard _guard;
  final _motion = WaveformMotion(WaveformMeter.debugStopwatch());
  final _pinch = WaveformPinch();
  late final WaveformPan _pan = WaveformPan(
    onPan: _panBy,
    canPan: () => _motion.view.canScroll,
    onZoom: (factor) => setState(
      () => _motion.zoom(factor, x: _pan.at, glide: !_pan.pinches && !_still()),
    ),
    still: _still,
  );

  bool _seekable = false;
  Duration? _abA;
  Duration? _abB;

  /// The pointer's x over the envelope (preview cursor); null when away.
  double? _hoverX;

  /// What the demuxer cache holds, drawn only for a network source.
  List<CacheRange> _cached = const [];

  final _envelope = WaveEnvelopeCache();
  final _labels = RulerLabels();
  late final WaveformSamples _samples;

  bool _still() => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  // Made when playback first starts, not lazily on first use: dispose
  // would otherwise make one for a meter that never played, and a ticker
  // cannot be made from a deactivated widget.
  Ticker? _ticker;
  Duration _lastFrame = Duration.zero;
  Timer? _slow;

  void _onFrame(Duration elapsed) {
    final fresh = _motion.frame((elapsed - _lastFrame).inMicroseconds / 1e6);
    _lastFrame = elapsed;
    _advance(fresh: fresh);
  }

  void _startFrames() {
    final ticker = _ticker ??= createTicker(_onFrame);
    if (ticker.isActive) return;
    _lastFrame = Duration.zero;
    ticker.start();
  }

  void _stopFrames() {
    if (_ticker?.isActive ?? false) _ticker!.stop();
  }

  double get _step =>
      _motion.step(MediaQuery.maybeDevicePixelRatioOf(context) ?? 1);

  /// Asks for each frame while the playhead moves a step in a few; when
  /// it is slower, wakes up once a step and leaves the screen alone.
  void _pace() {
    _slow?.cancel();
    if (!_motion.moves) return _stopFrames();
    if (_motion.viewMoves) return _startFrames();
    // Out of view it has nothing to show until it comes in.
    final wait = _motion.untilSeen ?? _step / _motion.speed;
    if (_motion.view.live || wait.isNaN || wait < 0.03) {
      return _startFrames();
    }
    _stopFrames();
    _slow = Timer(
      Duration(microseconds: (math.min(wait, 0.5) * 1e6).round()),
      _advance,
    );
  }

  /// Where the playhead and the clock were last built.
  double _builtX = double.nan;
  int _builtSecond = -1;

  /// Builds again once the playhead moved enough to be seen: on a whole
  /// track it crosses a few pixels a second, not one each frame. A view that
  /// moves is built when it has something [fresh].
  void _advance({bool fresh = false}) {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    _pace();
    if (!fresh &&
        !_motion.view.live &&
        _motion.width > 0 &&
        _motion.playhead.anchor.inSeconds == _builtSecond &&
        (_motion.runs || (_motion.playheadX - _builtX).abs() < _step)) {
      return;
    }
    setState(() {});
  }

  /// Whether a playback that is in [state] goes nowhere: an empty cache, a
  /// lost connection, a browser that holds the sound. One that [wants] to
  /// play and stands paused is on its way through a seek or opens its
  /// output.
  static bool _waits(MpvPlaybackState state, {required bool wants}) =>
      state == MpvPlaybackState.buffering ||
      state == MpvPlaybackState.loading ||
      (wants && state == MpvPlaybackState.paused) ||
      SoundGate.held;

  @override
  void onSubscribe() {
    final scope = PlaybackScope.of(context);
    _player = scope.player;
    _guard = scope.guard;
    final s = _player.state;
    final playhead = _motion.playhead
      ..begin(
        position: s.playback.position,
        rate: s.settings.rate,
        playing: s.playback.playWhenReady,
      );
    _seekable = s.playback.seekable;
    _motion.source(duration: _player.length);
    _samples = _motion.samples = WaveformSamples(_player)
      ..addListener(_onSamples);
    _abA = s.playback.abLoopA;
    _abB = s.playback.abLoopB;
    _setLoop();
    _cached = s.network.demuxerCacheState.seekableRanges;
    var state = s.playbackState;
    var wants = s.playback.playWhenReady;
    if (_waits(state, wants: wants)) {
      playhead.setStalled(true, s.playback.position);
    }
    if (s.playback.playWhenReady) _pace();

    void update(VoidCallback change) {
      if (mounted) setState(change);
    }

    final stream = _player.stream;
    listen(stream.position, (p) {
      if (_motion.heard(p)) _advance();
    });
    listen(_player.lengthChanges, (d) {
      final before = _motion.view.duration;
      if (d == before) return;
      // A file longer than it says grows while it is read. The same one
      // loaded again goes through no length at all.
      final grows = before > Duration.zero && d > before;
      update(() {
        _motion.source(duration: d, grows: grows);
        if (!grows) _newTrack();
      });
    });
    var path = _player.state.file.path;
    listen(stream.path, (p) {
      if (p == path) return;
      path = p;
      update(() {
        if (!_motion.view.live) _motion.fit();
        _newTrack();
      });
    });
    listen(stream.seekCompleted, (_) {
      _motion.seekDone(_player.state.playback.position);
      update(() {});
    });
    var track = _player.state.playback.playlist.index;
    listen(stream.playlist, (p) {
      if (p.index == track) return;
      track = p.index;
      update(_newTrack);
    });
    listen(stream.rate, (r) => update(() => _motion.setRate(r)));
    listen(stream.demuxerCacheState, (c) {
      _cached = c.seekableRanges;
      // Drawn for a network source alone.
      if (_player.state.network.demuxerViaNetwork) update(() {});
    });
    listen(stream.seekable, (v) => update(() => _seekable = v));
    listen(stream.waveform, (w) {
      final view = _motion.view;
      update(
        () => _motion.view = w == null
            ? view.withoutWave()
            : view.withSource(wave: w),
      );
    });
    listen(stream.abLoopA, (v) => update(() => _setLoop(a: () => v)));
    listen(stream.abLoopB, (v) => update(() => _setLoop(b: () => v)));
    void wait() {
      final stalled = _waits(state, wants: wants);
      if (stalled == playhead.stalled) return;
      playhead.setStalled(stalled, _player.state.playback.position);
      _pace();
      update(() {});
    }

    listen(stream.playbackState, (now) {
      state = now;
      wait();
    });
    listen(SoundGate.changes, (_) => wait());
    listen(stream.playWhenReady, (v) {
      wants = v;
      playhead.setPlaying(v);
      wait();
      _pace();
      update(() {});
    });
  }

  void _setLoop({Duration? Function()? a, Duration? Function()? b}) {
    if (a != null) _abA = a();
    if (b != null) _abB = b();
    _motion.loop = switch ((_abA, _abB)) {
      (final a?, final b?) => (a.inMicroseconds / 1e6, b.inMicroseconds / 1e6),
      _ => null,
    };
  }

  /// Another track, or this one from its start: the samples kept are not
  /// its own.
  void _newTrack() {
    _motion.restart();
    _samples.reset();
    _allow();
  }

  /// More samples are there, or it is known whether there will be.
  void _onSamples() {
    if (!mounted) return;
    setState(_allow);
  }

  void _allow() => _motion.allow(
    _samples.state == SamplesState.ready && _samples.rate > 0
        ? _closest / _samples.rate
        : WaveformViewport.minWindow,
  );

  /// The samples across the closest view.
  static const int _closest = 32;

  @override
  void didUpdateWidget(WaveformMeter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.unbind(this);
      _bind();
    }
  }

  void _bind() => widget.controller?.bind(
    this,
    zoom: (factor) => setState(() => _motion.zoom(factor, glide: !_still())),
    fit: () => setState(() => _motion.fit(glide: !_still())),
    goLive: _goLive,
    rejoin: _rejoin,
    samples: () => setState(() => _motion.toSamples(glide: !_still())),
  );

  @override
  void dispose() {
    widget.controller?.unbind(this);
    _pan.stop();
    _slow?.cancel();
    _ticker?.dispose();
    _labels.dispose();
    _envelope.dispose();
    _samples.dispose();
    super.dispose();
  }

  /// Live streams seek within the cached window even though mpv flags the
  /// stream as not seekable; a track needs a known length.
  bool get _canSeek =>
      _motion.view.live || (_seekable && _motion.view.duration > Duration.zero);

  void _seekToX(double x) {
    final target = _motion.timeAt(x);
    setState(() => _motion.seekTo(target));
    // Sample-accurate: this is a precise editor, where an exact landing
    // (instead of the nearest keyframe) matters.
    _guard(() => _player.seek(target, exact: true));
  }

  bool _panBy(double pixels) {
    // Fingers that pinch drift: a view that follows zooms on the playhead.
    if (_pan.pinching && _motion.withHead) return false;
    if (!mounted || !_motion.panBy(pixels)) return false;
    setState(() {});
    return true;
  }

  /// The view goes to the playhead, wherever a scroll left it.
  void _rejoin() => setState(_motion.rejoin);

  void _goLive() {
    Duration? to;
    setState(() => to = _motion.goLive());
    if (to case final to?) _guard(() => _player.seek(to));
  }

  void _pinchMove(PointerMoveEvent e) {
    final next = _pinch.move(e, _motion.view, _motion.width);
    if (next != null) setState(() => _motion.pinchTo(next));
  }

  void _hover(double? x) {
    setState(() => _hoverX = x);
    _tellHover();
  }

  /// The time under the pointer. Under a view that runs it changes at every
  /// frame, too fast to read.
  void _tellHover() {
    final x = _hoverX;
    widget.controller?.reportHover(
      x == null || _motion.runs ? null : _motion.timeAt(x),
      pixel: _pixel,
    );
  }

  /// The seconds under a pixel.
  double get _pixel =>
      _motion.width > 0 ? _motion.view.visibleSecs / _motion.width : 1;

  void _openMenu(Offset global, double x) {
    showWaveformMenu(
      context,
      player: _player,
      guard: _guard,
      at: _motion.timeAt(x),
      position: global & Size.zero,
      // As ever where the overview is what shows.
      pixel: _motion.view.visibleSecs < WaveformMotion.near ? _pixel : 1,
    );
  }

  void _startDrag(double x) {
    if (_pinch.active) return;
    setState(_motion.startDrag);
    _seekToX(x);
  }

  void _endDrag() => setState(_motion.endDrag);

  /// The waveform under the pointer, a finger, the wheel and the trackpad.
  Widget _canvas(BuildContext context, bool touch) {
    final canSeek = _canSeek;
    final canvas = LayoutBuilder(
      builder: (context, c) {
        _motion.width = c.maxWidth;
        return Listener(
          onPointerDown: _pinch.down,
          onPointerMove: _pinchMove,
          onPointerUp: _pinch.up,
          onPointerCancel: _pinch.up,
          onPointerSignal: _pan.signal,
          onPointerPanZoomStart: (_) => _pan.start(),
          onPointerPanZoomUpdate: _pan.update,
          onPointerPanZoomEnd: (_) => _pan.end(),
          child: MouseRegion(
            cursor: canSeek ? SystemMouseCursors.precise : MouseCursor.defer,
            onHover: (e) => _hover(e.localPosition.dx),
            onExit: (_) => _hover(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // The trackpad is left out: a two-finger swipe must pan the
              // view (through the Listener above), not be claimed as a
              // drag that seeks. Trackpad clicks arrive as mouse events.
              supportedDevices: const {
                PointerDeviceKind.mouse,
                PointerDeviceKind.touch,
                PointerDeviceKind.stylus,
                PointerDeviceKind.invertedStylus,
                PointerDeviceKind.unknown,
              },
              // A pointer seeks on press; touch waits for the tap to be a
              // single one, so a double tap only skips.
              onTapDown: canSeek && !touch
                  ? (d) => _seekToX(d.localPosition.dx)
                  : null,
              onTapUp: canSeek && touch
                  ? (d) {
                      if (!_pinch.active) _seekToX(d.localPosition.dx);
                    }
                  : null,
              onSecondaryTapUp: canSeek
                  ? (d) => _openMenu(d.globalPosition, d.localPosition.dx)
                  : null,
              onLongPressStart: canSeek
                  ? (d) {
                      if (_pinch.active) return;
                      _openMenu(d.globalPosition, d.localPosition.dx);
                    }
                  : null,
              onHorizontalDragStart: canSeek
                  ? (d) => _startDrag(d.localPosition.dx)
                  : null,
              onHorizontalDragUpdate: canSeek
                  ? (d) {
                      if (_motion.dragging && !_pinch.active) {
                        // A pressed mouse sends no hover of its own.
                        if (_hoverX != null) _hoverX = d.localPosition.dx;
                        _seekToX(d.localPosition.dx);
                      }
                    }
                  : null,
              onHorizontalDragCancel: () {
                if (_motion.dragging) _endDrag();
              },
              onHorizontalDragEnd: (_) {
                if (_motion.dragging) _endDrag();
              },
              child: WaveformPicture(
                view: _motion.view,
                position: _motion.shown,
                hoverX: canSeek && !_motion.dragging && !_motion.view.scope
                    ? _hoverX
                    : null,
                abA: _abA,
                abB: _abB,
                // The waveform of a live stream is what is held.
                cached:
                    _player.state.network.demuxerViaNetwork &&
                        !_motion.view.live
                    ? _cached
                    : const [],
                labels: _labels,
                envelope: _envelope,
                samples: _samples,
              ),
            ),
          ),
        );
      },
    );
    return DoubleTapSeek(
      enabled: touch && canSeek,
      onSeek: (by) => _guard(() => _player.seek(by, relative: true)),
      child: canvas,
    );
  }

  /// The lane as last built, and the view it was built for: the playhead
  /// moves on without it.
  Widget? _lane;
  WaveformViewport? _laneView;

  Widget? _laneOf(WaveformViewport view) {
    final lane = widget.lane;
    if (lane == null) return _lane = null;
    if (_lane == null || _laneView != view) _lane = lane(_laneView = view);
    return _lane;
  }

  /// Moves the view with the playback, and notes what this build shows.
  void _follow() {
    final controller = widget.controller;
    _motion
      ..place(still: _still)
      ..arrange(
        follow: controller?.follow ?? false,
        still: _still(),
        now:
            SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds /
            1e6,
      );
    if (_motion.glides || _motion.viewMoves) _startFrames();
    _builtSecond = _motion.playhead.anchor.inSeconds;
    _builtX = _motion.width > 0 ? _motion.playheadX : double.nan;
    _bind();
    final view = _motion.view, away = _motion.awayFromLive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Told after the frame: what they answer builds again.
      _look();
      controller?.report(
        view,
        away: away,
        holds: _motion.holds,
        samples:
            !view.live &&
            view.duration > Duration.zero &&
            _samples.state != SamplesState.unavailable &&
            (view.canZoomIn || view.narrowest >= WaveformMotion.near),
      );
      if (_hoverX != null) _tellHover();
    });
  }

  /// Says which samples the view needs: an oscilloscope searches some way
  /// beside what it shows.
  void _look() {
    final view = _motion.view, width = _motion.width;
    if (view.live || view.duration <= Duration.zero || width <= 0) return;
    final head = _motion.head, secs = view.visibleSecs;
    var from = view.viewStartAbs, to = from + secs;
    if (_motion.runs && secs < 2 * WaveformMotion.scopeWindow) {
      from = math.max(0, math.min(from, head - WaveformScope.needs));
      to = math.max(to, head + WaveformScope.needs);
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    _samples.look(
      from: from,
      to: to,
      columns: (width * dpr * (to - from) / secs).ceil(),
      head: head,
      running: _motion.runs,
    );
  }

  @override
  Widget build(BuildContext context) {
    _follow();
    final touch = context.layout.isTouch;
    final canSeek = _canSeek;
    final view = _motion.view;
    final now = _motion.playhead.anchor;
    const step = WaveformMeter.semanticStep;
    return Semantics(
      container: true,
      slider: true,
      label: 'Waveform and position',
      value: canSeek ? _motion.inWords(now) : 'Not seekable',
      increasedValue: canSeek ? _motion.inWords(now + step) : null,
      decreasedValue: canSeek ? _motion.inWords(now - step) : null,
      onIncrease: canSeek
          ? () => _guard(() => _player.seek(step, relative: true))
          : null,
      onDecrease: canSeek
          ? () => _guard(() => _player.seek(-step, relative: true))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?_laneOf(view),
          // The slider around it speaks for it.
          Expanded(child: ExcludeSemantics(child: _canvas(context, touch))),
          if (view.canScroll)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.inset),
              child: WaveformScrollBar(
                // On touch it is a full touch target tall.
                height: touch ? context.layout.minTap : 16,
                thickness: touch ? 12 : 8,
                enabled: view.canScroll,
                viewStart: math.max(0, view.leftRel),
                visibleSecs: view.visibleSecs,
                maxStart: view.maxStart,
                timelineSecs: view.scrollSecs,
                onChanged: (v) => setState(() => _motion.scrollTo(v)),
                onHold: _motion.holdScroll,
              ),
            )
          // Its room is always there on a live stream, whose cache soon
          // outgrows the view: the waveform keeps its height.
          else if (view.live)
            const SizedBox(height: 16),
        ],
      ),
    );
  }
}
