import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples_store.dart';

const _block = 4096;

SampleStore _store({int samples = 100, int fine = 100}) => SampleStore(
  blockSize: _block,
  sampleBytes: samples * _block * 4,
  fineBytes: fine * _block ~/ 64 * 12,
);

Float32List _noise(int count, [int seed = 1]) {
  final random = math.Random(seed);
  return Float32List.fromList([
    for (var i = 0; i < count; i++) random.nextDouble() * 2 - 1,
  ]);
}

({double lo, double hi, double rms}) _span(List<double> s, int from, int to) {
  var lo = double.infinity, hi = double.negativeInfinity, sum = 0.0;
  for (var i = from; i < to; i++) {
    final v = i < 0 || i >= s.length ? 0.0 : s[i];
    lo = math.min(lo, v);
    hi = math.max(hi, v);
    sum += v * v;
  }
  return (lo: lo, hi: hi, rms: math.sqrt(sum / (to - from)));
}

void _all(SampleStore store, Float32List samples, {int keepTo = 1000}) =>
    store.add(0, samples, 1, isLast: true, keepFrom: 0, keepTo: keepTo);

void main() {
  test('a span is exact wherever it begins and ends', () {
    final samples = _noise(_block * 5 + 777);
    final store = _store();
    _all(store, samples);
    final random = math.Random(2);
    for (var i = 0; i < 2000; i++) {
      final from = random.nextInt(samples.length + 3000) - 1500;
      final to = from + 1 + random.nextInt(i.isEven ? 200 : 12000);
      expect(store.gather(from, to), isTrue);
      final want = _span(samples, from, to);
      expect(store.lo, want.lo, reason: '$from $to');
      expect(store.hi, want.hi, reason: '$from $to');
      expect(store.rms, closeTo(want.rms, 1e-6), reason: '$from $to');
    }
  });

  test('without the samples a span moves out to the points', () {
    final samples = _noise(_block * 5);
    final store = _store(fine: 2);
    _all(store, samples, keepTo: 0);
    expect(store.gather(100, 200), isFalse, reason: 'too narrow to tell');
    expect(store.gather(100, 300), isTrue);
    final fine = _span(samples, 64, 320);
    expect((store.lo, store.hi), (fine.lo, fine.hi));
    expect(store.rms, closeTo(fine.rms, 1e-6));

    store.trimFine(0, 0);
    expect(store.hasFine(0), isFalse);
    expect(store.gather(100, 300), isFalse);
    expect(store.gather(1500, 4000), isTrue);
    final coarse = _span(samples, 1024, 4096);
    expect((store.lo, store.hi), (coarse.lo, coarse.hi));
    expect(store.rms, closeTo(coarse.rms, 1e-6));
  });

  test('copies across blocks, and silence outside the track', () {
    final samples = _noise(_block * 2 + 10);
    final store = _store();
    store.add(
      0,
      Float32List.sublistView(samples, 0, _block),
      1,
      isLast: false,
      keepFrom: 0,
      keepTo: 9,
    );
    final out = Float32List(200);
    expect(store.copy(_block - 100, out), isFalse);
    _all(store, samples);
    expect(store.copy(_block - 100, out), isTrue);
    expect(out, samples.sublist(_block - 100, _block + 100));
    expect(store.copy(-50, out), isTrue);
    expect(out.sublist(0, 50), everyElement(0));
    expect(out.sublist(50), samples.sublist(0, 150));
    expect(store.copy(samples.length - 5, out), isTrue);
    expect(out.sublist(0, 5), samples.sublist(samples.length - 5));
    expect(out.sublist(5), everyElement(0));
  });

  test('past an end that is not that of the track nothing is known', () {
    final store = _store()..silentPastEnd = false;
    _all(store, _noise(_block + 10));
    expect(store.end, _block + 10);
    expect(store.gather(0, _block), isTrue);
    expect(store.gather(_block * 3, _block * 4), isFalse);
    expect(store.copy(_block * 3, Float32List(4)), isFalse);
  });

  test('mixes to the mean of the channels', () {
    final store = _store();
    final six = Float32List(_block * 6);
    for (var i = 0; i < _block; i++) {
      for (var c = 0; c < 6; c++) {
        six[i * 6 + c] = (c + 1) / 10;
      }
    }
    store.add(0, six, 6, isLast: false, keepFrom: 0, keepTo: 1);
    final out = Float32List(3);
    expect(store.copy(7, out), isTrue);
    expect(out, everyElement(closeTo(0.35, 1e-6)));
  });

  test('a channel without a number counts as silence', () {
    for (final bad in [double.nan, double.infinity, -1e30]) {
      for (final channels in [1, 2, 3]) {
        final samples = Float32List(_block * channels)
          ..fillRange(0, _block * channels, 0.6);
        samples[10 * channels] = bad;
        final store = _store();
        store.add(0, samples, channels, isLast: true, keepFrom: 0, keepTo: 1);
        final out = Float32List(1);
        store.copy(10, out);
        expect(out[0], closeTo(0.6 * (channels - 1) / channels, 1e-6));
        expect(store.gather(0, _block), isTrue);
        expect(store.hi, closeTo(0.6, 1e-6));
        expect(store.lo.isFinite && store.rms.isFinite, isTrue);
      }
    }
  });

  test('drops the blocks unseen the longest, never the wanted ones', () {
    final store = _store(samples: 3);
    final samples = _noise(_block * 8);
    _all(store, samples);
    store
      ..touch(1, 2)
      ..trimSamples(5, 7);
    expect(
      [for (var b = 0; b < 8; b++) store.hasSamples(b)],
      [false, true, false, false, false, true, true, false],
    );
    store.trimSamples(0, 8);
    // Wanted blocks stay over the budget: dropped, they would be read again.
    _all(store, samples);
    store.trimSamples(0, 8);
    expect(
      [for (var b = 0; b < 8; b++) store.hasSamples(b)],
      [for (var b = 0; b < 8; b++) true],
    );
    // What is there again is right.
    final out = Float32List(_block);
    store.copy(_block * 3, out);
    expect(out, samples.sublist(_block * 3, _block * 4));
  });
}
