import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../http_options.dart';
import '../stream_actions.dart';
import '../stream_catalog.dart';
import '../widgets/http_options_panel.dart';
import '../widgets/playlist_builder.dart' show PlaylistBuilder, playingOrigin;
import 'lab_parts.dart';
import 'lab_stream_row.dart';
import 'lab_table.dart';
import 'lab_url_field.dart';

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

/// Whether [item] has [typed] in its name, its codec or its URL.
bool streamMatches(StreamItem item, String typed) {
  final q = typed.trim().toLowerCase();
  return q.isEmpty ||
      item.label.toLowerCase().contains(q) ||
      item.codec.toLowerCase().contains(q) ||
      item.url.toLowerCase().contains(q);
}

/// Every reference stream of the Lab: the codecs, then the streams with
/// chapters.
const labCatalog = [...labStreams, ...chapterStreams];

/// How many reference streams the Lab lists.
int get labStreamCount => [for (final c in labCatalog) ...c.items].length;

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

  bool _shown(StreamItem item) =>
      _filter.keeps(item) && streamMatches(item, _find.text);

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
