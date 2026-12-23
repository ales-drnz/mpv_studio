import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// The seven groups Settings is organised in, as the design board
/// draws them, each with at most five sections.
enum SettingsGroupId {
  general(
    'General',
    Icons.toggle_on_outlined,
    'Theme, lock screen and media keys, resume',
  ),
  playback(
    'Playback',
    Icons.play_circle_outline_rounded,
    'Playback, volume, tracks, controls and files',
  ),
  loudness(
    'Loudness',
    Icons.graphic_eq_rounded,
    'Normalization, ReplayGain and downmix',
  ),
  output(
    'Output',
    Icons.speaker_rounded,
    'Device, driver, sample format and resampler',
  ),
  network(
    'Network',
    Icons.cloud_outlined,
    'Connection, streaming, cache and server quality',
  ),
  visuals('Visuals', Icons.bar_chart_rounded, 'Visualizer and cover art'),
  advanced(
    'Advanced',
    Icons.build_outlined,
    'Logging, engine options, backup, about and licenses',
  );

  const SettingsGroupId(this.title, this.icon, this.summary);

  final String title;
  final IconData icon;

  /// One line naming what the group holds, under its title in the list.
  final String summary;

  /// The sections of the group, in page order.
  List<String> get sections => switch (this) {
    general => const [
      SettingsSections.appearance,
      SettingsSections.session,
      SettingsSections.resume,
    ],
    playback => const [
      SettingsSections.playback,
      SettingsSections.volume,
      SettingsSections.audioTrack,
      SettingsSections.controls,
      SettingsSections.files,
    ],
    loudness => const [
      SettingsSections.loudness,
      SettingsSections.replayGain,
      SettingsSections.downmix,
    ],
    output => const [
      SettingsSections.device,
      SettingsSections.driver,
      SettingsSections.passthrough,
      SettingsSections.resampler,
    ],
    network => const [
      SettingsSections.connection,
      SettingsSections.streaming,
      SettingsSections.cache,
      SettingsSections.demuxer,
      SettingsSections.serverQuality,
    ],
    visuals => const [SettingsSections.visualizer, SettingsSections.coverArt],
    advanced => const [
      SettingsSections.logging,
      SettingsSections.engineOptions,
      SettingsSections.player,
      SettingsSections.backup,
      SettingsSections.about,
    ],
  };

  /// The group [section] is in.
  static SettingsGroupId of(String section) =>
      values.firstWhere((g) => g.sections.contains(section));
}

/// One searchable setting: where it lives ([group], [section]), what it is
/// called and what it does, and other words people may search it by. The
/// rows take their title and description from here, so search and page
/// always agree.
@immutable
class SettingEntry {
  const SettingEntry(
    this.id,
    this.section,
    this.title,
    this.description, {
    this.keywords = const [],
  });

  /// Unique, stable: the anchor search jumps to.
  final String id;

  /// The group its section is in.
  SettingsGroupId get group => SettingsGroupId.of(section);

  /// The card the row sits in.
  final String section;
  final String title;
  final String description;
  final List<String> keywords;

  /// Whether the setting exists only outside a browser, where the
  /// browser decides it (TLS, proxies, cookies) or there is nothing to
  /// pick (drivers, passthrough, exclusive mode, folders).
  bool get nativeOnly =>
      section == SettingsSections.driver ||
      section == SettingsSections.passthrough ||
      section == SettingsSections.resampler ||
      const {
        'tlsVerify',
        'tlsCaFile',
        'httpProxy',
        'cookies',
        'exclusive',
        'resumeFolder',
        'diskCacheFolder',
        'queueFolder',
        'companionAudio',
        'tlsCertificate',
        'tlsKey',
        'rtspTransport',
      }.contains(id);

  /// How well this entry matches [query], 0 for not at all. Every word of
  /// the query must appear in the title, the description, the keywords,
  /// the section or the group; a match in the title ranks first.
  int score(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return 0;
    final title = this.title.toLowerCase();
    final rest = [
      description,
      section,
      group.title,
      ...keywords,
    ].join(' ').toLowerCase();
    var total = 0;
    for (final w in words) {
      if (title.startsWith(w)) {
        total += 4;
      } else if (title.contains(w)) {
        total += 3;
      } else if (rest.contains(w)) {
        total += 1;
      } else {
        return 0;
      }
    }
    return total;
  }

