import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/table_columns.dart';
import '../../../util/duration_format.dart';
import '../queue_details.dart';
import '../queue_groups.dart';
import 'queue_tile.dart' show QueueThumb;

/// The queue as the design board's dense table: a head as every table's,
/// then rows of 44 in six columns (the number, the cover with the title
/// and the artist, the album, the format, the length, the drag handle),
/// split by hairlines, under a header for each run of entries from one
/// source.
abstract final class QueueTable {
  static const double rowHeight = 44;

  /// A row's height where it is: taller with larger text, for the title
  /// and the artist in it.
  static double rowHeightOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(rowHeight).clamp(rowHeight, 88);

  /// The column widths but the title's, which takes the rest.
  static const double numW = 44, formatW = 112;
  static const double lengthW = 56, handleW = 28, gap = 12;

  /// The table's padding, 8 on each side.
  static const padding = EdgeInsets.symmetric(horizontal: 8);

  /// The album's column in a table [width] wide: three eighths of what it
  /// shares with the title, so neither is cut while the other has room.
  static double albumW(double width) {
    final fixed = padding.horizontal + numW + formatW + lengthW + handleW;
    return ((width - fixed - 5 * gap) * 3 / 8).clamp(96, 640).toDouble();
  }

  /// The columns, the head's and the rows' (a getter: the clock takes
  /// the palette in use). The cover opens the title's column, under its
  /// heading; the drag handle has none, nor a line.
  static List<TableColumn> table(double width) => [
    const TableColumn('#', width: numW, end: true),
    const TableColumn('Title, artist'),
    TableColumn('Album', width: albumW(width)),
    const TableColumn('Format', width: formatW),
    TableColumn(
      'Length',
      width: lengthW,
      end: true,
      heading: GlyphIcon(Glyphs.clock, size: 14, color: Tokens.fgFaint),
    ),
    const TableColumn('', width: handleW),
  ];

  /// The columns, in a row padded 8 on each side.
  static Widget columns({
    required Widget number,
    required Widget title,
    required Widget album,
    required Widget format,
    required Widget length,
    required Widget handle,
  }) => LayoutBuilder(
    builder: (context, box) => Padding(
      padding: padding,
      child: TableCells(
        columns: table(box.maxWidth),
        gap: gap,
        children: [number, title, album, format, length, handle],
      ),
    ),
  );
}

/// The table's head: #, Title, artist, Album, Format, a clock over the
/// lengths, as every table's head; a hairline under it.
class QueueTableHead extends StatelessWidget {
  const QueueTableHead({super.key});

  @override
  Widget build(BuildContext context) => Container(
    foregroundDecoration: _Hairline(Tokens.line, top: false),
    child: LayoutBuilder(
      builder: (context, box) => TableHeader(
        columns: QueueTable.table(box.maxWidth),
        gap: QueueTable.gap,
        padding: QueueTable.padding,
      ),
    ),
  );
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
  final void Function(Rect at)? onMenu;

  static double _height(BuildContext context) => context.layout.isTouch
      ? MediaQuery.textScalerOf(context).scale(48).clamp(48, 88)
      : 40;

  static EdgeInsets _margin(BuildContext context, QueueGroup group) =>
      context.layout.isTouch
      ? EdgeInsets.only(top: group.start == 0 ? 0 : 12)
      : const EdgeInsets.only(top: 8, bottom: 2);

  /// The room the header of [group] takes in the list.
  static double extentOf(BuildContext context, QueueGroup group) =>
      _height(context) + _margin(context, group).vertical;

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgDim);
    final count = group.length == 1 ? '1 track' : '${group.length} tracks';
    // Under a finger the buttons are its size and the name has the line
    // to itself, the count and the place under it.
    final touch = context.layout.isTouch;
    final title = Text(
      group.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Tokens.label.copyWith(
        fontSize: touch ? 13.5 : 12.5,
        fontWeight: FontWeight.w600,
        color: Tokens.fg,
      ),
    );
    final figures = [count, if (total > Duration.zero) formatDuration(total)];
    return Semantics(
      header: true,
      label:
          '${group.title}, $count'
          '${total > Duration.zero ? ', ${formatDuration(total)}' : ''}',
      explicitChildNodes: true,
      child: Container(
        height: _height(context),
        margin: _margin(context, group),
        padding: EdgeInsets.only(left: touch ? 16 : 12, right: 8),
        decoration: ShapeDecoration(
          // Under a finger the rows are cards: the header is plain, not
          // to be taken for one of them.
          color: touch ? Colors.transparent : Tokens.surface,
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
              child: touch
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        title,
                        MetaLine([...figures, ?group.place], style: mono),
                      ],
                    )
                  : Row(
                      spacing: 8,
                      children: [
                        Flexible(child: title),
                        MetaLine(figures, style: mono),
                      ],
                    ),
            ),
            if (!touch && group.place != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text(
                  group.place!,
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
                    onMenu!(menuAnchor(context));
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
              dimension: context.layout.isTouch ? 40 : 28,
              child: Center(
                child: GlyphIcon(
                  glyph,
                  size: context.layout.isTouch ? 20 : 16,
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

/// One row of the table. Playing: the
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
  final void Function(Rect? at) onMore;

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
      number: Align(alignment: AlignmentDirectional.centerEnd, child: number),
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
          onSecondaryTapUp: (d) => w.onMore(d.globalPosition & Size.zero),
          child: Container(
            height: QueueTable.rowHeightOf(context),
            foregroundDecoration: w.lineAbove
                ? _Hairline(Tokens.line, top: true)
                : null,
            // Clear of the rows above and below: two lit ones never meet.
            padding: const EdgeInsets.symmetric(vertical: Tokens.rowGap / 2),
            child: Material(
              color: w.selected
                  ? Tokens.accentWash
                  : _hover
                  ? Tokens.surface
                  : Colors.transparent,
              shape: shape,
              child: InkWell(onTap: w.onTap, customBorder: shape, child: row),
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
