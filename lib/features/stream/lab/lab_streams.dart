import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/table_columns.dart';
import '../../queue/widgets/queue_board.dart' show belowBox;
import '../http_options.dart';
import '../stream_actions.dart';
import '../stream_catalog.dart';
import '../widgets/http_options_panel.dart';
import '../widgets/reference_list.dart' show PlaylistBuilder, playingOrigin;
import 'lab_parts.dart';

/// The filters over the reference streams.
enum LabFilter {
  all('All'),
  live('Live'),
  hls('HLS'),
  lossless('Lossless'),
  chapters('Chapters');

  const LabFilter(this.label);
  final String label;

  bool keeps(StreamItem item) => switch (this) {
    all => true,
    live => item.live,
    hls => item.kind == StreamKind.hls,
    lossless => item.kind == StreamKind.lossless,
    chapters => item.chapters,
  };
}

/// Every reference stream of the Lab: the codecs, then the streams with
/// chapters.
const labCatalog = [...labStreams, ...chapterStreams];

/// How many reference streams the Lab lists.
int get labStreamCount => [for (final c in labCatalog) ...c.items].length;

/// The table's columns: the name takes the room, then codec, bitrate,
/// channels, kind and host, which the user resizes, then the actions.
const _columns = [
  TableColumn('Stream'),
  TableColumn('Codec', width: 84, initial: 84, min: 48, max: 240),
  TableColumn('Bitrate', width: 78, initial: 78, min: 56, max: 160),
  TableColumn('Ch', width: 24, initial: 24, min: 24, max: 80),
  TableColumn('Kind', width: 78, initial: 78, min: 56, max: 160),
  TableColumn('Host', width: 132, initial: 132, min: 80, max: 280),
  // What is over on a wide window; the actions of a row lie on its end.
  TableColumn('', width: 0),
];
const _gap = 12.0;

/// The width of a row's three actions.
const _actionsWidth = 88.0;

/// The streams table's columns, shared by its header and rows below,
/// resized from the header and kept between sessions.
class LabColumns extends StatelessWidget {
  const LabColumns({super.key, required this.child});

  final Widget child;

  static String _key(TableColumn c) => 'labColumn.${c.label}';

  @override
  Widget build(BuildContext context) => ResizableColumns(
    columns: _columns,
    gap: _gap,
    // The rows' insets: 24 at the start, 20 at the end (the row's 12
    // off the edge, the scroll bar's gutter, and its own 8).
    inset: 44,
    flexMin: 220,
    flexMax: 440,
    restored: [
      for (final c in _columns)
        c.resizable ? UiMemory.recall<double>(context, _key(c)) : null,
    ],
    onKeep: (widths) {
      for (final (i, c) in _columns.indexed) {
        if (c.resizable) UiMemory.keep(context, _key(c), widths[i]);
      }
    },
    child: child,
  );
}

/// The Streams tab of the Lab board: a URL field with its HTTP options in
/// place, the filters, and the reference streams as a table grouped by
/// what they test. A row plays on a double click, its actions show on
/// hover, a right click opens the same menu with Copy URL.
class LabStreams extends StatefulWidget {
  const LabStreams({
    super.key,
    required this.actions,
    required this.recent,
    this.hasGlobalUserAgent = _none,
    this.filter = LabFilter.all,
    this.filterRequest,
    this.urlRequest,
    this.stacked = false,
    this.find,
    this.finding = false,
  });

  /// A narrow page's: the address, the filters and the streams one above
  /// the other, each stream on two lines.
  final bool stacked;

  /// Stacked: what is typed in the filter field, and whether it shows (the
  /// page's search button).
  final TextEditingController? find;
  final bool finding;

  final StreamActions actions;
  final LabRecent recent;
  final bool Function() hasGlobalUserAgent;

  /// The filter to show; a new [filterRequest] sets it again.
  final LabFilter filter;
  final Object? filterRequest;

  /// A new one puts the focus in the address field.
  final Object? urlRequest;

  static bool _none() => false;

  @override
  State<LabStreams> createState() => _LabStreamsState();
}

