import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../studio/app_info.dart';
import '../../../studio/playback_issues.dart';
import '../../../studio/settings_restore.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/controls/phone_rows.dart';
import '../../../ui/widgets/section_body.dart';
import '../licenses_panel.dart';
import '../setting_anchor.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';
import 'board_reset_row.dart';
import 'engine_options_editor.dart';

/// How much of the engine log reaches the Console.
class LoggingSection extends StatelessWidget {
  const LoggingSection({super.key});

  /// The levels the board offers, as the Console's toolbar does: Errors
  /// and Fatal are one to the listener, and Off, Fatal and Trace stay in
  /// the Console's menu.
  static const boardLevels = <(LogLevel, String)>[
    (LogLevel.error, 'Error'),
    (LogLevel.warn, 'Warn'),
    (LogLevel.info, 'Info'),
    (LogLevel.v, 'Verbose'),
    (LogLevel.debug, 'Debug'),
  ];

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final settings = scope.settings;
    final entry = SettingsCatalog.logLevel;
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) => SettingsGroup(
        label: SettingsSections.logging,
        children: [
          SettingAnchor(
            entry: entry,
            child: SettingTile(
              title: entry.title,
              description: entry.description,
              phoneValue:
                  boardLevels
                      .where((l) => l.$1 == settings.logLevel)
                      .firstOrNull
                      ?.$2 ??
                  settings.logLevel.name,
              phoneMenu: true,
              phoneBody: PhoneChoices<LogLevel>(
                choices: [
                  for (final (v, label) in boardLevels)
                    (value: v, label: label, detail: null, raw: null),
                ],
                value: settings.logLevel,
                onPick: (level) {
                  scope.player.setLogLevel(level);
                  settings.recordLogLevel(level);
                },
              ),
              trailing: BoardSegments<LogLevel>(
                label: entry.title,
                options: boardLevels,
                selected: settings.logLevel,
                onPick: (level) {
                  scope.player.setLogLevel(level);
                  settings.recordLogLevel(level);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Raw mpv options applied on every launch, one `name=value` per line.
class EngineOptionsSection extends StatelessWidget {
  const EngineOptionsSection({super.key});

  @override
  Widget build(BuildContext context) => const SettingsGroup(
    label: SettingsSections.engineOptions,
    children: [EngineOptionsBoardRow()],
  );
}

/// Restarting the player, the welcome screen and resetting everything.
class PlayerSection extends StatelessWidget {
  const PlayerSection({super.key});

  /// Resets every setting. The row asks for a second press itself, with
  /// no dialog. The settings before it are kept ([SettingsRestore]): the
  /// restarted studio offers them back for the rest of the session.
  static Future<void> _reset(BuildContext context, SettingsScope scope) async {
    final snapshot = scope.settings.snapshot();
    await scope.settings.resetToDefaults();
    if (!context.mounted) return;
    final restart = scope.restart;
    if (restart != null) {
      // The studio the restart brings up says so, offering the snapshot
      // back for the rest of the session.
      SettingsRestore.hold(snapshot);
      await restart();
    } else {
      showSettingsMessage(context, 'Settings reset. Restart the app.');
    }
  }

  /// Runs [restart] and says [done] once the player is back: the restart
  /// takes this page and the app's messenger down, so the next studio's
  /// notices say it.
  static Future<void> _restartSaying(
    BuildContext context,
    Future<void> Function() restart,
    String done,
  ) {
    PlaybackIssues.carryOver(done);
    return restart();
  }

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final restart = scope.restart;
    final welcome = scope.showWelcome;
    return SettingsGroup(
      label: SettingsSections.player,
      children: [
        SettingAnchor(
          entry: SettingsCatalog.restartPlayer,
          child: SettingTile(
            title: SettingsCatalog.restartPlayer.title,
            description: SettingsCatalog.restartPlayer.description,
            enabled: restart != null,
            trailing: BoardTextButton(
              label: 'Restart',
              glyph: Glyphs.restart,
              tonal: true,
              onTap: restart == null
                  ? null
                  : () => unawaited(
                      _restartSaying(context, restart, 'Player restarted'),
                    ),
            ),
          ),
        ),
        SettingAnchor(
          entry: SettingsCatalog.welcome,
          child: SettingTile(
            title: SettingsCatalog.welcome.title,
            description: SettingsCatalog.welcome.description,
            enabled: welcome != null,
            trailing: BoardTextButton(
              label: 'Open',
              trailingGlyph: Glyphs.chevronRight,
              onTap: welcome == null ? null : () => welcome(context),
            ),
          ),
        ),
        BoardResetRow(onConfirmed: () => _reset(context, scope)),
      ],
    );
  }
}

/// The app and engine versions, and the open source licenses.
class AboutSection extends StatelessWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context) {
    final state = SettingsScope.of(context).player.state;
    String or(String v) => v.isEmpty ? Tokens.noValue : v;
    return SettingsGroup(
      label: SettingsSections.about,
      children: [
        SettingAnchor(
          entry: SettingsCatalog.about,
          child: const InfoRow(label: 'App', value: appName),
        ),
        InfoRow(label: 'Engine', value: or(state.versions.mpvVersion)),
        InfoRow(label: 'FFmpeg', value: or(state.versions.ffmpegVersion)),
        SettingAnchor(
          entry: SettingsCatalog.licenses,
          child: SettingTile(
            title: SettingsCatalog.licenses.title,
            description: SettingsCatalog.licenses.description,
            trailing: TileButton(
              label: 'View',
              tooltip: 'Show the open source licenses',
              // The page inside Settings where there is one (the board);
              // else Flutter's license page. Both list the libmpv texts
              // mpv_audio_kit registers at MpvAudioKit.ensureInitialized
              // and those of every Dart package.
              onPressed: () {
                final open = OpenLicenses.maybeOf(context);
                if (open != null) return open();
                showLicensePage(
                  context: context,
                  applicationName: appName,
                  applicationVersion: appVersion,
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