  /// The keywords that brought this entry up for [query], for the words
  /// that are in neither its title nor its description: the reason a
  /// result that shows none of the words is there.
  List<String> keywordsFor(String query) {
    final shown = '$title $description'.toLowerCase();
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty || shown.contains(w));
    return [
      for (final k in keywords)
        if (words.any(k.toLowerCase().contains)) k,
    ];
  }

  @override
  String toString() => 'SettingEntry($id)';
}

/// A word of the settings close to [query] (one or two letters off), for
/// a search that finds nothing; null when none is.
String? closestSettingWord(String query, {bool web = kIsWeb}) {
  final q = query.trim().toLowerCase();
  if (q.length < 3) return null;
  final limit = q.length < 6 ? 1 : 2;
  String? best;
  var bestDistance = limit + 1;
  for (final e in SettingsCatalog.all) {
    if (web && e.nativeOnly) continue;
    final words = '${e.title} ${e.keywords.join(' ')}'.toLowerCase().split(
      RegExp(r'[^a-z0-9]+'),
    );
    for (final w in words) {
      if (w.length < 3) continue;
      final d = _distance(q, w, bestDistance);
      if (d < bestDistance) {
        bestDistance = d;
        best = w;
      }
    }
  }
  return best;
}

/// The edit distance of [a] and [b], or [cap] once it reaches it.
int _distance(String a, String b, int cap) {
  if ((a.length - b.length).abs() >= cap) return cap;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final row = List<int>.filled(b.length + 1, 0)..[0] = i;
    var low = row[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      row[j] = [
        prev[j] + 1,
        row[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (row[j] < low) low = row[j];
    }
    if (low >= cap) return cap;
    prev = row;
  }
  return prev[b.length] < cap ? prev[b.length] : cap;
}

/// The settings matching [query], best first, then in page order.
List<SettingEntry> searchSettings(String query, {bool web = kIsWeb}) {
  final scored = [
    for (final (i, e) in SettingsCatalog.all.indexed)
      if (!(web && e.nativeOnly))
        if (e.score(query) case final s when s > 0) (e, s, i),
  ]..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$3 - b.$3);
  return [for (final (e, _, _) in scored) e];
}

/// The section cards, by title.
abstract final class SettingsSections {
  static const playback = 'Playback';
  static const volume = 'Volume';
  static const resume = 'Resume';
  static const loudness = 'Loudness normalization';
  static const replayGain = 'ReplayGain';
  static const downmix = 'Downmix';
  static const audioTrack = 'Audio track';
  static const visualizer = 'Visualizer';
  static const coverArt = 'Cover art';
  static const session = 'Lock screen and media keys';
  static const appearance = 'Appearance';
  static const controls = 'Seeking and controls';
  static const files = 'Files and languages';
  static const resampler = 'Resampler';
  static const serverQuality = 'Server quality';
  static const backup = 'Backup';
  static const device = 'Device';
  static const driver = 'Driver';
  static const passthrough = 'Passthrough and identity';
  static const cache = 'Cache';
  static const demuxer = 'Demuxer';
  static const streaming = 'Streaming';
  static const connection = 'Connection';
  static const logging = 'Logging';
  static const engineOptions = 'Engine options';
  static const player = 'Player';
  static const about = 'About and licenses';
}

