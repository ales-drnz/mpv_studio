import 'package:flutter/foundation.dart';

import '../media_server.dart';
import 'stream_options.dart';

/// Where a server's playback quality is kept, for the library and for
/// Settings, which both change it.
abstract final class ServerQuality {
  /// Counts the changes made in Settings, for a library on show.
  static final changed = ValueNotifier<int>(0);

  static String key(ServerKind kind) => 'libraryQuality.${kind.name}';

  static String name(ServerKind kind) => switch (kind) {
    ServerKind.jellyfin => 'Jellyfin',
    ServerKind.plex => 'Plex',
  };

  /// The streaming protocols of [kind], the preferred one first.
  static List<StreamProtocol> protocols(ServerKind kind) => switch (kind) {
    ServerKind.jellyfin => const [StreamProtocol.hls],
    ServerKind.plex => const [StreamProtocol.dash, StreamProtocol.hls],
  };

  static StreamOptions fallback(ServerKind kind) =>
      StreamOptions(protocol: protocols(kind).first);

  /// The options in [line], or the [fallback] of [kind].
  static StreamOptions read(ServerKind kind, String? line) =>
      decodeStreamOptions(line) ?? fallback(kind);
}
