import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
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
import 'waveform_viewport.dart';

export 'waveform_controller.dart';

/// A tape-style meter: a time ruler on top, the track's envelope
/// below with the chapter starts and the A-B loop marked, and a scrollbar
/// at the bottom. It starts on the whole track; once zoomed in, the
/// playhead moves through the view and the view itself moves only when the
/// user scrolls.
///
/// Tap or drag, on the bars or on the ruler, to seek; on touch a single
/// tap seeks once a double tap is
/// ruled out, and a double tap on either half skips 10 s. Right-click or
/// long press opens the menu (seek, loop points, chapters). The wheel and
/// trackpad pan the view; the pill and two fingers zoom it. Fills its
/// parent.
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
    onZoom: _zoom,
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

  bool _still() => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  // Made when playback first starts, not lazily on first use: dispose
  // would otherwise make one for a meter that never played, and a ticker
  // cannot be made from a deactivated widget.
  Ticker? _ticker;
  Duration _lastFrame = Duration.zero;
  Timer? _slow;

  void _onFrame(Duration elapsed) {
    _motion.glideOn((elapsed - _lastFrame).inMicroseconds / 1e6);
    _lastFrame = elapsed;
    _advance();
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
    final wait = _step / _motion.speed;
    if (_motion.view.live || !wait.isFinite || wait < 0.03) {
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
  /// track it crosses a few pixels a second, not one each frame.
  void _advance() {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    _pace();
    if (!_motion.view.live &&
        _motion.width > 0 &&
        _motion.playhead.anchor.inSeconds == _builtSecond &&
        (_motion.playheadX - _builtX).abs() < _step) {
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
    _motion.view = _motion.view.withSource(duration: _player.length);
    _abA = s.playback.abLoopA;
    _abB = s.playback.abLoopB;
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
      update(() => _motion.view = _motion.view.withSource(duration: d));
    });
    listen(stream.seekCompleted, (_) {
      _motion.seekDone(_player.state.playback.position);
      update(() {});
    });
    var track = _player.state.playback.playlist.index;
    listen(stream.playlist, (p) {
      if (p.index == track) return;
      track = p.index;
      update(_motion.rejoin);
    });
    listen(stream.rate, (r) => update(() => playhead.rate = r));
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
    listen(stream.abLoopA, (v) => update(() => _abA = v));
    listen(stream.abLoopB, (v) => update(() => _abB = v));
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
    zoom: _zoom,
    fit: _fit,
    goLive: _goLive,
    rejoin: _rejoin,
  );

  @override
  void dispose() {
    widget.controller?.unbind(this);
    _pan.stop();
    _slow?.cancel();
    _ticker?.dispose();
    _labels.dispose();
    _envelope.dispose();
    super.dispose();
  }

  /// Live streams seek within the cached window even though mpv flags the
  /// stream as not seekable; a track needs a known length.
  bool get _canSeek =>
      _motion.view.live || (_seekable && _motion.view.duration > Duration.zero);

  void _seekToX(double x) {
    final target = _motion.view.timeAtX(x, _motion.width);
    setState(() => _motion.seekTo(target));
    // Sample-accurate: this is a precise editor, where an exact landing
    // (instead of the nearest keyframe) matters.
    _guard(() => _player.seek(target, exact: true));
  }

  bool _panBy(double pixels) {
    if (!mounted || !_motion.panBy(pixels)) return false;
    setState(() {});
    return true;
  }

  void _zoom(double factor) => setState(() => _motion.zoom(factor));

  void _fit() => setState(_motion.fit);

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
    widget.controller?.reportHover(
      x == null ? null : _motion.view.timeAtX(x, _motion.width),
    );
  }

  void _openMenu(Offset global, double x) {
    showWaveformMenu(
      context,
      player: _player,
      guard: _guard,
      at: _motion.view.timeAtX(x, _motion.width),
      position: global & Size.zero,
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
                hoverX: canSeek && !_motion.dragging ? _hoverX : null,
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
    _motion.place(still: _still);
    if (_motion.glides) _startFrames();
    _builtSecond = _motion.playhead.anchor.inSeconds;
    _builtX = _motion.width > 0 ? _motion.playheadX : double.nan;
    _bind();
    final controller = widget.controller;
    if (controller == null) return;
    if (controller.follow) _motion.pageOn();
    final view = _motion.view, away = _motion.awayFromLive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.report(view, away: away);
    });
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
