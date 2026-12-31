import 'dart:async';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'fake_analysis.dart';

/// A [PlayerApi] with no engine behind it, for widget tests.
///
/// [state] is a plain [PlayerState] the test edits with [emit]; every
/// state stream replays the current value on listen and follows each
/// [emit]. The stream-only values ([playbackState], [prefetchState] and so
/// on) are fields set through [emitExtra]. Commands are recorded in
/// [calls] and applied to [state] where it makes sense.
class FakePlayer implements PlayerApi {
  FakePlayer([PlayerState? initial]) : _state = initial ?? const PlayerState();

  PlayerState _state;
  final _changes = StreamController<void>.broadcast(sync: true);
  late final FakePlayerStream _stream = FakePlayerStream(this);

  /// Commands received, e.g. `play`, `seek +5000`, `setMute true`.
  final List<String> calls = [];

  MpvPlaybackState playbackState = MpvPlaybackState.idle;
  PrefetchState prefetchState = PrefetchState.idle;
  Duration prefetchCacheDuration = Duration.zero;
  WaveformData? waveform;
  LoudnessScan? loudnessScan;

  /// None unless a test sets a [FakeAnalysis].
  @override
  PlayerAnalysis analysis = const NoAnalysis();

  @override
  PlayerState get state => _state;

  @override
  PlayerStream get stream => _stream;

  /// Applies [change] to [state] and notifies every stream.
  void emit(PlayerState Function(PlayerState s) change) {
    _state = change(_state);
    _changes.add(null);
  }

  /// Runs [change] on the stream-only fields and notifies every stream.
  void emitExtra(void Function(FakePlayer p) change) {
    change(this);
    _changes.add(null);
  }

  /// Whether a stream skips a value equal to the one before, as the
  /// engine's do. Off by default: tests rely on every emit reaching them.
  bool distinct = false;

  Stream<T> watch<T>(T Function(FakePlayer p) pick) {
    Stream<T> all() async* {
      yield pick(this);
      yield* _changes.stream.map((_) => pick(this));
    }

    return distinct ? all().distinct() : all();
  }

  @override
  Future<void> play() async {
    calls.add('play');
    emit((s) => s.copyWith(playWhenReady: true));
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emit((s) => s.copyWith(playWhenReady: false));
  }

  @override
  Future<bool> next({bool force = false}) async {
    calls.add('next');
    return true;
  }

  @override
  Future<bool> previous({bool force = false}) async {
    calls.add('previous');
    return true;
  }

  @override
  Future<void> seek(
    Duration position, {
    bool relative = false,
    bool exact = false,
  }) async {
    calls.add(
      relative
          ? 'seek ${position.isNegative ? '' : '+'}${position.inMilliseconds}'
          : 'seek ${position.inMilliseconds}',
    );
  }

  @override
  Future<void> seekToPercent(
    double percent, {
    bool relative = false,
    bool exact = false,
  }) async {
    calls.add('seekToPercent ${percent.round()}');
  }

  @override
  Future<void> jump(int index) async {
    calls.add('jump $index');
  }

  @override
  Future<void> setChapter(int index) async {
    calls.add('setChapter $index');
  }

  @override
  Future<void> setRate(double rate) async {
    calls.add('setRate $rate');
    emit((s) => s.copyWith(rate: rate));
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume $volume');
    emit((s) => s.copyWith(volume: volume));
  }

  @override
  Future<void> setMute(bool mute) async {
    calls.add('setMute $mute');
    emit((s) => s.copyWith(mute: mute));
  }

  @override
  Future<void> retry() async => calls.add('retry');

  @override
  Future<void> setAudioEffects(List<AudioEffect> effects) async {
    calls.add('setAudioEffects ${effects.length}');
    emit((s) => s.copyWith(audioEffects: List.unmodifiable(effects)));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakePlayer: ${invocation.memberName}');
}

/// The streams of a [FakePlayer]. Only the ones the app's shell and Engine
/// panel read are wired; the rest throw.
class FakePlayerStream implements PlayerStream {
  FakePlayerStream(this._p);
  final FakePlayer _p;

  Stream<T> _s<T>(T Function(PlayerState s) pick) =>
      _p.watch((p) => pick(p.state));

