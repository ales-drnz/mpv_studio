import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/library/album_tiles.dart';
import 'package:mpv_studio/features/stream/library/board_toolbar.dart';
import 'package:mpv_studio/features/stream/library/filling_grid.dart';

import '../support/layout_harness.dart';

/// The album grid fills its width: as many columns of at least the
/// board's tile as fit, stretched so no gap is left on the right.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('the tiles stretch so the row fills the width', (tester) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 900,
            child: FillingGrid(
              children: [
                for (var i = 0; i < 8; i++)
                  Builder(
                    builder: (context) => SizedBox(
                      key: ValueKey(i),
                      width: AlbumTile.widthOf(context),
                      height: 40,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      size: const Size(1000, 600),
    );
    // 4 columns of 213: 4 × 213 + 3 × 16 = 900.
    expect(tester.getSize(find.byKey(const ValueKey(0))).width, 213);
    expect(tester.getRect(find.byKey(const ValueKey(3))).right, 900);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(4))).dy,
      greaterThan(tester.getTopLeft(find.byKey(const ValueKey(3))).dy),
    );
  });

  test('never narrower than the board tile', () {
    for (final w in const <double>[168, 400, 700, 1234, 1900]) {
      expect(FillingGrid.tileFor(w), greaterThanOrEqualTo(AlbumTile.size));
    }
  });

  test('two slightly smaller covers rather than one stretched', () {
    // Beside an open album at 1024 the grid is 348 wide: two of 166, not
    // one cover 348 wide.
    expect(FillingGrid.tileFor(348), 166);
    // Too narrow for two of 85 % of the tile: one column still.
    expect(FillingGrid.tileFor(280), 280);
  });

  testWidgets('a narrow header gives way instead of overflowing', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 420,
            child: BoardToolbar(
              crumbs: const ['Jellyfin', 'Porter Robinson', 'Nurture'],
              count: 368,
              search: search,
              searchHint: 'Search Server',
              onSearch: (_) {},
              onBack: () {},
              trailing: const [SizedBox(width: 120, height: 36)],
            ),
          ),
        ),
      ),
      size: const Size(1000, 600),
    );
    expectNoOverflow(tester);
  });

  testWidgets('crumbs that fit are written whole, the title too', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 840,
            child: BoardToolbar(
              crumbs: const ['Jellyfin', 'Albums'],
              count: 15,
              search: search,
              searchHint: 'Search home-server',
              onSearch: (_) {},
              // The sort, the views and the account: a 176 wide row for
              // crumbs 170 wide, which equal shares cut.
              trailing: const [SizedBox(width: 400, height: 36)],
            ),
          ),
        ),
      ),
      size: const Size(1000, 600),
    );
    for (final crumb in ['Jellyfin', 'Albums']) {
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(crumb))
            .didExceedMaxLines,
        isFalse,
        reason: crumb,
      );
    }
    expectNoOverflow(tester);
  });
}
