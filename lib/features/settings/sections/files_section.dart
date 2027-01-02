import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../studio/engine_setting.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../../../util/media_import.dart';
import '../setting_anchor.dart';
import '../setting_values.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';

/// What opens with a file: its folder, the audio beside it, and the
/// language of the track that plays.
class FilesSection extends StatelessWidget {
  const FilesSection({super.key, this.web = kIsWeb});

  /// Whether the app runs in a browser, which shows no folder.
  final bool web;

  /// [text] as mpv's language list ("it,en"), or null when a part of it
  /// is no language code.
  static String? languages(String text) {
    final codes = [
      for (final c in text.toLowerCase().split(RegExp(r'[\s,;]+')))
        if (c.isNotEmpty) c,
    ];
    final code = RegExp(r'^[a-z]{2,3}(-[a-z0-9]{2,8})*$');
    return codes.every(code.hasMatch) ? codes.join(',') : null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    final settings = scope.settings;
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) => SettingsGroup(
        label: SettingsSections.files,
        children: [
          SettingAnchor(
            entry: SettingsCatalog.audioLanguages,
            child: TextRow(
              label: SettingsCatalog.audioLanguages.title,
              description:
                  '${SettingsCatalog.audioLanguages.description}. '
                  'Press Enter to apply.',
              value: settings.engineValue(EngineSetting.audioLanguages),
              hint: 'it, en',
              emptyText: 'Any',
              onSubmitted: (text) {
                final value = languages(text);
                if (value == null) {
                  showSettingsMessage(
                    context,
                    'Write language codes, such as it, en or ja.',
                  );
                  return;
                }
                scope.run(
                  () => writeEngineSetting(
                    scope,
                    EngineSetting.audioLanguages,
                    value,
                  ),
                );
              },
            ),
          ),
          if (!web) ...[
            anchoredSwitch(
              scope,
              SettingsCatalog.queueFolder,
              value: settings.queueFolder && canListFolders,
              enabled: canListFolders,
              set: (v) async => settings.recordQueueFolder(v),
            ),
            anchoredSegments<String>(
              scope,
              SettingsCatalog.companionAudio,
              selected: settings.engineValue(EngineSetting.companionAudio),
              set: (v) =>
                  writeEngineSetting(scope, EngineSetting.companionAudio, v),
              options: const [
                SegmentOption('no', 'Off'),
                SegmentOption('exact', 'Same name'),
                SegmentOption(
                  'fuzzy',
                  'Similar',
                  tooltip: 'Names that contain the name of the video',
                ),
                SegmentOption(
                  'all',
                  'All',
                  tooltip: 'Every audio file in the folder',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
