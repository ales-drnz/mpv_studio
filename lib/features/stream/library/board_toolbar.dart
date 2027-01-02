import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import 'board_chips.dart';

/// The toolbar of a library view: 64 high, where it is ("Jellyfin ›
/// Albums 412"), then the search and [trailing].
class BoardToolbar extends StatelessWidget {
  const BoardToolbar({
    super.key,
    required this.crumbs,
    required this.count,
    required this.search,
    required this.searchHint,
    required this.onSearch,
    required this.trailing,
    this.onBack,
  });

  final List<String> crumbs;
  final int? count;
  final TextEditingController search;
  final String searchHint;
  final ValueChanged<String> onSearch;
  final List<Widget> trailing;

  /// Goes up a level (an artist's albums back to the artists).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final up = Tokens.body.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: Tokens.fgDim,
    );
    return LayoutBuilder(builder: (context, c) => _bar(c.maxWidth, up));
  }

  /// The narrowest pane that has it all on one line; below it the crumbs
  /// and the account take a line, the search and the rest the next.
  static const double oneLine = 800;

  static final _title = Tokens.heading.copyWith(
    fontSize: 20,
    fontWeight: FontWeight.w600,
  );

  /// Each crumb's width as written.
  List<double> _widths(BuildContext context, TextStyle up) {
    final scaler = MediaQuery.textScalerOf(context);
    return [
      for (final (i, c) in crumbs.indexed)
        () {
          final p = TextPainter(
            text: TextSpan(
              text: c,
              style: i == crumbs.length - 1 ? _title : up,
            ),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = p.width;
          p.dispose();
          return w;
        }(),
    ];
  }

  Widget _bar(double width, TextStyle up) {
    final crumbRow = Builder(
      builder: (context) => _crumbs(up, _widths(context, up)),
    );
    return _layout(width, crumbRow);
  }

  /// The crumbs share the room as their text does: a row's loose flexes
  /// share it equally, which cut "Albums" beside a short "Jellyfin" though
  /// both fit. Weighted by width, each is whole when all fit and each
  /// gives way as much as the others when they do not.
  Widget _crumbs(TextStyle up, List<double> widths) {
    Widget give(int i, Widget child) =>
        Flexible(flex: math.max(1, (widths[i] * 10).round()), child: child);
    return Row(
      spacing: 4,
      children: [
        for (final (i, c) in crumbs.indexed) ...[
          if (i > 0)
            GlyphIcon(Glyphs.chevronRight, size: 16, color: Tokens.fgFaint),
          // Every crumb gives way on a narrow pane, the last
          // one too, each with an ellipsis.
          if (i < crumbs.length - 1)
            give(
              i,
              i == crumbs.length - 2 && onBack != null
                  ? InkWell(
                      onTap: onBack,
                      customBorder: Tokens.shape(Tokens.rXs),
                      child: Text(
                        c,
                        style: up,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  : Text(
                      c,
                      style: up,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            )
          else
            give(
              i,
              Semantics(
                header: true,
                child: Text(
                  c,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _title,
                ),
              ),
            ),
        ],
        if (count != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              '$count',
              maxLines: 1,
              style: Tokens.numeric.copyWith(
                fontSize: 12,
                color: Tokens.fgFaint,
              ),
            ),
          ),
      ],
    );
  }

  Widget _layout(double width, Widget crumbRow) {
    Widget searchBox(double? searchWidth) => Container(
      width: searchWidth,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.pill),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: TextField(
              controller: search,
              onChanged: onSearch,
              style: Tokens.body.copyWith(fontSize: 13),
              decoration:
                  InputDecoration.collapsed(
                    hintText: searchHint,
                    hintStyle: Tokens.body.copyWith(
                      fontSize: 13,
                      color: Tokens.fgFaint,
                    ),
                  ).copyWith(
                    // Not the theme's focus ring: the box is the field.
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
            ),
          ),
        ],
      ),
    );
    if (width >= oneLine) {
      return SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: crumbRow),
              // 208 as the board draws it, narrower on a tight pane.
              searchBox(math.min(208, math.max(120, width * 0.235))),
              ...trailing,
            ],
          ),
        ),
      );
    }
    return NarrowToolbar(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: crumbRow),
                  if (trailing.isNotEmpty) trailing.last,
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: searchBox(null)),
                  ...trailing.take(trailing.length - 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
