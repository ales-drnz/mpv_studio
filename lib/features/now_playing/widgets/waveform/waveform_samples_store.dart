import 'dart:math' as math;
import 'dart:typed_data';

/// The samples of a track in blocks, with summaries of them that take far
/// less room and stay when the samples go. Knows nothing of the player.
///
/// A block has up to three layers: its samples, a point (min, max, sum of
/// squares) for every [finePoint] of them, and one for every [coarsePoint].
/// The first two each have a budget; the last is so small (4 MB for an hour
/// at 96 kHz) that it stays.
///
/// What lies before the first sample and after the last is silence, known
/// without reading. The sample numbers are divided and never shifted: on the
/// web a shift cuts them to 32 bits.
class SampleStore {
  SampleStore({
    this.blockSize = 1 << 16,
    required int sampleBytes,
    required int fineBytes,
  }) : assert(blockSize % coarsePoint == 0),
       _maxSamples = math.max(1, sampleBytes ~/ (4 * blockSize)),
       _maxFine = math.max(
         1,
         fineBytes ~/ (blockSize ~/ finePoint * _bytesPerPoint),
       );

  static const int finePoint = 64;
  static const int coarsePoint = 1024;
  static const int _bytesPerPoint = 12;

  /// The narrowest span a layer answers for without the samples. Its ends
  /// move out to the points: at most half its width a side.
  static const int fineSpan = 2 * finePoint;
  static const int coarseSpan = 2 * coarsePoint;

  /// The samples of a block.
  final int blockSize;

  final int _maxSamples, _maxFine;
  final List<_Block?> _blocks = [];

  /// The blocks that hold samples, and those that hold fine points.
  final List<int> _withSamples = [], _withFine = [];

  /// Buffers of blocks that went, for the next ones.
  final List<Float32List> _spare = [];
  late final Float32List _scratch = Float32List(blockSize);

  int _tick = 0;
  int? _end;

  /// How many samples the track has, once a read met its end.
  int? get end => _end;

  /// Whether nothing but silence follows [end]. Not where the reader stopped
  /// in the middle of a track, as one that goes on in another format: what
  /// comes there is not known.
  bool silentPastEnd = true;

  /// How much the layers hold, in bytes.
  int get bytes =>
      _withSamples.length * blockSize * 4 +
      _withFine.length * (blockSize ~/ finePoint) * _bytesPerPoint +
      _coarse * (blockSize ~/ coarsePoint) * _bytesPerPoint;
  int _coarse = 0;

  bool _outside(int block) {
    final end = _end;
    return block < 0 || (end != null && block * blockSize >= end);
  }

  _Block? _at(int block) =>
      block >= 0 && block < _blocks.length ? _blocks[block] : null;

  bool hasSamples(int block) => _outside(block) || _at(block)?.samples != null;
  bool hasFine(int block) => _outside(block) || _at(block)?.fine != null;
  bool hasCoarse(int block) => _outside(block) || _at(block) != null;

  /// Adds the interleaved [samples] of [channels] channels from the start of
  /// [block] on, mixed to mono: the mean, as the engine mixes the overview.
  /// They fill whole blocks, unless the track ends with them ([isLast]).
  /// The samples themselves are kept for the blocks from [keepFrom] up to
  /// [keepTo].
  void add(
    int block,
    Float32List samples,
    int channels, {
    required bool isLast,
    required int keepFrom,
    required int keepTo,
  }) {
    final count = samples.length ~/ channels;
    if (isLast) {
      // One that began past the end only says that it is not further.
      final end = block * blockSize + count;
      _end = math.min(_end ?? end, end);
    }
    for (var at = 0; at < count; at += blockSize, block++) {
      final n = math.min(blockSize, count - at);
      // A piece of a block is only whole where the track ends.
      if (n < blockSize && !isLast) break;
      final keep = block >= keepFrom && block < keepTo;
      final old = _at(block);
      if (old != null && old.fine != null && (!keep || old.samples != null)) {
        continue;
      }
      final mono = keep
          ? (_spare.isEmpty ? Float32List(blockSize) : _spare.removeLast())
          : _scratch;
      if (n < blockSize) mono.fillRange(n, blockSize, 0);
      _mix(samples, at * channels, channels, mono, n);
      final fine = Float32List(blockSize ~/ finePoint * 3);
      final coarse = Float32List(blockSize ~/ coarsePoint * 3);
      if (!_summarise(mono, fine, coarse)) {
        _mixDamaged(samples, at * channels, channels, mono, n);
        _summarise(mono, fine, coarse);
      }
      _put(block, fine, coarse, keep ? mono : null);
    }
  }

