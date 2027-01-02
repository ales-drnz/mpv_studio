import 'dart:async';

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/output_view.dart';
import '../../audio/resampler.dart';
import '../../audio/spectrum.dart';
import '../../studio/control_steps.dart';
import '../../studio/engine_setting.dart';
import '../stream/library/server_quality.dart';
import '../stream/library/stream_options.dart';
import '../stream/media_server.dart';
import 'sections/connection_section.dart' show ConnectionSection;
import 'settings_scope.dart';

/// What the Settings page knows of one setting's value.
class SettingValue {
  const SettingValue({
    required this.read,
    required this.fallback,
    required this.write,
    this.format,
  });

  /// The value now.
  final Object? Function(SettingsScope s) read;

  /// The value of a fresh install.
  final Object? Function(SettingsScope s) fallback;

  /// Sets [v], as the row does. The player calls are made directly: run
  /// the returned future through the scope's guard, as the rows do.
  final Future<void> Function(SettingsScope s, Object? v) write;

  /// The value as the row shows it, for "60 s"; toString without.
  final String Function(Object? v)? format;

  bool modified(SettingsScope s) => !_same(read(s), fallback(s));
  Future<void> reset(SettingsScope s) => write(s, fallback(s));
  String show(Object? v) => format?.call(v) ?? '$v';
}

/// Whether two values of a setting are the same, as "modified" reads
/// them.
bool sameSettingValue(Object? a, Object? b) => _same(a, b);

/// Whether [a] and [b] are the same value: doubles within 1e-9, an empty
/// string as null, lists and sets element by element.
bool _same(Object? a, Object? b) {
  if (a == '') a = null;
  if (b == '') b = null;
  if (a is double && b is double) return (a - b).abs() < 1e-9;
  if (a is Duration && b is Duration) {
    return a.inMicroseconds == b.inMicroseconds;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) return a.length == b.length && a.containsAll(b);
  return a == b;
}

// ---- Helpers ------------------------------------------------------------

/// A value the row keeps in the player's settings.
SettingValue _player<T>(
  T Function(PlayerSettings p) read,
  T fallback,
  Future<void> Function(PlayerApi p, T v) write, {
  String Function(T v)? format,
}) => SettingValue(
  read: (s) => read(s.player.state.settings),
  fallback: (_) => fallback,
  write: (s, v) => write(s.player, v as T),
  format: format == null ? null : (v) => format(v as T),
);

/// A value the row keeps in the persisted [AppSettings] only.
SettingValue _app<T>(
  T Function(SettingsScope s) read,
  T fallback,
  FutureOr<void> Function(SettingsScope s, T v) write, {
  String Function(T v)? format,
}) => SettingValue(
  read: read,
  fallback: (_) => fallback,
  write: (s, v) async => write(s, v as T),
  format: format == null ? null : (v) => format(v as T),
);

/// One field of the cache settings, written as the row does: a copy of the
/// current settings with it changed.
SettingValue _cache<T>(
  T Function(CacheSettings c) read,
  T fallback,
  CacheSettings Function(CacheSettings c, T v) change, {
  String Function(T v)? format,
}) => _player<T>(
  (p) => read(p.cache),
  fallback,
  (p, v) => p.setCache(change(p.state.settings.cache, v)),
  format: format,
);

SettingValue _demuxer<T>(
  T Function(DemuxerSettings d) read,
  DemuxerSettings Function(DemuxerSettings d, T v) change, {
  required String Function(T v) format,
}) => SettingValue(
  read: (s) => read(s.player.state.settings.demuxer),
  fallback: (s) => read(s.settings.engineDemuxer),
  write: (s, v) =>
      s.player.setDemuxer(change(s.player.state.settings.demuxer, v as T)),
  format: (v) => format(v as T),
);