/// Every searchable setting, in page order.
abstract final class SettingsCatalog {
  // ---- Listening ------------------------------------------------------
  static const speed = SettingEntry(
    'speed',
    SettingsSections.playback,
    'Speed',
    'Playback rate without changing pitch',
    keywords: ['rate', 'tempo', 'faster', 'slower'],
  );
  static const pitch = SettingEntry(
    'pitch',
    SettingsSections.playback,
    'Pitch',
    'Shift pitch without changing speed',
    keywords: ['key', 'transpose'],
  );
  static const pitchCorrection = SettingEntry(
    'pitchCorrection',
    SettingsSections.playback,
    'Pitch correction',
    'Keep pitch constant when changing speed',
    keywords: ['scaletempo', 'chipmunk'],
  );
  static const repeat = SettingEntry(
    'repeat',
    SettingsSections.playback,
    'Repeat',
    'Loop the current track or the whole queue',
    keywords: ['loop'],
  );
  static const shuffle = SettingEntry(
    'shuffle',
    SettingsSections.playback,
    'Shuffle',
    'Play the queue in random order',
    keywords: ['random'],
  );
  static const gapless = SettingEntry(
    'gapless',
    SettingsSections.playback,
    'Gapless',
    'Remove the silence between consecutive tracks',
    keywords: ['gap', 'silence', 'album'],
  );
  static const volumeLimit = SettingEntry(
    'volumeLimit',
    SettingsSections.volume,
    'Volume limit',
    'Ceiling for the soft volume control',
    keywords: ['maximum', 'boost', 'loud'],
  );
  static const volumeGain = SettingEntry(
    'volumeGain',
    SettingsSections.volume,
    'Volume gain',
    'Decoder-side gain applied before output',
    keywords: ['preamp', 'db', 'louder'],
  );
  static const gainFloor = SettingEntry(
    'gainFloor',
    SettingsSections.volume,
    'Lowest gain',
    'Floor for the applied volume gain',
    keywords: ['clamp', 'minimum'],
  );
  static const gainCeiling = SettingEntry(
    'gainCeiling',
    SettingsSections.volume,
    'Highest gain',
    'Ceiling for the applied volume gain',
    keywords: ['clamp', 'maximum'],
  );
  static const systemVolume = SettingEntry(
    'systemVolume',
    SettingsSections.volume,
    'System volume',
    'The OS mixer level of this app, separate from the player volume',
    keywords: ['mixer', 'ao-volume'],
  );
  static const systemMute = SettingEntry(
    'systemMute',
    SettingsSections.volume,
    'System mute',
    'The OS mixer mute of this app',
    keywords: ['mixer', 'silence'],
  );
  static const resume = SettingEntry(
    'resume',
    SettingsSections.resume,
    'Resume from last position',
    'Restore position, speed, volume and track on reopen, ideal for '
        'audiobooks and podcasts',
    keywords: ['watch later', 'bookmark', 'audiobook', 'podcast'],
  );
  static const resumeFolder = SettingEntry(
    'resumeFolder',
    SettingsSections.resume,
    'Resume folder',
    'Where resume points are stored',
    keywords: ['watch later', 'directory', 'path'],
  );
  static const saveResume = SettingEntry(
    'saveResume',
    SettingsSections.resume,
    'Save resume point now',
    'Write the position of the current file',
    keywords: ['watch later', 'bookmark'],
  );
  static const clearResume = SettingEntry(
    'clearResume',
    SettingsSections.resume,
    'Clear resume point',
    'Delete the saved position of the current file',
    keywords: ['watch later', 'forget'],
  );
  static const normalize = SettingEntry(
    'normalize',
    SettingsSections.loudness,
    'Normalize volume',
    'Steer each track to the target loudness, without ReplayGain '
        'tags',
    keywords: ['ebu', 'r128', 'lufs', 'loudness', 'level'],
  );
  static const normalizeTarget = SettingEntry(
    'normalizeTarget',
    SettingsSections.loudness,
    'Target loudness',
    '-18 LUFS is the ReplayGain 2.0 reference; streaming uses '
        'about -14',
    keywords: ['lufs', 'level'],
  );
  static const replayGainMode = SettingEntry(
    'replayGainMode',
    SettingsSections.replayGain,
    'ReplayGain mode',
    'Match loudness per track or per album',
    keywords: ['normalization', 'tags', 'album', 'track'],
  );
  static const replayGainPreamp = SettingEntry(
    'replayGainPreamp',
    SettingsSections.replayGain,
    'ReplayGain pre-amp',
    'Extra gain applied on top of ReplayGain',
    keywords: ['preamp', 'db'],
  );
  static const replayGainFallback = SettingEntry(
    'replayGainFallback',
    SettingsSections.replayGain,
    'Fallback gain',
    'Gain used when a track has no ReplayGain tags',
    keywords: ['untagged', 'db'],
  );
  static const replayGainClip = SettingEntry(
    'replayGainClip',
    SettingsSections.replayGain,
    'Allow clipping',
    'Permit output clipping on loud tracks',
    keywords: ['distortion', 'peak'],
  );
  static const normalizeDownmix = SettingEntry(
    'normalizeDownmix',
    SettingsSections.downmix,
    'Normalize downmix',
    'Scale surround down when downmixed, so 5.1 on stereo does '
        'not clip',
    keywords: ['surround', '5.1', 'stereo', 'clipping'],
  );
  static const audioTrack = SettingEntry(
    'audioTrack',
    SettingsSections.audioTrack,
    'Audio track',
    'Which audio track of the file plays',
    keywords: ['aid', 'language', 'dub', 'stream'],
  );
  static const addExternal = SettingEntry(
    'addExternal',
    SettingsSections.audioTrack,
    'Add external audio file',
    'Load a separate dub or commentary as a selectable track',
    keywords: ['dub', 'commentary', 'file'],
  );
  static const rescanExternal = SettingEntry(
    'rescanExternal',
    SettingsSections.audioTrack,
    'Rescan external files',
    'Look again for the companion audio files of this video',
    keywords: ['refresh', 'dub'],
  );
  static const fftWindow = SettingEntry(
    'fftWindow',
    SettingsSections.visualizer,
    'FFT window',
    'Window function applied before the transform',
    keywords: ['spectrum', 'hann', 'blackman'],
  );
  static const fftSize = SettingEntry(
    'fftSize',
    SettingsSections.visualizer,
    'FFT size',
    'Samples per reading of the highs; the bass always has 16384',
    keywords: ['spectrum', 'resolution'],
  );
  static const spectrumChannels = SettingEntry(
    'spectrumChannels',
    SettingsSections.visualizer,
    'Spectrum channels',
    'All shows the loudest channel at each frequency',
    keywords: ['stereo', 'left', 'right', 'mid', 'side', 'visualizer'],
  );
  static const spectrumDetail = SettingEntry(
    'spectrumDetail',
    SettingsSections.visualizer,
    'Spectrum detail',
    'Every point, or bands of a fraction of an octave',
    keywords: ['bands', 'octave', 'resolution', 'visualizer'],
  );
  static const coverArt = SettingEntry(
    'coverArt',
    SettingsSections.coverArt,
    'Load external art',
    'Look for cover images next to the audio file',
    keywords: ['artwork', 'cover', 'image', 'folder.jpg'],
  );
  static const sessionPublish = SettingEntry(
    'sessionPublish',
    SettingsSections.session,
    'Publish to the OS',
    'Lock screen, Control Center, Bluetooth, headset and MPRIS',
    keywords: ['media session', 'notification', 'smtc', 'mpris', 'keys'],
  );
  static const sessionInterruption = SettingEntry(
    'sessionInterruption',
    SettingsSections.session,
    'When interrupted',
    'How playback reacts to a call, Siri or an alarm',
    keywords: ['call', 'phone', 'ducking', 'audio focus'],
  );
  static const sessionMix = SettingEntry(
    'sessionMix',
    SettingsSections.session,
    'Play along with other apps',
    'Leaves their audio on; iOS then hides the lock screen controls',
    keywords: ['mix', 'audio focus', 'background'],
  );
  static const sessionControls = SettingEntry(
    'sessionControls',
    SettingsSections.session,
    'Shown controls',
    'The buttons advertised to the system, in order',
    keywords: ['media session', 'buttons', 'skip', 'like'],
  );
  static const theme = SettingEntry(
    'theme',
    SettingsSections.appearance,
    'Theme',
    'Dark, light, or the same as the system',
    keywords: ['dark mode', 'light mode', 'colors', 'appearance'],
  );

