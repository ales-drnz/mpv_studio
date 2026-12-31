import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// A [PlayerAnalysis] whose track is worked out by [value], for tests:
///
/// ```dart
/// final player = FakePlayer()
///   ..analysis = FakeAnalysis(value: (n, c) => math.sin(n / 20));
/// ```
///
/// Without a [latency] every answer comes in a microtask, so a widget test
/// needs a pump and leaves no timer behind.
final class FakeAnalysis extends PlayerAnalysis {
  FakeAnalysis({
    required this.value,
    this.rate = 44100,
    this.channels = 1,
    this.length = 44100 * 300,
    this.seeks = true,
    this.seeksInexact = false,
    this.origin = Duration.zero,
    this.latency = Duration.zero,
    this.openLatency = Duration.zero,
    this.maxCount,
  });

  /// The value of sample [n] in channel [c].
  double Function(int n, int c) value;
  int rate;
  int channels;

  /// The samples of each channel.
  int length;
  bool seeks;

  /// Whether a track opened without `exact` seeks, whatever [seeks] says.
  bool seeksInexact;

  /// The position of sample 0.
  Duration origin;

  /// How long a read takes, and an open.
  Duration latency, openLatency;

  /// The most samples one read gives: as the engine's on a desktop when null.
  int? maxCount;

  /// How much of a stream is there: a read past it fails when it does not
  /// grow, and would never come back when it does. Null for a file.
  TrackGrowth? growth;

  /// Thrown by [openTrack] and by the reads while they are not null.
  Object? openError, readError;

  /// While not null, opens and reads wait for it.
  Completer<void>? gate;

  /// How many times a track was asked for, and those not closed yet.
  int opens = 0;
  final Set<FakeTrackSamples> open = {};

  /// The reads asked for, in order, and how many are in flight.
  final List<({int first, int count})> reads = [];
  int inFlight = 0;

  /// The most reads that ever ran together.
  int mostInFlight = 0;

  @override
  Future<TrackSamples> openTrack({int? index, bool exact = true}) async {
    opens++;
    await _wait(openLatency);
    final error = openError;
    if (error != null) throw error;
    final track = FakeTrackSamples._(
      this,
      seeks: seeks || (seeksInexact && !exact),
    );
    open.add(track);
    return track;
  }

  /// The file of the track ends: what is open closes, as in the engine.
  void endTrack() {
    for (final track in open.toList()) {
      track._closedBy = const SamplesUnavailableException(
        SamplesUnavailableReason.trackGone,
      );
    }
    open.clear();
  }

  Future<void> _wait(Duration latency) async {
    await gate?.future;
    if (latency > Duration.zero) await Future<void>.delayed(latency);
  }
}

/// The samples a [FakeAnalysis] opens.
final class FakeTrackSamples extends TrackSamples {
  FakeTrackSamples._(this._of, {required this.seeks})
    : sampleRate = _of.rate,
      channels = _of.channels,
      _length = _of.length,
      _value = _of.value,
      _origin = _of.origin;

  final FakeAnalysis _of;
  final int _length;
  final double Function(int n, int c) _value;
  final Duration _origin;
  Object? _closedBy;

  @override
  Media? get media => null;
  @override
  final int sampleRate;
  @override
  final int channels;
  @override
  final bool seeks;
  @override
  TrackGrowth get growth => _of.growth ?? super.growth;
  @override
  int get maxCount => _of.maxCount ?? (8 << 20) ~/ (4 * channels);
  @override
  Duration get duration =>
      Duration(microseconds: _length * 1000000 ~/ sampleRate);
  @override
  Duration positionOf(int sample) =>
      _origin + Duration(microseconds: (sample * 1e6 / sampleRate).round());
  @override
  int sampleAt(Duration position) =>
      ((position - _origin).inMicroseconds * sampleRate / 1e6).round();

  @override
  Future<SampleRange> read({required int first, required int count}) async {
    RangeError.checkNotNegative(first, 'first');
    RangeError.checkValueInInterval(count, 1, maxCount, 'count');
    _of.reads.add((first: first, count: count));
    if (++_of.inFlight > _of.mostInFlight) _of.mostInFlight = _of.inFlight;
    try {
      await _of._wait(_of.latency);
      final error = _closedBy ?? _of.readError;
      if (error != null) throw error;
      if (_of.growth case final there?
          when math.min(first + count, _length) > there.samples) {
        if (there.growing) return await Completer<SampleRange>().future;
        throw const SamplesUnavailableException(
          SamplesUnavailableReason.notKept,
        );
      }
      final n = (_length - first).clamp(0, count);
      final samples = Float32List(n * channels);
      for (var i = 0, k = 0; i < n; i++) {
        for (var c = 0; c < channels; c++) {
          samples[k++] = _value(first + i, c);
        }
      }
      return SampleRange(
        first: first,
        samples: samples,
        channels: channels,
        isLast: first + n >= _length,
      );
    } finally {
      _of.inFlight--;
    }
  }

  @override
  Future<void> close() async {
    _closedBy ??= StateError('The samples of this track were closed');
    _of.open.remove(this);
  }
}

/// The analysis of a player that has none: every call is unsupported.
final class NoAnalysis extends PlayerAnalysis {
  const NoAnalysis();
}
