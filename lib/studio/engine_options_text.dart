import 'package:flutter/foundation.dart';

/// An engine option as the settings keep it: its name and its value.
typedef EngineOption = (String, String);

/// The options in the stored list [raw]; what is no pair is left out.
List<EngineOption> readEngineOptions(Object? raw) => [
  if (raw is List)
    for (final e in raw)
      if (e is List && e.length == 2 && e[0] is String && e[1] is String)
        (e[0] as String, e[1] as String),
];

/// The options as the editor shows them, a `name=value` a line: the [text]
/// last applied, comments and blank lines kept, while it still sets
/// [options]; else [options] written out.
String engineOptionsText(Object? text, List<EngineOption> options) {
  final listed = [for (final (name, value) in options) '$name=$value'];
  if (text is String) {
    final kept = [
      for (final l in text.split('\n'))
        if (l.trim().isNotEmpty && !l.trim().startsWith('#'))
          l.trim().replaceFirst(RegExp(r'\s*=\s*'), '='),
    ];
    if (listEquals(kept, listed)) return text;
  }
  return listed.join('\n');
}