  // ---- Output ---------------------------------------------------------
  static const device = SettingEntry(
    'device',
    SettingsSections.device,
    'Device',
    'Hardware output the audio is sent to',
    keywords: ['speaker', 'headphones', 'sound card', 'dac'],
  );
  static const exclusive = SettingEntry(
    'exclusive',
    SettingsSections.device,
    'Exclusive mode',
    'Take exclusive control of the output device',
    keywords: ['bit perfect', 'wasapi', 'hog'],
  );
  static const sampleFormat = SettingEntry(
    'sampleFormat',
    SettingsSections.device,
    'Sample format',
    'Bit depth and number type sent to the device',
    keywords: ['bit depth', '16-bit', '24-bit', 'float'],
  );
  static const channels = SettingEntry(
    'channels',
    SettingsSections.device,
    'Channels',
    'Speaker layout requested from the output',
    keywords: ['stereo', 'mono', 'surround', '5.1'],
  );
  static const sampleRate = SettingEntry(
    'sampleRate',
    SettingsSections.device,
    'Sample rate',
    'Output sampling frequency',
    keywords: ['khz', '44.1', '48', 'resample'],
  );
  static const outputBuffer = SettingEntry(
    'outputBuffer',
    SettingsSections.device,
    'Output buffer',
    'Audio queued at the device; higher hides dropouts',
    keywords: ['latency', 'dropouts', 'stutter'],
  );
  static const audioDelay = SettingEntry(
    'audioDelay',
    SettingsSections.device,
    'Audio delay',
    'Shift audio earlier or later to fix sync',
    keywords: ['sync', 'latency', 'offset'],
  );
  static const mediaRole = SettingEntry(
    'mediaRole',
    SettingsSections.device,
    'Music media role',
    'Tag the stream as music for the OS audio server',
    keywords: ['pulseaudio', 'pipewire', 'routing'],
  );
  static const driver = SettingEntry(
    'driver',
    SettingsSections.driver,
    'Output driver',
    'Backend mpv uses to reach the audio device',
    keywords: ['ao', 'pulse', 'pipewire', 'alsa', 'wasapi', 'coreaudio'],
  );
  static const nullFallback = SettingEntry(
    'nullFallback',
    SettingsSections.driver,
    'Fallback to null output',
    'Keep playing silently when no output is available',
    keywords: ['null', 'headless'],
  );
  static const streamSilence = SettingEntry(
    'streamSilence',
    SettingsSections.driver,
    'Stream silence',
    'Keep the device open by feeding silence between tracks',
    keywords: ['pop', 'click', 'wake'],
  );
  static const reloadOutput = SettingEntry(
    'reloadOutput',
    SettingsSections.driver,
    'Reload audio output',
    'Reopen the output driver and device',
    keywords: ['reset', 'reconnect'],
  );
  static const spdif = SettingEntry(
    'spdif',
    SettingsSections.passthrough,
    'S/PDIF passthrough',
    'Send compressed audio untouched to a receiver',
    keywords: ['passthrough', 'ac3', 'dts', 'receiver', 'hdmi'],
  );
  static const clientName = SettingEntry(
    'clientName',
    SettingsSections.passthrough,
    'Client name',
    'Name shown for this app in the OS mixer',
    keywords: ['mixer', 'name'],
  );

