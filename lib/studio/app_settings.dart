import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../audio/output_view.dart';
import '../audio/spectrum.dart';
import '../features/effects/effects_codec.dart';
import '../features/queue/queue_controller.dart';
import 'control_steps.dart';
import 'engine_options_text.dart';
import 'engine_setting.dart';
import 'saved_queue.dart';
import 'settings_store.dart';
import 'spectrum_ranges.dart';
import 'studio_log.dart';

part 'app_settings_sync.dart';

/// The user's engine configuration, effects chain, network options and app
/// preferences, persisted so they survive a restart ([SettingsStore]).
///
/// Persistence is observer-driven: [attach] subscribes to the player's
/// streams and snapshots every relevant value as it changes, no matter
/// which surface changed it (Now Playing, Settings, the OS media session).
/// On launch the caller seeds the player from the persisted values via
/// [applyTo]. Values without a stream (the TLS CA file,
/// the user agent, the log level, the raw options) and the creation-only
/// [PlayerConfiguration] fields are recorded explicitly by the Settings
/// page.
///
/// The [Player] stays the single runtime source of truth; the UI reads
/// live values from its streams and writes through its setters. This
/// store only records and replays.
class AppSettings {
  AppSettings(this._store) {
    spectrumView.addListener(() {
      final v = spectrumView.value;
      _store.writeAll({
        'specChannels': v.channels.name,
        'specDetail': v.detail.name,
      });
    });
    outputView.addListener(() {
      final v = outputView.value;
      _store.writeAll({
        'soundView': v.shown.name,
        'specTilt': v.tilt.name,
        'specHold': v.hold,
        'gramLinear': v.linear,
      });
    });
  }

  /// Loads the persisted settings (or defaults on first run).
  static Future<AppSettings> load() async =>
      AppSettings(await SettingsStore.load());

  final SettingsStore _store;
  final List<StreamSubscription<Object?>> _subs = [];

  /// Notifies on every recorded change: the restart banner listens.
  Listenable get changes => _store;

  double _double(String k, double d) => _store.readDouble(k, d);
  int _int(String k, int d) => _store.readInt(k, d);
  bool _bool(String k, bool d) => _store.readBool(k, d);
  String _string(String k, String d) => _store.readString(k, d);
  E _enum<E extends Enum>(String k, List<E> values, E d) =>
      _store.readEnum(k, values, d);
  void _snap(String k, Object? value) => _store.write(k, value);

  // ---- Playback ---------------------------------------------------------
  double get volume => _double('volume', 50);
  double get volumeMax => _double('volumeMax', 130);
  bool get mute => _bool('mute', false);
  double get rate => _double('rate', 1);
  double get pitch => _double('pitch', 1);
  double get volumeGain => _double('volumeGain', 0);
  double get volumeGainMin => _double('volumeGainMin', -96);
  double get volumeGainMax => _double('volumeGainMax', 12);
  bool get pitchCorrection => _bool('pitchCorrection', true);
  Loop get loop => _enum('loop', Loop.values, Loop.off);
  bool get shuffle => _bool('shuffle', false);
  Gapless get gapless => _enum('gapless', Gapless.values, Gapless.weak);
  bool get prefetchPlaylist => _bool('prefetchPlaylist', false);

  ReplayGain get rgMode => _enum('rgMode', ReplayGain.values, ReplayGain.no);
  double get rgPreamp => _double('rgPreamp', 0);
  bool get rgClip => _bool('rgClip', false);
  double get rgFallback => _double('rgFallback', 0);

  ReplayGainSettings get replayGainSettings => ReplayGainSettings(
    mode: rgMode,
    preamp: rgPreamp,
    clip: rgClip,
    fallback: rgFallback,
  );

  /// The ReplayGain mode the normalization turned off, to give it back.
  ReplayGain get heldReplayGain =>
      _enum('rgHeld', ReplayGain.values, ReplayGain.no);
  void recordHeldReplayGain(ReplayGain v) => _snap('rgHeld', v.name);

  /// EBU R128 volume normalization (offline loudness scan, volume-gain).
  bool get loudnessNormalization => _bool('loudnessNormalization', false);

