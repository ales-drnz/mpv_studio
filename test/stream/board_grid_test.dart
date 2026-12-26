import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:mpv_studio/features/stream/library/album_tiles.dart';
import 'package:mpv_studio/features/stream/library/board_lists.dart';

import '../support/layout_harness.dart';

void main() {
  setUpAll(loadStudioFonts);

  testWidgets('a long library builds the rows in sight only', (tester) async {
    final paging = PagingController<int, int>(
      getNextPageKey: (state) =>
          (state.items?.length ?? 0) >= 2000 ? null : state.items?.length ?? 0,
      fetchPage: (at) async => [for (var i = at; i < at + 500; i++) i],
    );
    addTearDown(paging.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: BoardGrid<int>(
          paging: paging,
          empty: 'None',
          error: (e) => Text('$e'),
          tile: (i) => Builder(
            builder: (context) => SizedBox(
              key: ValueKey(i),
              width: AlbumTile.widthOf(context),
              height: 220,
              child: Text('n$i'),
            ),
          ),
        ),
      ),
      size: const Size(1000, 700),
    );
    await tester.pumpAndSettle();
    int built() => find.textContaining('n').evaluate().length;
    expect(built(), lessThan(40));
    // The rows fill the width inside the margins of 24.
    expect(tester.getRect(find.byKey(const ValueKey(0))).left, 24);
    expect(
      tester.getRect(find.byKey(const ValueKey(4))).right,
      closeTo(976, 5),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(5))).dy -
          tester.getBottomLeft(find.byKey(const ValueKey(0))).dy,
      20,
    );
    // Every page comes as its end draws near.
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    for (var i = 0; i < 40 && scroll.position.extentAfter > 0; i++) {
      scroll.position.jumpTo(
        (scroll.position.pixels + 4000).clamp(
          0,
          scroll.position.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      expect(built(), lessThan(40));
    }
    expect(find.text('n1999'), findsOneWidget);
  });
}