  void _put(
    int block,
    Float32List fine,
    Float32List coarse,
    Float32List? samples,
  ) {
    while (_blocks.length <= block) {
      _blocks.add(null);
    }
    var b = _blocks[block];
    if (b == null) {
      b = _blocks[block] = _Block(coarse);
      _coarse++;
    }
    b.used = ++_tick;
    if (b.fine == null) {
      b.fine = fine;
      _withFine.add(block);
    }
    if (samples != null && b.samples == null) {
      b.samples = samples;
      _withSamples.add(block);
    }
  }

  /// The blocks from [from] up to [to] are looked at: the last to go.
  void touch(int from, int to) {
    _tick++;
    final last = math.min(to, _blocks.length);
    for (var i = math.max(0, from); i < last; i++) {
      _blocks[i]?.used = _tick;
    }
  }

  /// Drops the samples over their budget, the longest unseen first. The
  /// blocks from [from] up to [to] stay whatever they weigh: they are wanted,
  /// and would only be read again.
  void trimSamples(int from, int to) {
    while (_withSamples.length > _maxSamples) {
      final i = _oldest(_withSamples, from, to);
      if (i < 0) break;
      final b = _blocks[_withSamples[i]]!;
      if (_spare.length < 4) _spare.add(b.samples!);
      b.samples = null;
      _withSamples[i] = _withSamples.last;
      _withSamples.removeLast();
    }
  }

  /// The same for the fine points.
  void trimFine(int from, int to) {
    while (_withFine.length > _maxFine) {
      final i = _oldest(_withFine, from, to);
      if (i < 0) break;
      _blocks[_withFine[i]]!.fine = null;
      _withFine[i] = _withFine.last;
      _withFine.removeLast();
    }
  }