SettingValue _replayGain<T>(
  T Function(ReplayGainSettings r) read,
  T fallback,
  ReplayGainSettings Function(ReplayGainSettings r, T v) change, {
  String Function(T v)? format,
}) => _player<T>(
  (p) => read(p.replayGain),
  fallback,
  (p, v) => p.setReplayGain(change(p.state.settings.replayGain, v)),
  format: format,
);

SettingValue _spectrum<T>(
  T Function(SpectrumSettings x) read,
  T fallback,
  SpectrumSettings Function(SpectrumSettings x, T v) change, {
  String Function(T v)? format,
}) => _player<T>(
  (p) => read(p.spectrum),
  fallback,
  (p, v) async => p.setSpectrum(change(p.state.settings.spectrum, v)),
  format: format,
);

SettingValue _output<T>(
  T Function(OutputView o) read,
  T fallback,
  OutputView Function(OutputView o, T v) change, {
  String Function(T v)? format,
}) => _app<T>(
  (s) => read(s.settings.outputView.value),
  fallback,
  (s, v) =>
      s.settings.outputView.value = change(s.settings.outputView.value, v),
  format: format,
);

/// Sets the engine option of [e] to [value], and keeps it once the engine
/// took it.
Future<void> writeEngineSetting(
  SettingsScope s,
  EngineSetting e,
  String value,
) async {
  await s.player.setRawProperty(e.option, value);
  s.settings.recordEngineValue(e, value);
}

SettingValue _engine(EngineSetting e, {String Function(String v)? format}) =>
    _app<String>(
      (s) => s.settings.engineValue(e),
      e.fallback,
      (s, v) => writeEngineSetting(s, e, v),
      format: format,
    );

/// The playback quality of the server [kind], as the library keeps it.
StreamOptions serverQualityOf(SettingsScope s, ServerKind kind) =>
    ServerQuality.read(
      kind,
      s.settings.uiValue<String>(ServerQuality.key(kind)),
    );

Future<void> writeServerQuality(
  SettingsScope s,
  ServerKind kind,
  StreamOptions o,
) async {
  s.settings.recordUiValue(ServerQuality.key(kind), encodeStreamOptions(o));
  ServerQuality.changed.value++;
}

SettingValue _quality(ServerKind kind) => _app<StreamOptions>(
  (s) => serverQualityOf(s, kind),
  ServerQuality.fallback(kind),
  (s, v) => writeServerQuality(s, kind, v),
  format: describeStreamOptions,
);

/// Records the session with one part changed and publishes it, as the
/// Session section's edit does.
Future<void> _session(
  SettingsScope s, {
  bool? on,
  List<MediaAction>? actions,
  InterruptionPolicy? interruption,
  bool? mix,
}) {
  final st = s.settings;
  final o = on ?? st.sessionOn;
  final a = actions ?? st.sessionActions;
  final i = interruption ?? st.sessionInterruption;
  final m = mix ?? st.sessionMix;
  st.recordSession(
    on: o,
    actions: a,
    fastForwardSecs: st.sessionFastForwardSecs,
    rewindSecs: st.sessionRewindSecs,
    interruption: i,
    mix: m,
  );
  return s.player.setMediaSession(
    o
        ? st.composeMediaSession(a, interruptionPolicy: i, mixWithOthers: m)
        : null,
  );
}

