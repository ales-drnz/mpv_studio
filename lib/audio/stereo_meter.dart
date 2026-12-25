import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'channel_meter.dart';
import 'pcm_analysis.dart';
import 'pcm_joiner.dart';

/// The two channels of a level meter, fed the frames of the player's tap,
/// and the clock their bars fall by.
///
/// The highest levels are those of one track. The engine names the next
/// one while the end of this one is still on its way out, a quarter of a
/// second when no pause parts them: they count from when the next one is
/// heard, its position past 0, and [_joint] after that, as the step from
/// one track to the other is a peak of neither.
class StereoMeter {
  StereoMeter({required double minDb, required bool truePeak})
    : left = ChannelMeter(minDb: minDb, truePeak: truePeak),
      right = ChannelMeter(minDb: minDb, truePeak: truePeak);

  final ChannelMeter left, right;

  /// Two frames in a row overlap: each sample is measured once.
  final _joiner = PcmJoiner();

  static const Duration _joint = Duration(milliseconds: 50);
  bool _newTrack = false, _started = false;
  Duration? _heardAt;

  Duration _at = Duration.zero;

  /// How long the bars have moved.
  Duration get clock => _clock;
  Duration _clock = Duration.zero;

  /// Nothing is left to show moving.
  bool get resting => left.resting && right.resting;

  /// The engine named the next track.
  void trackNamed() {
    _newTrack = true;
    _started = false;
    _heardAt = null;
  }

  /// The engine started the track it named.
  void trackStarted() => _started = true;

  /// The track of now is one already playing: its start is past.
  void trackUnderWay() => _newTrack = _started = false;

  /// Takes what is new in [f], with the player at [position].
  void add(PcmFrame f, {required Duration position}) {
    if (f.channels < 1) return;
    final from = _joiner.firstNew(f);
    final samples = finiteSamples(f.samples), broke = _joiner.broke;
    if (_newTrack) {
      resetMax();
      if (_started && position > Duration.zero) _heardAt ??= f.timestamp;
      final heard = _heardAt;
      _newTrack = heard == null || f.timestamp - heard < _joint;
    }
    left.add(
      samples,
      channels: f.channels,
      channel: 0,
      sampleRate: f.sampleRate,
      from: from,
      broke: broke,
    );
    right.add(
      samples,
      channels: f.channels,
      channel: f.channels > 1 ? 1 : 0,
      sampleRate: f.sampleRate,
      from: from,
      broke: broke,
    );
    final passed = (f.timestamp - _at).inMicroseconds / 1e6;
    _at = f.timestamp;
    // A seek or a new track turns the clock back.
    _tick(passed > 0 && passed < 0.2 ? passed : 0.033);
  }

  /// Lets [seconds] pass with no sound: the bars come down.
  void silence(double seconds) {
    left.silence(seconds);
    right.silence(seconds);
    _tick(seconds);
  }

  void _tick(double dt) {
    _clock += Duration(microseconds: (dt * 1e6).round());
    left.peak.tick(dt, _clock);
    right.peak.tick(dt, _clock);
  }

  /// Back to the floor at once; the highest levels stay.
  void reset() {
    left.reset();
    right.reset();
  }

  /// Forgets the highest levels and the clip lights.
  void resetMax() {
    left.resetMax();
    right.resetMax();
  }
}
