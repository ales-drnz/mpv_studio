import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Finds what is new in each [PcmFrame] of a tap.
///
/// A tap hands over the latest 4096 samples of each channel, so two
/// frames in a row overlap. An analysis longer than one frame, or one
/// that must see each sample once, needs the new part only.
class PcmJoiner {
  Float32List _last = Float32List(0);
  int _length = 0, _channels = 0, _rate = 0;
  Duration _at = Duration.zero;

  /// Whether the last frame does not go on from the one before it: sound
  /// was missed between the two, or the track jumped.
  bool get broke => _broke;
  bool _broke = false;

  /// How long after the frame before the last one came, in seconds by the
  /// tap's clock; 0 for the first, and after a jump back.
  double get elapsed => _elapsed;
  double _elapsed = 0;

  /// How far the tap's clock is from the samples at most, in seconds: up to
  /// half a millisecond was measured. A block of the output is far longer.
  static const double _clockError = 0.001;

  /// The least samples two frames must share for one to go on from the
  /// other when the clock says that they do not.
  static const int _proof = 64;

  /// The index of the first sample (per channel) of [f] that the frame
  /// before did not hold; 0 when all of it is new.
  int firstNew(PcmFrame f) {
    final frames = f.channels < 1 ? 0 : f.samples.length ~/ f.channels;
    final passed = (f.timestamp - _at).inMicroseconds / 1e6;
    _elapsed = _length > 0 && passed > 0 ? passed : 0;
    // At a high rate a block of the output fills the tap: the frame starts
    // where the one before ends.
    final follows =
        _length == f.samples.length &&
        f.channels == _channels &&
        f.sampleRate == _rate &&
        (passed - frames / f.sampleRate).abs() < _clockError;
    final from = follows ? 0 : _find(f, frames);
    _broke = from == 0 && _length > 0 && !follows;
    final length = frames * f.channels;
    if (_last.length < length) _last = Float32List(length);
    _last.setRange(0, length, f.samples);
    _length = length;
    _channels = f.channels;
    _rate = f.sampleRate;
    _at = f.timestamp;
    return from;
  }

  int _find(PcmFrame f, int frames) {
    if (_length == 0 || f.channels != _channels || f.sampleRate != _rate) {
      return 0;
    }
    final elapsed = (f.timestamp - _at).inMicroseconds;
    if (elapsed <= 0) return 0;
    // The tap's clock is not the samples': it says where to look first,
    // the samples themselves prove the match.
    final guess = (elapsed * f.sampleRate / 1e6).round();
    // The clock runs on in a pause, and the sound goes on where it was.
    final late = guess >= frames;
    final least = math.max(1, frames - _length ~/ _channels);
    final most = frames - (late ? _proof : 1);
    if (least > most) return 0;
    final centre = guess.clamp(least, most);
    // Bounds the work on sounds that nearly repeat.
    var budget = 8 * frames * _channels;
    for (var d = 0; centre - d >= least || centre + d <= most; d++) {
      for (final n in d == 0 ? [centre] : [centre - d, centre + d]) {
        if (n < least || n > most) continue;
        final length = (frames - n) * _channels;
        final same = _same(f.samples, length);
        if (same == length) return frames - n;
        budget -= same;
        if (budget < 0) return 0;
      }
    }
    return 0;
  }

  /// How many of the first [length] values of [s] repeat the end of the
  /// frame before.
  int _same(Float32List s, int length) {
    final base = _length - length;
    final mid = length >> 1;
    if (s[0] != _last[base] ||
        s[length - 1] != _last[_length - 1] ||
        s[mid] != _last[base + mid]) {
      return 0;
    }
    var i = 0;
    while (i < length && s[i] == _last[base + i]) {
      i++;
    }
    return i;
  }
}