  /// Normalization target, LUFS. -18 = ReplayGain 2.0 reference.
  double get loudnessTargetLufs => _double('loudnessTargetLufs', -18);

  void recordLoudnessNormalization(bool v) => _snap('loudnessNormalization', v);
  void recordLoudnessTargetLufs(double v) => _snap('loudnessTargetLufs', v);

  // ---- Output -----------------------------------------------------------
  // Empty = let mpv auto-probe. mpv has no driver literally named
  // "auto": setting `ao=auto` disables audio output entirely.
  String get audioDriver => _string('audioDriver', '');
  bool get audioExclusive => _bool('audioExclusive', false);
  Format get audioFormat => _enum('audioFormat', Format.values, Format.auto);
  String get audioChannels => _string('audioChannels', 'auto');
  int get audioSampleRate => _int('audioSampleRate', 0);
  int get audioBufferMs => _int('audioBufferMs', 200);
  int get audioDelayUs => _int('audioDelayUs', 0);
  bool get audioMediaRole => _bool('audioMediaRole', true);
  bool get audioNullUntimed => _bool('audioNullUntimed', false);
  bool get audioStreamSilence => _bool('audioStreamSilence', false);
  String get audioClientName => _string('audioClientName', '');

  /// The S/PDIF passthrough codecs, as mpv names them.
  List<String> get audioSpdif => _strings('audioSpdif');

  // ---- Cache and demuxer ------------------------------------------------
  Cache get cacheMode => _enum('cacheMode', Cache.values, Cache.auto);
  int get cacheSecs => _int('cacheSecs', 3600);
  bool get cacheOnDisk => _bool('cacheOnDisk', false);
  bool get cachePause => _bool('cachePause', true);
  int get cachePauseWaitMs => _int('cachePauseWaitMs', 1000);
  bool get cachePauseInitial => _bool('cachePauseInitial', false);

  CacheSettings get cacheSettings => CacheSettings(
    mode: cacheMode,
    secs: Duration(seconds: cacheSecs),
    onDisk: cacheOnDisk,
    pause: cachePause,
    pauseWait: Duration(milliseconds: cachePauseWaitMs),
    pauseInitial: cachePauseInitial,
  );

  /// The read-ahead the player started with, before the stored settings:
  /// smaller on phones and in a browser. What a reset goes back to.
  DemuxerSettings engineDemuxer = const DemuxerSettings();

  /// The demuxer read-ahead settings; null until the user changed one, so
  /// mpv keeps its own defaults.
  DemuxerSettings? get demuxerSettings {
    if (!_store.containsKey('demuxerMaxBytes')) return null;
    const d = DemuxerSettings();
    return DemuxerSettings(
      maxBytes: _int('demuxerMaxBytes', d.maxBytes),
      maxBackBytes: _int('demuxerMaxBackBytes', d.maxBackBytes),
      readahead: Duration(
        milliseconds: _int('demuxerReadaheadMs', d.readahead.inMilliseconds),
      ),
    );
  }

  // ---- Network ----------------------------------------------------------
  int get networkTimeoutSecs => _int(
    'networkTimeoutSecs',
    const PlayerSettings().networkTimeout.inSeconds,
  );

  /// How the player tries a lost connection again, stored as the seconds
  /// before it gives up: 0 for never trying, -1 for never giving up.
  NetworkRecovery get networkRecovery => switch (_int(
    'networkRecoverySecs',
    const NetworkRecovery().giveUpAfter!.inSeconds,
  )) {
    0 => NetworkRecovery.off,
    < 0 => const NetworkRecovery(giveUpAfter: null),
    final secs => NetworkRecovery(giveUpAfter: Duration(seconds: secs)),
  };
  bool get tlsVerify => _bool('tlsVerify', true);

  /// A CA bundle to verify TLS servers against; empty for the system one.
  String get tlsCaFile => _string('tlsCaFile', '');

  /// The HTTP proxy URL for network streams; empty for none.
  String get httpProxy => _string('httpProxy', '');

  /// Whether mpv keeps an HTTP cookie jar for network streams.
  bool get cookies => _bool('cookies', false);

