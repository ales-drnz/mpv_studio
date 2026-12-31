import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'waveform_samples_store.dart';

/// Whether the samples of the track can be read.
enum SamplesState {
  /// Not asked for yet, or the track is opening.
  waiting,
  ready,

  /// A radio, a file that cannot be read: the overview is all there is.
  unavailable,
}

/// The extremes and the level of a run of samples.
typedef SampleSpan = ({double lo, double hi, double rms});

/// What the view shows, as last told by [WaveformSamples.look].
typedef _Look = ({
  double from,
  double to,
  int columns,
  double head,
  bool running,
});

/// The samples of the track that plays, mixed to mono as the overview is:
/// read where the view looks, kept while there is room. Tells its
/// listeners when more of them are there, or when [state] changes.
///
/// One loop opens the track and reads it, so there is never more than one
/// call to the engine under way. After each answer it looks again at what the
/// view shows by then, and a fast scroll leaves nothing behind to work off.
/// The answers never come within [look]: listeners are always told later.
class WaveformSamples extends ChangeNotifier {
  WaveformSamples(this.player);

  final PlayerApi player;

  /// The widest view, in seconds, that gets samples: of a file at hand, and
  /// of one over the network, where each read downloads it once more.
  static const double widestLocal = 600;
  static const double widestNetwork = 20;

  /// Up to this many samples a column the samples themselves are kept, and
  /// up to the second the finer summary: past them nobody could tell.
  static const int _samplesBelow = 512;
  static const int _fineBelow = 8 * SampleStore.coarsePoint;

  /// The most values one answer brings, of all channels together: what the
  /// main isolate mixes and summarises in little more than a millisecond.
  static const int _valuesPerRead = 1 << 18;

  /// How far a track that decodes from its start is moved on at once: a
  /// longer jump would hold up the next look. Some 50 ms of decoding.
  static const int _hop = 1 << 21;

  /// How often a track that is still downloading is looked at again. The
  /// engine looks four times a second itself.
  static const _growthPause = Duration(milliseconds: 500);

  /// The clock of the pauses after a failure.
  @visibleForTesting
  static Duration Function() debugClock = _sinceStart;
  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _sinceStart() => _clock.elapsed;

  SamplesState _state = SamplesState.waiting;
  SamplesState get state => _state;

  int _rate = 0;

  /// Samples a second; 0 until [state] is ready.
  int get rate => _rate;

  double _origin = 0;

  /// The time of sample 0, in seconds of the track.
  double get originSecs => _origin;

  int _revision = 0;

  /// Grows each time samples arrive or leave, so a drawing knows it is old.
  int get revision => _revision;

  /// How many samples the track has; null until its end was read.
  int? get length => _store?.end;

  /// The bytes held for the track.
  @visibleForTesting
  int get bytes => _store?.bytes ?? 0;

  SampleStore? _store;
  TrackSamples? _track;

  /// What was open, to know the same track again after its file reloads.
  Object? _identity;

  /// Where the decoder stands: the sample after the last one read.
  int _at = 0;

  /// The look not served yet when the loop ended, or the last one served.
  _Look? _look;
  bool _busy = false;
  bool _disposed = false;

  /// Grows with every [reset]: answers of an earlier one are for a track
  /// that is gone.
  int _generation = 0;

  /// Failures since the last read that went well, and when to try again.
  int _failures = 0;
  Duration _notBefore = Duration.zero;

  /// Tries again by itself: a view that stands does not look again.
  Timer? _retry;

  /// Looks again at a track that is still downloading.
  Timer? _more;

  /// A stream the player left by a seek far ahead: the first block of what
  /// it does not have, and how much there was when a read said so.
  int? _cut;
  int _cutAt = 0;

  /// The blocks of the view, and those wanted around it.
  int _from = 0, _to = 0, _wantFrom = 0, _wantTo = 0;

  /// The view shows [from] to [to] (seconds) in [columns] physical pixels.
  /// [head] is the playhead and [running] whether the view runs with it: then
  /// what comes next is read ahead of time. Cheap: called at every frame.
  void look({
    required double from,
    required double to,
    required int columns,
    required double head,
    required bool running,
  }) {
    if (_disposed || columns <= 0 || !(to > from) || !(to - from).isFinite) {
      return;
    }
    final now = (
      from: from,
      to: to,
      columns: columns,
      head: head.isFinite ? head : from,
      running: running,
    );
    if (now == _look && _failures == 0) return;
    _look = now;
    if (_busy || _state == SamplesState.unavailable) return;
    if (_failures > 0 && debugClock() < _notBefore) return;
    final wanted = _track == null ? _wantsTrack(now) : _next(now) != null;
    if (wanted) unawaited(_run());
  }

