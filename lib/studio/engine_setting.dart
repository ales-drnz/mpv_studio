/// The engine options Settings has a row for and mpv_audio_kit no setter:
/// kept by the app, and written as raw properties.
enum EngineSetting {
  nullFallback('audio-fallback-to-null', 'yes', 'Fallback to null output'),
  resampler('audio-swresample-o', '', 'Resampler'),
  audioLanguages('alang', '', 'Preferred languages'),
  companionAudio('audio-file-auto', 'no', 'Companion audio files'),
  ac3Compression('ad-lavc-ac3drc', '0', 'Dolby range compression'),
  tlsCertificate('tls-cert-file', '', 'Client certificate'),
  tlsKey('tls-key-file', '', 'Client certificate key'),
  rtspTransport('rtsp-transport', 'tcp', 'RTSP transport');

  const EngineSetting(this.option, this.fallback, this.label);

  /// mpv's name of the option.
  final String option;

  /// The value the player starts with.
  final String fallback;

  /// The setting's title in Settings.
  final String label;

  /// The key it is stored under.
  String get key => 'engine.$name';
}
