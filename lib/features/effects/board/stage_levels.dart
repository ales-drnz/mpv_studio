import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/pcm_analysis.dart';
import '../rack_environment.dart';

/// What one side of a stage carries: the level of each channel with its
/// held peak, and the spectrum, read from the stage's tap.
class SideLevels {
  static const double floor = -60;

  double left = floor, right = floor;
  double holdLeft = floor, holdRight = floor;
  Float32List? bands;

  double get level => left > right ? left : right;
  double get hold => holdLeft > holdRight ? holdLeft : holdRight;

  void _push(PcmFrame f, BandProcessor? processor) {
    final p = channelPeaks(f);
    final l = amplitudeToDb(p.left, floorDb: floor);
    final r = amplitudeToDb(p.right, floorDb: floor);
    left = emaTowards(left, l, l > left ? 0.6 : 0.12);
    right = emaTowards(right, r, r > right ? 0.6 : 0.12);
    if (left > holdLeft) holdLeft = left;
    if (right > holdRight) holdRight = right;
    final fft = processor?.process(f);
    if (fft != null) bands = Float32List.fromList(fft.bands);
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
  }) {
    for (final side in sides) {
      final levels = side == TapSide.pre ? pre : post;
      final processor = spectrum == null ? null : BandProcessor(spectrum!);
      _subs.add(
        taps(filter, instance, side).listen((f) {
          levels._push(f, processor);
          if (pre.level > SideLevels.floor && post.level > SideLevels.floor) {
            final d = post.level - pre.level;
            if (d < drop) drop = d;
          }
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

  final pre = SideLevels();
  final post = SideLevels();

  /// The deepest the level fell through the stage since the holds last
  /// started over, in dB: after minus before, 0 or below.
  double drop = 0;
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

/// The instance of [stage] among the stages of its filter in [effects]
/// (0 for the first bass, 1 for the second).
int instanceOf(List<AudioEffect> effects, int index) {
  var n = 0;
  for (var i = 0; i < index; i++) {
    if (effects[i].filter == effects[index].filter) n++;
  }
  return n;
}
