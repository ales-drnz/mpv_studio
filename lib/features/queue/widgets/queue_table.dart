import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../util/duration_format.dart';
import '../queue_details.dart';
import '../queue_groups.dart';
import 'queue_tile.dart' show QueueThumb;

/// The queue as the design board's dense table: a 32 high head, then rows
/// of 44 in six columns (the number, the cover with the title and the
/// artist, the album, the format, the length, the drag handle), split by
/// hairlines, under a header for each run of entries from one source.
abstract final class QueueTable {
  static const double rowHeight = 44;
  static const double headHeight = 32;

  /// The column widths but the title's, which takes the rest.
  static const double numW = 44, albumW = 172, formatW = 112;
  static const double lengthW = 56, handleW = 28, gap = 12;

  /// The columns, in a row padded 8 on each side.
  static Widget columns({
    required Widget number,
    required Widget title,
    required Widget album,
    required Widget format,
    required Widget length,
    required Widget handle,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        SizedBox(width: numW, child: number),
        const SizedBox(width: gap),
        Expanded(child: title),
        const SizedBox(width: gap),
        SizedBox(width: albumW, child: album),
        const SizedBox(width: gap),
        SizedBox(width: formatW, child: format),
        const SizedBox(width: gap),
        SizedBox(width: lengthW, child: length),
        const SizedBox(width: gap),
        SizedBox(width: handleW, child: handle),
      ],
    ),
  );
}

/// The table's head: #, Title · Artist, Album, Format, a clock over the
/// lengths; a hairline under it.
class QueueTableHead extends StatelessWidget {
  const QueueTableHead({super.key});

  @override
  Widget build(BuildContext context) {
    final style = Tokens.label.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Tokens.fgFaint,
    );
    return Container(
      height: QueueTable.headHeight,
      foregroundDecoration: _Hairline(Tokens.line, top: false),
      child: QueueTable.columns(
        number: Text('#', style: style, textAlign: TextAlign.end),
        title: Padding(
          padding: const EdgeInsets.only(left: 38),
          child: Text('Title · Artist', style: style),
        ),
        album: Text('Album', style: style),
        format: Text('Format', style: style),
        length: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Semantics(
            label: 'Length',
            child: GlyphIcon(Glyphs.clock, size: 14, color: Tokens.fgFaint),
          ),
        ),
        handle: const SizedBox.shrink(),
      ),
    );
  }
}

/// The header of a run of entries from one source: its icon and name, how
/// many tracks and how long, where it lives, and its buttons (the
/// playlists before and after, the group's menu).
class QueueGroupHeader extends StatelessWidget {
  const QueueGroupHeader({
    super.key,
    required this.group,
    required this.total,
    this.onPrevious,
    this.onNext,
    this.onMenu,
  });

  final QueueGroup group;

