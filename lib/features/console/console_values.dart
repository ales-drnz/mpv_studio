import 'dart:convert';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/redact.dart';
import 'console_runner.dart';
import 'property_reference.dart';

/// What mpv says of the property [name], or null when it refuses. A URL
/// (`path`) comes with the user name, password and tokens it opens with:
/// they are taken out, as in the log.
Future<String?> readProperty(PlayerApi player, String name) async {
  try {
    final raw = await player.getRawProperty(name);
    return raw == null ? null : redactSecrets(raw);
  } catch (_) {
    return null;
  }
}

/// A number as the board writes it: groups of three past four digits,
/// no trailing zeros. Anything else as it is.
String numberText(String raw) {
  final v = num.tryParse(raw.trim());
  if (v == null) return raw;
  if (v == v.roundToDouble() && v.abs() < 1e15) {
    final digits = v.round().abs().toString();
    if (digits.length <= 4) return v.round().toString();
    final groups = <String>[];
    for (var end = digits.length; end > 0; end -= 3) {
      groups.insert(0, digits.substring(end - 3 < 0 ? 0 : end - 3, end));
    }
    return '${v < 0 ? '-' : ''}${groups.join(' ')}';
  }
  var s = v.toStringAsFixed(3);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// The value of [name] beside its suggestion.
String suggestionValue(String name, String type, String? raw) {
  if (raw == null) return '—';
  if (raw.isEmpty) {
    return type.startsWith('Key/value') || type == 'Object' ? '—' : '""';
  }
  final zero = kPropertyDocs[name]?.zero;
  if (zero != null && num.tryParse(raw) == 0) return '0 ($zero)';
  return numberText(raw);
}

/// The value of [name] among the watches, in its own unit.
String watchValue(String name, String? raw) {
  if (raw == null) return '—';
  switch (name) {
    case 'time-pos':
      final s = double.tryParse(raw);
      if (s == null || !s.isFinite) return raw;
      // Rounded to the hundredth first: 59.999 is 1:00.00, not 0:60.00.
      final cs = (s * 100).round();
      final m = cs ~/ 6000;
      final rest = (cs % 6000) / 100;
      return '$m:${rest.toStringAsFixed(2).padLeft(5, '0')}';
    case 'audio-params' || 'audio-out-params':
      try {
        final p = jsonDecode(raw) as Map<String, Object?>;
        final rate = p['samplerate'] as num?;
        return [
          ?p['format'] as String?,
          if (rate != null) '${numberText('${rate / 1000}')} kHz',
          if (p['channel-count'] != null) '${p['channel-count']}ch',
        ].join(' ');
      } catch (_) {
        return raw;
      }
    case 'demuxer-cache-duration':
      final v = double.tryParse(raw);
      return v == null ? raw : '${v.toStringAsFixed(1)} s';
    case 'cache-buffering-state':
      return '$raw %';
  }
  return raw.isEmpty ? '""' : numberText(raw);
}

/// A command's answer in a few words: a structured value by its size,
/// the engine's refusal of a filter by where to go instead.
String answerSummary(ConsoleResult r) {
  if (r.kind == ConsoleResultKind.error &&
      r.text.contains('owned by the effects chain')) {
    return 'Refused by the engine: use Effects';
  }
  final value = RegExp(r'^\S+ = (.*)$', dotAll: true).firstMatch(r.text);
  if (value != null) {
    try {
      final node = jsonDecode(value.group(1)!);
      if (node is Map) return 'returned a map, ${node.length} keys';
      if (node is List) return 'returned a list, ${node.length} items';
    } on FormatException {
      // Plain text: said as it is.
    }
  }
  return redactSecrets(r.text);
}
