import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../ui/widgets/tonal_cover.dart';
import '../../../util/duration_format.dart';
import '../../../util/media_labels.dart';
import '../../../util/reactive.dart';
import '../queue_details.dart';

/// The icon of each source.
extension MediaOriginIcon on MediaOrigin {
  Glyph get glyph => switch (this) {
    MediaOrigin.file => Glyphs.audioFile,
    MediaOrigin.http => Glyphs.globe,
    MediaOrigin.smb => Glyphs.folder,
    MediaOrigin.jellyfin || MediaOrigin.plex => Glyphs.server,
  };
}

/// One queue row: position or state, cover, title, artist and source, the
/// outcome of its last play, the length, and the drag handle. A card tone
/// row; the selected one a field tone, the current one the secondary
/// selection fill with its content in [Tokens.onAccentContainer].
///
/// With a pointer the play, remove and more buttons show on hover and on
/// the selected row. On touch the whole row is the tap target and the
/// handle starts a reorder after a long press.
class QueueTile extends StatefulWidget {
  const QueueTile({
    super.key,
    required this.index,
    required this.row,
    required this.info,
    required this.outcome,
    required this.current,
    required this.selected,
    required this.player,
    required this.onTap,
    required this.onPlay,
    required this.onRemove,
    required this.onMore,
    this.gap = Tokens.s4,
    this.format,
    this.picking = false,
    this.movable = true,
  });

  /// The entry's format after its source (a phone, which has no column
  /// for it).
  final String? format;

  /// Entries are being picked: a tap picks, a box says which are.
  final bool picking;

  /// Whether the handle shows: not while the list is filtered or picked
  /// from.
  final bool movable;

  /// The entry's position in the queue, shown on the row.
  final int index;

  /// The row's position in the list, which the drag handle reports; it
  /// differs from [index] while a swiped row is hidden.
  final int row;
  final QueueRowInfo info;

  /// How its last play ended, null while it plays or before it played.
  final EntryOutcome? outcome;
  final bool current;
  final bool selected;

  /// Read for the embedded cover of the current entry.
  final PlayerApi player;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  /// Opens the row's menu, at the global position when there is one.
  final void Function(Rect? position) onMore;

  /// The space under the row, before the next one; 0 for the last row,
  /// which ends at the page end.
  final double gap;

  /// The height of a row where it is, its [gap] apart: the list places the
  /// rows by it without building them. Two lines of text or the cover,
  /// whichever is taller, and never under a finger's size.
  static double heightOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: 'x', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final text =
        line(Tokens.body) + Tokens.s4 + math.max(14, line(Tokens.caption));
    // The second line, with its icon and hairlines, comes out up to 2
    // taller than its text alone at twice the size.
    final slack = math.max(0, scaler.scale(2) - 2);
    return math.max(56, math.max(40, text + slack) + 2 * Tokens.s8);
  }

  @override
  State<QueueTile> createState() => _QueueTileState();
}

class _QueueTileState extends State<QueueTile> {
  bool _hovered = false;

  bool get _failed => widget.outcome?.end == EntryEnd.failed;

  String get _semanticLabel {
    final info = widget.info;
    final parts = [
      'Track ${widget.index + 1}',
      info.title,
      metaSpoken(info.subtitle),
      if (info.duration != null) formatDuration(info.duration!),
      if (widget.current) 'now playing',
      if (widget.outcome != null)
        _failed ? 'failed: ${widget.outcome!.reason}' : widget.outcome!.reason,
    ];
    return parts.join(', ');
  }

