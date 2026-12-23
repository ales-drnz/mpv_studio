import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../../studio/playback_issues.dart';
import '../../../../ui/chart_text.dart';
import '../../../../ui/layout/layout.dart';
import '../../../../ui/tokens.dart';
import '../../../../ui/widgets/round_icon_button.dart';
import '../../../../ui/widgets/studio_chip.dart';
import '../../../../util/duration_format.dart';
import '../../../../util/reactive.dart';
import '../../playback_scope.dart';
import '../double_tap_seek.dart';
import 'waveform_board_painter.dart';
import 'waveform_controls.dart';
import 'waveform_envelope.dart';
import 'waveform_menu.dart';
import 'waveform_painter.dart';
import 'waveform_pan.dart';
import 'waveform_viewport.dart';
import '../../../../util/track_length.dart';

/// To the percent, as a scan's progress is shown.
double? _percent(double? f) =>
    f == null ? null : (f.clamp(0.0, 1.0) * 100).round() / 100;

/// Drives a [WaveformMeter] from outside it (the waveform card's
/// toolbar): zoom in, out and to the whole track, and the zoom factor to
/// show. The meter binds itself while it is in the tree.
class WaveformController extends ChangeNotifier {
  void Function(double factor)? _zoom;
  VoidCallback? _fit;
  double _factor = 1;
  bool _follow = true;
  Duration? _hover;

  /// Whether a zoomed view pages along with the playhead.
  bool get follow => _follow;
  set follow(bool v) {
    if (v == _follow) return;
    _follow = v;
    notifyListeners();
  }

  /// The time under the pointer, while it is over the waveform.
  Duration? get hover => _hover;
  void _reportHover(Duration? t) {
    if (t == _hover) return;
    _hover = t;
    notifyListeners();
  }

  ({double? fraction})? _scan;

  /// The scan that draws the waveform, while it runs, and how far it is
  /// when that is known.
  ({double? fraction})? get scan => _scan;

  bool _canZoomIn = false;
  bool _canZoomOut = false;

  /// How far in the view is: the track's length over what shows.
  double get factor => _factor;
  bool get canZoomIn => _canZoomIn;
  bool get canZoomOut => _canZoomOut;

  void zoomIn() => _zoom?.call(WaveformViewport.zoomStep);
  void zoomOut() => _zoom?.call(1 / WaveformViewport.zoomStep);

  /// Shows the whole track.
  void fit() => _fit?.call();

  void _report(WaveformViewport view) {
    final whole = view.timelineSecs;
    final shown = view.visibleSecs;
    final f = whole.isFinite && shown.isFinite && shown > 0
        ? whole / shown
        : 1.0;
    final wave = view.wave;
    final scan = wave?.decoding == true
        ? (fraction: _percent(wave!.decodeFraction))
        : null;
    if (f == _factor &&
        scan == _scan &&
        view.canZoomIn == _canZoomIn &&
        view.canZoomOut == _canZoomOut) {
      return;
    }
    _factor = f;
    _scan = scan;
    _canZoomIn = view.canZoomIn;
    _canZoomOut = view.canZoomOut;
    notifyListeners();
  }
}

/// A tape-style meter: a time ruler on top, the track's envelope
/// below with the chapter starts and the A-B loop marked, and a scrollbar
/// at the bottom. It starts on the whole track; once zoomed in, the
/// playhead moves through the view and the view itself moves only when the
/// user scrolls.
///
/// Tap or drag to seek; on touch a single tap seeks once a double tap is
/// ruled out, and a double tap on either half skips 10 s. Right-click or
/// long press opens the menu (seek, loop points, chapters). The wheel and
/// trackpad pan the view; the pill zooms it. Fills its parent.
class WaveformMeter extends StatefulWidget {
  const WaveformMeter({
    super.key,
    this.controller,
    this.ownZoom = true,
    this.board = false,
    this.lane,
  });

  /// Drawn as the design board has it: the ruler on its own line, [lane]
  /// under it, thin bars, labelled loop handles; the scrollbar only once
  /// zoomed in.
  final bool board;

  /// What sits between the ruler and the bars in the [board] look (the
  /// chapter lane).
  final Widget? lane;

  /// Drives the zoom from outside; with it the meter reports its zoom.
  final WaveformController? controller;

