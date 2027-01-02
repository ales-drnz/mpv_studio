import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/shell/desktop_shell.dart';
import 'package:mpv_studio/shell/shell_commands.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/commands.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// Every command the shell puts in the palette has the board's line
/// icon: the palette draws only those, and a command without one showed
/// an empty tile at the head of its row.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('the shell\'s commands all have a line icon', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900), dock: true);
    final registry = CommandScope.of(
      tester.element(find.byType(SidebarItem).first),
    );
    final commands = registry.all.toList();
    // The sections and the side panel at least.
    expect(commands.length, greaterThanOrEqualTo(12));
    for (final c in commands) {
      expect(c.glyph, isNotNull, reason: c.id);
    }
  });

  test('the playback commands all have a line icon', () {
    final rack = RackController(FakeEngine(const []));
    addTearDown(rack.dispose);
    final commands = playbackCommands(
      player: demoPlayer(),
      guard: unguarded,
      rack: rack,
      showShortcuts: () {},
    );
    expect(commands, isNotEmpty);
    for (final c in commands) {
      expect(c.glyph, isNotNull, reason: c.id);
    }
  });
}
