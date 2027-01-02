import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../licenses_panel.dart';

/// The licenses as a page in the panel: the outline, the transport and
/// the status bar stay; back or Escape returns to Advanced.
class SettingsLicensesPage extends StatelessWidget {
  const SettingsLicensesPage({
    super.key,
    required this.versions,
    required this.focus,
    required this.onClose,
  });

  /// The engine's.
  final LibraryVersions versions;

  /// Holds the keyboard for Escape.
  final FocusNode focus;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: Focus(
        focusNode: focus,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 47,
              // At the cards' left edge: one 24 margin round the page.
              padding: const EdgeInsets.symmetric(horizontal: 24),
              alignment: Alignment.centerLeft,
              child: LicensesCrumb(onBack: onClose),
            ),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: LicensesPanel(
                  versions: {
                    if (versions.mpvVersion.isNotEmpty)
                      'mpv': _bare(versions.mpvVersion),
                    if (versions.ffmpegVersion.isNotEmpty)
                      'FFmpeg': _bare(versions.ffmpegVersion),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "0.42.0" of "mpv 0.42.0-dirty", "8.0" of "n8.0".
  static String _bare(String v) {
    final m = RegExp(r'\d+(?:\.\d+)+').firstMatch(v);
    return m?.group(0) ?? v;
  }
}
