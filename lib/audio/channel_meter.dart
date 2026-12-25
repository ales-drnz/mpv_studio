import 'dart:math' as math;
import 'dart:typed_data';

import 'level_follower.dart';
import 'pcm_analysis.dart';

/// The largest value a 16-bit sample can hold: from here up the signal is
/// at full scale.
const double kFullScale = 32767 / 32768;

/// What a level meter says of one channel: the sample peak with its hold,
/// the RMS over the last [window], and the highest sample and true peak
/// since [resetMax]. Feed it every sample once, in order ([add]); let time
/// pass without sound through [silence].
class ChannelMeter {
  ChannelMeter({this.minDb = -60, this.truePeak = true})
    : peak = LevelFollower(minDb: minDb);

  /// Whether the true peak is measured, which takes most of the work; else
  /// [maxTruePeakDb] is the sample peak.
  final bool truePeak;

  /// The time the RMS averages over, in blocks of [_blockSecs]: the 300 ms
  /// of a VU meter, as a plain window so that a steady tone reads exactly.
  static const Duration window = Duration(milliseconds: 300);
  static const double _blockSecs = 0.01;
  static const int _blocks = 30;

  /// RMS is calibrated on a sine wave (AES17): one at full scale reads
  /// 0 dBFS on the RMS and on the peak alike.
  static final double _sine = 10 * math.log(2) / math.ln10;

  /// The first two phases of the interpolator of ITU-R BS.1770, annex 2;
  /// the other two are these backwards.
  static const double _a0 = 0.0017089843750, _a1 = 0.0109863281250;
  static const double _a2 = -0.0196533203125, _a3 = 0.0332031250000;
  static const double _a4 = -0.0594482421875, _a5 = 0.1373291015625;
  static const double _a6 = 0.9721679687500, _a7 = -0.1022949218750;
  static const double _a8 = 0.0476074218750, _a9 = -0.0266113281250;
  static const double _a10 = 0.0148925781250, _a11 = -0.0083007812500;
  static const double _b0 = -0.0291748046875, _b1 = 0.0292968750000;
  static const double _b2 = -0.0517578125000, _b3 = 0.0891113281250;
  static const double _b4 = -0.1665039062500, _b5 = 0.4650878906250;
  static const double _b6 = 0.7797851562500, _b7 = -0.2003173828125;
  static const double _b8 = 0.1015625000000, _b9 = -0.0582275390625;
  static const double _b10 = 0.0330810546875, _b11 = -0.0189208984375;
  static const int _taps = 12;

  /// The most the interpolator can raise a peak by: the sizes of the second
  /// phase's factors, summed.
  static const double _mostGain = 2.0228271484375;

  final double minDb;

  /// The bar of the sample peak and its held line.
  final LevelFollower peak;

  final Float64List _sums = Float64List(_blocks);
  final Int32List _counts = Int32List(_blocks);
  int _block = 0;
  int _rate = 0;

  /// The samples before the next one, the newest last, for the
  /// interpolator.
  final Float64List _line = Float64List(_taps - 1);

  double _maxPeak = 0, _maxTrue = 0;
  bool _clipped = false;

  /// The highest sample since the last reset, in dBFS; null in silence.
  double? get maxPeakDb => _db(_maxPeak);

  /// The highest level between the samples too, in dBTP; null in silence.
  double? get maxTruePeakDb => _db(math.max(_maxTrue, _maxPeak));

  /// A sample reached full scale since the last reset.
  bool get clipped => _clipped;

  static double? _db(double amp) => amp <= 1e-6 ? null : amplitudeToDb(amp);

  /// The RMS of the last [window], in dBFS; [minDb] or lower is silence.
  double get rmsDb {
    var sum = 0.0;
    var n = 0;
    for (var i = 0; i < _blocks; i++) {
      sum += _sums[i];
      n += _counts[i];
    }
    if (n == 0 || sum <= 0) return minDb;
    return math.max(minDb, 10 * math.log(sum / n) / math.ln10 + _sine);
  }

  /// Takes channel [channel] of the interleaved [samples] from the frame
  /// [from] on. [broke] says that they do not go on from the ones before:
  /// between the two there is no level to read.
  void add(
    Float32List samples, {
    required int channels,
    required int channel,
    required int sampleRate,
    int from = 0,
    bool broke = false,
  }) {
    if (channels < 1 || sampleRate <= 0) return;
    if (sampleRate != _rate) {
      _rate = sampleRate;
      _clearWindow();
      _line.fillRange(0, _line.length, 0);
    }
    final perBlock = math.max(1, (sampleRate * _blockSecs).round());
    final frames = samples.length ~/ channels;
    if (from >= frames) return;
    var top = 0.0;
    for (var i = from, at = from * channels + channel; i < frames; i++) {
      final v = samples[at];
      at += channels;
      final a = v.abs();
      if (a > top) top = a;
      if (_counts[_block] >= perBlock) _nextBlock();
      _sums[_block] += v * v;
      _counts[_block]++;
    }
    peak.push(top);
    if (top > _maxPeak) _maxPeak = top;
    if (top >= kFullScale) _clipped = true;
    // From 176.4 kHz the samples are as close as the interpolator would
    // set them.
    if (truePeak && sampleRate < 176400) {
      _addTrue(samples, channels, channel, from, frames, top, broke: broke);
    }
  }

