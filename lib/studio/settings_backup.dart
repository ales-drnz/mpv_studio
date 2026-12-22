import 'dart:convert';

import '../util/redact.dart';
import 'settings_store.dart';

/// The settings and the effects chains as a file the user keeps: JSON with
/// no password, header or token in it.
abstract final class SettingsBackup {
  static const _app = 'mpv-studio';
  static const _format = 1;

  /// What stays on this device: the queue holds the addresses of its
  /// entries, tokens included, and the welcome is this install's own.
  static const _own = {'queue', 'onboarded'};

  static final _secret = RegExp(
    'header|cookie|passw|token|secret|key|auth',
    caseSensitive: false,
  );

  /// Whether the engine option [name] with [value] may carry a secret.
  static bool _private(String name, String value) {
    final line = '$name=$value';
    return _secret.hasMatch(line) || redactSecrets(line) != line;
  }

  /// The backup of [settings], and what was left out of it.
  static ({String json, List<String> leftOut}) encode(
    Map<String, Object?> settings, {
    required String version,
  }) {
    final out = {
      for (final e in settings.entries)
        if (!_own.contains(e.key)) e.key: e.value,
    };
    final leftOut = <String>[];
    final proxy = out['httpProxy'];
    if (proxy is String) {
      final uri = Uri.tryParse(proxy);
      if (uri == null || proxy.contains('@')) {
        out['httpProxy'] = uri == null || uri.userInfo.isEmpty
            ? ''
            : '${uri.replace(userInfo: '')}'.replaceFirst('//@', '//');
        leftOut.add('the proxy login');
      }
    }
    final raw = out['rawOptions'];
    if (raw is List) {
      final kept = [
        for (final o in raw)
          if (o is List && o.length == 2 && !_private('${o[0]}', '${o[1]}')) o,
      ];
      final dropped = raw.length - kept.length;
      if (dropped > 0) {
        leftOut.add(
          dropped == 1 ? '1 engine option' : '$dropped engine options',
        );
      }
      out['rawOptions'] = kept;
      // The text may hold a secret in a comment: the list writes it again.
      out.remove('rawOptionsText');
    }
    return (
      json: const JsonEncoder.withIndent('  ').convert({
        'app': _app,
        'format': _format,
        'version': version,
        'settings': out,
      }),
      leftOut: leftOut,
    );
  }

  /// The settings in [text], over what [current] keeps for itself. Throws
  /// a [FormatException] that says what is wrong with it.
  static Map<String, Object?> decode(
    String text, {
    required Map<String, Object?> current,
  }) {
    final Object? file;
    try {
      file = jsonDecode(text);
    } on FormatException {
      throw const FormatException('This is not an MPV Studio backup');
    }
    if (file is! Map || file['app'] != _app || file['settings'] is! Map) {
      throw const FormatException('This is not an MPV Studio backup');
    }
    final settings = (file['settings'] as Map).cast<String, Object?>();
    final format = file['format'];
    final schema = settings[schemaKey];
    if (format is! int ||
        format > _format ||
        (schema is num && schema > settingsSchema)) {
      throw const FormatException(
        'This backup comes from a newer MPV Studio: update the app first',
      );
    }
    return {
      for (final e in migrateSettings(settings).entries)
        if (!_own.contains(e.key)) e.key: e.value,
      for (final k in _own)
        if (current.containsKey(k)) k: current[k],
    };
  }
}
