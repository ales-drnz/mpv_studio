import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../support/fake_player.dart';

/// A [FakePlayer] with what the Playback page reads and calls: the A-B
/// loop, chapters, speed, volume and the transport modes. [nextResult]
/// and [previousResult] are what next and previous answer (false at an
/// end of the queue).
class PlaybackFake extends FakePlayer {
  PlaybackFake([super.initial]);

  bool nextResult = true;
  bool previousResult = true;

  /// The spectrum frame the fft stream hands over, or none.
  FftFrame? spectrum;

  /// What the fft stream hands over, over [spectrum] when set.
  Stream<FftFrame> Function()? fftSource;

  /// What the pcm stream hands over, or nothing.
  Stream<PcmFrame> Function()? pcmSource;

  /// The end of each seek and the start of each track.
  Stream<void> Function()? restartSource;

  /// The live loudness reading, or none.
  Loudness? loudness;

  /// What the meter hands over, over [loudness] when set.
  Stream<Loudness> Function()? loudnessSource;

  @override
  late final PlayerStream stream = PlaybackFakeStream(this);

  @override
  Future<bool> next({bool force = false}) async {
    calls.add(force ? 'next force' : 'next');
    return nextResult;
  }

  @override
  Future<bool> previous({bool force = false}) async {
    calls.add(force ? 'previous force' : 'previous');
    return previousResult;
  }

  @override
  Future<void> setShuffle(bool shuffle) async {
    calls.add('setShuffle $shuffle');
    emit((s) => s.copyWith(shuffle: shuffle));
  }

  @override
  Future<void> setLoop(Loop loop) async {
    calls.add('setLoop ${loop.name}');
    emit((s) => s.copyWith(loop: loop));
  }

  @override
  Future<void> setAbLoopA(Duration? position) async {
    calls.add('setAbLoopA ${position?.inMilliseconds}');
    emit((s) => s.copyWith(abLoopA: position));
  }

  @override
  Future<void> setAbLoopB(Duration? position) async {
    calls.add('setAbLoopB ${position?.inMilliseconds}');
    emit((s) => s.copyWith(abLoopB: position));
  }

  @override
  Future<void> setAbLoopCount(int? count) async {
    calls.add('setAbLoopCount $count');
    emit((s) => s.copyWith(abLoopCount: count));
  }

  @override
  Future<void> setChapter(int index) async {
    calls.add('setChapter $index');
    emit((s) => s.copyWith(currentChapter: index));
  }

  @override
  Future<void> setRate(double rate) async {
    calls.add('setRate $rate');
    emit((s) => s.copyWith(rate: rate));
  }

  @override
  Future<void> setPitch(double pitch) async {
    calls.add('setPitch ${pitch.toStringAsFixed(4)}');
    emit((s) => s.copyWith(pitch: pitch));
  }

  @override
  Future<void> setPitchCorrection(bool enable) async {
    calls.add('setPitchCorrection $enable');
    emit((s) => s.copyWith(pitchCorrection: enable));
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume ${volume.round()}');
    emit((s) => s.copyWith(volume: volume));
  }

  @override
  Future<void> stop({bool keepPlaylist = false}) async =>
      calls.add(keepPlaylist ? 'stop keepPlaylist' : 'stop');

  @override
  Future<void> reloadAudio() async => calls.add('reloadAudio');

  @override
  Future<void> jump(int index) async => calls.add('jump $index');

  @override
  Future<void> add(Media media) async {
    calls.add('add ${media.uri}');
    emit(
      (s) => s.copyWith(
        playlist: Playlist([
          ...s.playback.playlist.items,
          media,
        ], index: s.playback.playlist.index),
      ),
    );
  }

  @override
  Future<void> open(Media media, {bool? play}) async {
    calls.add('open ${media.uri} play $play');
    emit((s) => s.copyWith(playlist: Playlist([media])));
  }

  @override
  Future<void> openAll(List<Media> medias, {bool? play, int index = 0}) async {
    calls.add('openAll ${medias.length} play $play');
    emit((s) => s.copyWith(playlist: Playlist(medias, index: index)));
  }

  /// Records the command; refuses `af` as the engine does.
  @override
  Future<void> sendRawCommand(List<String> args) async {
    calls.add('sendRawCommand ${args.join(' ')}');
    if (args.contains('af')) {
      throw ArgumentError.value(
        'af',
        'args',
        'Command `af` is owned by the effects chain. Use '
            'Player.setAudioEffects',
      );
    }
  }

  /// What [getRawProperty] answers, by name; [setRawProperty] writes it.
  final rawProperties = <String, String>{};

  @override
  Future<String?> getRawProperty(String name) async => rawProperties[name];

  @override
  Future<void> setRawProperty(String name, String value) async {
    calls.add('setRawProperty $name $value');
    rawProperties[name] = value;
  }

  @override
  void setLogLevel(LogLevel level) =>
      calls.add('setLogLevel ${level.mpvValue}');
}

/// The streams of a [PlaybackFake]: the shared fake's, plus the ones the
/// Playback page and its info sheet read. The analysers (PCM, FFT) never
/// emit.
class PlaybackFakeStream extends FakePlayerStream {
  PlaybackFakeStream(this._fake) : super(_fake);

  final PlaybackFake _fake;

  Stream<T> _s<T>(T Function(PlayerState s) pick) =>
      _fake.watch((p) => pick(p.state));

