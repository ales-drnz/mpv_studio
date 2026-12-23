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
  ChannelMeter({this.minDb = -60}) : peak = LevelFollower(minDb: minDb);

  /// The time the RMS averages over, in blocks of [_blockSecs]: the 300 ms
  /// of a VU meter, as a plain window so that a steady tone reads exactly.
  static const Duration window = Duration(milliseconds: 300);
  static const double _blockSecs = 0.01;
  static const int _blocks = 30;

  /// RMS is calibrated on a sine wave (AES17): one at full scale reads
  /// 0 dBFS on the RMS and on the peak alike.
  static final double _sine = 10 * math.log(2) / math.ln10;

  /// The four phases of the interpolator of ITU-R BS.1770, annex 2; the
  /// last two are the first two backwards.
  static final List<Float64List> _phases = () {
    const a = [
      0.0017089843750, 0.0109863281250, -0.0196533203125, 0.0332031250000, //
      -0.0594482421875, 0.1373291015625, 0.9721679687500, -0.1022949218750,
      0.0476074218750, -0.0266113281250, 0.0148925781250, -0.0083007812500,
    ];
    const b = [
      -0.0291748046875, 0.0292968750000, -0.0517578125000, 0.0891113281250, //
      -0.1665039062500, 0.4650878906250, 0.7797851562500, -0.2003173828125,
      0.1015625000000, -0.0582275390625, 0.0330810546875, -0.0189208984375,
    ];
    return [
      Float64List.fromList(a),
      Float64List.fromList(b),
      Float64List.fromList(b.reversed.toList()),
      Float64List.fromList(a.reversed.toList()),
    ];
  }();
  static const int _taps = 12;

  /// The most the interpolator can raise a peak by.
  static final double _mostGain = _phases
      .map((p) => p.fold(0.0, (s, c) => s + c.abs()))
      .reduce(math.max);

  final double minDb;

  /// The bar of the sample peak and its held line.
  final LevelFollower peak;

  final Float64List _sums = Float64List(_blocks);
  final Int32List _counts = Int32List(_blocks);
  int _block = 0;
  int _rate = 0;

  /// The samples before the next one, for the interpolator.
  Float64List _line = Float64List(_taps - 1);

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
  /// [from] on.
  void add(
    Float32List samples, {
    required int channels,
    required int channel,
    required int sampleRate,
    int from = 0,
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
    _addTrue(samples, channels, channel, from, frames, top);
  }

  void _addTrue(
    Float32List s,
    int channels,
    int channel,
    int from,
    int frames,
    double top,
  ) {
    const kept = _taps - 1;
    final n = frames - from;
    var before = 0.0;
    for (final v in _line) {
      if (v.abs() > before) before = v.abs();
    }
    // From 176.4 kHz the samples are as close as the interpolator would
    // set them. Below, a part that could not beat the highest is passed.
    if (_rate < 176400 && math.max(top, before) * _mostGain > _maxTrue) {
      final x = Float64List(kept + n)..setRange(0, kept, _line);
      for (var i = 0, at = from * channels + channel; i < n; i++) {
        x[kept + i] = s[at];
        at += channels;
      }
      for (final p in _phases) {
        for (var i = 0; i < n; i++) {
          var y = 0.0;
          for (var k = 0; k < _taps; k++) {
            y += p[k] * x[i + kept - k];
          }
          if (y < 0) y = -y;
          if (y > _maxTrue) _maxTrue = y;
        }
      }
      _line = Float64List.sublistView(x, n);
      return;
    }
    final next = Float64List(kept);
    for (var i = 0; i < kept; i++) {
      final j = n - kept + i;
      next[i] = j < 0 ? _line[n + i] : s[(from + j) * channels + channel];
    }
    _line = next;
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
    _line = Float64List(_taps - 1);
  }

  /// Forgets the highest levels and the clip.
  void resetMax() {
    _maxPeak = _maxTrue = 0;
    _clipped = false;
  }
}
