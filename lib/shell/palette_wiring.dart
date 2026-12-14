import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/console/console_page.dart' show ConsoleRequest;
import '../features/settings/setting_anchor.dart';
import '../features/stream/library/server_playback.dart';
import '../features/stream/library/stream_options.dart';
import '../features/stream/media_server.dart';
import '../features/stream/stream_actions.dart';
import '../studio/playback_issues.dart';
import '../studio/player_scope.dart';
import '../ui/commands.dart';
import '../ui/widgets/studio_snack.dart';
import 'palette_sources.dart';
import 'sections.dart';
import 'ui_memory.dart';

/// What the app's palette searches beside the commands: the settings
/// (with their values), the library of the connected servers, and mpv's
/// commands, which run in the Console.
List<PaletteSource> appPaletteSources(
  BuildContext context,
  PlayerApi player,
  CallGuard guard,
  StatefulNavigationShell shell,
) {
  final normalizer = PlayerScope.normalizerOf(context);
  final issues = PlayerScope.issuesOf(context);
  final favorites = PlayerScope.favoritesOf(context);
  final servers = [
    PlayerScope.serverOf(context, ServerKind.jellyfin),
    PlayerScope.serverOf(context, ServerKind.plex),
  ];
  final actions = StreamActions(
    player: player,
    guard: guard,
    notify: (message) => issues.notify(message, isError: true),
    toast: studioToastFor(context),
  );
  ServerPlayback playback(MediaServer server) => ServerPlayback(
    server: server,
    actions: actions,
    favorites: favorites,
    options:
        decodeStreamOptions(
          UiMemory.recall<String>(
            context,
            'libraryQuality.${server.kind.name}',
          ),
        ) ??
        StreamOptions(protocol: server.protocols.first),
    onFailure: (e) =>
        issues.notify(describeFailure(server.classify(e), e), isError: true),
  );
  String rg(ReplayGain m) => switch (m) {
    ReplayGain.track => 'track',
    ReplayGain.album => 'album',
    ReplayGain.no => 'off',
  };
  String? valueOf(String id) => switch (id) {
    'normalize' => normalizer.enabled ? 'on' : 'off',
    'normalizeTarget' =>
      '${normalizer.targetLufs < 0 ? '−' : ''}'
          '${normalizer.targetLufs.abs().round()} LUFS',
    'replayGainMode' => rg(player.state.settings.replayGain.mode),
    'replayGainPreamp' => '${player.state.settings.replayGain.preamp} dB',
    _ => null,
  };
  return [
    LibraryPaletteSource(
      servers: servers,
      playAlbum: (server, album) async {
        final tracks = await paletteAlbumTracks(
          server,
          album,
          (m) => issues.notify(m, isError: true),
        );
        if (tracks == null) return;
        await playback(server).playFrom(tracks, 0);
      },
      queueAlbum: (server, album) async {
        final tracks = await paletteAlbumTracks(
          server,
          album,
          (m) => issues.notify(m, isError: true),
        );
        if (tracks == null || !context.mounted) return;
        await playback(server).run(context, RowAction.addToQueue, tracks);
      },
      playTrack: (server, t) => playback(server).playFrom([t], 0),
      queueTrack: (server, t) {
        if (context.mounted) {
          playback(server).run(context, RowAction.addToQueue, [t]);
        }
      },
    ),
    SettingsPaletteSource(
      valueOf: valueOf,
      open: (entry) {
        SettingsFocus.requested.value = entry.id;
        shell.goBranch(Section.settings.index);
      },
    ),
    MpvPaletteSource(
      run: (line) {
        ConsoleRequest.pending.value = line;
        shell.goBranch(Section.console.index);
      },
    ),
  ];
}

/// An album's tracks for the palette, or null when [server] fails, which
/// [notify] then says as the Library would.
Future<List<ServerTrack>?> paletteAlbumTracks(
  MediaServer server,
  ServerAlbum album,
  void Function(String message) notify,
) async {
  try {
    return await server.fetchAlbumTracks(album);
  } catch (e) {
    notify(describeFailure(server.classify(e), e));
    return null;
  }
}
