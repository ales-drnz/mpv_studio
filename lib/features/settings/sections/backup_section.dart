import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../studio/app_info.dart';
import '../../../studio/settings_backup.dart';
import '../../../studio/settings_restore.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_body.dart';
import '../setting_anchor.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'engine_options_editor.dart' show saySetting;

/// The settings and the effects chains in a file, and back. A phone has no
/// save dialog, so there they go through the clipboard.
class BackupSection extends StatelessWidget {
  const BackupSection({super.key, this.save = _save, this.open = _open});

  /// Writes the backup where the user says; false when they gave no place.
  final Future<bool> Function(String name, String json) save;

  /// The text of the backup the user picks; null when cancelled.
  final Future<String?> Function() open;

  static const _type = XTypeGroup(
    label: 'MPV Studio backup',
    extensions: ['json'],
    mimeTypes: ['application/json'],
    uniformTypeIdentifiers: ['public.json'],
  );

  static bool get _clipboard =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<bool> _save(String name, String json) async {
    if (_clipboard) {
      await Clipboard.setData(ClipboardData(text: json));
      return true;
    }
    final at = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [_type],
    );
    if (at == null) return false;
    await XFile.fromData(
      Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      name: name,
    ).saveTo(at.path);
    return true;
  }

  static Future<String?> _open() async {
    if (_clipboard) {
      return (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    }
    final file = await openFile(acceptedTypeGroups: const [_type]);
    return file?.readAsString();
  }

  Future<void> _export(BuildContext context, SettingsScope scope) async {
    final backup = SettingsBackup.encode(
      scope.settings.snapshot(),
      version: appVersion,
    );
    final String said;
    try {
      if (!await save('mpv-studio-settings.json', backup.json)) return;
      final done = _clipboard ? 'Settings copied' : 'Settings exported';
      said = backup.leftOut.isEmpty
          ? done
          : '$done without ${backup.leftOut.join(' and ')}';
    } on Object catch (e) {
      if (context.mounted) {
        saySetting(context, 'Could not export the settings: $e');
      }
      return;
    }
    if (context.mounted) saySetting(context, said);
  }

  Future<void> _import(BuildContext context, SettingsScope scope) async {
    final settings = scope.settings;
    final Map<String, Object?> next;
    try {
      final text = await open();
      if (text == null) return;
      next = SettingsBackup.decode(text, current: settings.snapshot());
    } on Object catch (e) {
      if (context.mounted) {
        saySetting(
          context,
          e is FormatException ? e.message : 'Could not read the backup: $e',
        );
      }
      return;
    }
    // Nothing is lost: the restarted studio offers these back.
    final before = settings.snapshot();
    final added = SettingsBackup.addedChains(before, next);
    final said = switch (added) {
      0 => 'Settings imported',
      1 => 'Settings imported, 1 chain added',
      _ => 'Settings imported, $added chains added',
    };
    await settings.restore(next);
    final restart = scope.restart;
    if (restart != null) {
      SettingsRestore.hold(before, message: said);
      await restart();
    } else if (context.mounted) {
      saySetting(context, '$said. Restart the app.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    return SettingsGroup(
      label: SettingsSections.backup,
      children: [
        SettingAnchor(
          entry: SettingsCatalog.exportSettings,
          child: SettingTile(
            title: SettingsCatalog.exportSettings.title,
            description: SettingsCatalog.exportSettings.description,
            trailing: TileButton(
              label: _clipboard ? 'Copy' : 'Export',
              tooltip: _clipboard
                  ? 'Copy the settings to the clipboard'
                  : 'Export the settings to a file',
              onPressed: () => _export(context, scope),
            ),
          ),
        ),
        SettingAnchor(
          entry: SettingsCatalog.importSettings,
          child: SettingTile(
            title: SettingsCatalog.importSettings.title,
            description: SettingsCatalog.importSettings.description,
            trailing: TileButton(
              label: _clipboard ? 'Paste' : 'Import',
              tooltip: _clipboard
                  ? 'Take the settings on the clipboard'
                  : 'Import the settings from a file',
              onPressed: () => _import(context, scope),
            ),
          ),
        ),
      ],
    );
  }
}
