import 'package:flutter/foundation.dart';

import 'waveform_viewport.dart';

/// To the percent, as a scan's progress is shown.
double? _percent(double? f) =>
    f == null ? null : (f.clamp(0.0, 1.0) * 100).round() / 100;

/// Drives a [WaveformMeter] from outside it (the waveform card's
/// toolbar): zoom in, out and to the whole track, and the zoom factor to
/// show. The meter binds itself while it is in the tree.
class WaveformController extends ChangeNotifier {
  Object? _meter;
  void Function(double factor)? _zoom;
  VoidCallback? _fit, _goLive, _rejoin;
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

  /// The time under the pointer, while it is over the waveform.
  Duration? get hover => _hover;

  /// The meter says where the pointer is.
  void reportHover(Duration? t) {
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
  }) {
    _meter = meter;
    _zoom = zoom;
    _fit = fit;
    _goLive = goLive;
    _rejoin = rejoin;
  }

  /// Lets go of [meter], unless another one took its place.
  void unbind(Object meter) {
    if (_meter != meter) return;
    _meter = null;
    _zoom = null;
    _fit = _goLive = _rejoin = null;
  }

  /// The meter says what it shows.
  void report(WaveformViewport view, {required bool away}) {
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
        view.canZoomIn == _canZoomIn &&
        view.canZoomOut == _canZoomOut) {
      return;
    }
    _factor = f;
    _away = away;
    _scan = scan;
    _canZoomIn = view.canZoomIn;
    _canZoomOut = view.canZoomOut;
    notifyListeners();
  }
}
