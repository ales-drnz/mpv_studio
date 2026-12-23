import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/tokens.dart';

/// The colour of the engine's state: green as it plays, amber as it
/// waits.
Color engineStateColor(MpvPlaybackState s) => switch (s) {
  MpvPlaybackState.idle => Tokens.fgFaint,
  MpvPlaybackState.loading || MpvPlaybackState.buffering => Tokens.amber,
  MpvPlaybackState.playing => Tokens.green,
  MpvPlaybackState.paused => Tokens.accent,
  MpvPlaybackState.completed => Tokens.fgDim,
};

/// What needs a word about the state: a stream its connection cut short,
/// or a request to play and an audio that differ. Null when they agree or
/// there is nothing to wait for (no file loaded, the end reached).
String? engineStateNote(PlayerState s, MpvPlaybackState phase) {
  final p = s.playback;
  if (p.completed && s.network.readError == true) {
    return 'The connection dropped: the stream ended before its end.';
  }
  if (p.playing && !p.playWhenReady) {
    return 'Audio runs without a play request: a raw command started it. '
        'The request follows the next play or pause.';
  }
  final waiting =
      phase == MpvPlaybackState.loading || phase == MpvPlaybackState.buffering;
  if (p.playWhenReady && !p.playing && waiting) {
    return 'Play requested, waiting for the engine to load or buffer.';
  }
  return null;
}
