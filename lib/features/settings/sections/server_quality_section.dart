import 'package:flutter/material.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/section_body.dart';
import '../../stream/library/server_quality.dart';
import '../../stream/library/stream_options.dart';
import '../../stream/media_server.dart';
import '../setting_anchor.dart';
import '../setting_values.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';

/// How each media server sends its tracks: the original file, or a
/// transcode. The same choice as the library's Quality.
class ServerQualitySection extends StatelessWidget {
  const ServerQualitySection({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final board = boardRows(context);
    Widget row(ServerKind kind, SettingEntry entry) {
      final options = serverQualityOf(scope, kind);
      void set(StreamOptions o) =>
          scope.run(() => writeServerQuality(scope, kind, o));
      return SettingAnchor(
        entry: entry,
        child: SettingTile(
          title: entry.title,
          description: entry.description,
          phoneValue: options.transcodes
              ? '${options.codec.label} ${options.bitrateKbps}'
              : options.mode.label,
          phoneBody: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, Tokens.s12),
            child: StreamOptionsForm(
              name: ServerQuality.name(kind),
              protocols: ServerQuality.protocols(kind),
              initial: options,
              onChanged: set,
            ),
          ),
          trailing: StreamOptionsButton(
            name: ServerQuality.name(kind),
            protocols: ServerQuality.protocols(kind),
            options: options,
            onChanged: set,
            trigger: !board
                ? null
                : (open, toggle) => BoardTextButton(
                    label: describeStreamOptions(options),
                    trailingGlyph: open ? Glyphs.chevronUp : Glyphs.chevronDown,
                    onTap: toggle,
                  ),
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: scope.settings.changes,
      builder: (context, _) => SettingsGroup(
        label: SettingsSections.serverQuality,
        children: [
          row(ServerKind.jellyfin, SettingsCatalog.jellyfinQuality),
          row(ServerKind.plex, SettingsCatalog.plexQuality),
        ],
      ),
    );
  }
}
