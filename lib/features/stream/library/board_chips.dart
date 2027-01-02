import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../media_server.dart';
import 'stream_options.dart';

/// A toolbar too narrow for its labels: the order and the quality show
/// their glyphs alone.
class NarrowToolbar extends InheritedWidget {
  const NarrowToolbar({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NarrowToolbar>() != null;

  @override
  bool updateShouldNotify(NarrowToolbar old) => false;
}

/// The orders of the albums in a menu at [at], [current] checked; null when
/// none is picked.
Future<AlbumSort?> pickAlbumSort(
  BuildContext context,
  Rect at,
  AlbumSort current,
) => showStudioMenu<AlbumSort>(
  context,
  position: at,
  title: 'Order',
  items: [
    for (final s in AlbumSort.values)
      StudioMenuItem(
        value: s,
        label: s.label,
        icon: s == current ? Icons.check_rounded : null,
      ),
  ],
);

/// The toolbar's order: a tonal pill with the sort glyph, the order and
/// a chevron, its choices in a menu.
class SortDropdown extends StatelessWidget {
  const SortDropdown({super.key, required this.value, required this.onChanged});

  final AlbumSort value;
  final ValueChanged<AlbumSort> onChanged;

  @override
  Widget build(BuildContext context) => _TonalPill(
    glyph: Glyphs.sort,
    label: NarrowToolbar.of(context) ? null : value.label,
    semantics: 'Order: ${value.label}',
    onTap: (at) async {
      final picked = await pickAlbumSort(context, at, value);
      if (picked != null) onChanged(picked);
    },
  );
}

class _TonalPill extends StatelessWidget {
  const _TonalPill({
    required this.glyph,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final Glyph glyph;

  /// Null on a narrow toolbar: the glyph and the chevron alone.
  final String? label;
  final String semantics;
  final void Function(Rect at) onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTonal;
    void tap() {
      onTap(menuAnchor(context));
    }

    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: tap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: Tokens.tonal,
          shape: Tokens.pill,
          child: InkWell(
            onTap: tap,
            customBorder: Tokens.pill,
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  GlyphIcon(glyph, size: 18, color: fg),
                  if (label case final label?)
                    Text(
                      label,
                      style: Tokens.label.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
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

/// Grid or rows: two connected 40 by 36 segments, the one shown in the
/// accent.
class GridRowsToggle extends StatelessWidget {
  const GridRowsToggle({
    super.key,
    required this.grid,
    required this.onChanged,
  });

  final bool grid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(bool forGrid) {
      final on = grid == forGrid;
      final shape = on
          ? Tokens.pill
          : connectedSegmentShape(first: forGrid, last: !forGrid, outer: 18);
      return Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        label: forGrid ? 'Grid' : 'Rows',
        excludeSemantics: true,
        onTap: () => onChanged(forGrid),
        child: Tooltip(
          message: forGrid ? 'Grid' : 'Rows',
          child: FocusRing(
            shape: shape,
            child: Material(
              color: on ? Tokens.accent : Tokens.tonal,
              shape: shape,
              child: InkWell(
                onTap: () => onChanged(forGrid),
                customBorder: shape,
                child: SizedBox(
                  width: 40,
                  height: 36,
                  child: Center(
                    child: GlyphIcon(
                      forGrid ? Glyphs.grid : Glyphs.rows,
                      size: 18,
                      color: on ? Tokens.onAccent : Tokens.onTonal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [seg(true), seg(false)],
    );
  }
}

/// A tonal chip of the toolbar, 36 high in its 12 corner; filled in
/// the accent while its popover shows.
class ToolbarChip extends StatelessWidget {
  const ToolbarChip({
    super.key,
    required this.children,
    required this.semantics,
    required this.onTap,
    this.open = false,
  });

  final List<Widget> children;
  final String semantics;
  final VoidCallback onTap;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Semantics(
      button: true,
      expanded: open,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.shape(Tokens.rSm),
        child: Material(
          color: open ? Tokens.accent : Tokens.tonal,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: IconTheme.merge(
                data: IconThemeData(color: open ? Tokens.onAccent : Tokens.fg),
                child: DefaultTextStyle.merge(
                  style: Tokens.label.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: open ? Tokens.onAccent : Tokens.fg,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The quality of the next tracks played: "Direct" or the transcode, its
/// choices in a popover.
class QualityChip extends StatelessWidget {
  const QualityChip({
    super.key,
    required this.server,
    required this.options,
    required this.onChanged,
  });

  final MediaServer server;
  final StreamOptions options;
  final ValueChanged<StreamOptions> onChanged;

  static String labelOf(StreamOptions o) => o.transcodes
      ? '${o.codec.label} ${o.bitrateKbps}'
      : PlaybackMode.direct.label;

  @override
  Widget build(BuildContext context) => StreamOptionsButton(
    name: server.name,
    protocols: server.protocols,
    options: options,
    onChanged: onChanged,
    trigger: (open, toggle) {
      final fg = open ? Tokens.onAccent : Tokens.fg;
      return ToolbarChip(
        open: open,
        semantics: 'Quality: ${describeStreamOptions(options)}',
        onTap: toggle,
        children: [
          GlyphIcon(Glyphs.hd, size: 18, color: fg),
          if (!NarrowToolbar.of(context)) Text(labelOf(options)),
          GlyphIcon(
            open ? Glyphs.chevronUp : Glyphs.chevronDown,
            size: 16,
            color: fg,
          ),
        ],
      );
    },
  );
}

/// A small button of the board (`.btn.sm`): 32 high, a pill, its 16 icon
/// and 13 label; tonal, or bare text.
class SmallBoardButton extends StatelessWidget {
  const SmallBoardButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.tonal = false,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final fg = tonal ? Tokens.onTonal : Tokens.fg;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: Tokens.pill,
        child: Material(
          color: tonal ? Tokens.tonal : Colors.transparent,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
