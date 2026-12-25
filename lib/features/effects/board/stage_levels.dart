import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/level_follower.dart';
import '../../../audio/pcm_analysis.dart';
import '../../../audio/spectrum.dart';
import '../rack_environment.dart';
import '../stage_curve.dart';

/// What one side of a stage carries: the level of each channel with its
/// held peak, and the spectrum, read from the stage's tap.
class SideLevels {
  static const double floor = -60;

  double left = floor, right = floor;
  double holdLeft = floor, holdRight = floor;
  Float32List? bands;
  Duration _at = Duration.zero;

  /// The loudest of all the channels, the centre and the surrounds too.
  double level = floor, hold = floor;

  /// Up at once, so a transient reads its own level; down as a meter
  /// falls, by the time of the audio.
  void _push(PcmFrame f, [SpectrumAnalyzer? analyzer]) {
    final p = channelPeaks(f), loudest = framePeak(f);
    final passed = (f.timestamp - _at).inMicroseconds / 1e6;
    _at = f.timestamp;
    // A seek or a new track turns the clock back.
    final fall = kMeterFall * (passed > 0 && passed < 1 ? passed : 0.033);
    double follow(double from, double amplitude) => math.max(
      math.max(from - fall, floor),
      amplitudeToDb(amplitude, floorDb: floor),
    );
    left = follow(left, p.left);
    right = follow(right, p.right);
    level = follow(level, loudest);
    if (left > holdLeft) holdLeft = left;
    if (right > holdRight) holdRight = right;
    if (level > hold) hold = level;
    if (analyzer?.push(f) case final b?) bands = b;
  }

  /// The held peaks start over.
  void resetHolds() {
    holdLeft = left;
    holdRight = right;
    hold = level;
  }
}

/// The levels before and after a stage of the chain, from its taps
/// (`stream.tap(filter, instance:, side:)`), while [listen] is on: libmpv
/// taps a few stages at a time.
class StageLevels extends ChangeNotifier {
  StageLevels({
    required this.taps,
    required this.filter,
    required this.instance,
    this.spectrum,
    this.view = const SpectrumView(),
    this.sides = const {TapSide.pre, TapSide.post},
    this.effect,
  }) {
    for (final side in sides) {
      final levels = side == TapSide.pre ? pre : post;
      final analyzer = spectrum == null
          ? null
          : SpectrumAnalyzer(spectrum!, view: view, points: 512);
      _subs.add(
        taps(filter, instance, side).listen((f) {
          levels._push(f, analyzer);
          if (f.sampleRate > 0 && f.channels > 0) {
            format.value = (f.sampleRate.toDouble(), f.channels);
          }
          if (side == TapSide.pre) _detect(f);
          notifyListeners();
        }),
      );
    }
  }

  final TapSource taps;
  final AudioFilter filter;
  final int instance;
  final SpectrumSettings? spectrum;
  final SpectrumView view;
  final Set<TapSide> sides;

  /// The stage as it is set, whose detector runs on what goes in.
  AudioEffect? effect;

  final pre = SideLevels();
  final post = SideLevels();

  /// The rate and the channels of the sound that goes through.
  /// It changes far less than the levels: a curve listens to this alone.
  final format = ValueNotifier<(double, int)>((kCurveRate, 2));
  double get rate => format.value.$1;
  int get channels => format.value.$2;

  final _detector = StageDetector();

  /// The level the stage's detector reads, in dB; null before a sound.
  double? get detected => _detected ? _detector.level : null;
  bool _detected = false;

  /// The gain the stage takes off now, in dB, 0 or below, by its own
  /// gain computer; null before a sound.
  double? get reduction => _detected && _detector.level > SideLevels.floor - 30
      ? _detector.reduction
      : null;

  /// The deepest [reduction] since the holds last started over.
  double drop = 0;

  /// The last peaks in and reductions, oldest first, for a history.
  final history = <(double, double)>[];
  static const int historyLength = 240;

  void _detect(PcmFrame f) {
    final e = effect;
    if (e == null || !e.enabled) {
      _detected = false;
      return;
    }
    _detector.push(f, e);
    _detected = true;
    if (_detector.deepest < drop) drop = _detector.deepest;
    history.add((amplitudeToDb(framePeak(f)), _detector.deepest));
    if (history.length > historyLength) history.removeAt(0);
  }

  final _subs = <StreamSubscription<PcmFrame>>[];

  /// The held peaks start over.
  void resetHolds() {
    for (final s in [pre, post]) {
      s.resetHolds();
    }
    drop = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    format.dispose();
    super.dispose();
  }
}

/// The levels of one stream of samples (the chain's output).
class StreamLevels extends ChangeNotifier {
  StreamLevels(Stream<PcmFrame> frames) {
    _sub = frames.listen((f) {
      side._push(f);
      notifyListeners();
    });
  }

  final side = SideLevels();
  late final StreamSubscription<PcmFrame> _sub;

  void resetHolds() {
    side.resetHolds();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