  // ---- Network --------------------------------------------------------
  static const cacheMode = SettingEntry(
    'cacheMode',
    SettingsSections.cache,
    'Cache',
    'Buffer the stream ahead of playback',
    keywords: ['buffer', 'network'],
  );
  static const cacheDuration = SettingEntry(
    'cacheDuration',
    SettingsSections.cache,
    'Cache duration',
    'How much audio to keep buffered ahead',
    keywords: ['buffer', 'seconds'],
  );
  static const cacheOnDisk = SettingEntry(
    'cacheOnDisk',
    SettingsSections.cache,
    'Cache on disk',
    'Spill the cache to disk instead of memory',
    keywords: ['disk', 'storage'],
  );
  static const pauseOnBuffer = SettingEntry(
    'pauseOnBuffer',
    SettingsSections.cache,
    'Pause on buffer',
    'Pause playback while the cache refills',
    keywords: ['stall', 'buffering'],
  );
  static const prebuffer = SettingEntry(
    'prebuffer',
    SettingsSections.cache,
    'Pre-buffer on start',
    'Buffer before playback starts, and again after a seek',
    keywords: ['buffering', 'start'],
  );
  static const bufferWait = SettingEntry(
    'bufferWait',
    SettingsSections.cache,
    'Buffer wait',
    'How much audio to gather before playing on after a stall',
    keywords: ['stall', 'seconds'],
  );
  static const readaheadMemory = SettingEntry(
    'readaheadMemory',
    SettingsSections.demuxer,
    'Read-ahead memory',
    'Memory the demuxer may use to read ahead',
    keywords: ['demuxer', 'cache size', 'mib'],
  );
  static const readaheadTime = SettingEntry(
    'readaheadTime',
    SettingsSections.demuxer,
    'Read-ahead time',
    'How far ahead of playback the demuxer reads',
    keywords: ['demuxer', 'seconds'],
  );
  static const seekback = SettingEntry(
    'seekback',
    SettingsSections.demuxer,
    'Seekback pool',
    'Recent audio kept so seeking back is instant',
    keywords: ['demuxer', 'rewind'],
  );
  static const diskCacheFolder = SettingEntry(
    'diskCacheFolder',
    SettingsSections.demuxer,
    'Disk cache folder',
    'Where the cache goes when it is kept on disk',
    keywords: ['directory', 'path', 'storage'],
  );
  static const prefetch = SettingEntry(
    'prefetch',
    SettingsSections.streaming,
    'Prefetch next track',
    'Open the next queue entry ahead of time',
    keywords: ['preload', 'gapless'],
  );
  static const forceSeeking = SettingEntry(
    'forceSeeking',
    SettingsSections.streaming,
    'Force seeking',
    'Seek in the cache on streams mpv calls unseekable (HTTP, '
        'HLS)',
    keywords: ['seekable', 'scrub', 'hls'],
  );
  static const hlsVariant = SettingEntry(
    'hlsVariant',
    SettingsSections.streaming,
    'HLS variant',
    'Which rendition to pick from an adaptive HLS playlist, from the next '
        'stream that opens',
    keywords: ['bitrate', 'quality', 'adaptive', 'm3u8'],
  );
  static const networkTimeout = SettingEntry(
    'networkTimeout',
    SettingsSections.connection,
    'Network timeout',
    'Give up on a stalled connection after this',
    keywords: ['seconds', 'stall'],
  );
  static const networkRecovery = SettingEntry(
    'networkRecovery',
    SettingsSections.connection,
    'Reconnect after a lost connection',
    'The track stays where it stopped, and the player tries again for this '
        'long',
    keywords: ['network', 'retry', 'recovery', 'offline', 'drop', 'give up'],
  );
  static const tlsVerify = SettingEntry(
    'tlsVerify',
    SettingsSections.connection,
    'Verify TLS certificates',
    'Reject servers with an untrusted certificate',
    keywords: ['https', 'ssl', 'security', 'certificate'],
  );
  static const tlsCaFile = SettingEntry(
    'tlsCaFile',
    SettingsSections.connection,
    'Extra TLS certificates',
    'A certificate bundle trusted beside the built-in ones, for servers '
        'with a private certificate authority',
    keywords: ['https', 'ssl', 'certificate', 'pem', 'self-signed'],
  );
  static const httpProxy = SettingEntry(
    'httpProxy',
    SettingsSections.connection,
    'HTTP proxy',
    'Send stream requests through a proxy, such as http://host:8080',
    keywords: ['proxy', 'vpn', 'firewall'],
  );
  static const cookies = SettingEntry(
    'cookies',
    SettingsSections.connection,
    'Cookies',
    'Keep the cookies servers set while a stream plays',
    keywords: ['http', 'session'],
  );
  static const userAgent = SettingEntry(
    'userAgent',
    SettingsSections.connection,
    'User agent',
    'Sent to every stream without its own. Empty: the engine\'s '
        'default.',
    keywords: ['http', 'header', 'browser'],
  );

