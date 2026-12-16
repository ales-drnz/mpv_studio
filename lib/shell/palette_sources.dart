import '../ui/commands.dart';
import 'package:flutter/widgets.dart';

import '../features/console/command_catalog.dart';
import '../features/settings/settings_catalog.dart';
import '../features/stream/library/server_cover.dart';
import '../features/stream/media_server.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show AudioFilter;
import '../ui/glyphs.dart';
import '../util/duration_format.dart';
import '../ui/widgets/meta_line.dart';

/// The settings in the palette: found by name, keywords or what they do,
/// with their value on the right; Enter opens the row in Settings.
class SettingsPaletteSource extends PaletteSource {
  SettingsPaletteSource({required this.open, this.valueOf});

  final void Function(SettingEntry entry) open;

  /// The current value of a setting, by id, when it is known.
  final String? Function(String id)? valueOf;

  @override
  PaletteScope get scope => PaletteScope.settings;

  @override
  int? get size => SettingsCatalog.all.length;

  @override
  Future<PaletteGroup?> search(String query) async {
    final q = query.trim();
    if (q.isEmpty || q.startsWith('>') || q == '?') return null;
    final found = searchSettings(q).take(2);
    return PaletteGroup('Settings', [
      for (final e in found)
        PaletteItem(
          title: '${e.section} › ${e.title}',
          detail: e.description,
          glyph: Glyphs.settings,
          value: valueOf?.call(e.id),
          run: () => open(e),
        ),
    ]);
  }
}

/// mpv's own commands: with ">" the line typed, run as it is, and the
/// commands it begins; without, the filter and the property commands
/// the words point at. Each runs in the Console, which logs it.
class MpvPaletteSource extends PaletteSource {
  MpvPaletteSource({required this.run});

  final void Function(String line) run;

  @override
  PaletteScope get scope => PaletteScope.mpv;

  @override
  int? get size => kMpvCommands.length;

  PaletteItem _item(String line, String detail) => PaletteItem(
    title: '> $line',
    detail: detail,
    glyph: Glyphs.prompt,
    mono: true,
    note: 'in Console',
    run: () => run(line),
  );

  @override
  Future<PaletteGroup?> search(String query) async {
    final q = query.trim();
    if (q.isEmpty || q == '?') return null;
    final items = <PaletteItem>[];
    if (q.startsWith('>')) {
      final line = q.substring(1).trim();
      if (line.isNotEmpty) items.add(_item(line, 'run this line'));
      final first = line.split(RegExp(r'\s+')).first.toLowerCase();
      for (final c in kMpvCommands) {
        if (items.length >= 5) break;
        if (c.name.startsWith(first) && c.name != line) {
          items.add(_item(c.name, c.doc));
        }
      }
    } else {
      final w = q.toLowerCase();
      // Every filter mpv knows, not only the rack's.
      for (final f in AudioFilter.values) {
        if (items.length >= 2) break;
        if (!f.name.toLowerCase().contains(w)) continue;
        items
          ..add(_item('af toggle @${f.name}', 'insert or remove the filter'))
          ..add(
            _item(
              'print-text \${af-metadata/${f.name}}',
              'read the live measurement',
            ),
          );
      }
    }
    if (items.isEmpty) return null;
    return PaletteGroup('mpv', items, hint: '>', note: '→ Console');
  }
}

/// The library of a connected server in the palette: its albums and
/// tracks that match, with their covers and formats. Enter plays,
/// Ctrl+Enter queues.
class LibraryPaletteSource extends PaletteSource {
  LibraryPaletteSource({
    required this.servers,
    required this.playAlbum,
    required this.queueAlbum,
    required this.playTrack,
    required this.queueTrack,
  });

  final List<MediaServer> servers;
  final void Function(MediaServer server, ServerAlbum album) playAlbum;
  final void Function(MediaServer server, ServerAlbum album) queueAlbum;
  final void Function(MediaServer server, ServerTrack track) playTrack;
  final void Function(MediaServer server, ServerTrack track) queueTrack;

  final _names = <MediaServer, Future<String?>>{};

  @override
  PaletteScope get scope => PaletteScope.library;

  @override
  Future<PaletteGroup?> search(String query) async {
    final q = query.trim();
    if (q.length < 2 || q.startsWith('>') || q == '?') return null;
    final server = servers.where((s) => s.isConnected).firstOrNull;
    if (server == null) return null;
    final found = await Future.wait([
      server.fetchAlbums(startIndex: 0, pageSize: 2, query: q),
      server.fetchTracks(startIndex: 0, pageSize: 2, query: q),
    ]);
    Map<String, ServerFormat> formats = const {};
    try {
      formats = await server.fetchAlbumFormats();
    } catch (_) {}
    final albums = (found[0] as LibraryPage<ServerAlbum>).items;
    final tracks = (found[1] as LibraryPage<ServerTrack>).items;
    Widget cover(String? url, String seed) =>
        ServerCover(url: url, radius: 8, seed: seed);
    // The server's own name, read once ("home-server"), else its host.
    final name = await (_names[server] ??= server
        .fetchInfo()
        .then((i) => i.serverName)
        .catchError((_) => null));
    final host = name ?? Uri.tryParse(server.host ?? '')?.host;
    return PaletteGroup(
      'Library',
      [
        for (final a in albums)
          PaletteItem(
            title: a.title,
            detail: [
              'Album',
              if (a.artist.isNotEmpty) a.artist,
              if (a.year != null) '${a.year}',
              if (a.trackCount case final n?) n == 1 ? '1 track' : '$n tracks',
            ].join(metaSeparator),
            lead: cover(a.artUrl, a.title),
            value: formats[a.id]?.label,
            run: () => playAlbum(server, a),
            runAlt: () => queueAlbum(server, a),
          ),
        for (final t in tracks)
          PaletteItem(
            title: t.title,
            detail: [
              'Track',
              if (t.artist.isNotEmpty) t.artist,
              if (t.album.isNotEmpty) t.album,
            ].join(metaSeparator),
            lead: cover(t.artUrl, t.album.isEmpty ? t.title : t.album),
            value: t.duration > Duration.zero
                ? formatDuration(t.duration)
                : null,
            run: () => playTrack(server, t),
            runAlt: () => queueTrack(server, t),
          ),
      ],
      note: [
        server.name,
        if (host != null && host.isNotEmpty) host,
      ].join(metaSeparator),
    );
  }
}
