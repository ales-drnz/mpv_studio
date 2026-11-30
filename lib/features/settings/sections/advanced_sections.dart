import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/inline_edit.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../setting_anchor.dart';
import '../settings_catalog.dart';
import '../../../studio/app_info.dart';
import '../../../studio/playback_issues.dart';
import '../../../studio/app_settings.dart';
import '../../../studio/settings_restore.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/controls/phone_rows.dart';
import '../licenses_panel.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';
import 'engine_options_editor.dart';
import 'reset_row.dart';

/// How much of the engine log reaches the Console.
class LoggingSection extends StatelessWidget {
  const LoggingSection({super.key});

  static const _levels = <(LogLevel, String)>[
    (LogLevel.off, 'Off'),
    (LogLevel.fatal, 'Fatal errors'),
    (LogLevel.error, 'Errors'),
    (LogLevel.warn, 'Warnings'),
    (LogLevel.info, 'Information'),
    (LogLevel.v, 'Verbose'),
    (LogLevel.debug, 'Debug'),
    (LogLevel.trace, 'Trace'),
  ];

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
          if (boardRows(context))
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
            )
          else
            anchoredDropdown<LogLevel>(
              scope,
              SettingsCatalog.logLevel,
              value: settings.logLevel,
              items: [
                for (final (level, label) in _levels)
                  DropdownMenuItem(value: level, child: Text(label)),
              ],
              set: (level) async {
                scope.player.setLogLevel(level);
                settings.recordLogLevel(level);
              },
            ),
        ],
      ),
    );
  }
}

/// Raw mpv options applied on every launch, one `name=value` per line.
class EngineOptionsSection extends StatefulWidget {
  const EngineOptionsSection({super.key});

  /// The options in [text]: one `name=value` per line, blank lines and
  /// lines starting with `#` skipped. Returns the bad lines in [errors].
  static List<(String, String)> parse(String text, List<String> errors) {
    final out = <(String, String)>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) {
        errors.add(line);
        continue;
      }
      out.add((line.substring(0, eq).trim(), line.substring(eq + 1).trim()));
    }
    return out;
  }

  static String format(List<(String, String)> options) =>
      [for (final (name, value) in options) '$name=$value'].join('\n');

  @override
  State<EngineOptionsSection> createState() => _EngineOptionsSectionState();
}

class _EngineOptionsSectionState extends State<EngineOptionsSection> {
  final _text = TextEditingController();
  AppSettings? _loadedFrom;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A new scope brings its own settings: show their options.
    final settings = SettingsScope.of(context).settings;
    if (identical(settings, _loadedFrom)) return;
    _loadedFrom = settings;
    _text.text = EngineOptionsSection.format(settings.rawOptions);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final scope = SettingsScope.of(context);
    final errors = <String>[];
    final options = EngineOptionsSection.parse(_text.text, errors);
    if (errors.isNotEmpty) {
      showSettingsMessage(
        context,
        'Not a name=value line: ${errors.first}. Nothing was applied.',
      );
      return;
    }
    scope.settings.recordRawOptions(options);
    var refused = 0;
    for (final (name, value) in options) {
      final ok = await scope.guard(() async {
        await scope.player.setRawProperty(name, value);
        return true;
      });
      if (ok != true) refused++;
    }
    if (!mounted) return;
    showSettingsMessage(
      context,
      refused == 0
          ? 'Applied ${options.length} engine options. They apply on every '
                'launch.'
          : 'Saved; the engine refused $refused of ${options.length} '
                'options.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = SettingsCatalog.rawOptions;
    if (boardRows(context)) {
      return const SettingsGroup(
        label: SettingsSections.engineOptions,
        children: [EngineOptionsBoardRow()],
      );
    }
    return SettingsGroup(
      label: SettingsSections.engineOptions,
      children: [
        SettingAnchor(
          entry: entry,
          child: SettingTile(
            title: entry.title,
            description: entry.description,
            below: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AppTextField(
                  controller: _text,
                  label: entry.title,
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  monospace: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  hint: 'demuxer-lavf-probesize=1048576',
                ),
                const SizedBox(height: Tokens.s8),
                TileButton(
                  label: 'Apply',
                  accent: true,
                  tooltip: 'Apply and keep the engine options',
                  onPressed: _apply,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Restarting the player, the welcome screen and resetting everything.
class PlayerSection extends StatelessWidget {
  const PlayerSection({super.key});

  /// Resets every setting. The button asks for a second press itself
  /// (an [InlineConfirm]): there is no dialog, and nothing undoes it.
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
    if (boardRows(context)) {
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
    return SettingsGroup(
      label: SettingsSections.player,
      children: [
        SettingAnchor(
          entry: SettingsCatalog.restartPlayer,
          child: SettingTile(
            title: SettingsCatalog.restartPlayer.title,
            description: SettingsCatalog.restartPlayer.description,
            enabled: restart != null,
            trailing: TileButton(
              label: 'Restart',
              tooltip: 'Restart the player',
              onPressed: restart == null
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
            trailing: TileButton(
              label: 'Show',
              tooltip: 'Show the welcome screen',
              onPressed: welcome == null ? null : () => welcome(context),
            ),
          ),
        ),
        SettingAnchor(
          entry: SettingsCatalog.reset,
          child: SettingTile(
            title: SettingsCatalog.reset.title,
            description: SettingsCatalog.reset.description,
            // Every engine, effect and network setting back to its
            // default and a restart; the theme and the saved chains stay.
            trailing: InlineConfirm(
              label: 'Reset',
              armedLabel: 'Press again to reset',
              icon: Icons.restart_alt_rounded,
              onConfirmed: () => _reset(context, scope),
            ),
          ),
        ),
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
