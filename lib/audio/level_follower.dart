import 'dart:math' as math;

import 'pcm_analysis.dart';

/// How fast a peak meter falls, by the broadcast standard for PPMs
/// (IEC 60268-10, type I): 20 dB in 1.7 seconds, whatever its scale.
const double kMeterFall = 20 / 1.7;

/// A sample-peak follower with peak-hold, in dBFS: the ballistics behind
/// a level bar, as pure Dart state. It rises at once to the highest
/// sample, so a transient reads its own level at any refresh rate, and
/// falls by [kMeterFall], down to its floor. Feed it frame peaks as they
/// arrive, then [tick] it once per render frame; read [db] for the live
/// bar and [holdDb] for the latched marker.
///
/// Keeping this off the widget means the meter widget is just "push peaks,
/// tick, paint": no smoothing maths interleaved with the build.
class LevelFollower {
  LevelFollower({
    this.minDb = -120,
    this.holdMillis = 1500,
    this.fallDbPerSecond = 12,
  }) : _db = minDb,
       _holdDb = minDb;

  /// Floor of the meter range; the follower never reports below this.
  final double minDb;

  /// How long the peak-hold marker stays latched before it starts to
  /// fall, and how fast it falls afterwards.
  final int holdMillis;
  final double fallDbPerSecond;

  double _db;
  double _holdDb;
  double _pendingAmp = 0;
  Duration _holdSetAt = Duration.zero;

  /// Current smoothed level, dBFS.
  double get db => _db;

  /// Latched peak-hold level, dBFS.
  double get holdDb => _holdDb;

  /// Back to the floor at once, for a meter that stops following.
  void reset() {
    _db = _holdDb = minDb;
    _pendingAmp = 0;
    _holdSetAt = Duration.zero;
  }

  /// Accumulate the loudest amplitude seen since the last [tick].
  void push(double amplitude) {
    if (amplitude > _pendingAmp) _pendingAmp = amplitude;
  }

  /// Advance the ballistics by [dtSeconds]; [now] is a monotonic clock used
  /// only for the hold timing. Call once per render frame.
  void tick(double dtSeconds, Duration now) {
    if (dtSeconds <= 0) return;
    final targetDb = _pendingAmp <= 1e-9
        ? minDb
        : amplitudeToDb(_pendingAmp, floorDb: minDb);
    _pendingAmp = 0;

    _db = targetDb >= _db
        ? targetDb
        : math.max(targetDb, _db - kMeterFall * dtSeconds);

    if (_db > _holdDb) {
      _holdDb = _db;
      _holdSetAt = now;
    } else if ((now - _holdSetAt).inMilliseconds > holdMillis) {
      final next = _holdDb - fallDbPerSecond * dtSeconds;
      _holdDb = next < _db ? _db : next;
    }
  }
}
