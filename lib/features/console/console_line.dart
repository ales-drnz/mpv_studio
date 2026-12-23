import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'console_log.dart';

/// What a Console line is.
enum ConsoleLineKind {
  /// An engine or library log entry.
  log,

  /// A command the user ran.
  input,

  /// A command's answer.
  output,

  /// How a command was routed to the Player API.
  routed,

  /// A command that failed.
  error,
}

/// One line of the Console.
@immutable
class ConsoleLine {
  const ConsoleLine(
    this.kind,
    this.text, {
    this.level = LogLevel.info,
    this.prefix = '',
    this.at,
  });

  ConsoleLine.log(LoggedEntry e)
    : kind = ConsoleLineKind.log,
      text = e.entry.text,
      level = e.entry.level,
      prefix = e.entry.prefix,
      at = e.at;

  final ConsoleLineKind kind;
  final LogLevel level;
  final String prefix;

  /// The text; a command without its prompt.
  final String text;

  /// When the line came, if known.
  final DateTime? at;

  /// The text as the log shows it: a command after its prompt.
  String get shown => kind == ConsoleLineKind.input ? '› $text' : text;

  /// The module column: mpv's prefix for a log line, the console for the
  /// commands and their answers.
  String get module => kind == ConsoleLineKind.log ? prefix : 'console';

  /// The line as plain text, for copying.
  String get plain => [
    if (at != null) consoleTime(at!),
    if (kind == ConsoleLineKind.log && prefix.isNotEmpty) '[$prefix]',
    shown,
  ].join(' ');

  /// Whether [query] (lower case) appears in the text or the prefix.
  bool matches(String query) =>
      query.isEmpty ||
      shown.toLowerCase().contains(query) ||
      prefix.toLowerCase().contains(query);
}

/// [t] as the log's time column reads it: 16:42:07.112.
String consoleTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
      '${t.millisecond.toString().padLeft(3, '0')}';
}

/// Severity rank, lower is more severe.
int logSeverity(LogLevel l) => switch (l) {
  LogLevel.fatal => 0,
  LogLevel.error => 1,
  LogLevel.warn => 2,
  LogLevel.info => 4,
  LogLevel.v => 5,
  LogLevel.debug => 6,
  LogLevel.trace => 7,
  LogLevel.off => 8,
};