/// The advertised session actions of a fresh install: AppSettings' own
/// default set, which is private there (the registry test checks they
/// agree).
const _defaultSessionActions = <MediaAction>[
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

// The engine's own defaults, for the values the launch does not seed.
const _kit = PlayerSettings();

/// How long the player tries to reach a server again, in words.
String networkRecoveryLabel(NetworkRecovery r) => switch (r) {
  NetworkRecovery(enabled: false) => 'Off',
  NetworkRecovery(giveUpAfter: null) => 'No limit',
  NetworkRecovery(:final giveUpAfter?) =>
    giveUpAfter.inSeconds % 60 == 0
        ? '${giveUpAfter.inMinutes} min'
        : '${giveUpAfter.inSeconds} s',
};
const _mib = 1024 * 1024;

String _x(double v) => '${v.toStringAsFixed(2)}x';
String _db1(double v) => '${v.toStringAsFixed(1)} dB';
String _db0(double v) => '${v.toStringAsFixed(0)} dB';
String _onOff(bool v) => v ? 'on' : 'off';
String _path(String v) => v.isEmpty ? 'default' : v;
String _ms(Duration d) => '${d.inMilliseconds} ms';
String _secs1(Duration d) => '${(d.inMicroseconds / 1e6).toStringAsFixed(1)} s';
String _mibs(int b) => '${(b / _mib).round()} MiB';

/// By entry id; entries that are actions (restart, reset, about, licenses,
/// buttons that add/rescan/save/clear/reload, welcome) are absent, and so
/// are the live readings with no default of a fresh install (the OS mixer's
/// volume and mute, the current file's audio track).
///
/// The fallbacks are what a fresh install runs with: AppSettings' defaults
/// for what the launch seeds into the player ([AppSettingsSync.applyTo]),
/// the engine's [PlayerSettings] defaults for what it leaves alone.
final Map<String, SettingValue> kSettingValues = {
  // ---- Listening: playback ------------------------------------------------
  'speed': _player<double>(
    (p) => p.rate,
    1,
    (p, v) => p.setRate(v),
    format: _x,
  ),
  'pitch': _player<double>(
    (p) => p.pitch,
    1,
    (p, v) => p.setPitch(v),
    format: _x,
  ),
  'pitchCorrection': _player<bool>(
    (p) => p.pitchCorrection,
    true,
    (p, v) => p.setPitchCorrection(v),
    format: _onOff,
  ),
  'repeat': SettingValue(
    read: (s) => s.player.state.playback.loop,
    fallback: (_) => Loop.off,
    write: (s, v) => s.player.setLoop(v as Loop),
    format: (v) => switch (v as Loop) {
      Loop.off => 'Off',
      Loop.file => 'Track',
      Loop.playlist => 'Queue',
    },
  ),
  'shuffle': SettingValue(
    read: (s) => s.player.state.playback.shuffle,
    fallback: (_) => false,
    write: (s, v) => s.player.setShuffle(v as bool),
    format: (v) => _onOff(v as bool),
  ),
  'gapless': _player<Gapless>(
    (p) => p.gapless,
    Gapless.weak,
    (p, v) => p.setGapless(v),
    format: (v) => switch (v) {
      Gapless.no => 'Off',
      Gapless.weak => 'Weak',
      Gapless.yes => 'Strict',
    },
  ),

  // ---- Listening: volume --------------------------------------------------
  'volumeLimit': _player<double>(
    (p) => p.volumeMax,
    130,
    (p, v) => p.setVolumeMax(v),
    format: (v) => '${v.round()}%',
  ),
  'volumeGain': _player<double>(
    (p) => p.volumeGain,
    0,
    (p, v) => p.setVolumeGain(v),
    format: _db1,
  ),
  'gainFloor': _player<double>(
    (p) => p.volumeGainMin,
    -96,
    (p, v) => p.setVolumeGainMin(v),
    format: _db0,
  ),
  'gainCeiling': _player<double>(
    (p) => p.volumeGainMax,
    12,
    (p, v) => p.setVolumeGainMax(v),
    format: _db0,
  ),

  // ---- Listening: controls and files --------------------------------------
  'keySeek': _app<Duration>(
    (s) => s.settings.controlSteps.seek,
    const Duration(seconds: 5),
    (s, v) {
      final c = s.settings.controlSteps;
      s.settings.recordControlSteps(
        ControlSteps(seek: v, skip: c.skip, volume: c.volume, rate: c.rate),
      );
    },
    format: (v) => '${v.inSeconds} s',
  ),
  'skipStep': _app<Duration>(
    (s) => s.settings.controlSteps.skip,
    const Duration(seconds: 10),
    (s, v) {
      final c = s.settings.controlSteps;
      s.settings.recordControlSteps(
        ControlSteps(seek: c.seek, skip: v, volume: c.volume, rate: c.rate),
      );
    },
    format: (v) => '${v.inSeconds} s',
  ),
  'volumeStep': _app<double>((s) => s.settings.controlSteps.volume, 5, (s, v) {
    final c = s.settings.controlSteps;
    s.settings.recordControlSteps(
      ControlSteps(seek: c.seek, skip: c.skip, volume: v, rate: c.rate),
    );
  }, format: (v) => '${v.round()}%'),
  'speedStep': _app<double>((s) => s.settings.controlSteps.rate, 0.1, (s, v) {
    final c = s.settings.controlSteps;
    s.settings.recordControlSteps(
      ControlSteps(seek: c.seek, skip: c.skip, volume: c.volume, rate: v),
    );
  }, format: (v) => '${v}x'),
  'queueFolder': _app<bool>(
    (s) => s.settings.queueFolder,
    false,
    (s, v) => s.settings.recordQueueFolder(v),
    format: _onOff,
  ),
  'audioLanguages': _engine(
    EngineSetting.audioLanguages,
    format: (v) => v.isEmpty ? 'any' : v,
  ),
  'companionAudio': _engine(
    EngineSetting.companionAudio,
    format: (v) => switch (v) {
      'exact' => 'Same name',
      'fuzzy' => 'Similar',
      'all' => 'All',
      _ => 'Off',
    },
  ),

  // ---- Listening: resume --------------------------------------------------
  'resume': _app<bool>(
    (s) => s.settings.resumePlayback,
    true,
    (s, v) => s.settings.recordResumePlayback(v),
    format: _onOff,
  ),
  'resumeFolder': _app<String>(
    (s) => s.settings.watchLaterDir,
    '',
    (s, v) => s.settings.recordWatchLaterDir(v),
    format: _path,
  ),

  // ---- Listening: loudness and ReplayGain ---------------------------------
  'normalize': _app<bool>(
    (s) => s.normalizer.enabled,
    false,
    (s, v) => s.normalizer.setEnabled(v),
    format: _onOff,
  ),
  'normalizeTarget': _app<double>(
    (s) => s.normalizer.targetLufs,
    -18,
    (s, v) => s.normalizer.setTargetLufs(v),
    format: (v) => '${v.toStringAsFixed(0)} LUFS',
  ),
  'replayGainMode': _replayGain<ReplayGain>(
    (r) => r.mode,
    ReplayGain.no,
    (r, v) => r.copyWith(mode: v),
    format: (v) => switch (v) {
      ReplayGain.no => 'Off',
      ReplayGain.track => 'Track',
      ReplayGain.album => 'Album',
    },
  ),
  'replayGainPreamp': _replayGain<double>(
    (r) => r.preamp,
    0,
    (r, v) => r.copyWith(preamp: v),
    format: _db1,
  ),
  'replayGainFallback': _replayGain<double>(
    (r) => r.fallback,
    0,
    (r, v) => r.copyWith(fallback: v),
    format: _db1,
  ),
  'replayGainClip': _replayGain<bool>(
    (r) => r.clip,
    false,
    (r, v) => r.copyWith(clip: v),
    format: _onOff,
  ),
  'normalizeDownmix': _app<bool>(
    (s) => s.settings.normalizeDownmix,
    false,
    (s, v) => s.settings.recordNormalizeDownmix(v),
    format: _onOff,
  ),

  'ac3Compression': _engine(
    EngineSetting.ac3Compression,
    format: (v) => '${((double.tryParse(v) ?? 0) * 100).round()}%',
  ),

  // ---- Listening: visualizer, cover art -----------------------------------
  'fftWindow': _spectrum<WindowFunction>(
    (x) => x.window,
    WindowFunction.hann,
    (x, v) => x.copyWith(window: v),
    format: (v) => switch (v) {
      WindowFunction.hann => 'Hann',
      WindowFunction.blackmanHarris => 'Blackman-Harris',
      WindowFunction.rectangular => 'Rectangular',
    },
  ),
  'fftSize': _spectrum<int>(
    (x) => x.fftSize,
    2048,
    (x, v) => x.copyWith(fftSize: v),
  ),
  'spectrumChannels': _app<SpectrumChannels>(
    (s) => s.settings.spectrumView.value.channels,
    SpectrumChannels.all,
    (s, v) => s.settings.spectrumView.value = s.settings.spectrumView.value
        .copyWith(channels: v),
    format: (v) => v.label,
  ),
  'spectrumDetail': _app<SpectrumDetail>(
    (s) => s.settings.spectrumView.value.detail,
    SpectrumDetail.full,
    (s, v) => s.settings.spectrumView.value = s.settings.spectrumView.value
        .copyWith(detail: v),
    format: (v) => v.label,
  ),
  'spectrumTilt': _output<SpectrumTilt>(
    (o) => o.tilt,
    const OutputView().tilt,
    (o, v) => o.copyWith(tilt: v),
    format: (v) => v.label,
  ),
  'spectrumHold': _output<bool>(
    (o) => o.hold,
    const OutputView().hold,
    (o, v) => o.copyWith(hold: v),
    format: _onOff,
  ),
  'spectrogramScale': _output<bool>(
    (o) => o.linear,
    const OutputView().linear,
    (o, v) => o.copyWith(linear: v),
    format: (v) => v ? 'Linear' : 'Logarithmic',
  ),
  'spectrumRise': _spectrum<double>(
    (x) => x.attackSmoothing,
    0.5,
    (x, v) => x.copyWith(attackSmoothing: v),
    format: (v) => v.toStringAsFixed(2),
  ),
  'spectrumFall': _spectrum<double>(
    (x) => x.releaseSmoothing,
    0.1,
    (x, v) => x.copyWith(releaseSmoothing: v),
    format: (v) => v.toStringAsFixed(2),
  ),
  'spectrumFloor': _spectrum<double>(
    (x) => x.minDb,
    kSpectrumFloorDb,
    (x, v) => x.copyWith(minDb: v),
    format: _db0,
  ),
  'spectrumCeiling': _spectrum<double>(
    (x) => x.maxDb,
    kSpectrumCeilingDb,
    (x, v) => x.copyWith(maxDb: v),
    format: _db0,
  ),
  'spectrumLow': _spectrum<double>(
    (x) => x.bandLowHz,
    20,
    (x, v) => x.copyWith(bandLowHz: v),
    format: (v) => '${v.round()} Hz',
  ),
  'spectrumHigh': _spectrum<double>(
    (x) => x.bandHighHz,
    20000,
    (x, v) => x.copyWith(bandHighHz: v),
    format: (v) =>
        '${(v / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kHz',
  ),
  'coverArt': _player<Cover>(
    (p) => p.coverArtAuto,
    Cover.no,
    (p, v) => p.setCoverArtAuto(v),
    format: (v) => switch (v) {
      Cover.no => 'Off',
      Cover.exact => 'Exact',
      Cover.fuzzy => 'Fuzzy',
      Cover.all => 'All',
    },
  ),

  // ---- Listening: OS media session ----------------------------------------
  'sessionPublish': _app<bool>(
    (s) => s.settings.sessionOn,
    true,
    (s, v) => _session(s, on: v),
    format: _onOff,
  ),
  'sessionInterruption': _app<InterruptionPolicy>(
    (s) => s.settings.sessionInterruption,
    InterruptionPolicy.pauseAndResume,
    (s, v) => _session(s, interruption: v),
    format: (v) => switch (v) {
      InterruptionPolicy.pauseAndResume => 'Pause and resume',
      InterruptionPolicy.pauseOnly => 'Pause only',
      InterruptionPolicy.keepPlaying => 'Keep playing',
    },
  ),
  'sessionMix': _app<bool>(
    (s) => s.settings.sessionMix,
    false,
    (s, v) => _session(s, mix: v),
    format: _onOff,
  ),
  'sessionControls': SettingValue(
    read: (s) => s.settings.sessionActions,
    fallback: (_) => _defaultSessionActions,
    write: (s, v) => _session(s, actions: List.of(v! as List<MediaAction>)),
    format: (v) => [for (final a in v! as List<MediaAction>) a.name].join(', '),
  ),

  // ---- Listening: appearance ----------------------------------------------
  // The row writes through the ThemeController, which records the mode;
  // the scope has no controller, so this records it alone.
  'theme': _app<ThemeMode>(
    (s) => s.settings.themeMode,
    ThemeMode.dark,
    (s, v) => s.settings.recordThemeMode(v),
    format: (v) => switch (v) {
      ThemeMode.dark => 'Dark',
      ThemeMode.light => 'Light',
      ThemeMode.system => 'System',
    },
  ),

  // ---- Output: device -----------------------------------------------------
  'device': SettingValue(
    read: (s) => s.player.state.output.audioDevice,
    fallback: (_) => Device.auto,
    write: (s, v) => s.player.setAudioDevice(v! as Device),
    format: (v) => (v! as Device).description,
  ),
  'exclusive': _player<bool>(
    (p) => p.audioExclusive,
    false,
    (p, v) => p.setAudioExclusive(v),
    format: _onOff,
  ),
  'sampleFormat': _player<Format>(
    (p) => p.audioFormat,
    Format.auto,
    (p, v) => p.setAudioFormat(v),
    format: (v) => v.mpvValue,
  ),
  'channels': _player<Channels>(
    (p) => p.audioChannels,
    Channels.auto,
    (p, v) => p.setAudioChannels(v),
    format: (v) => v.mpvValue,
  ),
  'sampleRate': _player<int>(
    (p) => p.audioSampleRate,
    0,
    (p, v) => p.setAudioSampleRate(v),
    format: (v) => v == 0 ? 'auto' : '${(v / 1000).toStringAsFixed(1)} kHz',
  ),
  'outputBuffer': _player<Duration>(
    (p) => p.audioBuffer,
    const Duration(milliseconds: 200),
    (p, v) => p.setAudioBuffer(v),
    format: _ms,
  ),
  'audioDelay': _player<Duration>(
    (p) => p.audioDelay,
    Duration.zero,
    (p, v) => p.setAudioDelay(v),
    format: (v) => '${(v.inMicroseconds / 1e6).toStringAsFixed(3)} s',
  ),
  // AppSettings' default (on), seeded at launch; the engine's is off.
  'mediaRole': _player<bool>(
    (p) => p.audioMediaRole,
    true,
    (p, v) => p.setAudioMediaRole(v),
    format: _onOff,
  ),

  // ---- Output: driver and passthrough -------------------------------------
  'driver': _player<String>(
    (p) => p.audioDriver,
    '',
    (p, v) => p.setAudioDriver(v),
    format: (v) => v.isEmpty ? 'auto' : v,
  ),
  'nullFallback': _engine(
    EngineSetting.nullFallback,
    format: (v) => _onOff(v == 'yes'),
  ),
  'nullUntimed': _player<bool>(
    (p) => p.audioNullUntimed,
    false,
    (p, v) => p.setAudioNullUntimed(v),
    format: _onOff,
  ),
  'streamSilence': _player<bool>(
    (p) => p.audioStreamSilence,
    false,
    (p, v) => p.setAudioStreamSilence(v),
    format: _onOff,
  ),
  'spdif': SettingValue(
    read: (s) => s.player.state.settings.audioSpdif,
    fallback: (_) => const <Spdif>{},
    write: (s, v) => s.player.setAudioSpdif({...v! as Set<Spdif>}),
    format: (v) {
      final codecs = v! as Set<Spdif>;
      return codecs.isEmpty
          ? 'off'
          : [for (final c in codecs) c.mpvValue].join(', ');
    },
  ),
  // Not seeded while AppSettings holds none: the engine's own name.
  'clientName': _player<String>(
    (p) => p.audioClientName,
    _kit.audioClientName,
    (p, v) => p.setAudioClientName(v),
  ),

  // One value for the five rows: a quality is all of them.
  'resampler': SettingValue(
    read: (s) => ResamplerSettings.parse(
      s.settings.engineValue(EngineSetting.resampler),
    ),
    fallback: (_) => ResamplerSettings.standard,
    write: (s, v) => writeEngineSetting(
      s,
      EngineSetting.resampler,
      (v! as ResamplerSettings).encode(),
    ),
  ),

  // ---- Network: cache -----------------------------------------------------
  'cacheMode': _cache<Cache>(
    (c) => c.mode,
    Cache.auto,
    (c, v) => c.copyWith(mode: v),
    format: (v) => switch (v) {
      Cache.auto => 'Auto',
      Cache.yes => 'On',
      Cache.no => 'Off',
    },
  ),
  // AppSettings' default (an hour), seeded at launch; the engine's is 1000 h.
  'cacheDuration': _cache<Duration>(
    (c) => c.secs,
    const Duration(seconds: 3600),
    (c, v) => c.copyWith(secs: v),
    format: (v) => '${(v.inSeconds / 60).round()} min',
  ),
  'cacheOnDisk': _cache<bool>(
    (c) => c.onDisk,
    false,
    (c, v) => c.copyWith(onDisk: v),
    format: _onOff,
  ),
  'pauseOnBuffer': _cache<bool>(
    (c) => c.pause,
    true,
    (c, v) => c.copyWith(pause: v),
    format: _onOff,
  ),
  'prebuffer': _cache<bool>(
    (c) => c.pauseInitial,
    false,
    (c, v) => c.copyWith(pauseInitial: v),
    format: _onOff,
  ),
  'bufferWait': _cache<Duration>(
    (c) => c.pauseWait,
    const Duration(seconds: 1),
    (c, v) => c.copyWith(pauseWait: v),
    format: _secs1,
  ),

  // ---- Network: demuxer ---------------------------------------------------
  // Not seeded until the user changes one: the engine's defaults.
  'readaheadMemory': _demuxer<int>(
    (d) => d.maxBytes,
    (d, v) => d.copyWith(maxBytes: v),
    format: _mibs,
  ),
  'readaheadTime': _demuxer<Duration>(
    (d) => d.readahead,
    (d, v) => d.copyWith(readahead: v),
    format: (v) => '${(v.inMilliseconds / 1000).round()} s',
  ),
  'seekback': _demuxer<int>(
    (d) => d.maxBackBytes,
    (d, v) => d.copyWith(maxBackBytes: v),
    format: _mibs,
  ),
  'diskCacheFolder': _app<String>(
    (s) => s.settings.demuxerCacheDir,
    '',
    (s, v) => s.settings.recordDemuxerCacheDir(v),
    format: _path,
  ),

  // ---- Network: streaming -------------------------------------------------
  'prefetch': _player<bool>(
    (p) => p.prefetchPlaylist,
    false,
    (p, v) => p.setPrefetchPlaylist(v),
    format: _onOff,
  ),
  'forceSeeking': _app<bool>(
    (s) => s.settings.forceSeekable,
    false,
    (s, v) => s.settings.recordForceSeekable(v),
    format: _onOff,
  ),
  'hlsVariant': _player<HlsBitrate>(
    (p) => p.hlsBitrate,
    HlsBitrate.max,
    (p, v) => p.setHlsBitrate(v),
    format: (v) => switch (v) {
      HlsBitrate.no => 'Off',
      HlsBitrate.min => 'Lowest',
      HlsBitrate.max => 'Highest',
    },
  ),

  'jellyfinQuality': _quality(ServerKind.jellyfin),
  'plexQuality': _quality(ServerKind.plex),

  // ---- Network: connection ------------------------------------------------
  'networkTimeout': _player<Duration>(
    (p) => p.networkTimeout,
    _kit.networkTimeout,
    (p, v) => p.setNetworkTimeout(v),
    format: (v) => '${v.inSeconds} s',
  ),
  'networkRecovery': _player<NetworkRecovery>(
    (p) => p.networkRecovery,
    _kit.networkRecovery,
    (p, v) => p.setNetworkRecovery(v),
    format: networkRecoveryLabel,
  ),
  'tlsVerify': _player<bool>(
    (p) => p.tlsVerify,
    true,
    (p, v) => p.setTlsVerify(v),
    format: _onOff,
  ),
  'tlsCaFile': SettingValue(
    read: (s) => s.settings.tlsCaFile,
    fallback: (_) => '',
    write: (s, v) {
      final path = (v as String?) ?? '';
      s.settings.recordTlsCaFile(path);
      return s.player.setTlsExtraCaFile(path);
    },
    format: (v) => _path((v as String?) ?? ''),
  ),
  'httpProxy': _player<String>(
    (p) => p.httpProxy,
    '',
    (p, v) => p.setHttpProxy(v),
    format: (v) => v.isEmpty ? 'none' : v,
  ),
  'cookies': _player<bool>(
    (p) => p.cookies,
    false,
    (p, v) => p.setCookies(v),
    format: _onOff,
  ),
  'userAgent': SettingValue(
    read: (s) => s.settings.userAgent,
    fallback: (_) => '',
    write: (s, v) {
      final agent = (v as String?) ?? '';
      s.settings.recordUserAgent(agent);
      return s.player.setRawProperty(
        'user-agent',
        agent.isEmpty ? ConnectionSection.engineUserAgent : agent,
      );
    },
    format: (v) {
      final agent = (v as String?) ?? '';
      return agent.isEmpty ? ConnectionSection.engineUserAgent : agent;
    },
  ),

  'tlsCertificate': _engine(
    EngineSetting.tlsCertificate,
    format: (v) => v.isEmpty ? 'none' : v,
  ),
  'tlsKey': _engine(
    EngineSetting.tlsKey,
    format: (v) => v.isEmpty ? 'none' : v,
  ),
  'rtspTransport': _engine(
    EngineSetting.rtspTransport,
    format: (v) => v.toUpperCase(),
  ),

  // ---- Advanced -----------------------------------------------------------
  'logLevel': _app<LogLevel>(
    (s) => s.settings.logLevel,
    LogLevel.info,
    (s, v) {
      s.player.setLogLevel(v);
      s.settings.recordLogLevel(v);
    },
    format: (v) => switch (v) {
      LogLevel.off => 'Off',
      LogLevel.fatal => 'Fatal errors',
      LogLevel.error => 'Errors',
      LogLevel.warn => 'Warnings',
      LogLevel.info => 'Information',
      LogLevel.v => 'Verbose',
      LogLevel.debug => 'Debug',
      LogLevel.trace => 'Trace',
    },
  ),
  // Written as Apply on restart does: recorded, set when the player
  // starts again.
  'rawOptions': SettingValue(
    read: (s) => s.settings.rawOptions,
    fallback: (_) => const <(String, String)>[],
    write: (s, v) async {
      s.settings.recordRawOptions(v! as List<(String, String)>);
    },
    format: (v) {
      final options = v! as List<(String, String)>;
      return options.isEmpty
          ? 'none'
          : [for (final (name, value) in options) '$name=$value'].join('\n');
    },
  ),
};