  /// The HLS variant picked from an adaptive playlist. A runtime setting
  /// since MPV Studio 0.3 (0.2 stored it under the same key).
  HlsBitrate get hlsBitrate =>
      _enum('hlsBitrate', HlsBitrate.values, HlsBitrate.max);

  /// The HTTP User-Agent for every stream that does not bring its own
  /// header; empty for mpv's default.
  String get userAgent => _string('userAgent', '');

  /// The TLS CA file has no stream to observe: the Settings field records
  /// it here (and calls the player setter).
  void recordTlsCaFile(String v) => _snap('tlsCaFile', v);

  /// The user agent is set through a raw property, with no stream.
  void recordUserAgent(String v) => _snap('userAgent', v);

  /// The value of an engine option the kit has no setter for.
  String engineValue(EngineSetting e) => _string(e.key, e.fallback);

  void recordEngineValue(EngineSetting e, String v) => _snap(e.key, v);

  // ---- Controls and files -----------------------------------------------
  ControlSteps get controlSteps {
    const d = ControlSteps();
    return ControlSteps(
      seek: Duration(seconds: _int('stepSeek', d.seek.inSeconds).clamp(1, 60)),
      skip: Duration(seconds: _int('stepSkip', d.skip.inSeconds).clamp(1, 60)),
      volume: _double('stepVolume', d.volume).clamp(1, 20),
      rate: _double('stepRate', d.rate).clamp(0.01, 0.5),
    );
  }

  /// Records [v] and puts it in use.
  void recordControlSteps(ControlSteps v) {
    _store.writeAll({
      'stepSeek': v.seek.inSeconds,
      'stepSkip': v.skip.inSeconds,
      'stepVolume': v.volume,
      'stepRate': v.rate,
    });
    ControlSteps.now.value = v;
  }

  /// Whether opening one file on an empty queue queues its folder too.
  bool get queueFolder => _bool('queueFolder', false);
  void recordQueueFolder(bool v) {
    _snap('queueFolder', v);
    QueueController.wholeFolder = v;
  }

  // ---- Advanced ---------------------------------------------------------
  /// The severity the engine log reaches the Console at.
  LogLevel get logLevel => _enum('logLevel', LogLevel.values, LogLevel.info);
  void recordLogLevel(LogLevel v) => _snap('logLevel', v.name);

  /// Extra mpv options written with `setRawProperty` on every launch, in
  /// order, as name and value.
  List<EngineOption> get rawOptions => readEngineOptions(_store['rawOptions']);

  void recordRawOptions(List<EngineOption> options) => _snap('rawOptions', [
    for (final (name, value) in options) [name, value],
  ]);

  /// The engine options as the editor last applied them, comments and
  /// blank lines kept; written out from [rawOptions] when those changed
  /// another way (an undo, a reset).
  String get rawOptionsText =>
      engineOptionsText(_store['rawOptionsText'], rawOptions);

  /// Records [text] as the editor shows it and [options], what it sets.
  void recordRawOptionsText(String text, List<EngineOption> options) {
    _snap('rawOptionsText', text);
    recordRawOptions(options);
  }

  /// The options the running player was given ([applyTo]); null before.
  List<EngineOption>? _launchedRawOptions;

  /// Whether the engine options changed since the player started: they
  /// apply when it starts again.
  bool get rawOptionsPending {
    final launched = _launchedRawOptions;
    return launched != null && !listEquals(launched, rawOptions);
  }

  // ---- Creation-only PlayerConfiguration fields -------------------------
  // Read ONCE when the Player is constructed (startAudioEngine): there is
  // no runtime setter. The Settings page records them here and offers to
  // restart the player ([RestartSetting.pending]).
  bool get resumePlayback => _bool('resumePlayback', true);
  // Empty string = use mpv's default location.
  String get watchLaterDir => _string('watchLaterDir', '');
  bool get forceSeekable => _bool('forceSeekable', false);
  bool get normalizeDownmix => _bool('normalizeDownmix', false);
  String get demuxerCacheDir => _string('demuxerCacheDir', '');

