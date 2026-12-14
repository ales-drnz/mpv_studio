import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/cpu_in_use.dart';
import 'engine_snapshot.dart';

/// One sample of the session, for the Engine's time axis.
typedef SessionSample = ({
  double t,
  double ahead,
  bool paused,

  /// Bytes a second coming in from the network.
  double speed,

  /// The app's share of the processor, 0 to 100, when it is known.
  double? cpu,
});

/// What the engine did since the app started, for the Engine page: the
/// cache, the network and the prefetch over the last ten minutes, track
/// changes, stalls and read errors, the tracks played. It runs from the
/// start, so the page tells the whole session when it opens.
class EngineSession extends ChangeNotifier {
  EngineSession(
    this.player, {
    this.interval = const Duration(milliseconds: 500),
    Stopwatch Function()? clock,
    ({Duration used, int cores})? Function()? cpu,
  }) : _clock = (clock ?? Stopwatch.new)()..start(),
       _cpu = cpu ?? cpuTime {
    final s = player.stream;
    _prefetch.add((t: 0, state: PrefetchState.idle));
    _subs.addAll([
      s.prefetchState.listen((v) {
        if (v != _prefetch.last.state) _prefetch.add((t: now, state: v));
      }),
      s.prefetchCacheDuration.listen((v) => prefetchCached = v),
      s.playlist.listen((p) {
        final key = p.index >= 0 && p.index < p.items.length
            ? p.items[p.index].uri
            : null;
        if (key != null && key != _track) {
          if (_track != null) changes.add(now);
          _track = key;
          tracksPlayed++;
        }
      }),
    ]);
    _sample();
    _timer = Timer.periodic(interval, (_) {
      _sample();
      notifyListeners();
    });
  }

  final PlayerApi player;
  final Duration interval;
  final Stopwatch _clock;
  final ({Duration used, int cores})? Function()? _cpu;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;

  /// How much history the session keeps, in seconds.
  static const double keep = 600;

  /// Seconds since the session started.
  double get now => _offset + _clock.elapsedMicroseconds / 1e6;

  Duration get uptime =>
      _clock.elapsed + Duration(microseconds: (_offset * 1e6).round());

  double _offset = 0;

  final samples = <SessionSample>[];
  final List<PrefetchMark> _prefetch = [];
  List<PrefetchMark> get prefetchMarks => List.unmodifiable(_prefetch);
  Duration prefetchCached = Duration.zero;

  /// When the track changed, in session seconds.
  final changes = <double>[];
  String? _track;
  int tracksPlayed = 0;

  /// Times the playback paused for the cache, and how long it waited in
  /// all.
  int stalls = 0;

  /// Times the demuxer's cache ran dry under the playback.
  int underruns = 0;
  double stalledFor = 0;

  /// The processor's cores, when the platform says.
  int? cores;

  /// Reads that failed.
  int readErrors = 0;

  bool _paused = false, _underrun = false, _readError = false;
  ({Duration used, int cores})? _lastCpu;
  double _lastT = 0;

  void _sample() {
    final st = player.state;
    final t = now;
    final net = st.network;
    final paused = net.pausedForCache;
    final underrun = net.demuxerCacheState.underrun;
    if (paused && !_paused) stalls++;
    if (underrun && !_underrun) underruns++;
    if (paused && _paused) stalledFor += t - _lastT;
    _paused = paused;
    _underrun = underrun;
    final err = net.readError ?? false;
    if (err && !_readError) readErrors++;
    _readError = err;
    double? cpu;
    final c = _cpu?.call();
    if (c != null) cores = c.cores;
    final last = _lastCpu;
    if (c != null && last != null && t > _lastT) {
      final used = (c.used - last.used).inMicroseconds / 1e6;
      cpu = (used / (t - _lastT) / c.cores * 100).clamp(0, 100).toDouble();
    }
    _lastCpu = c;
    _lastT = t;
    samples.add((
      t: t,
      ahead: secondsOf(net.bufferDuration),
      paused: paused,
      speed: net.cacheSpeed,
      cpu: cpu,
    ));
    samples.removeWhere((s) => s.t < t - keep);
    changes.removeWhere((c) => c < t - keep);
    while (_prefetch.length > 1 && _prefetch[1].t < t - keep) {
      _prefetch.removeAt(0);
    }
  }

  /// The app's share of the processor now, when it is known.
  double? get cpu =>
      samples.reversed.map((s) => s.cpu).whereType<double>().firstOrNull;

  /// A session as if it had run [age]: the board's scenes and the tests.
  @visibleForTesting
  void debugSeed({
    required Duration age,
    List<SessionSample> Function(double now)? samples,
    List<PrefetchMark> Function(double now)? marks,
    List<double> Function(double now)? changes,
    int stalls = 0,
    int underruns = 0,
    double stalledFor = 0,
    int tracksPlayed = 0,
    int readErrors = 0,
    int? cores,
  }) {
    _offset = age.inMicroseconds / 1e6;
    final t = now;
    if (samples != null) {
      this.samples
        ..clear()
        ..addAll(samples(t));
    }
    if (marks != null) {
      _prefetch
        ..clear()
        ..addAll(marks(t));
    }
    if (changes != null) {
      this.changes
        ..clear()
        ..addAll(changes(t));
    }
    this.stalls = stalls;
    this.underruns = underruns;
    final p = player.state.playback.playlist;
    if (p.index >= 0 && p.index < p.items.length) _track = p.items[p.index].uri;
    this.stalledFor = stalledFor;
    this.tracksPlayed = tracksPlayed;
    this.readErrors = readErrors;
    this.cores = cores ?? this.cores;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