class _LabStreamsState extends State<LabStreams> {
  late LabFilter _filter = widget.filter;
  HttpOptions _options = HttpOptions.lastUsed;
  bool _open = false;
  String? _problem;
  final _own = TextEditingController();

  TextEditingController get _find => widget.find ?? _own;

  @override
  void initState() {
    super.initState();
    _find.addListener(_typed);
  }

  void _typed() => setState(() {});

  @override
  void didUpdateWidget(LabStreams old) {
    super.didUpdateWidget(old);
    if (widget.filterRequest != null &&
        !identical(widget.filterRequest, old.filterRequest)) {
      _filter = widget.filter;
    }
  }

  @override
  void dispose() {
    _find.removeListener(_typed);
    _own.dispose();
    super.dispose();
  }

  void _send(String url, Future<void> Function(Media media) send) {
    final problem = _options.problem;
    setState(() {
      _problem = problem;
      if (problem != null) _open = true;
    });
    if (problem != null) return;
    HttpOptions.lastUsed = _options;
    final media = _options.media(url);
    widget.recent.add(media);
    send(media);
  }

  bool _shown(StreamItem item) {
    if (!_filter.keeps(item)) return false;
    final q = _find.text.trim().toLowerCase();
    return q.isEmpty ||
        item.label.toLowerCase().contains(q) ||
        item.codec.toLowerCase().contains(q) ||
        item.url.toLowerCase().contains(q);
  }

  Widget _field() => LabUrlField(
    shortcut: true,
    focusRequest: widget.urlRequest,
    stacked: widget.stacked,
    onPlay: (url) => _send(url, widget.actions.play),
    onQueue: (url) => _send(url, (m) => widget.actions.enqueue([m])),
    trailing: HttpOptionsChip(
      count: _options.count,
      open: _open,
      onTap: () => setState(() => _open = !_open),
    ),
  );

  Widget _problemLine() => Semantics(
    liveRegion: true,
    child: Text(_problem!, style: Tokens.label.copyWith(color: Tokens.red)),
  );

  Widget _optionsPanel({required bool board}) => HttpOptionsPanel(
    board: board,
    initial: _options,
    globalUserAgent: widget.hasGlobalUserAgent(),
    onChanged: (o) => setState(() {
      _options = o;
      if (_problem != null) _problem = o.problem;
    }),
  );

  List<Widget> _chips(List<StreamItem> all) => [
    for (final f in LabFilter.values)
      LabChip(
        label: f.label,
        count: all.where(f.keeps).length,
        on: f == _filter,
        onTap: () => setState(() => _filter = f),
      ),
  ];