  /// Whether the meter shows its own zoom pill beside its scrollbar
  /// (false where a toolbar above it has the zoom).
  final bool ownZoom;

  /// Height of the time ruler at the top.
  static const double rulerHeight = 24;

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
  /// The least meter width that fits the scrollbar beside the zoom pill.
  static const double _zoomRowWidth = 200;

  late PlayerApi _player;
  late CallGuard _guard;
  // Made when playback first starts, not lazily on first use: dispose
  // would otherwise make one for a meter that never played, and a ticker
  // cannot be made from a deactivated widget.
  Ticker? _ticker;
  Ticker get _frames => _ticker ??= createTicker((_) => _advance());

  /// Where the playhead and the clock were last built.
  double _builtX = double.nan;
  int _builtSecond = -1;

  double _playheadX() => _view.xOf(_livePos(), _width).clamp(-20, _width + 20);

  /// Builds again once the playhead moved enough to be seen: on a whole
  /// track it crosses a few pixels a second, not one each frame.
  void _advance() {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    _pace();
    if (!_view.live &&
        _width > 0 &&
        _anchor.inSeconds == _builtSecond &&
        (_playheadX() - _builtX).abs() < _step) {
      return;
    }
    setState(() {});
  }

  /// A quarter of a pixel of the screen.
  double get _step => 0.25 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1);

  Timer? _slow;

  /// Asks for each frame while the playhead moves a step in a few; when
  /// it is slower, wakes up once a step and leaves the screen alone.
  void _pace() {
    _slow?.cancel();
    if (!_playWhenReady || _stalled) {
      if (_ticker?.isActive ?? false) _ticker!.stop();
      return;
    }
    final speed = _width * _rate / _view.visibleSecs;
    final wait = _step / speed;
    if (_view.live || !wait.isFinite || wait < 0.03) {
      if (!_frames.isActive) _frames.start();
      return;
    }
    if (_ticker?.isActive ?? false) _ticker!.stop();
    _slow = Timer(
      Duration(microseconds: (math.min(wait, 0.5) * 1e6).round()),
      _advance,
    );
  }

  late final WaveformPan _pan = WaveformPan(
    onPan: _panBy,
    canPan: () => _view.canScroll,
    onZoom: _zoom,
    still: () => MediaQuery.maybeDisableAnimationsOf(context) ?? false,
  );

  /// The playhead between position events: [_anchor] plus the time the
  /// stopwatch has run, at the playback rate.
  final _sw = WaveformMeter.debugStopwatch();
  Duration _anchor = Duration.zero;
  double _rate = 1;
  bool _playWhenReady = false;

  /// The playback waits for data (an empty cache, a lost connection): the
  /// playhead stands still with it.
  bool _stalled = false;
  bool _seekable = false;

  /// The whole track at first; the zoom pill narrows it.
  WaveformViewport _view = const WaveformViewport();
  Duration? _abA;
  Duration? _abB;
  List<Chapter> _chapters = const [];
  int? _currentChapter;

  bool _dragging = false;
  Duration _dragPos = Duration.zero;

  /// The pointer's x over the envelope (preview cursor); null when away.
  double? _hoverX;

  /// The envelope's width at the last layout, for the wheel and pan.
  double _width = 0;

  /// What the demuxer cache holds, drawn only for a network source.
  List<CacheRange> _cached = const [];

  /// The envelope's paths, built once a view and size, not every frame.
  final _envelope = WaveEnvelopeCache();

  @override
  void onSubscribe() {
    final scope = PlaybackScope.of(context);
    _player = scope.player;
    _guard = scope.guard;
    final s = _player.state;
    _anchor = s.playback.position;
    _rate = s.settings.rate;
    _playWhenReady = s.playback.playWhenReady;
    _seekable = s.playback.seekable;
    _view = _view.withSource(duration: _player.length);
    _abA = s.playback.abLoopA;
    _abB = s.playback.abLoopB;
    _chapters = s.file.chapters;
    _currentChapter = s.playback.currentChapter;
    _cached = s.network.demuxerCacheState.seekableRanges;
    if (_playWhenReady) {
      _sw.start();
      _pace();
    }

    void update(VoidCallback change) {
      if (mounted) setState(change);
    }

    listen(_player.stream.position, (p) {
      _anchor = p;
      _sw.reset();
      if (!_stalled) _sw.start();
      _advance();
    });
    listen(_player.lengthChanges, (d) {
      update(() => _view = _view.withSource(duration: d));
    });
    // A seek or a new track: the position just jumped to an exact value.
    // Re-sync the interpolated playhead so it never runs on from the old
    // position and then snaps back.
    listen(_player.stream.seekCompleted, (_) {
      _anchor = _player.state.playback.position;
      _sw.reset();
      update(() {});
    });
    listen(_player.stream.rate, (r) => update(() => _rate = r));
    listen(_player.stream.demuxerCacheState, (c) {
      _cached = c.seekableRanges;
      // Drawn for a network source alone.
      if (_player.state.network.demuxerViaNetwork) update(() {});
    });
    listen(_player.stream.seekable, (v) => update(() => _seekable = v));
    listen(_player.stream.waveform, (w) {
      update(
        () =>
            _view = w == null ? _view.withoutWave() : _view.withSource(wave: w),
      );
    });
    listen(_player.stream.abLoopA, (v) => update(() => _abA = v));
    listen(_player.stream.abLoopB, (v) => update(() => _abB = v));
    listen(_player.stream.chapters, (v) => update(() => _chapters = v));
    listen(
      _player.stream.currentChapter,
      (v) => update(() => _currentChapter = v),
    );
    listen(_player.stream.playbackState, (state) {
      final stalled =
          state == MpvPlaybackState.buffering ||
          state == MpvPlaybackState.loading;
      if (stalled == _stalled) return;
      _stalled = stalled;
      _anchor = _player.state.playback.position;
      _sw.reset();
      stalled ? _sw.stop() : _sw.start();
      _pace();
      update(() {});
    });
    listen(_player.stream.playWhenReady, (v) {
      _playWhenReady = v;
      if (v) {
        _sw.reset();
        if (!_stalled) _sw.start();
        _pace();
      } else {
        _anchor = _livePos();
        _sw.stop();
        _pace();
      }
      update(() {});
    });
  }

  @override
  void dispose() {
    _unbind(widget.controller);
    _pan.stop();
    _slow?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  /// The smooth playhead, interpolated between position events.
  Duration _livePos() {
    if (!_playWhenReady || !_sw.isRunning) return _anchor;
    final micros =
        _anchor.inMicroseconds + (_sw.elapsedMicroseconds * _rate).round();
    var d = Duration(microseconds: micros);
    if (d < Duration.zero) d = Duration.zero;
    final dur = _view.duration;
    if (dur > Duration.zero && d > dur) d = dur;
    return d;
  }

  /// Live streams seek within the cached window even though mpv flags the
  /// stream as not seekable; a track needs a known length.
  bool get _canSeek =>
      _view.live || (_seekable && _view.duration > Duration.zero);

  void _seekTo(Duration target) {
    setState(() {
      _dragPos = target;
      _anchor = target;
    });
    // Sample-accurate: this is a precise editor, where an exact landing
    // (instead of the nearest keyframe) matters.
    _guard(() => _player.seek(target, exact: true));
  }

  void _seekToX(double x) => _seekTo(_view.timeAtX(x, _width));

  bool _panBy(double pixels) {
    if (!mounted) return false;
    final next = _view.scrollByPixels(pixels, _width);
    if (next.leftRel == _view.leftRel &&
        next.followsLive == _view.followsLive) {
      return false;
    }
    setState(() => _view = next);
    return true;
  }

  /// Zooms around the playhead while it is in view.
  void _zoom(double factor) =>
      setState(() => _view = _view.zoomBy(factor, around: _livePos()));

  void _fit() {
    var view = _view;
    for (var i = 0; i < 64 && view.canZoomOut; i++) {
      view = view.zoomBy(1 / WaveformViewport.zoomStep);
    }
    setState(() => _view = view);
  }

  void _bind(WaveformController? c) {
    c?._zoom = _zoom;
    c?._fit = _fit;
  }

  void _unbind(WaveformController? c) {
    if (c?._zoom == _zoom) c?._zoom = null;
    if (c?._fit == _fit) c?._fit = null;
  }

  @override
  void didUpdateWidget(WaveformMeter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _unbind(oldWidget.controller);
      _bind(widget.controller);
    }
  }

  void _openMenu(Offset global, double x) {
    showWaveformMenu(
      context,
      player: _player,
      guard: _guard,
      at: _view.timeAtX(x, _width),
      position: global,
    );
  }

  Widget _envelopeCanvas(BuildContext context, bool touch) {
    final canSeek = _canSeek;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final canvas = LayoutBuilder(
      builder: (context, c) {
        _width = c.maxWidth;
        return Listener(
          onPointerSignal: _pan.signal,
          onPointerPanZoomStart: (_) => _pan.start(),
          onPointerPanZoomUpdate: _pan.update,
          onPointerPanZoomEnd: (_) => _pan.end(),
          child: MouseRegion(
            cursor: canSeek ? SystemMouseCursors.precise : MouseCursor.defer,
            onHover: (e) {
              setState(() => _hoverX = e.localPosition.dx);
              widget.controller?._reportHover(
                _view.timeAtX(e.localPosition.dx, _width),
              );
            },
            onExit: (_) {
              setState(() => _hoverX = null);
              widget.controller?._reportHover(null);
            },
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
                  ? (d) => _seekToX(d.localPosition.dx)
                  : null,
              onSecondaryTapUp: canSeek
                  ? (d) => _openMenu(d.globalPosition, d.localPosition.dx)
                  : null,
              onLongPressStart: canSeek
                  ? (d) => _openMenu(d.globalPosition, d.localPosition.dx)
                  : null,
              onHorizontalDragStart: canSeek
                  ? (d) {
                      setState(() => _dragging = true);
                      _seekToX(d.localPosition.dx);
                    }
                  : null,
              onHorizontalDragUpdate: canSeek
                  ? (d) => _seekToX(d.localPosition.dx)
                  : null,
              onHorizontalDragEnd: canSeek
                  ? (_) => setState(() => _dragging = false)
                  : null,
              child: CustomPaint(
                size: Size.infinite,
                painter: widget.board
                    ? BoardWavePainter(
                        view: _view,
                        position: _dragging ? _dragPos : _livePos(),
                        palette: Tokens.palette,
                        hoverX: canSeek && !_dragging ? _hoverX : null,
                        abA: _abA,
                        abB: _abB,
                        dpr: dpr,
                        cache: _envelope,
                      )
                    : WaveformPainter(
                        view: _view,
                        position: _dragging ? _dragPos : _livePos(),
                        rulerHeight: WaveformMeter.rulerHeight,
                        palette: Tokens.palette,
                        hoverX: canSeek && !_dragging ? _hoverX : null,
                        abA: _abA,
                        abB: _abB,
                        chapters: _chapters,
                        currentChapter: _currentChapter,
                        cached: _player.state.network.demuxerViaNetwork
                            ? _cached
                            : const [],
                        scaler: chartTextScaler(context),
                        dpr: dpr,
                        cache: _envelope,
                      ),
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

  /// Back to the newest audio of a live stream: the view follows it
  /// again and the playback goes there, a second short of the edge.
  void _goLive() {
    setState(() => _view = _view.toLive());
    final wave = _view.wave;
    if (wave == null) return;
    final end = wave.start + wave.duration - const Duration(seconds: 1);
    // Already at the edge, only the view had moved: the audio stays.
    if (end <= _livePos() + const Duration(seconds: 2)) return;
    if (end > Duration.zero) _guard(() => _player.seek(end));
  }

  /// The board's look: the ruler, the lane, then the bars with room for
  /// the playhead's triangle above them; the scrollbar once zoomed in.
  Widget _boardBody(BuildContext context, bool touch, Widget scrollBar) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: BoardRulerPainter.height,
            child: CustomPaint(
              painter: BoardRulerPainter(
                view: _view,
                palette: Tokens.palette,
                cached: _player.state.network.demuxerViaNetwork
                    ? _cached
                    : const [],
              ),
            ),
          ),
          if (widget.lane case final lane?)
            Padding(padding: const EdgeInsets.only(top: 6), child: lane),
          Expanded(child: _envelopeCanvas(context, touch)),
          // Scrolled back on a live stream: the way back to the newest
          // audio, beside the scrollbar.
          if (_view.canScroll || (_view.live && !_view.followsLive))
            Row(
              children: [
                Expanded(child: _view.canScroll ? scrollBar : const SizedBox()),
                if (_view.live && !_view.followsLive) ...[
                  const SizedBox(width: Tokens.s8),
                  StudioChip(
                    label: 'Live',
                    icon: Icons.fast_forward_rounded,
                    tooltip: 'Follow the live end',
                    onTap: _goLive,
                  ),
                ],
              ],
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final canSeek = _canSeek;
    final dur = _view.duration;
    String at(Duration d) {
      // A live stream has no length: the time it has played, and that it
      // is live.
      if (_view.live) {
        return '${formatDuration(d < Duration.zero ? Duration.zero : d)}, live';
      }
      final clamped = d < Duration.zero ? Duration.zero : (d > dur ? dur : d);
      return '${formatDuration(clamped)} of ${formatDuration(dur)}';
    }

    const step = WaveformMeter.semanticStep;
    _builtSecond = _anchor.inSeconds;
    _builtX = _width > 0 ? _playheadX() : double.nan;
    _bind(widget.controller);
    // Following: a zoomed view pages on once the playhead leaves it.
    // A live stream follows its newest end on its own.
    if ((widget.controller?.follow ?? false) &&
        !_view.live &&
        _view.canScroll &&
        !_dragging &&
        _width > 0) {
      final x = _view.xOf(_livePos(), _width);
      if (x < 0 || x > _width) {
        final at = _livePos().inMicroseconds / 1e6 - _view.originSecs;
        _view = _view.scrollTo(at - _view.visibleSecs * 0.1);
      }
    }
    final controller = widget.controller;
    if (controller != null) {
      final view = _view;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller._report(view);
      });
    }
    final zoom = WaveformZoomControls(
      canZoomIn: _view.canZoomIn,
      canZoomOut: _view.canZoomOut,
      onZoomIn: () => _zoom(WaveformViewport.zoomStep),
      onZoomOut: () => _zoom(1 / WaveformViewport.zoomStep),
    );
    // The zoom pill sits beside the scrollbar, never over the waveform,
    // on every input. On touch the scrollbar is a full touch target tall.
    final scrollBar = WaveformScrollBar(
      height: touch ? context.layout.minTap : 16,
      thickness: touch ? 12 : 8,
      enabled: _view.canScroll,
      viewStart: _view.leftRel,
      visibleSecs: _view.visibleSecs,
      maxStart: _view.maxStart,
      timelineSecs: _view.timelineSecs,
      onChanged: (v) => setState(() => _view = _view.scrollTo(v)),
    );
    return Semantics(
      container: true,
      slider: true,
      label: 'Waveform and position',
      value: canSeek ? at(_anchor) : 'Not seekable',
      increasedValue: canSeek ? at(_anchor + step) : null,
      decreasedValue: canSeek ? at(_anchor - step) : null,
      onIncrease: canSeek
          ? () => _guard(() => _player.seek(step, relative: true))
          : null,
      onDecrease: canSeek
          ? () => _guard(() => _player.seek(-step, relative: true))
          : null,
      child: widget.board
          ? _boardBody(context, touch, scrollBar)
          : Column(
              children: [
                Expanded(child: _envelopeCanvas(context, touch)),
                // A meter too narrow for both keeps the scrollbar; Ctrl with
                // the wheel and the trackpad's pinch still zoom. Scrolled back on
                // a live stream it keeps the way to the live end, as an icon.
                LayoutBuilder(
                  builder: (context, c) => c.maxWidth < _zoomRowWidth
                      ? Row(
                          children: [
                            Expanded(child: scrollBar),
                            if (_view.live && !_view.followsLive) ...[
                              const SizedBox(width: Tokens.s4),
                              RoundIconButton(
                                icon: Icons.fast_forward_rounded,
                                size: Tokens.iconMd,
                                tooltip: 'Follow the live end',
                                onTap: _goLive,
                              ),
                            ],
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: scrollBar),
                            // Scrolled back on a live stream: back to the
                            // newest audio, following it again.
                            if (_view.live && !_view.followsLive) ...[
                              const SizedBox(width: Tokens.s8),
                              StudioChip(
                                label: 'Live',
                                icon: Icons.fast_forward_rounded,
                                tooltip: 'Follow the live end',
                                onTap: _goLive,
                              ),
                            ],
                            if (_view.wave?.decoding == true) ...[
                              const SizedBox(width: Tokens.s8),
                              WaveformScanIndicator(
                                fraction: _percent(_view.wave?.decodeFraction),
                              ),
                            ],
                            if (widget.ownZoom) ...[
                              const SizedBox(width: Tokens.s8),
                              zoom,
                            ],
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}
