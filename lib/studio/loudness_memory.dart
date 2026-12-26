import 'dart:async';
import 'dart:convert';

import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Media;

import '../features/stream/server_loudness.dart';
import '../util/redact.dart';
import 'loudness_file.dart'
    if (dart.library.js_interop) 'loudness_file_web.dart';

/// The loudness of the tracks measured before, so that one played again
/// starts at its level instead of taking it a moment later, when its scan
/// is ready. The scan still runs, and corrects a track that changed.
///
/// Kept in a file of its own, apart from the settings: it holds a number
/// made from each address, never the address.
class LoudnessMemory {
  LoudnessMemory([this._file]);

  /// The memory of this device; an empty one that is not kept where it
  /// cannot be read.
  static Future<LoudnessMemory> open() async {
    final memory = LoudnessMemory(await LoudnessFile.open());
    memory.read();
    return memory;
  }

  /// The most tracks kept: the ones measured longest ago leave first.
  static const int most = 5000;

  final LoudnessFile? _file;
  final _byKey = <String, ServerLoudness>{};
  Timer? _save;

  ServerLoudness? of(Media? media) =>
      media == null ? null : _byKey[_keyOf(media)];

  void put(Media media, ServerLoudness loudness) {
    final key = _keyOf(media);
    final same = _byKey.remove(key) == loudness;
    _byKey[key] = loudness;
    if (same) return;
    if (_byKey.length > most) _byKey.remove(_byKey.keys.first);
    if (_file != null) _save ??= Timer(const Duration(seconds: 5), _write);
  }

  /// A number for the track [media] plays: by the server's own name for
  /// it, whose address changes with the login, or by the address without
  /// what is secret in it.
  static String _keyOf(Media media) {
    final server = media.extras?['server'], id = media.extras?['serverId'];
    final uri = media.uri;
    final text = server is String && id is String
        ? '$server ${Uri.tryParse(uri)?.host ?? ''} $id'
        : redactSecrets(uri);
    int hash(int seed) {
      var h = seed;
      for (final b in utf8.encode(text)) {
        h = ((h ^ b) * 0x01000193) & 0xffffffff;
      }
      return h;
    }

    return '${hash(0x811c9dc5).toRadixString(36)}'
        '.${hash(0x1b873593).toRadixString(36)}';
  }

  /// Reads what the file keeps.
  void read() {
    try {
      final json = jsonDecode(_file?.read() ?? '{}');
      if (json is! Map) return;
      for (final MapEntry(:key, :value) in json.entries) {
        if (value case [final num integrated, final num? peak]) {
          _byKey['$key'] = ServerLoudness(
            integrated: integrated.toDouble(),
            peak: peak?.toDouble(),
          );
        }
      }
    } on Object {
      // A damaged file is measured anew.
    }
  }

  void _write() {
    _save?.cancel();
    _save = null;
    double short(double v) => (v * 100).roundToDouble() / 100;
    _file?.write(
      jsonEncode({
        for (final MapEntry(:key, :value) in _byKey.entries)
          key: [
            short(value.integrated),
            if (value.peak case final peak?) short(peak) else null,
          ],
      }),
    );
  }

  void dispose() {
    if (_save != null) _write();
  }
}
