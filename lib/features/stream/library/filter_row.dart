import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../media_server.dart';

/// The quick filters over the albums: Lossless, Hi-res, Favourites, a
/// genre, a year; on the right how many the filters keep.
class FilterRow extends StatelessWidget {
  const FilterRow({
    super.key,
    required this.server,
    required this.lossless,
    required this.hiRes,
    required this.favourites,
    required this.genre,
    required this.year,
    required this.onLossless,
    required this.onHiRes,
    required this.onFavourites,
    required this.onGenre,
    required this.onYear,
    required this.onFailure,
    this.summary,
  });

  final MediaServer server;

  /// Told when the genres or years cannot be read (an expired session
  /// signs in again).
  final ValueChanged<Object> onFailure;
  final bool lossless, hiRes, favourites;
  final ServerGenre? genre;
  final int? year;
  final ValueChanged<bool> onLossless, onHiRes, onFavourites;
  final ValueChanged<ServerGenre?> onGenre;
  final ValueChanged<int?> onYear;
  final String? summary;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          // The chips scroll sideways on a pane too narrow for them.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  FilterChipBoard(
                    label: 'Lossless',
                    on: lossless,
                    onTap: () => onLossless(!lossless),
                  ),
                  FilterChipBoard(
                    label: 'Hi-res ≥ 88.2 kHz',
                    on: hiRes,
                    onTap: () => onHiRes(!hiRes),
                  ),
                  FilterChipBoard(
                    label: 'Favourites',
                    glyph: Glyphs.heart,
                    on: favourites,
                    onTap: () => onFavourites(!favourites),
                  ),
                  _PickFilter<ServerGenre>(
                    title: 'Genre',
                    any: 'Any genre',
                    value: genre,
                    fetch: server.fetchGenres,
                    labelOf: (g) => g.name,
                    onPicked: onGenre,
                    onFailure: onFailure,
                  ),
                  _PickFilter<int>(
                    title: 'Year',
                    any: 'Any year',
                    value: year,
                    fetch: server.fetchYears,
                    labelOf: (y) => '$y',
                    onPicked: onYear,
                    onFailure: onFailure,
                  ),
                ],
              ),
            ),
          ),
          if (summary case final s?)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: MetaLine.text(
                s,
                maxLines: null,
                overflow: TextOverflow.clip,
                style: Tokens.numeric.copyWith(
                  fontSize: 11,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// A filter whose values the server lists when it is tapped, in a menu
/// with [any] first.
class _PickFilter<T extends Object> extends StatelessWidget {
  const _PickFilter({
    required this.title,
    required this.any,
    required this.value,
    required this.fetch,
    required this.labelOf,
    required this.onPicked,
    required this.onFailure,
  });

  final String title, any;
  final T? value;
  final Future<List<T>> Function() fetch;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onPicked;
  final ValueChanged<Object> onFailure;

  @override
  Widget build(BuildContext context) => FilterChipBoard(
    label: switch (value) {
      null => title,
      final value => labelOf(value),
    },
    on: value != null,
    dropdown: true,
    onTap: () async {
      final at = menuAnchor(context);
      final List<T> values;
      try {
        values = await fetch();
      } catch (e) {
        onFailure(e);
        return;
      }
      if (!context.mounted) return;
      final picked = await showStudioMenu<int>(
        context,
        position: at,
        title: title,
        items: [
          StudioMenuItem(value: -1, label: any),
          for (final (i, v) in values.indexed)
            StudioMenuItem(
              value: i,
              label: labelOf(v),
              icon: v == value ? Icons.check_rounded : null,
            ),
        ],
      );
      if (picked == null) return;
      onPicked(picked < 0 ? null : values[picked]);
    },
  );
}

/// A quick filter: 32 high in its 8 corner, a hairline; on, washed with
/// a check.
class FilterChipBoard extends StatelessWidget {
  const FilterChipBoard({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.glyph,
    this.dropdown = false,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final Glyph? glyph;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rXs);
    final fg = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Semantics(
      button: true,
      toggled: dropdown ? null : on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.shape(Tokens.rXs),
        child: Material(
          color: on ? Tokens.accentContainer : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 32,
              padding: EdgeInsets.only(left: 12, right: dropdown ? 8 : 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (on && !dropdown)
                    GlyphIcon(Glyphs.check, size: 16, color: fg)
                  else if (glyph case final g?)
                    GlyphIcon(g, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: fg,
                    ),
                  ),
                  if (dropdown)
                    GlyphIcon(Glyphs.chevronDown, size: 16, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