  Widget _stacked(List<Widget> rows, List<StreamItem> all) =>
      // Not a list view: the address and the options keep what is typed in
      // them out of sight too.
      SingleChildScrollView(
        padding: PageEnd.padding(context, top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.finding) ...[
              LabFindField(
                controller: _find,
                hint: 'Filter streams',
                stacked: true,
              ),
              const SizedBox(height: 12),
            ] else ...[
              _field(),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: _problemLine(),
                ),
              if (_open)
                Padding(
                  key: const ValueKey('http-options'),
                  padding: const EdgeInsets.only(top: 8),
                  child: _optionsPanel(board: false),
                ),
              const SizedBox(height: 12),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Out to the edge of a phone, never past a pane.
              clipBehavior: context.layout.isCompact
                  ? Clip.none
                  : Clip.hardEdge,
              child: Row(spacing: 6, children: _chips(all)),
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Text(
                  'No stream matches',
                  textAlign: TextAlign.center,
                  style: Tokens.body.copyWith(color: Tokens.fgFaint),
                ),
              )
            else
              ...rows,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final all = [for (final c in labCatalog) ...c.items];
    return PlaylistBuilder(
      player: a.player,
      builder: (context, pl) {
        final origin = playingOrigin(pl);
        final rows = <Widget>[];
        for (final c in labCatalog) {
          final items = c.items.where(_shown).toList();
          if (items.isEmpty) continue;
          rows.add(
            LabGroupHeader(c.name, items.length, stacked: widget.stacked),
          );
          for (final item in items) {
            if (widget.stacked && item != items.first) {
              rows.add(const SizedBox(height: Tokens.rowGap));
            }
            rows.add(
              LabStreamRow(
                item: item,
                media: streamMedia(item),
                playing: streamMedia(item).uri == origin,
                actions: a,
                recent: widget.recent,
                stacked: widget.stacked,
              ),
            );
          }
        }
        if (widget.stacked) return _stacked(rows, all);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 20, 10),
              child: _field(),
            ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(38, 0, 20, 10),
                child: _problemLine(),
              ),
            if (_open)
              Padding(
                // Keyed: the problem line above comes and goes as the
                // fields are typed in, which must not rebuild them.
                key: const ValueKey('http-options'),
                padding: const EdgeInsets.fromLTRB(24, 0, 20, 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: ShapeDecoration(
                    color: Tokens.surface,
                    shape: Tokens.shape(16),
                  ),
                  child: _optionsPanel(board: true),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 20, 10),
              child: Row(
                spacing: 6,
                children: [
                  ..._chips(all),
                  const Spacer(),
                  LabFindField(controller: _find, hint: 'Filter streams'),
                ],
              ),
            ),
            Expanded(
              child: LabColumns(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LabTableHeader(),
                    Expanded(
                      child: rows.isEmpty
                          ? Center(
                              child: Text(
                                'No stream matches',
                                style: Tokens.body.copyWith(
                                  color: Tokens.fgFaint,
                                ),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.only(
                                top: 2,
                                bottom: 16,
                              ),
                              children: rows,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The filter field (`flt`): 32 high, 220 wide, on surface 3.
class LabFindField extends StatelessWidget {
  const LabFindField({
    super.key,
    required this.controller,
    required this.hint,
    this.stacked = false,
  });

  /// A narrow page's: as wide as the page, a finger tall, ready to type in.
  final bool stacked;

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) => Container(
    width: stacked ? null : 220,
    height: stacked ? 44 : 32,
    padding: EdgeInsets.symmetric(horizontal: stacked ? 14 : 10),
    decoration: ShapeDecoration(
      color: Tokens.surface3,
      shape: stacked ? Tokens.pill : Tokens.shape(10),
    ),
    child: Row(
      spacing: 8,
      children: [
        GlyphIcon(Glyphs.search, size: 16, color: Tokens.fgFaint),
        Expanded(
          child: TextField(
            controller: controller,
            autofocus: stacked,
            style: Tokens.body.copyWith(fontSize: 13),
            decoration:
                InputDecoration.collapsed(
                  hintText: hint,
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
}

/// The row of column names over the table, between two hairlines, with
/// a line between each two and the edges to resize them. Below a
/// [LabColumns].
class LabTableHeader extends StatelessWidget {
  const LabTableHeader({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(height: 1, color: Tokens.line),
      const TableHeader(padding: EdgeInsets.only(left: 24, right: 20)),
      Container(height: 1, color: Tokens.line),
    ],
  );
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

/// A group's name over its rows, with how many it holds.
class LabGroupHeader extends StatelessWidget {
  const LabGroupHeader(
    this.name,
    this.count, {
    super.key,
    this.stacked = false,
    this.centred = false,
  });

  /// In a line with a button: its middle.
  final bool centred;

  /// On a narrow page, which has the margin already.
  final bool stacked;

  final String name;
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      height: stacked ? 40 : 30,
      alignment: centred ? Alignment.centerLeft : Alignment.bottomLeft,
      padding: EdgeInsets.only(
        left: stacked ? 4 : 24,
        bottom: centred
            ? 0
            : stacked
            ? 8
            : 5,
      ),
      child: Text.rich(
        TextSpan(
          text: name,
          children: [
            TextSpan(
              text: '  $count',
              style: Tokens.numeric.copyWith(
                fontSize: 11,
                color: Tokens.fgFaint,
              ),
            ),
          ],
        ),
        style: labHeading,
      ),
    ),
  );
}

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

  Future<void> _menu(Offset? at) async {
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
          onSecondaryTapUp: (d) => _menu(d.globalPosition),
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
                    onTap: () => _menu(belowBox(context)),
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
          onSecondaryTapUp: (d) => _menu(d.globalPosition),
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
