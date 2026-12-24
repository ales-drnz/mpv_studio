import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/channel_meter.dart';
import '../../../audio/level_follower.dart';
import '../../../audio/stereo_meter.dart';
import '../../../ui/meter_scale.dart';
import '../playback_scope.dart';

/// A [StereoMeter] fed by `player.stream.pcm`; moving only while there is
/// something to show, and only while its page shows. Painters repaint on
/// [moved]; the widget builds again only when what it says in words
/// changes ([spoken]).
mixin StereoLevels<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  late final _meter = StereoMeter(minDb: kMeterFloor, truePeak: truePeak);

  /// Whether the meter shows the true peak.
  bool get truePeak;

  ChannelMeter get leftMeter => _meter.left;
  ChannelMeter get rightMeter => _meter.right;
  LevelFollower get left => leftMeter.peak;
  LevelFollower get right => rightMeter.peak;
  Duration get clock => _meter.clock;
  bool get resting => _meter.resting;

  final moved = MeterMoved();

  /// The words of the meter: the text and the values for screen readers.
  Object get spoken;
  Object? _said;

  StreamSubscription<PcmFrame>? _sub;
  StreamSubscription<String>? _tracks;
  StreamSubscription<void>? _starts;
  Ticker? _ticker;
  Timer? _quiet;
  Duration _last = Duration.zero;
  PlayerApi? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = TickerMode.valuesOf(context).enabled
        ? PlaybackScope.of(context).player
        : null;
    if (player == _player) return;
    _sub?.cancel();
    _tracks?.cancel();
    _starts?.cancel();
    _player = player;
    _sub = player?.stream.pcm.listen(_onFrame);
    _meter.trackUnderWay();
    // The stream first tells the path of now, whose start is past.
    var path = player?.state.file.path;
    _tracks = player?.stream.path.listen((next) {
      if (next == path) return;
      path = next;
      _meter.trackNamed();
      clearMax();
    });
    _starts = player?.stream.seekCompleted.listen((_) => _meter.trackStarted());
    if (player == null) {
      // Out of sight: the levels of now mean nothing when it is back.
      _quiet?.cancel();
      _ticker?.stop();
      _meter.reset();
    }
  }

  /// Forgets the highest levels and the clip lights.
  void clearMax() {
    _meter.resetMax();
    moved.now();
    if (mounted) setState(() => _said = spoken);
  }

  /// The meter moves as the sound comes, some 30 times a second: more
  /// would redraw the page for steps under a pixel. Once it stops coming
  /// the ticker brings the bars down.
  void _onFrame(PcmFrame f) {
    if (f.channels < 1) return;
    _meter.add(f, position: _player?.state.playback.position ?? Duration.zero);
    if (_ticker?.isActive ?? false) _ticker!.stop();
    _show();
    _quiet?.cancel();
    _quiet = Timer(const Duration(milliseconds: 120), () {
      if (resting) return;
      _last = Duration.zero;
      (_ticker ??= createTicker(_onTick)).start();
    });
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    _meter.silence(dt);
    _show();
    if (resting) _ticker!.stop();
  }

  void _show() {
    moved.now();
    final said = spoken;
    if (said != _said) setState(() => _said = said);
  }

  @override
  void dispose() {
    _quiet?.cancel();
    _sub?.cancel();
    _tracks?.cancel();
    _starts?.cancel();
    _ticker?.dispose();
    moved.dispose();
    super.dispose();
  }
}

/// Says a meter moved, for its painters.
class MeterMoved extends ChangeNotifier {
  void now() => notifyListeners();
}
