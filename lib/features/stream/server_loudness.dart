import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show Media;

import 'media_server.dart' show ServerKind;

/// How loud a server measured a track to be. It describes the original
/// file, and holds for a transcode of it.
@immutable
class ServerLoudness {
  const ServerLoudness({required this.integrated, this.peak});

  /// From Jellyfin's gain, which is to -18 LUFS (its `DtoService`). It tells
  /// no peak.
  const ServerLoudness.fromJellyfinGain(double gain)
    : this(integrated: -18 - gain);

  /// From the loudness and the linear peak of a Plex stream.
  ServerLoudness.fromPlex(double loudness, double? peak)
    : this(
        integrated: loudness,
        peak: peak == null || peak <= 0
            ? null
            : 20 * math.log(peak) / math.ln10,
      );

  /// Integrated loudness, in LUFS.
  final double integrated;

  /// The highest sample, in dBFS; null when the server does not tell.
  final double? peak;

  @override
  bool operator ==(Object other) =>
      other is ServerLoudness &&
      other.integrated == integrated &&
      other.peak == peak;

  @override
  int get hashCode => Object.hash(integrated, peak);
}

/// The [ServerLoudness] of the tracks the servers told about, for the
/// normalizer to use where the engine cannot scan (a transcode). Notifies
/// when it learns one: Plex's comes while its track opens.
class ServerLoudnessStore extends ChangeNotifier {
  /// The store the app uses.
  static final shared = ServerLoudnessStore();

  final _byTrack = <(String, String), ServerLoudness>{};

  /// What is known of the queue entry [media]; null for one of no server.
  ServerLoudness? of(Media? media) {
    final extras = media?.extras;
    final server = extras?['server'], id = extras?['serverId'];
    if (server is! String || id is! String) return null;
    return _byTrack[(server, id)];
  }

  bool knows(ServerKind kind, String id) =>
      _byTrack.containsKey((kind.name, id));

  void put(ServerKind kind, String id, ServerLoudness loudness) {
    if (_byTrack[(kind.name, id)] == loudness) return;
    _byTrack[(kind.name, id)] = loudness;
    notifyListeners();
  }

  /// Forgets the tracks of [kind], whose ids another server gives to other
  /// tracks. Tells no one: the track that plays keeps its gain.
  void clear(ServerKind kind) =>
      _byTrack.removeWhere((key, _) => key.$1 == kind.name);
}