  void recordResumePlayback(bool v) {
    _snap('resumePlayback', v);
    if (!v) _snap('queue', null);
  }

  void recordWatchLaterDir(String v) => _snap('watchLaterDir', v);
  void recordForceSeekable(bool v) => _snap('forceSeekable', v);
  void recordNormalizeDownmix(bool v) => _snap('normalizeDownmix', v);
  void recordDemuxerCacheDir(String v) => _snap('demuxerCacheDir', v);

  /// The build-time configuration assembled from the persisted values,
  /// passed to the [Player] constructor in `startAudioEngine`.
  PlayerConfiguration get playerConfiguration => PlayerConfiguration(
    initialVolume: volume,
    autoPlay: true,
    logLevel: logLevel,
    resumePlayback: resumePlayback,
    watchLaterDir: watchLaterDir.isEmpty ? null : watchLaterDir,
    forceSeekable: forceSeekable,
    hlsBitrate: hlsBitrate,
    normalizeDownmix: normalizeDownmix,
    demuxerCacheDir: demuxerCacheDir.isEmpty ? null : demuxerCacheDir,
  );

  // ---- Appearance and app ----------------------------------------------
  /// The app theme: dark (the default), light, or following the system.
  /// Read at launch; the theme controller records changes through
  /// [recordThemeMode].
  ThemeMode get themeMode =>
      _enum('themeMode', ThemeMode.values, ThemeMode.dark);
  void recordThemeMode(ThemeMode v) => _snap('themeMode', v.name);

  /// Whether the welcome screen was completed or skipped.
  bool get onboarded => _bool('onboarded', false);
  void recordOnboarded(bool v) => _snap('onboarded', v);

  Cover get coverArtAuto => _enum('coverArtAuto', Cover.values, Cover.no);

  WindowFunction get specWindow =>
      _enum('specWindow', WindowFunction.values, WindowFunction.hann);
  int get specFft => _int('specFft', 2048);
  int get specBands => _int('specBands', 64);
  double get specAttack => _double('specAttack', 0.5).clamp(0.0, 1.0);
  double get specRelease => _double('specRelease', 0.1).clamp(0.0, 1.0);
  double get specLowHz => _double('specLowHz', 20);
  double get specHighHz => _double('specHighHz', 20000);
  double get specMinDb => _double('specMinDb', kSpectrumFloorDb);
  double get specMaxDb => _double('specMaxDb', kSpectrumCeilingDb);

  /// The channels the spectra show and how finely, kept as it changes.
  late final spectrumView = ValueNotifier(
    SpectrumView(
      channels: _enum(
        'specChannels',
        SpectrumChannels.values,
        SpectrumChannels.all,
      ),
      detail: _enum('specDetail', SpectrumDetail.values, SpectrumDetail.full),
    ),
  );

  /// Which picture of the sound Now Playing shows and how it is drawn,
  /// kept as it changes.
  late final outputView = ValueNotifier(
    OutputView(
      shown: _enum('soundView', SoundView.values, SoundView.spectrum),
      tilt: _enum('specTilt', SpectrumTilt.values, SpectrumTilt.fourHalf),
      hold: _bool('specHold', true),
      linear: _bool('gramLinear', false),
    ),
  );

  SpectrumSettings get spectrumSettings => withUsableRanges(
    SpectrumSettings(
      window: specWindow,
      fftSize: specFft,
      bandCount: specBands,
      bandLowHz: specLowHz,
      bandHighHz: specHighHz,
      attackSmoothing: specAttack,
      releaseSmoothing: specRelease,
      minDb: specMinDb,
      maxDb: specMaxDb,
    ),
    chosen: _bool('specFull', false),
  );

  // ---- OS media session -------------------------------------------------
  // The full capability set, in the order the Session page shows them.
  static const _defaultSessionActions = <MediaAction>[
    MediaAction.play,
    MediaAction.pause,
    MediaAction.playPause,
    MediaAction.stop,
    MediaAction.next,
    MediaAction.previous,
    MediaAction.seek,
    MediaAction.fastForward,
    MediaAction.rewind,
    MediaAction.setRepeatMode,
    MediaAction.setShuffle,
    MediaAction.setPlaybackRate,
    MediaAction.like,
  ];

