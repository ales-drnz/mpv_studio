import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_file.dart'
    if (dart.library.js_interop) 'settings_file_web.dart';

/// The JSON blob behind [AppSettings], kept in [SharedPreferences] under
/// one key. Reads are typed with a default; writes are debounced and
/// notify the listeners when a value actually changed.
///
/// [load] migrates a blob written by an older MPV Studio
/// ([migrateSettings]), so nothing the user set is lost across updates.
class SettingsStore extends ChangeNotifier {
  SettingsStore(
    this._prefs,
    Map<String, Object?> data, {
    this.debounce = const Duration(milliseconds: 400),
  }) : _data = data;

  /// The preferences key. Kept from MPV Studio 0.2: the blob carries its
  /// own [settingsSchema] version instead.
  static const key = 'mpv_studio.settings.v1';

  /// Loads the persisted blob (empty on first run, or when it is corrupt),
  /// migrated to the current [settingsSchema].
  static Future<SettingsStore> load() async {
    final prefs = await _open();
    final raw = prefs.getString(key);
    var data = <String, Object?>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) data = decoded.cast<String, Object?>();
      } on FormatException {
        // A corrupt blob starts clean rather than crash the launch.
      }
    }
    return SettingsStore(prefs, migrateSettings(data));
  }

  /// Whether the file of the preferences is looked at before they are
  /// read: off in a test whose preferences are in memory.
  @visibleForTesting
  static bool repairs = true;

  /// The preferences. On Linux and Windows they are one file, written over
  /// in place: when the last write was cut short (a power cut, a full disk)
  /// the copy of the last good start takes its place, or none does.
  static Future<SharedPreferences> _open() async {
    if (repairs) await repairSettings(key);
    try {
      final prefs = await SharedPreferences.getInstance();
      unawaited(keepGoodSettings(key));
      return prefs;
    } on FormatException {
      await setDamagedSettingsAside();
      try {
        return await SharedPreferences.getInstance();
      } on FormatException {
        await setDamagedSettingsAside();
        return SharedPreferences.getInstance();
      }
    }
  }

  final SharedPreferences _prefs;
  final Map<String, Object?> _data;
  final Duration debounce;

  /// The values of [writeLater], made when they are read or saved.
  final _later = <String, Object? Function()>{};
  Timer? _saveTimer;

  /// The raw value under [k], for the typed getters of [AppSettings].
  Object? operator [](String k) {
    _settle();
    return _data[k];
  }

  bool containsKey(String k) => _data.containsKey(k);

  /// Every value, copied: what [replaceAll] puts back.
  Map<String, Object?> copy() {
    _settle();
    return jsonDecode(jsonEncode(_data)) as Map<String, Object?>;
  }

  /// Records under [k] what [value] gives once it is needed: for what
  /// changes often and takes long to write out. Nobody is notified.
  void writeLater(String k, Object? Function() value) {
    _later[k] = value;
    _saveSoon();
  }

  void _settle() {
    if (_later.isEmpty) return;
    final later = Map.of(_later);
    _later.clear();
    later.forEach((k, value) => _data[k] = value());
  }

  /// Drops every value and writes [values] in their place.
  void replaceAll(Map<String, Object?> values) {
    _later.clear();
    _data
      ..clear()
      ..addAll(values);
    _changed();
  }

  // The typed readers fall back to the default for a value of the wrong
  // type (a hand-edited or damaged blob), so one bad value never stops the
  // launch.
  double readDouble(String k, double d) => switch (_data[k]) {
    final num v when v.isFinite => v.toDouble(),
    _ => d,
  };
  int readInt(String k, int d) => switch (_data[k]) {
    final num v when v.isFinite => v.toInt(),
    _ => d,
  };
  bool readBool(String k, bool d) => switch (_data[k]) {
    final bool v => v,
    _ => d,
  };
  String readString(String k, String d) => switch (_data[k]) {
    final String v => v,
    _ => d,
  };

  /// The [values] entry named by the string under [k], or [d].
  E readEnum<E extends Enum>(String k, List<E> values, E d) {
    final name = _data[k];
    for (final v in values) {
      if (v.name == name) return v;
    }
    return d;
  }

  /// Records [value] under [k]; saves (debounced) and notifies only when
  /// it changed. JSON values (lists, maps) compare by content.
  void write(String k, Object? value) {
    // JSON has no such number, and one would stop every save.
    if (value is double && !value.isFinite) return;
    _later.remove(k);
    final old = _data[k];
    final same = value is List || value is Map
        ? jsonEncode(old) == jsonEncode(value)
        : old == value;
    if (same && _data.containsKey(k)) return;
    _data[k] = value;
    _changed();
  }

  /// Records several values at once, with one save and one notification.
  void writeAll(Map<String, Object?> values) {
    var changed = false;
    values.forEach((k, v) {
      if (_data[k] == v && _data.containsKey(k)) return;
      _data[k] = v;
      changed = true;
    });
    if (changed) _changed();
  }

  /// Drops every value except the [keep] keys (and the schema version).
  void clear({Set<String> keep = const {}}) {
    _settle();
    _data.removeWhere((k, _) => k != schemaKey && !keep.contains(k));
    _changed();
  }

  void _changed() {
    _saveSoon();
    notifyListeners();
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(debounce, flush);
  }

  /// Writes the blob now, cancelling a pending debounced save.
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _settle();
    await _prefs.setString(key, jsonEncode(_data));
  }

  /// Writes a pending change and stops the debounce timer.
  Future<void> close() async {
    if (_saveTimer?.isActive ?? false) await flush();
    _saveTimer?.cancel();
  }
}

/// The key of the blob's schema version.
const schemaKey = 'schema';

/// The current version of the settings blob.
///
/// 1: MPV Studio 0.2 (no version key).
/// 2: MPV Studio 0.3: adds the network, logging and raw option keys,
///    stores an automatic output driver as an empty string, and marks a
///    0.2 user as past the welcome screen.
/// 3: MPV Studio 0.5.4: forgets the untimed null output. Its switch was
///    called "Fallback to null output", so nobody chose what it did.
/// 4: MPV Studio 0.5.5: a network timeout of 60 s, the default until then,
///    follows the new one: the player now tries again after it. So does
///    a read-ahead of 150 and 50 MiB, now smaller on phones and the web.
const settingsSchema = 4;

/// Upgrades [data] from whichever schema wrote it to [settingsSchema],
/// keeping every value an older version stored.
Map<String, Object?> migrateSettings(Map<String, Object?> data) {
  final out = Map<String, Object?>.of(data);
  final version = out[schemaKey];
  final from = version is num ? version.toInt() : 1;
  if (from < 2) {
    // 0.2 could store the driver picker's "auto" literally; mpv has no
    // driver of that name, and 0.3 stores automatic as empty.
    if (out['audioDriver'] == 'auto') out['audioDriver'] = '';
    // Someone who used 0.2 knows the app: the welcome screen is for a
    // first launch (Settings still opens it).
    if (out.isNotEmpty) out['onboarded'] = true;
  }
  if (from < 3) out.remove('audioNullUntimed');
  if (from < 4 && out['networkTimeoutSecs'] == 60) {
    out.remove('networkTimeoutSecs');
  }
  if (from < 4 &&
      out['demuxerMaxBytes'] == 150 << 20 &&
      out['demuxerMaxBackBytes'] == 50 << 20 &&
      out['demuxerReadaheadMs'] == 1000) {
    out
      ..remove('demuxerMaxBytes')
      ..remove('demuxerMaxBackBytes')
      ..remove('demuxerReadaheadMs');
  }
  out[schemaKey] = settingsSchema;
  return out;
}
