import 'package:dart_smb2/dart_smb2.dart' show Smb2ErrorType, Smb2Exception;
import 'package:material_ui/material_ui.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../source_failure.dart';
import '../stream_actions.dart';
import '../widgets/account_button.dart';
import '../widgets/playlist_builder.dart';
import '../widgets/stream_row.dart';
import '../widgets/stream_states.dart';
import 'samba_browser.dart';
import 'samba_share.dart';

/// Where a share's browser is: up a folder, the path, and the host with
/// its Disconnect.
class SambaPathBar extends StatelessWidget {
  const SambaPathBar({super.key, required this.browser});

  final SambaBrowser browser;

  @override
  Widget build(BuildContext context) {
    final path = browser.path;
    final share = browser.login?.share ?? '';
    return Padding(
      padding: const EdgeInsets.only(top: Tokens.s8, bottom: Tokens.s12),
      child: Row(
        children: [
          RowButton(
            icon: Icons.arrow_upward_rounded,
            tooltip: 'Up one folder',
            onPressed: path.isEmpty ? null : browser.up,
          ),
          const SizedBox(width: Tokens.s8),
          Expanded(
            child: Container(
              height: controlHeightOf(context),
              padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
              decoration: ShapeDecoration(
                color: Tokens.surface3,
                shape: Tokens.pill,
              ),
              child: Row(
                children: [
                  StudioIcon(
                    Icons.folder_open_rounded,
                    size: Tokens.iconMd,
                    color: Tokens.fgDim,
                  ),
                  const SizedBox(width: Tokens.s8),
                  Expanded(
                    child: Text(
                      path.isEmpty ? share : '$share/$path',
                      style: Tokens.body.copyWith(fontFamily: Tokens.mono),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Tokens.s8),
          AccountButton(
            label: browser.login?.host ?? 'Samba',
            icon: Icons.dns_outlined,
            action: 'Disconnect from the share',
            onAction: browser.disconnect,
          ),
        ],
      ),
    );
  }
}

/// The folder on show: its subfolders, then its audio files, or what
/// stands in for them while it loads, when it is empty or not readable.
class SambaFolder extends StatelessWidget {
  const SambaFolder({super.key, required this.browser, required this.actions});

  final SambaBrowser browser;
  final StreamActions actions;

  @override
  Widget build(BuildContext context) {
    final path = browser.path;
    final listed = browser.entries;
    if (browser.listing && listed == null) {
      return const StreamLoading(label: 'Reading the folder');
    }
    final error = browser.listError;
    if (error != null) {
      // One folder closed to this user, in a share that is open: the login
      // is good and stays.
      final closed =
          error is Smb2Exception && error.type == Smb2ErrorType.accessDenied;
      final kind = closed ? FailureKind.other : classifySambaError(error);
      return StreamMessage(
        icon: kind == FailureKind.network
            ? Icons.wifi_off_rounded
            : Icons.error_outline_rounded,
        error: true,
        title: 'Could not read this folder',
        message: closed
            ? 'This user may not open it.'
            : describeFailure(kind, error),
        actionLabel: kind == FailureKind.auth ? 'Sign in again' : 'Retry',
        onAction: kind == FailureKind.auth
            ? browser.disconnect
            : () => browser.open(path),
      );
    }
    final entries = listed ?? const <SambaEntry>[];
    if (entries.isEmpty) {
      return const StreamMessage(
        icon: Icons.folder_off_outlined,
        title: 'Nothing to play here',
        message: 'This folder has no subfolders and no audio files.',
      );
    }
    final login = browser.login!;
    void play(SambaEntry file) {
      final (:files, :index) = browser.queueFrom(file);
      if (files.isNotEmpty) actions.playAll(files, index: index);
    }

    return PlaylistBuilder(
      player: actions.player,
      builder: (context, pl) {
        final playing = pl.current?.uri ?? '';
        return Stack(
          children: [
            ListView.separated(
              padding: PageEnd.padding(context),
              itemCount: entries.length,
              // Rows 8 apart: a folder list reads as separate places.
              separatorBuilder: (_, _) => const SizedBox(height: StreamRow.gap),
              itemBuilder: (context, i) {
                final e = entries[i];
                if (e.isDirectory) {
                  return StreamRow(
                    title: e.name,
                    icon: Icons.folder_rounded,
                    onTap: () => browser.open(joinSambaPath(path, e.name)),
                    trailing: [
                      Padding(
                        padding: const EdgeInsets.only(right: Tokens.s8),
                        child: StudioIcon(
                          Icons.chevron_right_rounded,
                          size: 24,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ],
                  );
                }
                final media = sambaMedia(login, path, e.name);
                return StreamRow(
                  title: withoutExtension(e.name),
                  subtitle: formatFileSize(e.size),
                  icon: Icons.music_note_rounded,
                  current: media.uri == playing,
                  onTap: () => play(e),
                  menu: () => [for (final a in RowAction.queueActions) a.item],
                  onMenu: (a) => a == RowAction.playNow
                      ? play(e)
                      : actions.run(a, [media]),
                );
              },
            ),
            if (browser.listing)
              LinearProgressIndicator(
                minHeight: Tokens.progressH,
                borderRadius: BorderRadius.circular(Tokens.progressH / 2),
              ),
          ],
        );
      },
    );
  }
}

/// [bytes] as a short size, e.g. `4.2 MB`; '' for 0.
String formatFileSize(int bytes) {
  if (bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var b = bytes.toDouble();
  var u = 0;
  while (b >= 1024 && u < units.length - 1) {
    b /= 1024;
    u++;
  }
  return '${b.toStringAsFixed(b >= 10 || u == 0 ? 0 : 1)} ${units[u]}';
}