  /// The group's known length.
  final Duration total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final void Function(Offset at)? onMenu;

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);
    final count = group.length == 1 ? '1 track' : '${group.length} tracks';
    return Semantics(
      header: true,
      label:
          '${group.title}, $count'
          '${total > Duration.zero ? ', ${formatDuration(total)}' : ''}',
      explicitChildNodes: true,
      child: Container(
        height: 40,
        margin: const EdgeInsets.only(top: 8, bottom: 2),
        padding: const EdgeInsets.only(left: 12, right: 8),
        decoration: ShapeDecoration(
          color: Tokens.surface,
          shape: Tokens.shape(Tokens.rSm),
        ),
        child: Row(
          spacing: 8,
          children: [
            GlyphIcon(
              switch (group.source) {
                QueueSource.server => Glyphs.server,
                QueueSource.web => Glyphs.globe,
                QueueSource.files => Glyphs.folder,
                QueueSource.playlist => Glyphs.queue,
              },
              size: 16,
              color: Tokens.fg,
            ),
            Expanded(
              child: Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: Text(
                      group.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fg,
                      ),
                    ),
                  ),
                  Text(
                    [
                      count,
                      if (total > Duration.zero) formatDuration(total),
                    ].join(' · '),
                    style: mono,
                  ),
                ],
              ),
            ),
            if (group.place case final p?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text(
                  p,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono,
                ),
              ),
            if (onPrevious != null || onNext != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SmallIcon(
                    glyph: Glyphs.chevronLeft,
                    tooltip: 'The playlist before',
                    onTap: onPrevious,
                  ),
                  _SmallIcon(
                    glyph: Glyphs.chevronRight,
                    tooltip: 'The playlist after',
                    onTap: onNext,
                  ),
                ],
              ),
            if (onMenu != null)
              Builder(
                builder: (context) => _SmallIcon(
                  glyph: Glyphs.more,
                  tooltip: 'More',
                  onTap: () {
                    final box = context.findRenderObject() as RenderBox?;
                    onMenu!(
                      box?.localToGlobal(box.size.bottomLeft(Offset.zero)) ??
                          Offset.zero,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SmallIcon extends StatelessWidget {
  const _SmallIcon({required this.glyph, required this.tooltip, this.onTap});

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 28,
              child: Center(
                child: GlyphIcon(
                  glyph,
                  size: 16,
                  color: onTap == null ? Tokens.fgFaint : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// One row of the table. Playing: a 3 wide accent bar at its left, the
/// equaliser for its number and its title in the accent, no fill (it is
/// not the selection). Selected: washed, a check for its number. Under
/// the pointer: the card tone and the drag handle. Failed: the title
/// dims and the format says why, in red.
class QueueTableRow extends StatefulWidget {
  const QueueTableRow({
    super.key,
    required this.index,
    required this.row,
    required this.media,
    required this.info,
    required this.format,
    required this.player,
    this.failed = false,
    this.current = false,
    this.selected = false,
    this.lineAbove = false,
    required this.onTap,
    required this.onMore,
    required this.onPlay,
  });

  final int index;

  /// Its place in the list as drawn (for the drag handle).
  final int row;
  final Media media;
  final QueueRowInfo info;
  final String format;
  final PlayerApi player;
  final bool failed;
  final bool current;
  final bool selected;

  /// A hairline over it (not over the first row, nor between rows that
  /// are washed).
  final bool lineAbove;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final void Function(Offset? at) onMore;

  @override
  State<QueueTableRow> createState() => _QueueTableRowState();
}

class _QueueTableRowState extends State<QueueTableRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final info = w.info;
    final shape = Tokens.shape(10);
    final dim = Tokens.fgDim;
    final Widget number;
    if (w.current) {
      number = GlyphIcon(Glyphs.eq, size: 14, color: Tokens.accent);
    } else if (w.selected) {
      number = Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: Tokens.accent,
          shape: Tokens.shape(5),
        ),
        child: GlyphIcon(
          Glyphs.check,
          size: 14,
          strokeWidth: 3,
          color: Tokens.onAccent,
        ),
      );
    } else {
      number = Text(
        '${w.index + 1}',
        style: Tokens.numeric.copyWith(fontSize: 12, color: Tokens.fgFaint),
      );
    }
    final titleStyle = Tokens.body.copyWith(
      fontSize: 13.5,
      fontWeight: w.current ? FontWeight.w700 : FontWeight.w500,
      color: w.current
          ? Tokens.accent
          : w.failed
          ? dim
          : Tokens.fg,
    );
    final row = QueueTable.columns(
      number: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Align(alignment: AlignmentDirectional.centerEnd, child: number),
      ),
      title: Row(
        spacing: 10,
        children: [
          QueueThumb(
            artUrl: info.artUrl,
            current: w.current,
            player: w.player,
            size: 28,
            radius: 6,
            seed: info.album ?? info.title,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
                if (info.artist case final a?)
                  Text(
                    a,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(fontSize: 12, color: dim),
                  ),
              ],
            ),
          ),
        ],
      ),
      album: Text(
        info.album ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Tokens.body.copyWith(fontSize: 13, color: dim),
      ),
      format: w.failed
          ? Row(
              spacing: 4,
              children: [
                GlyphIcon(Glyphs.warn, size: 13, color: Tokens.red),
                Flexible(
                  child: Text(
                    w.format,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: Tokens.red,
                    ),
                  ),
                ),
              ],
            )
          : Text(
              w.format,
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
              style: Tokens.numeric.copyWith(fontSize: 11.5, color: dim),
            ),
      length: Text(
        info.duration == null ? '' : formatDuration(info.duration!),
        textAlign: TextAlign.end,
        style: Tokens.numeric.copyWith(fontSize: 12, color: dim),
      ),
      handle: Opacity(
        opacity: _hover ? 1 : 0,
        child: ReorderableDragStartListener(
          index: w.row,
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Center(
              child: GlyphIcon(Glyphs.drag, size: 18, color: Tokens.fgFaint),
            ),
          ),
        ),
      ),
    );
    final label = [
      info.title,
      ?info.artist,
      ?info.album,
      w.format,
      if (info.duration != null) formatDuration(info.duration!),
    ].join(', ');
    return Semantics(
      button: true,
      selected: w.selected,
      label: label,
      value: w.current
          ? 'playing'
          : w.failed
          ? 'failed'
          : null,
      excludeSemantics: true,
      onTap: w.onTap,
      onLongPress: () => w.onMore(null),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onSecondaryTapUp: (d) => w.onMore(d.globalPosition),
          child: Container(
            // Taller with larger text: the title and the artist in it.
            height: MediaQuery.textScalerOf(
              context,
            ).scale(QueueTable.rowHeight).clamp(QueueTable.rowHeight, 88),
            foregroundDecoration: w.lineAbove
                ? _Hairline(Tokens.line, top: true)
                : null,
            child: Material(
              color: w.selected
                  ? Tokens.accentWash
                  : _hover
                  ? Tokens.surface
                  : Colors.transparent,
              shape: shape,
              child: InkWell(
                onTap: w.onTap,
                customBorder: shape,
                child: Stack(
                  children: [
                    Positioned.fill(child: row),
                    if (w.current)
                      Positioned(
                        left: 0,
                        top: 8,
                        bottom: 8,
                        child: Container(
                          width: 3,
                          decoration: ShapeDecoration(
                            color: Tokens.accent,
                            shape: Tokens.shape(2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A hairline along the top or the bottom edge of a box.
class _Hairline extends Decoration {
  const _Hairline(this.color, {required this.top});

  final Color color;
  final bool top;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _HairlinePainter(color, top);
}

class _HairlinePainter extends BoxPainter {
  _HairlinePainter(this.color, this.top);

  final Color color;
  final bool top;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(
        offset.dx,
        top ? offset.dy - 1 : offset.dy + size.height - 1,
        size.width,
        1,
      ),
      Paint()..color = color,
    );
  }
}