  /// Whether the OS media session is published at all.
  bool get sessionOn => _bool('sessionOn', true);

  /// The user's ordered set of advertised [MediaAction]s. Absent key:
  /// the full default set; an empty stored list is a valid "none".
  List<MediaAction> get sessionActions {
    final raw = _store['sessionActions'];
    if (raw is! List) return List.of(_defaultSessionActions);
    return [
      for (final n in raw)
        for (final a in MediaAction.values)
          if (a.name == n) a,
    ];
  }

  /// Interval (seconds) the OS "skip forward" and "skip back" buttons jump
  /// when [MediaAction.fastForward] and [MediaAction.rewind] are
  /// advertised.
  int get sessionFastForwardSecs => _int('sessionFfSecs', 30);
  int get sessionRewindSecs => _int('sessionRwSecs', 10);

  /// How playback reacts to an OS audio interruption (a call, Siri, an
  /// alarm). Honoured on iOS and Android only (a no-op on desktop).
  InterruptionPolicy get sessionInterruption => _enum(
    'sessionInterruption',
    InterruptionPolicy.values,
    InterruptionPolicy.pauseAndResume,
  );

  /// Whether playback goes along with other apps' audio instead of taking
  /// it over. Honoured on iOS and Android only.
  bool get sessionMix => _bool('sessionMix', false);