  // ---- Advanced -------------------------------------------------------
  static const logLevel = SettingEntry(
    'logLevel',
    SettingsSections.logging,
    'Engine log level',
    'How much of the engine log reaches the Console',
    keywords: ['debug', 'verbose', 'console', 'trace'],
  );
  static const rawOptions = SettingEntry(
    'rawOptions',
    SettingsSections.engineOptions,
    'Raw engine options',
    'One name=value per line, checked as you type',
    keywords: ['mpv', 'property', 'experimental', 'conf'],
  );
  static const restartPlayer = SettingEntry(
    'restartPlayer',
    SettingsSections.player,
    'Restart player',
    'Start the audio engine again with the current settings, keeping '
        'the queue',
    keywords: ['reload', 'reboot', 'apply'],
  );
  static const welcome = SettingEntry(
    'welcome',
    SettingsSections.player,
    'Getting started',
    'Show the first-run choices again in Now Playing',
    keywords: ['onboarding', 'intro', 'getting started', 'demo'],
  );
  static const reset = SettingEntry(
    'reset',
    SettingsSections.player,
    'Reset all settings',
    'Every engine, effect and network setting to its default; '
        'the theme stays',
    keywords: ['defaults', 'factory', 'clear'],
  );
  static const about = SettingEntry(
    'about',
    SettingsSections.about,
    'Versions',
    'The app, engine and FFmpeg versions',
    keywords: ['about', 'version', 'mpv', 'ffmpeg', 'build'],
  );
  static const licenses = SettingEntry(
    'licenses',
    SettingsSections.about,
    'Open source licenses',
    'Of libmpv, mpv, FFmpeg, their libraries and the Dart '
        'packages',
    keywords: [
      'license',
      'licence',
      'open source',
      'legal',
      'notices',
      'third party',
      'lgpl',
    ],
  );

