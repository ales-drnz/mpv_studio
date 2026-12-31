import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_samples.dart';

import '../support/fake_analysis.dart';
import '../support/fake_player.dart';

const _rate = 44100;
const _block = 1 << 16;

double _wave(int n, int c) => 0.5 * math.sin(n / 30 + c);

/// The microtasks of the answers that take no time.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeAnalysis analysis;
  late FakePlayer player;
  late WaveformSamples samples;
  var disposed = false;
  var now = Duration.zero;

  void make({FakeAnalysis? of}) {
    analysis = of ?? FakeAnalysis(value: _wave);
    player = FakePlayer()..analysis = analysis;
    samples = WaveformSamples(player);
    disposed = false;
  }

  void drop() {
    if (!disposed) samples.dispose();
    disposed = true;
  }

  setUp(() {
    now = Duration.zero;
    WaveformSamples.debugClock = () => now;
    make();
  });
  tearDown(() async {
    drop();
    await _settle();
    expect(analysis.open, isEmpty, reason: 'a track was left open');
    expect(analysis.mostInFlight, lessThanOrEqualTo(1));
  });

  void look(
    double from,
    double to, {
    double? head,
    bool running = false,
    int columns = 1000,
  }) => samples.look(
    from: from,
    to: to,
    columns: columns,
    head: head ?? from,
    running: running,
  );

  bool has(double secs) => samples.copy((secs * _rate).round(), Float32List(9));

  test('opens at the first look, and tells of samples as they come', () async {
    expect(samples.state, SamplesState.waiting);
    await _settle();
    expect(analysis.opens, 0);
    var told = 0;
    samples.addListener(() => told++);
    look(10, 10.1);
    expect((told, analysis.opens), (0, 0), reason: 'nothing within a look');
    await _settle();
    expect(samples.state, SamplesState.ready);
    expect(samples.rate, _rate);
    expect(told, greaterThan(1));
    final out = Float32List(200);
    expect(samples.copy(441100, out), isTrue);
    for (var i = 0; i < out.length; i++) {
      expect(out[i], closeTo(_wave(441100 + i, 0), 1e-6));
    }
    // Nothing is read twice.
    final reads = analysis.reads.length, revision = samples.revision;
    look(10, 10.1);
    look(10.01, 10.11);
    await _settle();
    expect(analysis.reads, hasLength(reads));
    expect(samples.revision, revision);
  });

  test('sample 0 is where the track says', () async {
    analysis.origin = const Duration(milliseconds: 25);
    look(0, 0.1);
    await _settle();
    expect(samples.originSecs, 0.025);
  });

  test('the spans of columns share the sample at their border', () async {
    analysis.channels = 2;
    look(1, 1.5);
    await _settle();
    const first = 44100.7, step = 7.3;
    final lo = Float32List(1000), hi = Float32List(1000);
    final rms = Float32List(1000), known = Uint8List(1000);
    samples.spans(first, step, lo: lo, hi: hi, rms: rms, known: known);
    expect(known, everyElement(1));
    for (var c = 0; c < 1000; c++) {
      final a = (first + c * step).floor();
      final b = (first + (c + 1) * step).floor();
      var l = 9.0, h = -9.0, sum = 0.0;
      for (var n = a; n <= b; n++) {
        final v = (_wave(n, 0) + _wave(n, 1)) / 2;
        l = math.min(l, v);
        h = math.max(h, v);
        sum += v * v;
      }
      expect(lo[c], closeTo(l, 1e-6));
      expect(hi[c], closeTo(h, 1e-6));
      expect(rms[c], closeTo(math.sqrt(sum / (b - a + 1)), 1e-6));
    }
    final span = samples.span(44100, 44200)!;
    expect(span.hi, greaterThan(span.lo));
    samples.spans(_rate * 200, step, lo: lo, hi: hi, rms: rms, known: known);
    expect(known, everyElement(0));
  });

  test('the playhead comes first, then the rest of the view', () async {
    look(0, 20, head: 10, columns: 2400);
    await _settle();
    const head = 10 * _rate ~/ _block * _block;
    expect(analysis.reads.first, (first: head, count: _block));
    expect(analysis.reads[1].first, head + _block);
    expect(has(0) && has(19.9), isTrue);
  });

  test('only the latest look is read for', () async {
    analysis.gate = Completer();
    look(1, 1.01);
    await _settle();
    analysis.gate!.complete();
    analysis.gate = null;
    await _settle();
    analysis
      ..reads.clear()
      ..gate = Completer();
    for (var t = 20.0; t < 200; t += 5) {
      look(t, t + 0.01);
      await _settle();
    }
    expect(analysis.reads, hasLength(1));
    analysis.gate!.complete();
    analysis.gate = null;
    await _settle();
    expect(analysis.reads[1].first, 195 * _rate ~/ _block * _block);
    expect(has(195), isTrue);
    expect(has(100), isFalse);
  });

  test('a view that runs is read ahead of', () async {
    look(10, 10.001, running: true);
    await _settle();
    expect(has(12.9), isTrue);
    expect(has(40), isFalse);
    final reads = analysis.reads.length;
    look(10.01, 10.011, running: true);
    await _settle();
    expect(analysis.reads, hasLength(reads));
  });

  test('a wide view is summarised, and only the playhead kept', () async {
    look(0, 300, head: 100);
    await _settle();
    expect(samples.length, 300 * _rate);
    expect(samples.span(0, 300 * _rate), isNotNull);
    expect(has(100), isTrue);
    expect(has(200), isFalse);
    expect(samples.bytes, lessThan(5 << 20));
  });

  test('a file of hours is opened, and read only where it is near', () async {
    analysis.length = _rate * 3600 * 3;
    look(0, 3600 * 3, head: 5000);
    await _settle();
    expect(samples.state, SamplesState.ready);
    expect(analysis.reads, hasLength(lessThan(3)));
    look(5000, 5600, head: 5000);
    await _settle();
    expect(samples.span(5000 * _rate, 5600 * _rate), isNotNull);
  });

  test('a scroll through the whole track stays within the budget', () async {
    for (var t = 0.0; t < 299; t += 0.5) {
      look(t, t + 1, running: true);
      await _settle();
      expect(has(t) && has(t + 1), isTrue);
    }
    expect(samples.bytes, lessThan(40 << 20));
  });

  test('a phone keeps less', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (var t = 0.0; t < 299; t += 1) {
      look(t, t + 1);
      await _settle();
    }
    debugDefaultTargetPlatformOverride = null;
    expect(samples.bytes, lessThan(18 << 20));
  });

  test('over the network only a close view is worth a download', () async {
    player.emit(
      (s) => s.copyWith(network: s.network.copyWith(demuxerViaNetwork: true)),
    );
    look(0, 300);
    await _settle();
    expect(analysis.opens, 0);
    look(0, 15, columns: 2400);
    await _settle();
    expect(has(14.9), isTrue);
    expect(has(17), isFalse);
    final reads = analysis.reads.length;
    look(0, 300);
    await _settle();
    expect(analysis.reads, hasLength(reads));
  });

  group('a track decoded from its start', () {
    test('is read in order', () async {
      analysis.seeks = false;
      look(0, 300, head: 100);
      await _settle();
      var at = 0;
      for (final r in analysis.reads.take(48)) {
        expect(r.first, at);
        at += r.count;
      }
      expect(samples.length, 300 * _rate);
      expect(has(100), isTrue, reason: 'kept as it was passed');
    });

    test('is moved on in steps', () async {
      analysis.seeks = false;
      look(250, 250.01);
      await _settle();
      expect(has(250), isTrue);
      analysis.reads.clear();
      look(5, 5.01);
      await _settle();
      expect(has(5), isTrue);
      analysis.reads.clear();
      look(200, 200.01);
      await _settle();
      expect(has(200), isTrue);
      expect(analysis.reads.length, lessThan(12));
      var at = 0;
      for (final r in analysis.reads) {
        expect(r.first - at, lessThanOrEqualTo((1 << 21) + 4 * _block));
        expect(r.first, greaterThanOrEqualTo(at));
        at = r.first + r.count;
      }
    });

    test('is opened to jump when it is long and can', () async {
      analysis
        ..seeks = false
        ..seeksInexact = true;
      look(200, 200.01);
      await _settle();
      expect(analysis.opens, 1, reason: 'a short one stays exact');
      samples.reset();
      analysis
        ..length = _rate * 7200
        ..reads.clear();
      look(7000, 7000.01);
      await _settle();
      expect(analysis.opens, 3);
      expect(analysis.open, hasLength(1));
      expect(analysis.reads.first.first, 7000 * _rate ~/ _block * _block);
    });

    test('lets another look in on the way', () async {
      analysis.seeks = false;
      look(1, 1.01);
      await _settle();
      analysis
        ..reads.clear()
        ..gate = Completer();
      look(290, 290.01);
      await _settle();
      look(8, 8.01);
      analysis.gate!.complete();
      analysis.gate = null;
      await _settle();
      expect(has(8), isTrue);
      expect(analysis.reads.length, lessThan(4));
    });
  });

  group('a stream that is still downloading', () {
    setUp(() => player.emit((s) => s.copyWith(demuxerViaNetwork: true)));

    test('is read up to what is there, then as more comes', () async {
      analysis.growth = const TrackGrowth(
        samples: _block * 2 + 100,
        growing: true,
      );
      look(0, 10);
      await _settle();
      expect(samples.state, SamplesState.ready);
      expect(analysis.inFlight, 0, reason: 'no read waits for the download');
      expect((has(0), has(2.9), has(3.5)), (true, true, false));
      // The view stands: it does not look again.
      analysis.growth = const TrackGrowth(samples: _rate * 60, growing: true);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect((has(3.5), has(9.9)), (true, true));
    });

    test('is read to its end once it is all there', () async {
      analysis
        ..length = _block * 3 + 500
        ..growth = const TrackGrowth(samples: _block * 3 + 500, growing: true);
      look(0, 10);
      await _settle();
      expect(samples.length, isNull);
      analysis.growth = TrackGrowth(samples: analysis.length, growing: false);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(samples.length, _block * 3 + 500);
    });

    test('keeps what comes before a part the player left out', () async {
      analysis.growth = const TrackGrowth(
        samples: _block * 4 + 100,
        growing: false,
      );
      look(0, 10);
      await _settle();
      expect(samples.state, SamplesState.ready);
      expect((has(0), has(5.9), has(6.5)), (true, true, false));
      final reads = analysis.reads.length;
      look(0.1, 10.1);
      await _settle();
      expect(analysis.reads, hasLength(reads), reason: 'asked for once');
      expect(analysis.opens, 1);
      // The player went back, and follows the stream again.
      analysis.growth = const TrackGrowth(samples: _rate * 60, growing: true);
      look(0.2, 10.2);
      await _settle();
      expect(has(9), isTrue);
    });
  });

  test('the end can come sooner than the file says', () async {
    analysis.length = _block * 3;
    look(0, 60);
    await _settle();
    expect(samples.length, _block * 3);
    final reads = analysis.reads.length;
    look(0, 61);
    await _settle();
    expect(analysis.reads, hasLength(reads));
    expect(samples.span(_block * 2, _block * 9), isNotNull);
  });

  group('tracks that change', () {
    test('one that opens too late is closed', () async {
      analysis.gate = Completer();
      look(1, 1.1);
      await _settle();
      samples.reset();
      analysis.rate = 48000;
      look(2, 2.1);
      analysis.gate!.complete();
      await _settle();
      expect(analysis.opens, 2);
      expect(analysis.open, hasLength(1));
      expect(samples.rate, 48000);
    });

    test('an answer for the old one is dropped', () async {
      look(1, 1.1);
      await _settle();
      analysis.gate = Completer();
      look(50, 50.1);
      await _settle();
      samples.reset();
      expect(samples.state, SamplesState.waiting);
      expect(has(1), isFalse);
      analysis.value = (n, c) => 0.25;
      look(50, 50.1);
      analysis.gate!.complete();
      await _settle();
      final out = Float32List(4);
      expect(samples.copy(50 * _rate, out), isTrue);
      expect(out, everyElement(0.25));
    });

    test('a reset tells, but not within the call', () async {
      look(1, 1.1);
      await _settle();
      var told = 0;
      samples.addListener(() => told++);
      samples.reset();
      expect(told, 0);
      await _settle();
      expect(told, 1);
    });

    test('disposed while it opens, nothing stays open', () async {
      analysis.gate = Completer();
      look(1, 1.1);
      await _settle();
      drop();
      analysis.gate!.complete();
      await _settle();
      expect(analysis.open, isEmpty);
    });

    test('disposed while it reads, nothing is told', () async {
      look(1, 1.1);
      await _settle();
      analysis.gate = Completer();
      look(90, 90.1);
      await _settle();
      drop();
      analysis.gate!.complete();
      await _settle();
    });

    test('the file that loads again is opened again', () async {
      look(1, 1.1);
      await _settle();
      analysis.endTrack();
      look(90, 90.1);
      await _settle();
      expect(analysis.opens, 2);
      expect(samples.state, SamplesState.ready);
      expect(has(90), isTrue);
    });
  });

  group('failures', () {
    SamplesUnavailableException why(SamplesUnavailableReason reason) =>
        SamplesUnavailableException(reason);

    Future<int> frames(int count, {Duration each = Duration.zero}) async {
      for (var i = 0; i < count; i++) {
        now += each;
        look(1 + i / 1000, 1.1 + i / 1000);
        await _settle();
      }
      return analysis.opens;
    }

    test('what cannot be read again is asked for once', () async {
      for (final error in [
        why(SamplesUnavailableReason.notReopenable),
        why(SamplesUnavailableReason.externalAudio),
        const PlayerDisposedException(),
        UnsupportedError('openTrack'),
      ]) {
        make();
        analysis.openError = error;
        var told = 0;
        samples.addListener(() => told++);
        expect(await frames(50, each: const Duration(minutes: 1)), 1);
        expect(samples.state, SamplesState.unavailable);
        expect(told, 1);
        analysis.openError = null;
        samples.reset();
        expect(samples.state, SamplesState.waiting);
        await frames(1);
        expect(samples.state, SamplesState.ready);
        drop();
      }
    });

    test('a player without an analysis has no samples', () async {
      player.analysis = const NoAnalysis();
      look(1, 2);
      expect(samples.state, SamplesState.waiting);
      await _settle();
      expect(samples.state, SamplesState.unavailable);
    });

    test('the end of a file is no loop', () async {
      analysis.openError = why(SamplesUnavailableReason.trackGone);
      expect(await frames(50), 2);
      expect(samples.state, SamplesState.waiting);
      expect(await frames(100, each: const Duration(seconds: 1)), lessThan(9));
      analysis.openError = null;
      now += const Duration(minutes: 1);
      await frames(1);
      expect(samples.state, SamplesState.ready);
    });

    test('a file that does not open is given up', () async {
      analysis.openError = why(SamplesUnavailableReason.unreadable);
      expect(await frames(100, each: const Duration(seconds: 1)), 3);
      expect(samples.state, SamplesState.unavailable);
    });

    test('a connection that drops keeps what is there', () async {
      await frames(1);
      analysis.readError = why(SamplesUnavailableReason.unreadable);
      final opens = analysis.opens;
      for (var i = 0; i < 20; i++) {
        look(90 + i / 100, 90.1 + i / 100);
        await _settle();
      }
      expect(analysis.opens, opens);
      expect(has(1), isTrue);
      expect(samples.state, SamplesState.ready);
      analysis.readError = null;
      now += const Duration(seconds: 2);
      look(90, 90.1);
      await _settle();
      expect(has(90), isTrue);
    });
  });

  test('blocks fit an answer that holds little', () async {
    analysis
      ..channels = 16
      ..maxCount = 32768;
    look(1, 1.5);
    await _settle();
    expect(has(1.4), isTrue);
  });
}