  /// Builds the session config the app advertises from [actions], keeping
  /// the rate ladder and identity. The skip intervals and interruption
  /// policy default to the persisted values but can be overridden for a
  /// live edit. Shared by [mediaSession] (launch) and the Session settings
  /// (live).
  MediaSession composeMediaSession(
    Iterable<MediaAction> actions, {
    int? fastForwardSecs,
    int? rewindSecs,
    InterruptionPolicy? interruptionPolicy,
    bool? mixWithOthers,
  }) => MediaSession(
    mixWithOthers: mixWithOthers ?? sessionMix,
    artwork: MediaSessionArtwork.embedded,
    actions: actions.toSet(),
    interruptionPolicy: interruptionPolicy ?? sessionInterruption,
    fastForwardInterval: Duration(
      seconds: fastForwardSecs ?? sessionFastForwardSecs,
    ),
    rewindInterval: Duration(seconds: rewindSecs ?? sessionRewindSecs),
    supportedPlaybackRates: const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0],
    appName: 'MPV Studio',
    // Where a Linux desktop finds the icon beside the media controls.
    desktopEntry: 'studio.mpv.mpv_studio',
  );

  /// The session to publish on launch, or `null` when disabled.
  MediaSession? get mediaSession =>
      sessionOn ? composeMediaSession(sessionActions) : null;

  /// The Session settings record their edits explicitly (the advertised
  /// set isn't reconstructable from the unordered live stream).
  void recordSession({
    required bool on,
    required List<MediaAction> actions,
    required int fastForwardSecs,
    required int rewindSecs,
    required InterruptionPolicy interruption,
    required bool mix,
  }) => _store.writeAll({
    'sessionOn': on,
    'sessionActions': [for (final a in actions) a.name],
    'sessionFfSecs': fastForwardSecs,
    'sessionRwSecs': rewindSecs,
    'sessionInterruption': interruption.name,
    'sessionMix': mix,
  });

  // ---- Effects ----------------------------------------------------------
  /// The persisted effects chain, in order. Reads the blob of MPV Studio
  /// 0.2 too, which the next change rewrites in the current format.
  /// A chain that cannot be read is dropped rather than stopping the
  /// launch.
  List<AudioEffect> get effects {
    try {
      return EffectsCodec.decode(_store['effects']);
    } on Object catch (e) {
      StudioLog.write(
        'persisted effects chain unreadable: $e',
        level: LogLevel.warn,
      );
      return const [];
    }
  }

  /// While true the chain on `stream.audioEffects` is not recorded: the
  /// rack's global bypass plays a switched-off copy of the chain, and
  /// records the user's chain itself through [recordEffects].
  bool holdEffects = false;

  /// Records the effects chain explicitly.
  void recordEffects(List<AudioEffect> fx) =>
      _snap('effects', EffectsCodec.encode(fx));

  /// The effects chains saved under a name, in the order they were saved.
  /// A chain that cannot be read is left out.
  Map<String, List<AudioEffect>> get savedChains {
    final raw = _store['savedChains'];
    if (raw is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in raw.entries)
        if (key is String) key: EffectsCodec.decode(value),
    };
  }

  /// Records [chains]. A chain that reads back as it is stored keeps the
  /// stored form, so stages this build cannot read (from a newer one)
  /// are not lost when another chain is saved.
  void recordSavedChains(Map<String, List<AudioEffect>> chains) {
    final stored = _store['savedChains'];
    final before = stored is Map ? stored : const {};
    _snap('savedChains', {
      for (final MapEntry(:key, :value) in chains.entries)
        key:
            before[key] != null &&
                listEquals(EffectsCodec.decode(before[key]), value)
            ? before[key]
            : EffectsCodec.encode(value),
    });
  }

  // ---- Queue and places -------------------------------------------------

  /// Keeps the queue as it changes, for the next launch.
  /// Only with Resume on: off, nothing is kept and what was is dropped.
  ///
  /// The player starts out empty and says so: the queue of the last session
  /// stays until this one has a queue of its own.
  void watchQueue(PlayerApi p) {
    var queued = false;
    _subs.add(
      p.stream.playlist.listen((q) {
        if (q.items.isNotEmpty) queued = true;
        if (!resumePlayback) {
          _snap('queue', null);
        } else if (queued) {
          _store.writeLater('queue', () => encodeQueue(q));
        }
      }),
    );
  }

  /// The entries of the queue of the last session.
  List<Media> get savedQueue => decodeQueue(_store['queue'])?.items ?? const [];

  /// Loads the queue of the last session on [p], paused on its entry.
  /// Where that cannot be opened, see `RestoredPlace`.
  Future<void> restoreQueue(PlayerApi p) async {
    final queue = decodeQueue(_store['queue']);
    if (queue == null || p.state.playback.playlist.items.isNotEmpty) return;
    await p.openAll(queue.items, index: queue.index, play: false);
  }

  /// A place in the app kept between launches (the section, the open
  /// settings group), or null.
  T? uiValue<T>(String name) {
    final ui = _store['ui'];
    if (ui is! Map) return null;
    final value = ui[name];
    if (T == double && value is num) return value.toDouble() as T;
    return value is T ? value : null;
  }

  void recordUiValue(String name, Object? value) {
    final ui = _store['ui'];
    _snap('ui', {
      ...?(ui is Map ? ui.cast<String, Object?>() : null),
      name: value,
    });
  }

  // ---- Lifecycle --------------------------------------------------------

  /// Writes what is pending at once, without the debounce: the app is
  /// going to the background, where a phone may end it without notice.
  Future<void> saveNow() => _store.flush();
  List<String> _strings(String k) {
    final raw = _store[k];
    return raw is List ? [for (final e in raw) ?(e is String ? e : null)] : [];
  }

  /// The keys a reset keeps: the theme, the welcome screen choice and the
  /// saved effects chains (the user's own work, not a setting).
  static const _keptOnReset = {'themeMode', 'onboarded', 'savedChains'};

  /// Stops recording and forgets every value but the theme, the welcome
  /// screen choice and the saved chains, saved at once. Restart the player afterwards
  /// so the defaults take effect.
  Future<void> resetToDefaults() async {
    await _detach();
    _store.clear(keep: _keptOnReset);
    await _store.flush();
  }

  /// Every value as it is now, for [restore] after a reset.
  Map<String, Object?> snapshot() => _store.copy();

  /// Stops recording and puts back the values of a [snapshot], saved at
  /// once. Restart the player afterwards so they take effect.
  Future<void> restore(Map<String, Object?> snapshot) async {
    await _detach();
    _store.replaceAll(snapshot);
    await _store.flush();
  }

  Future<void> _detach() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
  }

  /// Cancels observers and flushes any pending write.
  Future<void> dispose() async {
    await _detach();
    await _store.close();
  }
}