  @override
  Stream<bool> get playWhenReady => _s((s) => s.playback.playWhenReady);
  @override
  Stream<bool> get playing => _s((s) => s.playback.playing);
  @override
  Stream<bool> get completed => _s((s) => s.playback.completed);
  @override
  Stream<Duration> get position => _s((s) => s.playback.position);
  @override
  Stream<bool> get seeking => _s((s) => s.playback.seeking);
  @override
  Stream<bool> get live => _s((s) => s.playback.live);
  @override
  Stream<bool> get audioExclusive => _s((s) => s.settings.audioExclusive);
  @override
  Stream<ExclusiveOutput> get exclusiveOutput => _s((s) => s.output.exclusive);
  @override
  Stream<Duration> get duration => _s((s) => s.playback.duration);
  @override
  Stream<bool> get mute => _s((s) => s.settings.mute);
  @override
  Stream<Duration?> get abLoopA => _s((s) => s.playback.abLoopA);
  @override
  Stream<Duration?> get abLoopB => _s((s) => s.playback.abLoopB);
  @override
  Stream<PcmFrame> get pcm => const Stream.empty();
  @override
  Stream<double> get volume => _s((s) => s.settings.volume);
  @override
  Stream<double> get volumeMax => _s((s) => s.settings.volumeMax);
  @override
  Stream<bool> get shuffle => _s((s) => s.playback.shuffle);
  @override
  Stream<Loop> get loop => _s((s) => s.playback.loop);
  @override
  Stream<double> get rate => _s((s) => s.settings.rate);
  @override
  Stream<Playlist> get playlist => _s((s) => s.playback.playlist);
  @override
  Stream<Map<String, String>> get metadata => _s((s) => s.file.metadata);
  @override
  Stream<String> get mediaTitle => _s((s) => s.file.mediaTitle);
  @override
  Stream<Map<String, String>> get chapterMetadata =>
      _s((s) => s.file.chapterMetadata);
  @override
  Stream<CoverArt?> get coverArt => _s((s) => s.file.coverArt);
  @override
  Stream<List<MpvTrack>> get tracks => _s((s) => s.file.tracks);
  @override
  Stream<SpectrumSettings> get spectrum => _s((s) => s.settings.spectrum);
  @override
  Stream<String> get currentAo => _s((s) => s.output.currentAo);
  @override
  Stream<Device> get audioDevice => _s((s) => s.output.audioDevice);
  @override
  Stream<double?> get audioBitrate => _s((s) => s.file.audioBitrate);
  @override
  Stream<AudioParams> get audioParams => _s((s) => s.file.audioParams);
  @override
  Stream<AudioParams> get audioOutParams => _s((s) => s.output.audioOutParams);
  @override
  Stream<AudioOutputState> get audioOutputState =>
      _s((s) => s.output.audioOutputState);
  @override
  Stream<String> get audioDriver => _s((s) => s.settings.audioDriver);
  @override
  Stream<double> get pitch => _s((s) => s.settings.pitch);
  @override
  Stream<List<Chapter>> get chapters => _s((s) => s.file.chapters);
  @override
  Stream<int?> get currentChapter => _s((s) => s.playback.currentChapter);
  @override
  Stream<bool> get pitchCorrection => _s((s) => s.settings.pitchCorrection);
  @override
  Stream<DemuxerCacheState> get demuxerCacheState =>
      _s((s) => s.network.demuxerCacheState);
  @override
  Stream<List<AudioEffect>> get audioEffects =>
      _s((s) => s.settings.audioEffects);
  @override
  Stream<MpvPlaybackState> get playbackState =>
      _p.watch((p) => p.playbackState);
  @override
  Stream<PrefetchState> get prefetchState => _p.watch((p) => p.prefetchState);
  @override
  Stream<Duration> get prefetchCacheDuration =>
      _p.watch((p) => p.prefetchCacheDuration);
  @override
  Stream<bool> get durationEstimated => _s((s) => s.playback.durationEstimated);
  @override
  Stream<bool> get seekable => _s((s) => s.playback.seekable);
  @override
  Stream<bool> get demuxerViaNetwork => _s((s) => s.network.demuxerViaNetwork);
  @override
  Stream<NetworkWait> get networkWait => _s((s) => s.network.wait);
  @override
  Stream<NetworkRecovery> get networkRecovery =>
      _s((s) => s.settings.networkRecovery);
  @override
  Stream<MpvTrack?> get currentAudioTrack =>
      _s((s) => s.file.currentAudioTrack);
  @override
  Stream<int> get fileSize => _s((s) => s.file.fileSize);
  @override
  Stream<String> get fileFormat => _s((s) => s.file.fileFormat);
  @override
  Stream<WaveformData?> get waveform => _p.watch((p) => p.waveform);
  @override
  Stream<LoudnessScan?> get loudnessScan => _p.watch((p) => p.loudnessScan);

  @override
  Stream<String> get path => _s((s) => s.file.path);
  @override
  Stream<void> get seekCompleted => const Stream.empty();
  @override
  Stream<FftFrame> get fft => const Stream.empty();
  @override
  Stream<Loudness> get loudnessMeter => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakePlayerStream: ${invocation.memberName}');
}
