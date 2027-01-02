import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/table_columns.dart';
import '../stream_actions.dart';
import '../stream_catalog.dart';
import 'lab_parts.dart';

/// The width of a row's three actions.
const _actionsWidth = 88.0;

/// One reference stream: its name, codec, bitrate, channels, kind and
/// host. Hovered, it lights up with Play next, Add to queue and Play; the
/// one playing has its name in bold on a lit row. A double click plays it, a right
/// click opens its menu.
class LabStreamRow extends StatefulWidget {
  const LabStreamRow({
    super.key,
    required this.item,
    required this.media,
    required this.playing,
    required this.actions,
    required this.recent,
    this.glyph,
    this.stacked = false,
  });

  /// A narrow page's: a card on two lines that a tap plays, its menu on a
  /// button.
  final bool stacked;

  final StreamItem item;

  /// What it plays as: the reference entry, or a signed one.
  final Media media;
  final bool playing;
  final StreamActions actions;
  final LabRecent recent;

  /// The row's mark when it does not play: the stream's kind by default.
  final Glyph? glyph;

  @override
  State<LabStreamRow> createState() => _LabStreamRowState();
}

class _LabStreamRowState extends State<LabStreamRow> {
  bool _hover = false, _focus = false;

  /// When the last primary press on the row went down. A double click is
  /// read from the raw presses: a double-tap recognizer would hold every
  /// tap in the row, the hover buttons' too, for its timeout.
  Duration? _lastDown;

  void _down(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;
    final last = _lastDown;
    _lastDown = e.timeStamp;
    if (last != null && e.timeStamp - last <= kDoubleTapTimeout) {
      _lastDown = null;
      _run(RowAction.playNow);
    }
  }

  Future<void> _run(RowAction action) {
    widget.recent.add(widget.media, label: widget.item.label);
    return widget.actions.run(action, [widget.media]);
  }

  Future<void> _menu(Rect? at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: [
        for (final a in [
          RowAction.playNow,
          RowAction.playNext,
          RowAction.addToQueue,
        ])
          StudioMenuItem(value: a.name, label: a.label, icon: a.icon),
        const StudioMenuItem(
          value: 'copy',
          label: 'Copy URL',
          icon: Icons.content_copy_rounded,
        ),
      ],
    );
    if (picked == null) return;
    if (picked == 'copy') {
      await Clipboard.setData(ClipboardData(text: widget.item.url));
      widget.actions.toast?.call('URL copied');
      return;
    }
    await _run(RowAction.values.byName(picked));
  }

  Widget _card(BuildContext context, String kbps) {
    final item = widget.item;
    final playing = widget.playing;
    final shape = Tokens.shape(Tokens.rLg);
    return Semantics(
      container: true,
      button: true,
      label: [item.label, item.codec, kbps, item.kind.label].join(', '),
      value: playing ? 'playing' : null,
      onTap: () => _run(RowAction.playNow),
      onLongPress: () => _menu(null),
      child: Material(
        color: playing ? Tokens.accentWash : Tokens.surface,
        shape: shape,
        child: InkWell(
          onTap: () => _run(RowAction.playNow),
          onLongPress: () => _menu(null),
          onSecondaryTapUp: (d) => _menu(d.globalPosition & Size.zero),
          customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 14,
                            fontWeight: playing
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            if (playing)
                              GlyphIcon(
                                Glyphs.loudBars,
                                size: 16,
                                color: Tokens.accent,
                              )
                            else if (widget.glyph != null)
                              GlyphIcon(
                                widget.glyph!,
                                size: 15,
                                color: Tokens.fgFaint,
                              ),
                            KindTag(item.kind),
                            Expanded(
                              child: MetaLine([
                                item.codec,
                                kbps,
                                '${item.channels}ch',
                                item.host,
                              ], style: labMono.copyWith(fontSize: 12)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Builder(
                  builder: (context) => LabIconButton(
                    glyph: Glyphs.moreV,
                    tooltip: 'More',
                    size: 40,
                    onTap: () => _menu(menuAnchor(context)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final playing = widget.playing;
    final lit = _hover || _focus;
    final shape = Tokens.shape(10);
    final kbps = item.kbps == null ? 'VBR' : '${item.kbps} kbps';
    if (widget.stacked) return _card(context, kbps);
    final name = Row(
      spacing: 8,
      children: [
        GlyphIcon(
          playing
              ? Glyphs.loudBars
              : widget.glyph ??
                    (item.kind == StreamKind.hls ? Glyphs.stack : Glyphs.radio),
          size: 15,
          color: playing ? Tokens.accent : Tokens.fgFaint,
        ),
        Expanded(
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tokens.body.copyWith(
              fontSize: 13,
              fontWeight: playing ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
    final spare = TableColumns.of(context).columns.last.width ?? 0;
    final beside = spare >= _actionsWidth;
    final row = _Cells(
      name: name,
      cells: [
        Text(
          item.codec,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: labMono,
        ),
        Text(kbps, maxLines: 1, style: labMono),
        Text('${item.channels}', style: labMono),
        KindTag(item.kind),
        // The actions take its place where they have no room beside it.
        if (lit && !beside)
          const SizedBox.shrink()
        else
          Text(
            item.host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labMono.copyWith(color: Tokens.fgFaint),
          ),
        const SizedBox.shrink(),
      ],
    );
    final actions = !lit
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              LabIconButton(
                glyph: Glyphs.playnext,
                tooltip: 'Play next',
                size: 28,
                onTap: () => _run(RowAction.playNext),
              ),
              LabIconButton(
                glyph: Glyphs.addToQueue,
                tooltip: 'Add to queue',
                size: 28,
                onTap: () => _run(RowAction.addToQueue),
              ),
              LabIconButton(
                glyph: Glyphs.play,
                tooltip: 'Play',
                size: 28,
                accent: true,
                onTap: () => _run(RowAction.playNow),
              ),
            ],
          );
    return Focus(
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focus = f),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onSecondaryTapUp: (d) => _menu(d.globalPosition & Size.zero),
          child: Listener(
            onPointerDown: _down,
            child: Semantics(
              container: true,
              label: [item.label, item.codec, kbps, item.kind.label].join(', '),
              value: playing ? 'playing' : null,
              onLongPress: () => _menu(null),
              child: Padding(
                // The right 12 keeps the scroll bar's gutter.
                // Clear of the rows above and below: two lit ones never meet.
                padding: const EdgeInsets.fromLTRB(
                  8,
                  Tokens.rowGap / 2,
                  Tokens.scrollGutter,
                  Tokens.rowGap / 2,
                ),
                child: Material(
                  color: playing
                      ? Tokens.accentWash
                      : _hover
                      ? Tokens.surface3
                      : Colors.transparent,
                  shape: shape,
                  child: InkWell(
                    // The ink of a click; a second one plays ([_down]).
                    onTap: () {},
                    customBorder: shape,
                    child: SizedBox(
                      height: 36 - Tokens.rowGap,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: 16,
                                right: 8,
                              ),
                              child: row,
                            ),
                          ),
                          if (actions != null)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 2,
                              child: actions,
                            ),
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

/// A name that takes the room, then the fixed columns, on the widths of
/// the [LabColumns] above.
class _Cells extends StatelessWidget {
  const _Cells({required this.name, required this.cells});

  final Widget name;
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => TableCells(children: [name, ...cells]);
}