  /// The subtitle without the source, which the icon before it says, unless
  /// the source is all there is.
  String get _who {
    final info = widget.info;
    final source = '$metaSeparator${info.origin.label}';
    return info.subtitle.endsWith(source)
        ? info.subtitle.substring(0, info.subtitle.length - source.length)
        : info.subtitle;
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    final touch = layout.isTouch;
    final info = widget.info;
    final current = widget.current;
    final showActions = !touch && (_hovered || widget.selected);

    // On the current row everything takes the container's content tone;
    // the semantic red would not read on the ring grey in dark.
    final on = current ? Tokens.onAccentContainer : null;
    final Widget lead;
    if (widget.picking) {
      lead = _PickBox(widget.selected);
    } else if (_failed) {
      lead = GlyphIcon(Glyphs.warn, size: 18, color: on ?? Tokens.red);
    } else if (current) {
      lead = GlyphIcon(Glyphs.eq, size: 18, color: on);
    } else {
      lead = Text(
        '${widget.index + 1}',
        style: Tokens.numeric,
        maxLines: 1,
        textAlign: TextAlign.center,
      );
    }

    final titleColor = on ?? (_failed ? Tokens.fgDim : Tokens.fg);
    final Color background;
    if (current) {
      background = Tokens.accentContainer;
    } else if (widget.selected) {
      background = Tokens.surface3;
    } else {
      background = Tokens.surface;
    }

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          info.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Tokens.body.copyWith(
            color: titleColor,
            fontWeight: current ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        const SizedBox(height: Tokens.s4),
        Row(
          children: [
            GlyphIcon(info.origin.glyph, size: 14, color: on ?? Tokens.fgFaint),
            const SizedBox(width: Tokens.s4),
            if (widget.outcome != null) ...[
              OutcomeBadge(widget.outcome!, onContainer: current),
              const SizedBox(width: Tokens.s8),
            ],
            // The reason of a failure is in the badge's tooltip and the
            // details: the row keeps its usual subtitle.
            Flexible(
              child: MetaLine.text(
                [_who, ?widget.format].join(metaSeparator),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tokens.caption.copyWith(color: on),
              ),
            ),
          ],
        ),
      ],
    );

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.s8,
        Tokens.s8,
        Tokens.s4,
        Tokens.s8,
      ),
      child: Row(
        children: [
          SizedBox(width: 32, child: Center(child: lead)),
          const SizedBox(width: Tokens.s8),
          QueueThumb(
            artUrl: info.artUrl,
            current: current,
            player: widget.player,
            seed: info.album ?? info.title,
          ),
          const SizedBox(width: Tokens.s12),
          Expanded(child: text),
          // An unknown length keeps the column, so the right edge of
          // the list stays even.
          const SizedBox(width: Tokens.s8),
          Text(
            info.duration == null
                ? Tokens.noValue
                : formatDuration(info.duration!),
            style: Tokens.numeric.copyWith(
              color: on ?? (info.duration == null ? Tokens.fgFaint : null),
            ),
          ),
          if (showActions) ...[
            const SizedBox(width: Tokens.s4),
            RoundIconButton(
              icon: Icons.play_arrow_rounded,
              size: 20,
              tooltip: 'Play',
              color: Tokens.fgDim,
              onContainer: current,
              onTap: widget.onPlay,
            ),
            RoundIconButton(
              icon: Icons.close_rounded,
              size: 20,
              tooltip: 'Remove',
              color: Tokens.fgDim,
              onContainer: current,
              onTap: widget.onRemove,
            ),
            Builder(
              builder: (context) => RoundIconButton(
                icon: Icons.more_vert_rounded,
                size: 20,
                tooltip: 'More',
                color: Tokens.fgDim,
                onContainer: current,
                onTap: () {
                  widget.onMore(menuAnchor(context));
                },
              ),
            ),
          ],
        ],
      ),
    );

    final handle = touch
        ? ReorderableDelayedDragStartListener(
            index: widget.row,
            child: _Handle(size: layout.minTap, color: on),
          )
        : ReorderableDragStartListener(
            index: widget.row,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Tooltip(
                message: 'Drag to reorder',
                child: _Handle(size: layout.minTap, color: on),
              ),
            ),
          );

    return Padding(
      padding: EdgeInsets.only(bottom: widget.gap),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: FocusRing(
          shape: Tokens.shape(Tokens.rMd),
          inside: true,
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: ShapeDecoration(
                color: background,
                shape: Tokens.shape(Tokens.rMd),
              ),
              // The ink spans the whole row, the handle included, so the
              // hover fills the row edge to edge in every state and takes
              // its rounded corners. A tap on the handle does nothing.
              child: Semantics(
                container: true,
                button: true,
                selected: widget.selected,
                label: _semanticLabel,
                // The row's own actions, since the children (and their
                // gestures) are hidden from the reader; the long press menu
                // also holds the hover buttons.
                onTap: widget.onTap,
                onTapHint: touch && !widget.picking ? 'play' : 'select',
                onLongPress: () => widget.onMore(null),
                onLongPressHint: 'show actions',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onSecondaryTapUp: (d) =>
                      widget.onMore(d.globalPosition & Size.zero),
                  onLongPress: touch ? () => widget.onMore(null) : null,
                  child: InkWell(
                    onTap: widget.onTap,
                    customBorder: Tokens.shape(Tokens.rMd),
                    excludeFromSemantics: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Row(
                        children: [
                          Expanded(child: ExcludeSemantics(child: content)),
                          if (widget.movable)
                            ExcludeSemantics(
                              child: GestureDetector(
                                onTap: () {},
                                child: handle,
                              ),
                            )
                          else
                            const SizedBox(width: Tokens.s12),
                        ],
                      ),
                    ),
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

/// Whether an entry is picked: a filled box with a check, or an empty one.
class _PickBox extends StatelessWidget {
  const _PickBox(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: on ? Tokens.accent : Tokens.surface4,
      shape: Tokens.shape(6),
    ),
    child: on
        ? GlyphIcon(
            Glyphs.check,
            size: 16,
            strokeWidth: 3,
            color: Tokens.onAccent,
          )
        : null,
  );
}

class _Handle extends StatelessWidget {
  const _Handle({required this.size, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Center(
      child: GlyphIcon(Glyphs.drag, size: 20, color: color ?? Tokens.fgFaint),
    ),
  );
}

/// How an entry's last play ended: a small pill for a play or a skip, a
/// red dot and a dim label for a failure.
/// [onContainer] draws it for the current row's secondary selection fill.
class OutcomeBadge extends StatelessWidget {
  const OutcomeBadge(this.outcome, {super.key, this.onContainer = false});

  final EntryOutcome outcome;
  final bool onContainer;

  @override
  Widget build(BuildContext context) {
    final failed = outcome.end == EntryEnd.failed;
    final label = outcome.badge;
    final color = onContainer ? Tokens.onAccentContainer : Tokens.fgDim;
    final text = Text(
      label,
      maxLines: 1,
      style: Tokens.caption.copyWith(color: color, fontWeight: FontWeight.w600),
    );
    if (!failed) {
      final badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: Tokens.s8),
        decoration: ShapeDecoration(
          color: onContainer
              ? Tokens.onAccentContainer.withValues(alpha: 0.14)
              : Tokens.surface3,
          shape: Tokens.pill,
        ),
        child: text,
      );
      // A cut play says where and what was lost on hover.
      return outcome.end == EntryEnd.cut
          ? Tooltip(message: outcome.reason, child: badge)
          : badge;
    }
    // A failure: a red dot carries the meaning, the label stays in the
    // row's dim tone (4.5:1 or more on rows and on the selection), and
    // the reason is the tooltip's.
    return Tooltip(
      message: outcome.reason,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            key: const ValueKey('failed-dot'),
            width: 6,
            height: 6,
            decoration: ShapeDecoration(
              color: onContainer ? Tokens.onAccentContainer : Tokens.red,
              shape: const CircleBorder(),
            ),
          ),
          const SizedBox(width: Tokens.s4),
          text,
        ],
      ),
    );
  }
}

