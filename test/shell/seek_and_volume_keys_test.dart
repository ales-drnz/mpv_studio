import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/transport_seek_row.dart';
import 'package:mpv_studio/shell/transport_volume.dart';
import 'package:mpv_studio/studio/playback_issues.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';

void main() {
  Future<FakePlayer> pump(WidgetTester tester) async {
    final player = demoPlayer();
    await pumpStudio(
      tester,
      Scaffold(
        body: Row(
          children: [
            Expanded(
              child: TransportSeekRow(player: player, guard: unguarded),
            ),
            TransportVolume(player: player, guard: unguarded),
          ],
        ),
      ),
    );
    return player;
  }

  testWidgets('a screen reader steps through the track', (tester) async {
    final handle = tester.ensureSemantics();
    final player = await pump(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('Seek'));
    final data = node.getSemanticsData();
    expect(data.label, 'Seek');
    expect(data.value, contains(' of '));
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(player.calls.where((c) => c.startsWith('seek')), hasLength(1));
    handle.dispose();
  });

  testWidgets('Tab reaches the seek line, the mute and the volume', (
    tester,
  ) async {
    final player = await pump(tester);
    int calls(String name) =>
        player.calls.where((c) => c.startsWith(name)).length;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(calls('seek'), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(calls('seek'), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(calls('setVolume'), 1);
    expect(calls('seek'), 2);
  });
}
