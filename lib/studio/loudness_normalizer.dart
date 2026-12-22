import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'app_settings.dart';
import 'playback_issues.dart';

/// EBU R128 volume normalization, driven by the engine's offline loudness
/// scan (`player.stream.loudnessScan`).
///
/// The loudness is ALWAYS measured (it rides the waveform analyzer's single
/// decode pass), regardless of the toggle: the result feeds both normalization
/// AND the Now Playing info sheet, so opening the sheet finds the measurement
/// ready instead of arming a fresh decode (which would restart the scan from
/// zero). The "Normalize volume" toggle only controls whether the measured
/// gain is APPLIED.
///
/// The gain rides mpv's `volume-gain` (a dB stage separate from the user
/// volume slider), so toggling normalization never touches the user's volume
/// setting. Tracks the scan cannot measure up-front (adaptive or live streams
/// report `unavailable`) play at unity gain.
///
/// Owned by [MpvStudio]; the Settings rows and the Now Playing badge observe
/// this notifier.
class LoudnessNormalizer extends ChangeNotifier {
  LoudnessNormalizer(this._player, this._settings, {CallGuard? guard})
    : _guard = guard ?? unguarded;

  final PlayerApi _player;
  final AppSettings _settings;

  /// Runs the `volume-gain` writes, so a refused one becomes a notice.
  final CallGuard _guard;

  StreamSubscription<LoudnessScan?>? _sub;
  LoudnessScan? _lastScan;
  double _appliedGainDb = 0;

  /// The level a boost stops at, in dBTP: 1 dB under full scale.
  static const double ceilingDbtp = -1;

  bool _enabled = false;

  /// Whether normalization (the gain) is active. The measurement runs either
  /// way.
  bool get enabled => _enabled;

  /// The most recent scan result for the loaded track (`null` until the
  /// first result lands, and again across a track change).
  LoudnessScan? get lastScan => _lastScan;

  /// The gain currently applied by the normalizer, in dB (0 when off,
  /// when no scan is available yet, or for unmeasurable sources).
  double get appliedGainDb => _appliedGainDb;

  /// Target integrated loudness, LUFS. -18 is the ReplayGain 2.0
  /// reference; streaming services typically sit between -14 and -16.
  double get targetLufs => _settings.loudnessTargetLufs;

  /// Restores the persisted state on launch and arms the (permanent) loudness
  /// measurement. The subscription itself drives the engine's scan
  /// (listener-gated); it stays alive for the normalizer's lifetime so the
  /// measurement is always available without re-decoding.
  void restore() {
    _enabled = _settings.loudnessNormalization;
    _sub = _player.stream.loudnessScan.listen(_onScan);
  }

  /// Turns the gain on/off and records the choice. The measurement keeps
  /// running either way.
  void setEnabled(bool on) {
    if (on == _enabled) return;
    _enabled = on;
    _settings.recordLoudnessNormalization(on);
    if (on) {
      _onScan(_lastScan);
      return;
    }
    // The stage goes back to the user, with the gain they had set.
    _appliedGainDb = 0;
    unawaited(_guard(() => _player.setVolumeGain(_settings.volumeGain)));
    notifyListeners();
  }

  /// Changes the target and re-applies it to the current track.
  void setTargetLufs(double lufs) {
    _settings.recordLoudnessTargetLufs(lufs);
    _onScan(_lastScan);
  }

  void _onScan(LoudnessScan? scan) {
    _lastScan = scan;
    // Off, the stage is the user's: nothing is written to it.
    if (_enabled) {
      if (scan?.state == LoudnessScanState.ready) {
        _apply(_gainFor(scan!));
      } else if (scan?.state != LoudnessScanState.scanning) {
        // No measurement, or an unmeasurable source: unity gain. The
        // scanning ticks are skipped so volume-gain is not re-applied on
        // every poll.
        _apply(0);
      }
    }
    notifyListeners();
  }

  /// The gain that takes [scan]'s track to the target. A boost stops
  /// where the track's true peak would pass [ceilingDbtp], and the whole
  /// stays inside the volume gain's own limits, as mpv applies it.
  double _gainFor(LoudnessScan scan) {
    var gain = targetLufs - scan.integrated!;
    final peak = scan.truePeak ?? scan.samplePeak;
    if (gain > 0 && peak != null) {
      gain = math.min(gain, math.max(0, ceilingDbtp - peak));
    }
    return gain.clamp(
      math.max(-24.0, math.min(0.0, _settings.volumeGainMin)),
      math.min(24.0, math.max(0.0, _settings.volumeGainMax)),
    );
  }

  void _apply(double gainDb) {
    _appliedGainDb = gainDb;
    unawaited(_guard(() => _player.setVolumeGain(gainDb)));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
