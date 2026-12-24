import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../util/media_labels.dart';

/// One readable problem for the user, shown as a toast by the shell.
@immutable
class PlaybackNotice {
  const PlaybackNotice(
    this.message, {
    this.isError = true,
    this.actionLabel,
    this.onAction,
  });

  final String message;

  /// A way out the toast offers (play a stream again), instead of the
  /// way to the log.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A problem (shown longer, with a way to the log) rather than plain
  /// information such as "End of queue".
  final bool isError;

  @override
  String toString() => 'PlaybackNotice($message${isError ? '' : ', info'})';
}

/// The toast text for a track that stopped on [error]. [title] names the
/// track when known.
String describeEndFileError(EndFileError error, {String? title}) {
  final track = title == null || title.isEmpty ? 'the track' : '"$title"';
  if (error.isAudioOutputError) {
    return 'The audio device could not be opened. Pick another output in '
        'Settings, Output.';
  }
  if (error.isFormatError) {
    return 'Could not play $track: no playable audio found.';
  }
  if (error.isLoadingError) {
    return 'Could not open $track. Check the file or the connection.';
  }
  return 'Playback of $track stopped: ${_sentence(error.message)}$_seeLog';
}

/// Where the rest of an error the toast cannot explain is.
const _seeLog = ' The Console log has the details.';

/// The toast text for a player call that threw [error].
String describeCallError(Object error) => switch (error) {
  MpvCommandException(:final name, :final message) =>
    'The player refused "$name": ${_sentence(message)}$_seeLog',
  SourceException(:final uri, :final message) =>
    'Could not open "${nameFromUri(uri)}": ${_sentence(message)}',
  PlayerInitException(:final message) =>
    'The audio engine did not start: ${_sentence(message)}',
  RangeError() => 'That queue entry is no longer there.',
  _ => 'Something went wrong: ${_sentence(error.toString())}$_seeLog',
};

/// [text] trimmed, with a final full stop.
String _sentence(String text) {
  final t = text.trim();
  if (t.isEmpty) return 'unknown error.';
  return RegExp(r'[.!?]$').hasMatch(t) ? t : '$t.';
}
