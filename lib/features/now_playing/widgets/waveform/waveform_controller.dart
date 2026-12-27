import 'package:flutter/foundation.dart';

import 'waveform_viewport.dart';

/// To the percent, as a scan's progress is shown.
double? _percent(double? f) =>
    f == null ? null : (f.clamp(0.0, 1.0) * 100).round() / 100;

/// Drives a [WaveformMeter] from outside it (the waveform card's
/// toolbar): zoom in, out, to the samples and to the whole track, and the
/// zoom factor to show. The meter binds itself while it is in the tree.
class WaveformController extends ChangeNotifier {
  Object? _meter;
  void Function(double factor)? _zoom;
  VoidCallback? _fit, _goLive, _rejoin, _samples;
  double _factor = 1;
  bool _follow = true;
  Duration? _hover;

  /// Whether a zoomed view pages along with the playhead.
  bool get follow => _follow;
  set follow(bool v) {
    if (v == _follow) return;
    _follow = v;
    if (v) _rejoin?.call();
    notifyListeners();
  }

  bool _holds = false;

  /// Whether the view goes along with the playhead at the moment: [follow]
  /// is on and the user did not put the view elsewhere.
  bool get follows => _follow && !_holds;

  /// The Follow button: a view put elsewhere comes back to the playhead.
  void toggleFollow() {
    if (!_follow || !_holds) {
      follow = !_follow;
      return;
    }
    _holds = false;
    _rejoin?.call();
    notifyListeners();
  }

  /// The time under the pointer, while it is over the waveform, and how many
  /// seconds a pixel there covers.
  Duration? get hover => _hover;
  double get hoverPixel => _hoverPixel;
  double _hoverPixel = 0;

  /// The meter says where the pointer is.
  void reportHover(Duration? t, {double pixel = 0}) {
    if (t == _hover && pixel == _hoverPixel) return;
    _hover = t;
    _hoverPixel = pixel;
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

  bool _canSamples = false;

  /// Closes in on the playhead down to the samples of the track, where they
  /// can be read and do not show yet.
  void toSamples() => _samples?.call();
  bool get canZoomToSamples => _canSamples;

  bool _away = false;

  /// Whether a live stream shows or plays something older than its newest
  /// audio; [goLive] brings it back there.
  bool get awayFromLive => _away;
  void goLive() => _goLive?.call();

  /// Hands the controls to [meter], the waveform in the tree.
  void bind(
    Object meter, {
    required void Function(double factor) zoom,
    required VoidCallback fit,
    required VoidCallback goLive,
    required VoidCallback rejoin,
    VoidCallback? samples,
  }) {
    _meter = meter;
    _zoom = zoom;
    _fit = fit;
    _goLive = goLive;
    _rejoin = rejoin;
    _samples = samples;
  }

  /// Lets go of [meter], unless another one took its place.
  void unbind(Object meter) {
    if (_meter != meter) return;
    _meter = null;
    _zoom = null;
    _fit = _goLive = _rejoin = _samples = null;
  }

  /// The meter says what it shows: whether that [holds] where the user put
  /// it, and whether [samples] are there to be seen from closer.
  void report(
    WaveformViewport view, {
    required bool away,
    bool holds = false,
    bool samples = false,
  }) {
    // A live stream has no whole: the window it opens with counts as one.
    final whole = view.live ? WaveformViewport.liveWindow : view.timelineSecs;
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
        away == _away &&
        holds == _holds &&
        samples == _canSamples &&
        view.canZoomIn == _canZoomIn &&
        view.canZoomOut == _canZoomOut) {
      return;
    }
    _factor = f;
    _away = away;
    _holds = holds;
    _canSamples = samples;
    _scan = scan;
    _canZoomIn = view.canZoomIn;
    _canZoomOut = view.canZoomOut;
    notifyListeners();
  }
}