  static const keySeek = SettingEntry(
    'keySeek',
    SettingsSections.controls,
    'Arrow key seek',
    'How far Left and Right go',
    keywords: ['keyboard', 'step', 'rewind', 'forward'],
  );
  static const skipStep = SettingEntry(
    'skipStep',
    SettingsSections.controls,
    'Skip buttons',
    'How far the skip buttons and a double tap on the cover go',
    keywords: ['step', 'rewind', 'forward', 'double tap', '10 s'],
  );
  static const volumeStep = SettingEntry(
    'volumeStep',
    SettingsSections.controls,
    'Volume step',
    'How much Up and Down change the volume',
    keywords: ['keyboard', 'louder', 'quieter'],
  );
  static const speedStep = SettingEntry(
    'speedStep',
    SettingsSections.controls,
    'Speed step',
    'How much the [ and ] keys change the speed',
    keywords: ['keyboard', 'rate', 'faster', 'slower'],
  );
  static const audioLanguages = SettingEntry(
    'audioLanguages',
    SettingsSections.files,
    'Preferred languages',
    'The audio track to pick in files with more than one, best first',
    keywords: ['alang', 'dub', 'track', 'code'],
  );
  static const queueFolder = SettingEntry(
    'queueFolder',
    SettingsSections.files,
    'Queue the whole folder',
    'On a computer, one file opened on an empty queue brings its folder',
    keywords: ['directory', 'album', 'next'],
  );
  static const companionAudio = SettingEntry(
    'companionAudio',
    SettingsSections.files,
    'Companion audio files',
    'Load the audio files next to a video as tracks',
    keywords: ['external', 'dub', 'commentary', 'audio-file-auto'],
  );
  static const nullUntimed = SettingEntry(
    'nullUntimed',
    SettingsSections.driver,
    'Untimed null output',
    'With no output, run through the audio as fast as it decodes',
    keywords: ['null', 'headless', 'speed'],
  );
  static const resampler = SettingEntry(
    'resampler',
    SettingsSections.resampler,
    'Resampler quality',
    'The filter used when the output runs at another sample rate',
    keywords: ['swresample', 'conversion', 'src', 'treble', 'aliasing'],
  );
  static const resamplerLength = SettingEntry(
    'resamplerLength',
    SettingsSections.resampler,
    'Filter length',
    'In taps; longer is steeper and uses more processor',
    keywords: ['swresample', 'taps', 'resampler'],
  );
  static const resamplerCutoff = SettingEntry(
    'resamplerCutoff',
    SettingsSections.resampler,
    'Cutoff',
    'Where the treble ends, as a share of half the lower sample rate',
    keywords: ['swresample', 'resampler', 'treble', 'nyquist'],
  );
  static const resamplerWindow = SettingEntry(
    'resamplerWindow',
    SettingsSections.resampler,
    'Filter window',
    'The shape the filter is cut with',
    keywords: ['swresample', 'resampler', 'kaiser', 'blackman'],
  );
  static const resamplerBeta = SettingEntry(
    'resamplerBeta',
    SettingsSections.resampler,
    'Kaiser beta',
    'Higher rejects more, over a wider slope',
    keywords: ['swresample', 'resampler', 'window'],
  );
  static const ac3Compression = SettingEntry(
    'ac3Compression',
    SettingsSections.downmix,
    'Dolby range compression',
    'Apply the night mode gain in AC-3 tracks, from the next file',
    keywords: ['ac3', 'drc', 'dynamic range', 'dolby', 'night'],
  );
  static const tlsCertificate = SettingEntry(
    'tlsCertificate',
    SettingsSections.connection,
    'Client certificate',
    'Sent to servers that ask for one, from the next stream',
    keywords: ['https', 'mtls', 'ssl', 'pem'],
  );
  static const tlsKey = SettingEntry(
    'tlsKey',
    SettingsSections.connection,
    'Client certificate key',
    'The private key of the client certificate',
    keywords: ['https', 'mtls', 'ssl', 'pem'],
  );
  static const rtspTransport = SettingEntry(
    'rtspTransport',
    SettingsSections.connection,
    'RTSP transport',
    'How RTSP streams travel, from the next stream',
    keywords: ['tcp', 'udp', 'camera', 'radio'],
  );
  static const jellyfinQuality = SettingEntry(
    'jellyfinQuality',
    SettingsSections.serverQuality,
    'Jellyfin quality',
    'The original file or a transcode, from the next track',
    keywords: ['bitrate', 'transcode', 'direct', 'opus', 'aac'],
  );
  static const plexQuality = SettingEntry(
    'plexQuality',
    SettingsSections.serverQuality,
    'Plex quality',
    'The original file or a transcode, from the next track',
    keywords: ['bitrate', 'transcode', 'direct', 'opus', 'aac'],
  );
  static const spectrumRise = SettingEntry(
    'spectrumRise',
    SettingsSections.visualizer,
    'Rise',
    'How fast a band climbs to a louder value',
    keywords: ['spectrum', 'attack', 'smoothing'],
  );
  static const spectrumFall = SettingEntry(
    'spectrumFall',
    SettingsSections.visualizer,
    'Fall',
    'How fast it sinks back; low leaves an afterglow',
    keywords: ['spectrum', 'release', 'smoothing'],
  );
  static const spectrumFloor = SettingEntry(
    'spectrumFloor',
    SettingsSections.visualizer,
    'Floor',
    'The level drawn as silence',
    keywords: ['spectrum', 'range', 'db'],
  );
  static const spectrumCeiling = SettingEntry(
    'spectrumCeiling',
    SettingsSections.visualizer,
    'Ceiling',
    'The level drawn at the top',
    keywords: ['spectrum', 'range', 'db'],
  );
  static const spectrumLow = SettingEntry(
    'spectrumLow',
    SettingsSections.visualizer,
    'Lowest frequency',
    'The left edge of the spectrum',
    keywords: ['spectrum', 'bass', 'hz'],
  );
  static const spectrumHigh = SettingEntry(
    'spectrumHigh',
    SettingsSections.visualizer,
    'Highest frequency',
    'The right edge of the spectrum',
    keywords: ['spectrum', 'treble', 'hz'],
  );
  static const exportSettings = SettingEntry(
    'exportSettings',
    SettingsSections.backup,
    'Export settings',
    'Settings and effects chains, without passwords or the queue',
    keywords: ['backup', 'save', 'copy', 'json'],
  );
  static const importSettings = SettingEntry(
    'importSettings',
    SettingsSections.backup,
    'Import settings',
    'Replaces these settings and restarts the player',
    keywords: ['backup', 'restore', 'load', 'json'],
  );