/// The entry's cover: the server artwork when it has one, the embedded
/// cover for the current track, else a placeholder.
class QueueThumb extends StatelessWidget {
  const QueueThumb({
    super.key,
    required this.artUrl,
    required this.current,
    required this.player,
    this.size = 40,
    this.radius = Tokens.rSm,
    this.seed,
  });

  /// What picks the drawn cover when there is no art (the album, else
  /// the title).
  final String? seed;

  final String? artUrl;
  final bool current;
  final PlayerApi player;
  final double size;

  /// The corner radius of the cover.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = artUrl;
    final cache = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final Widget image;
    if (url != null) {
      image = Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: cache,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _ThumbPlaceholder(size, seed),
      );
    } else if (current) {
      image = Live<CoverArt?>(
        stream: player.stream.coverArt,
        initial: player.state.file.coverArt,
        builder: (context, art) => art == null
            ? _ThumbPlaceholder(size, seed)
            : Image.memory(
                art.bytes,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: cache,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _ThumbPlaceholder(size, seed),
              ),
      );
    } else {
      image = _ThumbPlaceholder(size, seed);
    }
    return ClipPath(
      clipper: ShapeBorderClipper(shape: Tokens.shape(radius)),
      child: SizedBox(width: size, height: size, child: image),
    );
  }
}

class _ThumbPlaceholder extends StatelessWidget {
  const _ThumbPlaceholder(this.size, this.seed);

  final double size;
  final String? seed;

  @override
  Widget build(BuildContext context) => seed != null
      ? TonalCover(seed: seed!)
      : ColoredBox(
          color: Tokens.surface3,
          child: Center(
            child: StudioIcon(
              Icons.music_note_rounded,
              size: (size * 0.45).clamp(16.0, 32.0),
              color: Tokens.fgFaint,
            ),
          ),
        );
}