  void _addTrue(
    Float32List s,
    int channels,
    int channel,
    int from,
    int frames,
    double top, {
    required bool broke,
  }) {
    if (broke) {
      if (frames - from < _taps) return _line.fillRange(0, _line.length, 0);
      for (var i = 0; i < _taps - 1; i++) {
        _line[i] = s[(from + i) * channels + channel];
      }
      from += _taps - 1;
    }
    var before = 0.0;
    for (var i = 0; i < _taps - 1; i++) {
      final v = _line[i].abs();
      if (v > before) before = v;
    }
    // A part that could not beat the highest is passed.
    if (math.max(top, before) * _mostGain > _maxTrue) {
      _interpolate(s, channels, from * channels + channel, frames - from);
    }
    // The last samples, for the next part.
    final n = frames - from;
    final fresh = math.min(n, _taps - 1), old = _taps - 1 - fresh;
    for (var i = 0; i < old; i++) {
      _line[i] = _line[i + fresh];
    }
    for (var i = 0; i < fresh; i++) {
      _line[old + i] = s[(frames - fresh + i) * channels + channel];
    }
  }

  /// Raises the highest true peak by the [n] samples from [at] on. The
  /// samples under the interpolator move through local variables: this runs
  /// for every sample played, and reading them from a list each time takes
  /// several times as long.
  void _interpolate(Float32List s, int channels, int at, int n) {
    var top = _maxTrue;
    // x0 is the newest.
    var x0 = _line[10], x1 = _line[9], x2 = _line[8], x3 = _line[7];
    var x4 = _line[6], x5 = _line[5], x6 = _line[4], x7 = _line[3];
    var x8 = _line[2], x9 = _line[1], x10 = _line[0], x11 = 0.0;
    for (var i = 0; i < n; i++) {
      x11 = x10;
      x10 = x9;
      x9 = x8;
      x8 = x7;
      x7 = x6;
      x6 = x5;
      x5 = x4;
      x4 = x3;
      x3 = x2;
      x2 = x1;
      x1 = x0;
      x0 = s[at];
      at += channels;
      final a =
          (_a0 * x0 + _a1 * x1 + _a2 * x2 + _a3 * x3) +
          (_a4 * x4 + _a5 * x5 + _a6 * x6 + _a7 * x7) +
          (_a8 * x8 + _a9 * x9 + _a10 * x10 + _a11 * x11);
      final b =
          (_b0 * x0 + _b1 * x1 + _b2 * x2 + _b3 * x3) +
          (_b4 * x4 + _b5 * x5 + _b6 * x6 + _b7 * x7) +
          (_b8 * x8 + _b9 * x9 + _b10 * x10 + _b11 * x11);
      final c =
          (_b11 * x0 + _b10 * x1 + _b9 * x2 + _b8 * x3) +
          (_b7 * x4 + _b6 * x5 + _b5 * x6 + _b4 * x7) +
          (_b3 * x8 + _b2 * x9 + _b1 * x10 + _b0 * x11);
      final d =
          (_a11 * x0 + _a10 * x1 + _a9 * x2 + _a8 * x3) +
          (_a7 * x4 + _a6 * x5 + _a5 * x6 + _a4 * x7) +
          (_a3 * x8 + _a2 * x9 + _a1 * x10 + _a0 * x11);
      if (a > top) top = a;
      if (-a > top) top = -a;
      if (b > top) top = b;
      if (-b > top) top = -b;
      if (c > top) top = c;
      if (-c > top) top = -c;
      if (d > top) top = d;
      if (-d > top) top = -d;
    }
    _maxTrue = top;
  }

  double _rest = 0;

  /// Lets [seconds] pass with no sound: the RMS empties.
  void silence(double seconds) {
    _rest += seconds;
    // A thousandth of a block forgives the rounding of the steps.
    while (_rest >= _blockSecs * 0.999) {
      _rest -= _blockSecs;
      _nextBlock();
      _counts[_block] = math.max(1, (_rate * _blockSecs).round());
    }
  }

  void _nextBlock() {
    _block = (_block + 1) % _blocks;
    _sums[_block] = 0;
    _counts[_block] = 0;
  }

  void _clearWindow() {
    _sums.fillRange(0, _blocks, 0);
    _counts.fillRange(0, _blocks, 0);
    _block = 0;
    _rest = 0;
  }

  /// Nothing is left to show moving.
  bool get resting =>
      peak.db <= minDb && peak.holdDb <= minDb && rmsDb <= minDb;

  /// Back to the floor at once; the highest levels stay.
  void reset() {
    peak.reset();
    _clearWindow();
    _line.fillRange(0, _line.length, 0);
  }

  /// Forgets the highest levels and the clip.
  void resetMax() {
    _maxPeak = _maxTrue = 0;
    _clipped = false;
  }
}