  int _oldest(List<int> blocks, int from, int to) {
    var found = -1;
    var least = 0;
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (block >= from && block < to) continue;
      final used = _blocks[block]!.used;
      if (found < 0 || used < least) {
        found = i;
        least = used;
      }
    }
    return found;
  }

  /// See WaveformSamples.copy.
  bool copy(int first, Float32List out) {
    var i = 0;
    while (i < out.length) {
      final n = first + i;
      if (n < 0) {
        final to = math.min(out.length, -first);
        out.fillRange(i, to, 0);
        i = to;
        continue;
      }
      final block = n ~/ blockSize;
      final at = n - block * blockSize;
      final to = math.min(out.length, i + blockSize - at);
      if (_outside(block)) {
        if (!silentPastEnd) return false;
        out.fillRange(i, to, 0);
      } else {
        final samples = _at(block)?.samples;
        if (samples == null) return false;
        out.setRange(i, to, samples, at);
      }
      i = to;
    }
    return true;
  }

  // What [_gather] found. Lists, for the doubles in them are not boxed.
  final Float64List _found = Float64List(3);
  int _count = 0;

  /// The lowest, the highest and the RMS value of the span last gathered.
  double get lo => _found[0];
  double get hi => _found[1];
  double get rms => _count == 0 ? 0 : math.sqrt(_found[2] / _count);

  /// Works out [lo], [hi] and [rms] of the samples from [first] up to [end]:
  /// false where they are not all known.
  ///
  /// Exact where the samples are there. Where only a summary is left, and
  /// the span is at least [fineSpan] or [coarseSpan] wide, its ends move out
  /// to the points of that summary.
  bool gather(int first, int end) {
    if (end <= first) return false;
    _found[0] = double.infinity;
    _found[1] = double.negativeInfinity;
    _found[2] = 0;
    _count = 0;
    final width = end - first;
    var n = first;
    if (n < 0) {
      n = math.min(0, end);
      _silence(n - first);
    }
    while (n < end) {
      final block = n ~/ blockSize;
      final start = block * blockSize;
      final a = n - start;
      final b = math.min(end - start, blockSize);
      if (_outside(block)) {
        if (!silentPastEnd) return false;
        _silence(end - n);
        break;
      }
      final found = _at(block);
      if (found == null) return false;
      final samples = found.samples, fine = found.fine;
      if (samples != null) {
        _exact(samples, fine, found.coarse, a, b);
      } else if (fine != null && width >= fineSpan) {
        _rounded(fine, found.coarse, a, b);
      } else if (width >= coarseSpan) {
        _points(
          found.coarse,
          a ~/ coarsePoint,
          (b + coarsePoint - 1) ~/ coarsePoint,
          coarsePoint,
        );
      } else {
        return false;
      }
      n = start + b;
    }
    return true;
  }

  void _silence(int samples) {
    if (_found[0] > 0) _found[0] = 0;
    if (_found[1] < 0) _found[1] = 0;
    _count += samples;
  }

  /// The points of [layer] from [from] up to [to], of [each] samples.
  void _points(Float32List layer, int from, int to, int each) {
    if (to <= from) return;
    var lo = _found[0], hi = _found[1], sum = _found[2];
    for (var i = from * 3; i < to * 3; i += 3) {
      final l = layer[i], h = layer[i + 1];
      if (l < lo) lo = l;
      if (h > hi) hi = h;
      sum += layer[i + 2];
    }
    _found[0] = lo;
    _found[1] = hi;
    _found[2] = sum;
    _count += (to - from) * each;
  }

  void _raw(Float32List samples, int a, int b) {
    if (b <= a) return;
    var lo = _found[0], hi = _found[1], sum = _found[2];
    for (var i = a; i < b; i++) {
      final v = samples[i];
      if (v < lo) lo = v;
      if (v > hi) hi = v;
      sum += v * v;
    }
    _found[0] = lo;
    _found[1] = hi;
    _found[2] = sum;
    _count += b - a;
  }

  /// Samples at the ragged ends, whole points between them.
  void _exact(
    Float32List samples,
    Float32List? fine,
    Float32List coarse,
    int a,
    int b,
  ) {
    final f0 = (a + finePoint - 1) ~/ finePoint, f1 = b ~/ finePoint;
    if (fine == null || f1 <= f0) return _raw(samples, a, b);
    _raw(samples, a, f0 * finePoint);
    _inner(fine, coarse, f0, f1);
    _raw(samples, f1 * finePoint, b);
  }

  void _rounded(Float32List fine, Float32List coarse, int a, int b) =>
      _inner(fine, coarse, a ~/ finePoint, (b + finePoint - 1) ~/ finePoint);

  /// The fine points from [f0] up to [f1], the coarse ones where they fit.
  void _inner(Float32List fine, Float32List coarse, int f0, int f1) {
    const per = coarsePoint ~/ finePoint;
    final c0 = (f0 + per - 1) ~/ per, c1 = f1 ~/ per;
    if (c1 <= c0) return _points(fine, f0, f1, finePoint);
    _points(fine, f0, c0 * per, finePoint);
    _points(coarse, c0, c1, coarsePoint);
    _points(fine, c1 * per, f1, finePoint);
  }

  static void _mix(
    Float32List from,
    int at,
    int channels,
    Float32List to,
    int count,
  ) {
    switch (channels) {
      case 1:
        to.setRange(0, count, from, at);
      case 2:
        for (var i = 0; i < count; i++) {
          to[i] = (from[at + 2 * i] + from[at + 2 * i + 1]) * 0.5;
        }
      default:
        final share = 1 / channels;
        for (var i = 0, k = at; i < count; i++, k += channels) {
          var sum = 0.0;
          for (var c = 0; c < channels; c++) {
            sum += from[k + c];
          }
          to[i] = sum * share;
        }
    }
  }

  /// Beyond any sound: past it the squares would not fit a Float32.
  static const double _loudest = 1e15;

  /// [_mix] for samples that hold what is no number: such a channel counts
  /// as silence there, as it does for the engine.
  static void _mixDamaged(
    Float32List from,
    int at,
    int channels,
    Float32List to,
    int count,
  ) {
    for (var i = 0; i < count; i++) {
      var sum = 0.0;
      for (var c = 0; c < channels; c++) {
        final v = from[at + i * channels + c];
        if (v.abs() <= _loudest) sum += v;
      }
      to[i] = sum / channels;
    }
  }

  /// Works out both summaries of [mono]: false when it holds what is no
  /// number, which its sums then are not either.
  static bool _summarise(Float32List mono, Float32List fine, Float32List big) {
    const per = coarsePoint ~/ finePoint;
    for (var c = 0, i = 0, f = 0; c < big.length; c += 3) {
      var bigLo = double.infinity, bigHi = double.negativeInfinity;
      var bigSum = 0.0;
      for (var p = 0; p < per; p++, f += 3) {
        var lo = double.infinity, hi = double.negativeInfinity, sum = 0.0;
        for (final stop = i + finePoint; i < stop; i++) {
          final v = mono[i];
          if (v < lo) lo = v;
          if (v > hi) hi = v;
          sum += v * v;
        }
        fine[f] = lo;
        fine[f + 1] = hi;
        fine[f + 2] = sum;
        if (lo < bigLo) bigLo = lo;
        if (hi > bigHi) bigHi = hi;
        bigSum += sum;
      }
      if (!(bigSum <= coarsePoint * _loudest * _loudest)) return false;
      big[c] = bigLo;
      big[c + 1] = bigHi;
      big[c + 2] = bigSum;
    }
    return true;
  }
}

class _Block {
  _Block(this.coarse);

  Float32List? samples;
  Float32List? fine;
  final Float32List coarse;
  int used = 0;
}
