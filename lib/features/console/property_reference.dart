import 'package:flutter/foundation.dart';

/// What the Console's Reference says about an mpv property beyond what mpv
/// itself answers (its type, range and value come from `option-info` and
/// the property): a sentence on what it does, the unit of its range, what
/// a zero means, the property that shows what it ended up as, an example
/// and the setting that changes it in the app.
@immutable
class PropertyDoc {
  const PropertyDoc(
    this.doc, {
    this.unit = '',
    this.zero,
    this.effective,
    this.example,
    this.setting,
  });

  final String doc;

  /// The unit after the range: Hz, s, dB.
  final String unit;

  /// What a value of 0 means (auto, off), said after it.
  final String? zero;

  /// The property that reads what the value ended up as.
  final String? effective;

  /// A line to try, with the command.
  final String? example;

  /// The id of the setting that changes it (SettingsCatalog).
  final String? setting;
}

/// The properties the app documents: the ones its settings and pages
/// stand for. Others show what mpv says about them.
const kPropertyDocs = <String, PropertyDoc>{
  'audio-samplerate': PropertyDoc(
    'Sample rate asked of the audio output. 0 lets the driver choose; the '
    'engine resamples to whatever the device accepts.',
    unit: 'Hz',
    zero: 'auto',
    effective: 'audio-out-params/samplerate',
    example: 'set audio-samplerate 48000',
    setting: 'sampleRate',
  ),
  'audio-channels': PropertyDoc(
    'Speaker layout asked of the output: auto-safe, stereo, 5.1 or a list '
    'to choose from.',
    effective: 'audio-out-params/hr-channels',
    example: 'set audio-channels stereo',
    setting: 'channels',
  ),
  'audio-format': PropertyDoc(
    'Sample format asked of the output; empty lets the driver choose.',
    effective: 'audio-out-params/format',
    example: 'set audio-format s32',
    setting: 'sampleFormat',
  ),
  'audio-device': PropertyDoc(
    'The output device, as the driver names it (pipewire/…, alsa/hw:1,0).',
    example: 'set audio-device auto',
    setting: 'device',
  ),
  'audio-exclusive': PropertyDoc(
    'Takes the device for this player alone, bypassing the system mixer.',
    example: 'set audio-exclusive yes',
    setting: 'exclusive',
  ),
  'audio-buffer': PropertyDoc(
    'Audio queued at the device, in seconds: more rides out stalls, less '
    'answers sooner.',
    unit: 's',
    example: 'set audio-buffer 0.2',
    setting: 'outputBuffer',
  ),
  'audio-delay': PropertyDoc(
    'Shifts the audio against the clock, in seconds.',
    unit: 's',
    example: 'set audio-delay 0.05',
    setting: 'audioDelay',
  ),
  'audio-spdif': PropertyDoc(
    'Codecs passed through to the receiver untouched (ac3, dts, eac3).',
    example: 'set audio-spdif ac3,dts',
    setting: 'spdif',
  ),
  'audio-stream-silence': PropertyDoc(
    'Keeps the output open, playing silence, while paused or between '
    'files, so a receiver does not drop the first second.',
    example: 'set audio-stream-silence yes',
    setting: 'streamSilence',
  ),
  'audio-pitch-correction': PropertyDoc(
    'Keeps the pitch when the speed changes.',
    example: 'set audio-pitch-correction yes',
    setting: 'pitchCorrection',
  ),
  'audio-client-name': PropertyDoc(
    'The name the player gives the sound server.',
    setting: 'clientName',
  ),
  'ao': PropertyDoc(
    'The audio drivers to try, in order.',
    example: 'set ao pipewire',
    setting: 'driver',
  ),
  'volume': PropertyDoc(
    'The player volume in percent, before the device.',
    example: 'set volume 70',
    setting: 'volumeLimit',
  ),
  'volume-max': PropertyDoc(
    'The highest volume in percent; past 100 the signal is amplified.',
    example: 'set volume-max 130',
    setting: 'volumeLimit',
  ),
  'speed': PropertyDoc(
    'Playback speed, 1 for normal.',
    example: 'set speed 1.25',
    setting: 'speed',
  ),
  'gapless-audio': PropertyDoc(
    'Plays one file into the next without reopening the output.',
    example: 'set gapless-audio weak',
    setting: 'gapless',
  ),
  'replaygain': PropertyDoc(
    'Which ReplayGain tag to apply: no, track or album.',
    example: 'set replaygain album',
    setting: 'replayGainMode',
  ),
  'replaygain-preamp': PropertyDoc(
    'Gain added on top of the ReplayGain tag.',
    unit: 'dB',
    example: 'set replaygain-preamp 3',
    setting: 'replayGainPreamp',
  ),
  'replaygain-fallback': PropertyDoc(
    'Gain for files without a ReplayGain tag.',
    unit: 'dB',
    setting: 'replayGainFallback',
  ),
  'replaygain-clip': PropertyDoc(
    'Lets the gain clip instead of lowering it to the peak.',
    setting: 'replayGainClip',
  ),
  'cache': PropertyDoc(
    'Whether the demuxer caches ahead: auto caches network streams only.',
    example: 'set cache yes',
    setting: 'cacheMode',
  ),
  'cache-secs': PropertyDoc(
    'How far ahead the cache reads, in seconds.',
    unit: 's',
    setting: 'cacheDuration',
  ),
  'cache-on-disk': PropertyDoc(
    'Keeps the cache in a file instead of memory.',
    setting: 'cacheOnDisk',
  ),
  'cache-pause': PropertyDoc(
    'Pauses while the cache refills, instead of stuttering.',
    setting: 'pauseOnBuffer',
  ),
  'demuxer-max-bytes': PropertyDoc(
    'The most memory the demuxer cache takes ahead of the playhead.',
    setting: 'readaheadMemory',
  ),
  'demuxer-readahead-secs': PropertyDoc(
    'The least the demuxer reads ahead, in seconds.',
    unit: 's',
    setting: 'readaheadTime',
  ),
  'demuxer-max-back-bytes': PropertyDoc(
    'Memory kept behind the playhead, for seeking back.',
    setting: 'seekback',
  ),
  'demuxer-cache-duration': PropertyDoc(
    'Seconds of audio cached ahead of the playhead.',
    unit: 's',
  ),
  'cache-buffering-state': PropertyDoc(
    'How full the cache is before playback resumes, in percent.',
  ),
  'prefetch-playlist': PropertyDoc(
    'Opens the next file in the queue before this one ends.',
    setting: 'prefetch',
  ),
  'force-seekable': PropertyDoc(
    'Seeks in streams that do not say they can, through the cache.',
    setting: 'forceSeeking',
  ),
  'hls-bitrate': PropertyDoc(
    'Which HLS variant to pick: min, max or a bitrate.',
    setting: 'hlsVariant',
  ),
  'network-timeout': PropertyDoc(
    'Seconds before a stalled connection gives up.',
    unit: 's',
    setting: 'networkTimeout',
  ),
  'network-hold': PropertyDoc(
    'Keeps a track where it stopped when the network fails, instead of '
    'ending it.',
    setting: 'networkRecovery',
  ),
  'network-held': PropertyDoc(
    'Whether the track is held where it stopped until the network is back.',
  ),
  'demuxer-read-error': PropertyDoc(
    'Whether the reading of the track stopped on an error.',
  ),
  'demuxer-read-cause': PropertyDoc('What stopped the reading of the track.'),
  'tls-verify': PropertyDoc(
    'Checks the certificates of HTTPS servers.',
    setting: 'tlsVerify',
  ),
  'http-proxy': PropertyDoc(
    'The proxy HTTP streams go through.',
    setting: 'httpProxy',
  ),
  'user-agent': PropertyDoc(
    'The User-Agent the player sends to servers.',
    setting: 'userAgent',
  ),
  'msg-level': PropertyDoc(
    'Log levels by module: all=v, ao=trace.',
    example: 'set msg-level all=v',
    setting: 'logLevel',
  ),
  'time-pos': PropertyDoc(
    'The playhead, in seconds from the start.',
    unit: 's',
    example: 'set time-pos 60',
  ),
  'audio-params': PropertyDoc(
    'What the decoder hands over: format, sample rate and channels.',
  ),
  'audio-out-params': PropertyDoc(
    'What the output plays: format, sample rate and channels.',
  ),
};
