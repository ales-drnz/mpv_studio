import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/widgets/queue_table.dart';
import 'package:mpv_studio/features/queue/widgets/queue_tile.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'queue_fake.dart';
import 'queue_fixture.dart';

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('End shows the last of a long queue', (tester) async {
    final player = QueueFakePlayer(
      PlayerState(
        playback: PlaybackState(
          playlist: Playlist([
            for (var i = 0; i < 3000; i++) Media('/m/s$i.flac'),
          ], index: 0),
        ),
      ),
    );
    final details = player.details();
    addTearDown(details.dispose);
    await pumpQueue(tester, player, details);
    await tester.tap(find.text('s2'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.text('s2999').hitTestable(), findsOneWidget);
    expect(find.byType(QueueTableRow).evaluate().length, lessThan(60));
  });

  for (final scale in const [1.0, 1.3, 2.0]) {
    testWidgets('a phone row is whole with text at $scale', (tester) async {
      final (player, details) = await threeEntries(() => tester.pump());
      await pumpQueue(
        tester,
        player,
        details,
        size: const Size(390, 844),
        input: InputMode.touch,
        textScale: scale,
      );
      expectNoOverflow(tester);
      final row = find.byType(QueueTile).first;
      expect(
        tester.getSize(row).height,
        closeTo(QueueTile.heightOf(tester.element(row)) + 4, 0.01),
      );
    });
  }
}
