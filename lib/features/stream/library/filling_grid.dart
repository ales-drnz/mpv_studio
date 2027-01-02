import 'package:material_ui/material_ui.dart';

import 'album_tiles.dart';
import 'phone_library.dart';

/// The tiles in as many columns of at least [AlbumTile.size] as the
/// width holds, 16 apart, each stretched so the row fills the width: no
/// gap left on the right.
class FillingGrid extends StatelessWidget {
  const FillingGrid({super.key, required this.children});

  final List<Widget> children;

  static const double gap = 16;

  /// A phone's columns are 12 apart, its rows 16.
  static const double phoneGap = 12;

  /// How far under [min] a tile may go so the grid is not one column: a
  /// lone cover would stretch to the whole width (348 beside an open
  /// album at 1024), two a little smaller still read as a grid.
  static const double pairShrink = 0.85;

  /// The width of a tile in a grid [width] wide, at least [min] wide and
  /// [gap] apart; two columns of at least [pairShrink] × [min] rather than
  /// one.
  static double tileFor(
    double width, {
    double min = AlbumTile.size,
    double gap = gap,
  }) {
    final columns = columnsFor(width, min: min, gap: gap);
    return (width - gap * (columns - 1)) / columns;
  }

  /// How many columns of [tileFor] a grid [width] wide has.
  static int columnsFor(
    double width, {
    double min = AlbumTile.size,
    double gap = gap,
  }) {
    final columns = ((width + gap) / (min + gap)).floor().clamp(1, 1 << 20);
    return columns == 1 && width >= 2 * min * pairShrink + gap ? 2 : columns;
  }

  @override
  Widget build(BuildContext context) {
    final phone = PhoneTiles.of(context);
    final across = phone ? phoneGap : gap;
    return LayoutBuilder(
      builder: (context, c) => TileWidth(
        width: tileFor(
          c.maxWidth,
          min: phone ? AlbumTile.phoneSize : AlbumTile.size,
          gap: across,
        ).floorToDouble(),
        child: SizedBox(
          width: c.maxWidth,
          child: Wrap(
            spacing: across,
            runSpacing: phone ? 16 : 20,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// [FillingGrid] for a scroll view, of [count] tiles: only the rows near
/// the window are built, so a long library scrolls as a short one and lets
/// go of the covers it left behind.
class SliverFillingGrid extends StatelessWidget {
  const SliverFillingGrid({super.key, required this.count, required this.tile});

  final int count;
  final Widget Function(int index) tile;

  @override
  Widget build(BuildContext context) {
    final phone = PhoneTiles.of(context);
    final min = phone ? AlbumTile.phoneSize : AlbumTile.size;
    final gap = phone ? FillingGrid.phoneGap : FillingGrid.gap;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final columns = FillingGrid.columnsFor(width, min: min, gap: gap);
        final rows = (count / columns).ceil();
        return SliverList.separated(
          itemCount: rows,
          separatorBuilder: (_, _) => SizedBox(height: phone ? 16 : 20),
          itemBuilder: (_, row) => TileWidth(
            width: FillingGrid.tileFor(
              width,
              min: min,
              gap: gap,
            ).floorToDouble(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: gap,
              children: [
                for (var i = row * columns; i < (row + 1) * columns; i++)
                  if (i < count) tile(i),
              ],
            ),
          ),
        );
      },
    );
  }
}
