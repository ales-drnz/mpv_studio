import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_parts.dart';
import 'package:mpv_studio/shell/shell_commands.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

/// Ctrl+M (the palette's "Show loudness meters"): asked from another
/// section it reaches a page built later, and it is off where the page
/// has no meter card.
void main() {
  setUpAll(loadStudioFonts);

  Future<Map<String, Object?>> pumpBoard(WidgetTester tester) async {
    final memory = <String, Object?>{};
    await pumpStudio(
      tester,
      MapUiMemory(
        values: memory,
        child: Scaffold(
          body: TransportPresence(
            barShown: true,
            child: NowPlayingPage(player: playingTrack()),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    return memory;
  }

  testWidgets('an ask made before the page is built is not lost', (
    tester,
  ) async {
    // The branch is lazy: the page starts after the ask.
    NowPlayingRequests.toggleMeters.value++;
    final memory = await pumpBoard(tester);
    expect(find.byType(MeterCard), findsNothing);
    expect(memory['boardMeters'], isFalse);
    // A later ask, with the page up, shows them again.
    NowPlayingRequests.toggleMeters.value++;
    await tester.pumpAndSettle();
    expect(find.byType(MeterCard), findsOneWidget);
    expect(memory['boardMeters'], isTrue);
  });

  testWidgets('a page built with nothing asked keeps its meters', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(find.byType(MeterCard), findsOneWidget);
  });

  test('the command is off where there is no meter card', () {
    var board = false;
    final meters = loudnessCommands(
      player: playingTrack(),
      guard: unguarded,
      normalizing: () => false,
      setNormalizing: (_) {},
      toggleMeters: () {},
      metersShown: () => board,
    ).singleWhere((c) => c.id == 'view.meters');
    expect(meters.enabled, isFalse);
    board = true;
    expect(meters.enabled, isTrue);
  });
}
