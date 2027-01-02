import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/stream_page.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';

ServerTrack _t(String id, String title) => ServerTrack(
  id: id,
  title: title,
  artist: 'Lantern Coast',
  album: 'Harbour Lights',
  duration: const Duration(minutes: 3),
);

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('an expired session keeps the server address', (tester) async {
    final server = FakeServer(
      connected: true,
      host: 'https://jf.home.test',
      fetchError: FakeAuthError(),
    );
    await pumpStudio(
      tester,
      streamView(
        player: StreamPlayer(),
        jellyfin: server,
        tab: StreamTab.jellyfin,
      ),
      size: const Size(1440, 900),
    );
    await tester.pumpAndSettle();
    expect(find.text('The session expired. Sign in again.'), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(
      fields.map((f) => f.controller?.text),
      contains('https://jf.home.test'),
    );
  });

  testWidgets('a page still loading for the old search stays out', (
    tester,
  ) async {
    final server = FakeServer(
      connected: true,
      tracks: [
        for (var i = 0; i < 60; i++) _t('$i', i < 55 ? 'Song $i' : 'Amber $i'),
      ],
    );
    await pumpStudio(
      tester,
      streamView(
        player: StreamPlayer(),
        jellyfin: server,
        tab: StreamTab.jellyfin,
      ),
      size: const Size(1440, 900),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    // The next page of the first search starts and waits.
    server.trackGate = Completer();
    await tester.dragUntilVisible(
      find.text('Song 49'),
      find.byType(Scrollable).last,
      const Offset(0, -400),
    );
    await tester.pump();
    // A new search lands first.
    final gate = server.trackGate!;
    server.trackGate = null;
    await tester.enterText(find.byType(TextField).first, 'Amber');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Song 5'), findsNothing);
    expect(find.text('Amber 55'), findsOneWidget);
  });
}
