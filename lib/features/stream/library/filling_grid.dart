import 'package:flutter/material.dart';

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
    var columns = ((width + gap) / (min + gap)).floor().clamp(1, 1 << 20);
    if (columns == 1 && width >= 2 * min * pairShrink + gap) columns = 2;
    return (width - gap * (columns - 1)) / columns;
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