  @override
  Stream<double> get rate => _s((s) => s.settings.rate);
  @override
  Stream<double> get volume => _s((s) => s.settings.volume);
  @override
  Stream<double> get volumeMax => _s((s) => s.settings.volumeMax);
  @override
  Stream<bool> get seekable => _s((s) => s.playback.seekable);
  @override
  Stream<bool> get shuffle => _s((s) => s.playback.shuffle);
  @override
  Stream<Loop> get loop => _s((s) => s.playback.loop);
  @override
  Stream<Duration?> get abLoopA => _s((s) => s.playback.abLoopA);
  @override
  Stream<Duration?> get abLoopB => _s((s) => s.playback.abLoopB);
  @override
  Stream<int?> get abLoopCount => _s((s) => s.playback.abLoopCount);
  @override
  Stream<int?> get remainingAbLoops => _s((s) => s.playback.remainingAbLoops);
  @override
  Stream<List<Chapter>> get chapters => _s((s) => s.file.chapters);
  @override
  Stream<int?> get currentChapter => _s((s) => s.playback.currentChapter);
  @override
  Stream<Map<String, String>> get chapterMetadata =>
      _s((s) => s.file.chapterMetadata);
  @override
  Stream<AudioParams> get audioParams => _s((s) => s.file.audioParams);
  @override
  Stream<AudioParams> get audioOutParams => _s((s) => s.output.audioOutParams);
  @override
  Stream<String> get fileFormat => _s((s) => s.file.fileFormat);
  @override
  Stream<double> get volumeGain => _s((s) => s.settings.volumeGain);
  @override
  Stream<String> get streamPath => _s((s) => s.file.streamPath);
  @override
  Stream<String> get playlistPath => _s((s) => s.file.playlistPath);
  @override
  Stream<String> get path => _s((s) => s.file.path);
  @override
  Stream<String> get filename => _s((s) => s.file.filename);
  @override
  Stream<int> get fileSize => _s((s) => s.file.fileSize);
  @override
  Stream<Duration> get audioPts => _s((s) => s.playback.audioPts);
  @override
  Stream<Duration> get timeRemaining => _s((s) => s.playback.timeRemaining);
  @override
  Stream<bool> get partiallySeekable => _s((s) => s.playback.partiallySeekable);
  @override
  Stream<bool> get eofReached => _s((s) => s.playback.eofReached);
  @override
  Stream<void> get seekCompleted =>
      _fake.restartSource?.call() ?? const Stream.empty();
  @override
  Stream<PcmFrame> get pcm => _fake.pcmSource?.call() ?? const Stream.empty();
  @override
  Stream<Loudness> get loudnessMeter {
    if (_fake.loudnessSource case final source?) return source();
    final l = _fake.loudness;
    return l == null ? const Stream.empty() : Stream.value(l);
  }

  @override
  Stream<FftFrame> get fft {
    if (_fake.fftSource case final source?) return source();
    final frame = _fake.spectrum;
    return frame == null ? const Stream.empty() : Stream.value(frame);
  }
}

/// A track with a title, an artist, a waveform and two chapters, a third
/// of the way in.
PlaybackFake playingTrack() {
  final fake = PlaybackFake(
    const PlayerState(
      playback: PlaybackState(
        playlist: Playlist([
          Media(
            'https://example.test/one.flac',
            extras: {
              'title': 'Paper Lanterns',
              'artist': 'Halvorsen Trio',
              'album': 'Portrait in Jazz',
            },
          ),
          Media('https://example.test/two.flac'),
        ]),
        duration: Duration(minutes: 5, seconds: 37),
        position: Duration(minutes: 2, seconds: 3),
        seekable: true,
        currentChapter: 1,
      ),
      settings: PlayerSettings(
        volume: 80,
        volumeMax: 130,
        // The live reading comes from the chain's meter.
        audioEffects: [Ebur128Effect(metadata: true)],
      ),
      file: FileState(
        audioParams: AudioParams(
          codec: 'flac',
          sampleRate: 96000,
          hrChannels: 'stereo',
        ),
        chapters: [
          Chapter(time: Duration.zero, title: 'Intro'),
          Chapter(time: Duration(minutes: 1, seconds: 40), title: 'Theme'),
          Chapter(time: Duration(minutes: 4), title: 'Coda'),
        ],
      ),
    ),
  );
  fake.waveform = demoWaveform(const Duration(minutes: 5, seconds: 37));
  fake.spectrum = demoSpectrum();
  return fake;
}

/// A deterministic spectrum: loud low bands, a bump in the mids and a
/// falling top, so the curve reaches both sides of its box.
FftFrame demoSpectrum() {
  const n = 64;
  final bands = Float32List(n);
  for (var i = 0; i < n; i++) {
    final x = i / (n - 1);
    final bump = 0.25 * math.exp(-math.pow((x - 0.45) / 0.12, 2));
    bands[i] = (0.75 - 0.6 * x + bump + 0.05 * math.sin(i * 1.7))
        .clamp(0.0, 1.0)
        .toDouble();
  }
  return FftFrame(
    bins: Float32List(0),
    bands: bands,
    timestamp: Duration.zero,
    sampleRate: 48000,
    bandLowHz: 20,
    bandHighHz: 20000,
  );
}

/// A deterministic envelope of [duration]: a slow swell with a beat.
WaveformData demoWaveform(Duration duration) {
  const n = 400;
  final min = Float32List(n);
  final max = Float32List(n);
  final rms = Float32List(n);
  for (var i = 0; i < n; i++) {
    final swell = 0.35 + 0.45 * (i / n);
    final beat = (i % 8 == 0) ? 0.2 : 0.0;
    final peak = (swell + beat).clamp(0.0, 0.98);
    max[i] = peak;
    min[i] = -peak * 0.9;
    rms[i] = peak * 0.5;
  }
  return WaveformData(
    duration: duration,
    min: min,
    max: max,
    rms: rms,
    filled: Uint8List.fromList(List.filled(n, 1)),
  );
}