  /// Another track plays: forgets this one.
  void reset() {
    _generation++;
    _look = null;
    _failures = 0;
    _retry?.cancel();
    _close();
    final told = _state != SamplesState.waiting || _store != null;
    _state = SamplesState.waiting;
    _forget();
    // Not within the call, which may come while widgets build.
    if (told) scheduleMicrotask(_tell);
  }

  void _forget() {
    _store = null;
    _identity = null;
    _rate = 0;
    _origin = 0;
    _revision++;
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  void _close() {
    final track = _track;
    _track = null;
    _more?.cancel();
    _cut = null;
    // Ends a read under way too, which then throws in the loop.
    if (track != null) unawaited(track.close());
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _retry?.cancel();
    _close();
    _store = null;
    super.dispose();
  }

  bool get _network => player.state.network.demuxerViaNetwork;

  /// Whether a view shows detail worth reading.
  bool _isDetail(_Look look) =>
      look.to - look.from <= (_network ? widestNetwork : widestLocal);

  /// A file at hand is opened for any view: it costs little, and the view
  /// knows how far it can zoom.
  bool _wantsTrack(_Look look) => !_network || _isDetail(look);

  Future<void> _run() async {
    _busy = true;
    try {
      // Out of the frame that looked.
      await Future<void>.value();
      while (!_disposed) {
        final look = _look;
        if (look == null || _state == SamplesState.unavailable) return;
        if (_failures > 0 && debugClock() < _notBefore) return;
        final generation = _generation;
        ({int first, int count})? read;
        try {
          final track = _track;
          if (track == null) {
            if (!_wantsTrack(look)) return;
            await _open(generation);
          } else {
            read = _next(look);
            if (read == null) return _awaitMore(track, look);
            await _read(track, read, generation);
          }
        } catch (e) {
          // A track closed by [reset] throws too, and says nothing.
          if (generation != _generation) continue;
          if (read == null || !_leftOut(e, read)) _failed(e);
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _open(int generation) async {
    var track = await player.analysis.openTrack();
    if (generation == _generation && _isFarToDecode(track)) {
      // AAC in an MP4 file reaches any place at once when the values may
      // differ in the last digits, instead of after seconds.
      unawaited(track.close());
      track = await player.analysis.openTrack(exact: false);
    }
    if (generation != _generation) {
      unawaited(track.close());
      return;
    }
    _track = track;
    _at = 0;
    final media = track.media;
    final identity = (
      media,
      track.sampleRate,
      track.channels,
      track.duration,
      track.positionOf(0),
    );
    // A file that loaded again keeps its samples; another one, or one that
    // cannot tell, does not.
    if (media == null || identity != _identity || _store == null) {
      _forget();
      _store = _makeStore(track);
      _identity = identity;
    }
    _rate = track.sampleRate;
    _origin = track.positionOf(0).inMicroseconds / 1e6;
    _state = SamplesState.ready;
    _tell();
  }

  /// Whether the end of [track] is only reached by decoding, or
  /// downloading, a long way up to it.
  bool _isFarToDecode(TrackSamples track) {
    final length = track.duration;
    return !track.seeks &&
        (_network || length == null || length.inSeconds > widestLocal);
  }

  static SampleStore _makeStore(TrackSamples track) {
    // A block comes in one answer, however many channels it has.
    var block = 1 << 16;
    while (block > track.maxCount && block > SampleStore.coarsePoint) {
      block ~/= 2;
    }
    final phone = switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    final small = kIsWeb || phone;
    return SampleStore(
      blockSize: block,
      sampleBytes: (small ? 12 : 32) << 20,
      fineBytes: (small ? 6 : 16) << 20,
    );
  }

  /// Whether [error] says that the player has only what comes before a part
  /// of [read]: what is there stays, and that part is not asked for again.
  bool _leftOut(Object error, ({int first, int count}) read) {
    final track = _track, store = _store;
    if (track == null ||
        store == null ||
        error is! SamplesUnavailableException ||
        error.reason != SamplesUnavailableReason.notKept) {
      return false;
    }
    final size = store.blockSize, there = track.growth.samples;
    // Less than was asked for, so that it comes to an end.
    final cut = math.min(there ~/ size, (read.first + read.count - 1) ~/ size);
    if (cut <= 0) return false;
    _cut = cut;
    _cutAt = there;
    return true;
  }

  /// How many blocks can be read at once; null when all of them can. A read
  /// past them would wait for the download, and hold up the next look.
  int? get _reach {
    final growth = _track!.growth;
    if (growth.growing) return growth.samples ~/ _store!.blockSize;
    // The player went back, and has more of it now.
    if (growth.samples > _cutAt) _cut = null;
    return _cut;
  }

  /// Comes back for what [look] shows of [track] and is not downloaded yet.
  void _awaitMore(TrackSamples track, _Look look) {
    _more?.cancel();
    if (!track.growth.growing || !_isDetail(look) || _wantTo <= _reach!) return;
    _more = Timer(_growthPause, () {
      if (!_busy) unawaited(_run());
    });
  }

  void _failed(Object error) {
    _failures++;
    final reason = error is SamplesUnavailableException ? error.reason : null;
    final gone = reason == SamplesUnavailableReason.trackGone;
    final again =
        gone ||
        reason == SamplesUnavailableReason.noTrack ||
        reason == SamplesUnavailableReason.tooManyOpen ||
        // A connection that dropped, or a file that is not there at all.
        (reason == SamplesUnavailableReason.unreadable &&
            (_store != null || _failures < 3));
    _close();
    if (!again) {
      _state = SamplesState.unavailable;
      _tell();
      return;
    }
    // The file ended or loads again: the one that plays now is opened at
    // once, but only once. Everything else waits, longer each time.
    final wait = gone && _failures == 1
        ? Duration.zero
        : Duration(seconds: math.min(30, 1 << math.min(5, _failures - 1)));
    _notBefore = debugClock() + wait;
    _retry?.cancel();
    if (wait == Duration.zero) return;
    _retry = Timer(wait, () {
      _notBefore = Duration.zero;
      if (!_busy) unawaited(_run());
    });
  }

  Future<void> _read(
    TrackSamples track,
    ({int first, int count}) read,
    int generation,
  ) async {
    final range = await track.read(first: read.first, count: read.count);
    if (generation != _generation) return;
    _failures = 0;
    _at = range.first + range.count;
    final store = _store!;
    final last = range.isLast || range.count < read.count;
    // A step over what is known: nothing to keep.
    if (read.count < store.blockSize && !last) return;
    if (range.first % store.blockSize != 0) return;
    // Where the samples go is decided by the look of now, not of then.
    final keep = _look;
    if (keep != null) _aim(keep);
    final samples = _wantsSamples;
    store.add(
      range.first ~/ store.blockSize,
      range.samples,
      range.channels,
      isLast: last,
      keepFrom: samples ? _wantFrom : _headBlock,
      keepTo: samples ? _wantTo : _headBlock + 2,
    );
    if (last) {
      final length = track.duration?.inMicroseconds;
      final end = track.positionOf(store.end!) - track.positionOf(0);
      store.silentPastEnd =
          length == null || length - end.inMicroseconds < 1000000;
    }
    samples
        ? store.trimSamples(_wantFrom, _wantTo)
        : store.trimSamples(_headBlock, _headBlock + 2);
    // A view of the coarse points alone has no claim on the fine ones.
    _wantsFine ? store.trimFine(_wantFrom, _wantTo) : store.trimFine(0, 0);
    _revision++;
    _tell();
  }

  bool _wantsSamples = false, _wantsFine = false;
  int _headBlock = 0;

  /// Works out the blocks [look] shows, and those worth having around it.
  void _aim(_Look look) {
    final size = _store!.blockSize;
    int block(double secs) {
      final n = ((secs - _origin) * _rate / size).floor();
      return n < 0 ? 0 : n;
    }

    final span = look.to - look.from;
    final perColumn = span * _rate / look.columns;
    _wantsSamples = perColumn < _samplesBelow;
    _wantsFine = perColumn < _fineBelow;
    // A few samples more on either side, for the curve that leaves the view.
    final from = block(look.from - 32 / _rate);
    final to = block(look.to + 32 / _rate) + 1;
    if (from != _from || to != _to) _store!.touch(from, to);
    _from = from;
    _to = to;
    _headBlock = block(look.head);
    // Ahead: the page that comes next, or the three seconds that run in.
    // Beside a view that stands, enough for a short scroll. Over the network
    // only the playback has a claim on more.
    final beside = _network ? 0.0 : math.min(span / 2, 5.0);
    final ahead = !look.running
        ? beside
        : _network
        ? 1.5
        : math.max(3.0, math.min(span, 30.0));
    _wantFrom = math.min(from, block(look.from - beside));
    _wantTo = math.max(to, block(look.to + ahead) + 1);
  }

  bool _known(int block) => _wantsSamples
      ? _store!.hasSamples(block)
      : _wantsFine
      ? _store!.hasFine(block)
      : _store!.hasCoarse(block);

  /// The first block from [from] up to [to] that is not known, or -1.
  int _missing(int from, int to) {
    for (var i = from; i < to; i++) {
      if (!_known(i)) return i;
    }
    return -1;
  }

  /// What to read now for [look]; null when all of it is there.
  ({int first, int count})? _next(_Look look) {
    final track = _track!, store = _store!;
    _aim(look);
    final reach = _reach;
    int within(int to) => reach == null ? to : math.min(to, reach);
    final to = within(_to), wantTo = within(_wantTo);
    var block = -1, stop = to;
    if (_isDetail(look)) {
      // On screen first, from the playhead on, or from where the decoder
      // stands when only that is quick. Then around the view.
      final start = track.seeks ? _headBlock : _at ~/ store.blockSize;
      if (start > _from && start < to) block = _missing(start, to);
      if (block < 0) block = _missing(_from, to);
      if (block < 0) {
        block = _missing(to, wantTo);
        stop = wantTo;
      }
      if (block < 0 && track.seeks) {
        block = _missing(_wantFrom, within(_from));
        stop = within(_from);
      }
    }
    var single = false;
    if (block < 0 && !_network && !_wantsSamples) {
      // The samples around the playhead, for a zoom that goes there, unless
      // much has to be decoded for a zoom that may never come.
      final end = within(_headBlock + 2);
      for (var i = _headBlock; i < end && block < 0; i++) {
        if (!store.hasSamples(i)) block = i;
      }
      final way = track.seeks || block < 0
          ? 0
          : block * store.blockSize - _base(block);
      if (way > widestLocal * _rate) block = -1;
      single = true;
    }
    if (block < 0) return null;
    if (!track.seeks) {
      final way = _onTheWay(block);
      if (way != null) return way;
    }
    // As many blocks in a row as one answer may bring.
    final size = store.blockSize;
    final most = single || block == _headBlock ? 1 : _blocksPerRead(track);
    var count = 1;
    while (count < most && block + count < stop && !_known(block + count)) {
      count++;
    }
    return (first: block * size, count: count * size);
  }

  int _blocksPerRead(TrackSamples track) => math.max(
    1,
    math.min(_valuesPerRead ~/ track.channels, track.maxCount) ~/
        _store!.blockSize,
  );

  /// The read that brings a track decoded from its start nearer to [block],
  /// each a short step, so that another look can come in between. It asks
  /// for one sample: to bring them all here would take longer than the
  /// decoding does. Null when [block] is a step away.
  ({int first, int count})? _onTheWay(int block) {
    final base = _base(block);
    if (block * _store!.blockSize - base <= _hop) return null;
    return (first: base + _hop, count: 1);
  }

  /// Where a track decoded from its start decodes from to reach [block]:
  /// behind the decoder everything begins again.
  int _base(int block) => block * _store!.blockSize >= _at ? _at : 0;

  /// Copies the samples from number [first] on into [out]; false, with
  /// [out] in no state to use, unless they are all there. Samples before
  /// the first or after the last of the track read as 0.
  bool copy(int first, Float32List out) => _store?.copy(first, out) ?? false;

  /// The span of the samples from [first] up to [end], null where not all are
  /// known. Costs little however wide it is.
  ///
  /// It is exact while the samples are kept, that is around a view of less
  /// than 512 of them a column. Where only their summary is left the ends
  /// move out to its points: 64 samples apart for a span of 128 or more, and
  /// 1024 apart, once that summary went too, for one of 2048 or more. So the
  /// span never misses a peak it holds, and may show one just beside it.
  SampleSpan? span(int first, int end) {
    final store = _store;
    if (store == null || !store.gather(first, end)) return null;
    return (lo: store.lo, hi: store.hi, rms: store.rms);
  }

  /// The spans of [lo].length columns, column c holding the samples from
  /// first + c * step up to and including first + (c + 1) * step (rounded
  /// down, fractions allowed). [known] is 0 where they are not all known.
  /// No garbage: for every frame. As exact as [span].
  void spans(
    double first,
    double step, {
    required Float32List lo,
    required Float32List hi,
    required Float32List rms,
    required Uint8List known,
  }) {
    final store = _store;
    if (store == null) {
      known.fillRange(0, lo.length, 0);
      return;
    }
    var from = first.floor();
    for (var c = 0; c < lo.length; c++) {
      final to = (first + (c + 1) * step).floor();
      if (store.gather(from, to + 1)) {
        lo[c] = store.lo;
        hi[c] = store.hi;
        rms[c] = store.rms;
        known[c] = 1;
      } else {
        known[c] = 0;
      }
      from = to;
    }
  }
}
