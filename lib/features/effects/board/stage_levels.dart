import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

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
  final _reader = SpectrumReader();

  double get level => left > right ? left : right;
  double get hold => holdLeft > holdRight ? holdLeft : holdRight;

  void _push(PcmFrame f, BandProcessor? processor, [SpectrumSettings? spec]) {
    final p = channelPeaks(f);
    final l = amplitudeToDb(p.left, floorDb: floor);
    final r = amplitudeToDb(p.right, floorDb: floor);
    left = emaTowards(left, l, l > left ? 0.6 : 0.12);
    right = emaTowards(right, r, r > right ? 0.6 : 0.12);
    if (left > holdLeft) holdLeft = left;
    if (right > holdRight) holdRight = right;
    final fft = processor?.process(f);
    if (fft != null && spec != null) bands = _reader.read(fft, spec);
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
    this.sides = const {TapSide.pre, TapSide.post},
    this.effect,
  }) {
    for (final side in sides) {
      final levels = side == TapSide.pre ? pre : post;
      final processor = spectrum == null ? null : BandProcessor(spectrum!);
      _subs.add(
        taps(filter, instance, side).listen((f) {
          levels._push(f, processor, spectrum);
          if (f.sampleRate > 0) rate = f.sampleRate.toDouble();
          if (f.channels > 0) channels = f.channels;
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
  final Set<TapSide> sides;

  /// The stage as it is set, whose detector runs on what goes in.
  AudioEffect? effect;

  final pre = SideLevels();
  final post = SideLevels();

  /// The rate and the channels of the sound that goes through.
  double rate = kCurveRate;
  int channels = 2;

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
    final p = channelPeaks(f);
    history.add((
      amplitudeToDb(p.left > p.right ? p.left : p.right),
      _detector.deepest,
    ));
    if (history.length > historyLength) history.removeAt(0);
  }

  final _subs = <StreamSubscription<PcmFrame>>[];

  /// The held peaks start over.
  void resetHolds() {
    for (final s in [pre, post]) {
      s.holdLeft = s.left;
      s.holdRight = s.right;
    }
    drop = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// The levels of one stream of samples (the chain's output).
class StreamLevels extends ChangeNotifier {
  StreamLevels(Stream<PcmFrame> frames) {
    _sub = frames.listen((f) {
      side._push(f, null);
      notifyListeners();
    });
  }

  final side = SideLevels();
  late final StreamSubscription<PcmFrame> _sub;

  void resetHolds() {
    side
      ..holdLeft = side.left
      ..holdRight = side.right;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
