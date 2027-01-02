import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/widgets/studio_snack.dart';
import '../settings/setting_anchor.dart';
import 'engine_board.dart';

/// The Engine section. Builds the live [EngineBoard] only while the
/// section is on screen: the sections stay mounted in the shell's
/// IndexedStack, and the board's subscriptions (the loudness scan among
/// them) should not run in the background.
class EnginePage extends StatelessWidget {
  const EnginePage({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Visibility.of(context)) return const SizedBox.shrink();
    final rack = PlayerScope.rackOf(context);
    void go(Section s) =>
        StatefulNavigationShell.maybeOf(context)?.goBranch(s.index);
    return EngineBoard(
      player: PlayerScope.of(context),
      session: PlayerScope.engineSessionOf(context),
      chain: () => rack.chain.effects,
      bypassed: () => rack.bypass,
      onSetting: (id) {
        SettingsFocus.requested.value = id;
        go(Section.settings);
      },
      onLink: (l) => go(switch (l) {
        EngineLink.library => Section.stream,
        EngineLink.effects => Section.effects,
        EngineLink.console => Section.console,
      }),
      // The status bar on a desktop; a toast where there is none.
      onSay: (m) => switch (StatusNotesScope.read(context)) {
        final notes? when TransportPresence.of(context) => notes.show(m),
        _ => showStudioSnack(context, m),
      },
    );
  }
}