  /// Every entry, in page order.
  static const all = <SettingEntry>[
    speed,
    pitch,
    pitchCorrection,
    repeat,
    shuffle,
    gapless,
    volumeLimit,
    volumeGain,
    gainFloor,
    gainCeiling,
    systemVolume,
    systemMute,
    normalize,
    normalizeTarget,
    replayGainMode,
    replayGainPreamp,
    replayGainFallback,
    replayGainClip,
    normalizeDownmix,
    ac3Compression,
    resume,
    resumeFolder,
    saveResume,
    clearResume,
    audioTrack,
    addExternal,
    rescanExternal,
    keySeek,
    skipStep,
    volumeStep,
    speedStep,
    audioLanguages,
    queueFolder,
    companionAudio,
    fftWindow,
    fftSize,
    spectrumChannels,
    spectrumDetail,
    spectrumRise,
    spectrumFall,
    spectrumFloor,
    spectrumCeiling,
    spectrumLow,
    spectrumHigh,
    coverArt,
    theme,
    sessionPublish,
    sessionInterruption,
    sessionMix,
    sessionControls,
    device,
    exclusive,
    sampleFormat,
    channels,
    sampleRate,
    outputBuffer,
    audioDelay,
    mediaRole,
    driver,
    nullFallback,
    nullUntimed,
    streamSilence,
    reloadOutput,
    spdif,
    clientName,
    resampler,
    resamplerLength,
    resamplerCutoff,
    resamplerWindow,
    resamplerBeta,
    networkTimeout,
    networkRecovery,
    tlsVerify,
    tlsCaFile,
    httpProxy,
    cookies,
    userAgent,
    tlsCertificate,
    tlsKey,
    rtspTransport,
    prefetch,
    forceSeeking,
    hlsVariant,
    jellyfinQuality,
    plexQuality,
    cacheMode,
    cacheDuration,
    cacheOnDisk,
    pauseOnBuffer,
    prebuffer,
    bufferWait,
    readaheadMemory,
    readaheadTime,
    seekback,
    diskCacheFolder,
    logLevel,
    rawOptions,
    restartPlayer,
    welcome,
    reset,
    exportSettings,
    importSettings,
    about,
    licenses,
  ];
}
