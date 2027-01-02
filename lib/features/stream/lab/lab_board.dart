import 'package:material_ui/material_ui.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../console/board/console_toolbar.dart' show ToolbarIcon;
import '../../effects/board/fx_parts.dart' show FxIconButton;
import '../pcm_tab.dart';
import '../signed_url_resolver.dart';
import '../stream_actions.dart';
import '../stream_page.dart' show StreamTab;
import 'lab_parts.dart';
import 'lab_resolver.dart';
import 'lab_side.dart';
import 'lab_streams.dart';

/// The Lab board's tabs.
enum LabTool {
  streams('Streams', Glyphs.radio),
  resolver('Resolver', Glyphs.lock),
  pcm('Live PCM', Glyphs.loud);

  const LabTool(this.label, this.glyph);
  final String label;
  final Glyph glyph;

  /// The tab a route's [tab] opens: Lab and Chapters are Streams.
  static LabTool of(StreamTab tab) => switch (tab) {
    StreamTab.resolver => resolver,
    StreamTab.pcm => pcm,
    _ => streams,
  };

  /// The route's name of it, as the Stream page keeps it.
  String get tabName => switch (this) {
    streams => StreamTab.lab.name,
    resolver => StreamTab.resolver.name,
    pcm => StreamTab.pcm.name,
  };
}

/// The Lab as the design board draws it on a desktop: a 56 toolbar with
/// the title and the three tools as connected segments, the tool's page,
/// and the side panel ([LabSide]) that reads the stream playing. Every
/// tool stays alive once opened, so a live signal keeps playing across a
/// switch.
class LabBoard extends StatefulWidget {
  const LabBoard({
    super.key,
    required this.actions,
    required this.resolver,
    this.hasGlobalUserAgent = _none,
    this.initialTab = StreamTab.lab,
    this.tabRequest,
    this.urlRequest,
    this.memoryKey = 'labTab',
    this.recent,
    this.openPcm,
    this.stacked = false,
  });

  /// A phone, a tablet or a narrow window: the tools and the panel's
  /// Probe, Chapters and Recent as tabs over one page.
  final bool stacked;

  final StreamActions actions;
  final SignedUrlResolver resolver;
  final bool Function() hasGlobalUserAgent;

  /// The tab a route asked for: Chapters opens Streams on its filter.
  final StreamTab initialTab;

  /// The navigation that asked for [initialTab] (see the Stream page).
  final Object? tabRequest;

  /// A new one opens Streams with the focus in its address field.
  final Object? urlRequest;
  final String memoryKey;

  /// The URLs opened from the Lab; the app's when null.
  final LabRecent? recent;

  /// Opens Live PCM's input; the player's when null (see [PcmTab.open]).
  final OpenLivePcm? openPcm;

  static bool _none() => false;

  /// The key of the stack of tools, whose index is the tool on screen.
  static const toolsKey = ValueKey('lab-tools');

  @override
  State<LabBoard> createState() => _LabBoardState();
}

class _LabBoardState extends State<LabBoard> {
  late LabTool _tool = widget.urlRequest != null
      ? LabTool.streams
      : widget.tabRequest != null
      ? LabTool.of(widget.initialTab)
      : _remembered() ?? LabTool.of(widget.initialTab);
  final _visited = <LabTool>{};
  bool _side = true;
  LabSideTab _sideTab = LabSideTab.probe;

  /// Stacked: a tab of the panel is on screen, not a tool.
  bool _paneShown = false;

  /// Stacked: the streams' filter field is open.
  bool _finding = false;
  final _find = TextEditingController();

  /// From this width the panel stands beside the stacked tools too.
  static const double _besideAt = 900;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  LabRecent get _recent => widget.recent ?? LabRecent.shared;

  LabTool? _remembered() {
    final name = UiMemory.recall<String>(context, widget.memoryKey);
    if (name == null) return null;
    final tab = StreamTab.byName(name);
    return tab == null ? null : LabTool.of(tab);
  }

  void _pick(LabTool tool) {
    setState(() {
      _tool = tool;
      _paneShown = false;
    });
    UiMemory.keep(context, widget.memoryKey, tool.tabName);
  }

  @override
  void didUpdateWidget(LabBoard old) {
    super.didUpdateWidget(old);
    final request = widget.tabRequest;
    if (request != null && !identical(request, old.tabRequest)) {
      _tool = LabTool.of(widget.initialTab);
      _paneShown = false;
    }
    if (!identical(widget.urlRequest, old.urlRequest)) {
      _tool = LabTool.streams;
      _paneShown = false;
      _finding = false;
      // Not under the page's build: the filter field listens.
      if (_find.text.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _find.clear();
        });
      }
    }
  }

  Widget _page(LabTool tool) => switch (tool) {
    LabTool.streams => LabStreams(
      actions: widget.actions,
      recent: _recent,
      urlRequest: widget.urlRequest,
      hasGlobalUserAgent: widget.hasGlobalUserAgent,
      filter: widget.initialTab == StreamTab.chapters
          ? LabFilter.chapters
          : LabFilter.all,
      filterRequest: widget.initialTab == StreamTab.chapters
          ? widget.tabRequest
          : null,
      stacked: widget.stacked,
      find: _find,
      finding: _finding,
    ),
    LabTool.resolver => LabResolver(
      actions: widget.actions,
      resolver: widget.resolver,
      recent: _recent,
      stacked: widget.stacked,
    ),
    LabTool.pcm => PcmTab(
      actions: widget.actions,
      open: widget.openPcm,
      stacked: widget.stacked,
    ),
  };

  /// The tools, each alive once opened; none of them ticks while [off].
  Widget _tools({bool off = false}) => IndexedStack(
    key: LabBoard.toolsKey,
    index: LabTool.values.indexOf(_tool),
    sizing: StackFit.expand,
    children: [
      for (final t in LabTool.values)
        TickerMode(
          enabled: t == _tool && !off,
          child: _visited.contains(t) ? _page(t) : const SizedBox.shrink(),
        ),
    ],
  );

  Widget _column(BuildContext context) => LayoutBuilder(
    builder: (context, page) {
      final beside = page.maxWidth >= _besideAt;
      final pane = _paneShown && !beside;
      final streams = _tool == LabTool.streams && !pane;
      return PageFrame(
        title: 'Lab',
        scrollable: false,
        maxWidth: beside ? Breakpoints.full : Breakpoints.wide,
        actions: [
          if (streams)
            FxIconButton(
              glyph: Glyphs.search,
              tooltip: _finding ? 'Close the filter' : 'Filter streams',
              size: context.layout.minTap,
              selected: _finding,
              color: _finding ? Tokens.onAccentContainer : null,
              fill: _finding ? Tokens.accentContainer : null,
              onTap: () => setState(() {
                _finding = !_finding;
                if (!_finding) _find.clear();
              }),
            ),
        ],
        bottom: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: context.layout.isCompact ? Clip.none : Clip.hardEdge,
            child: _tabs(pane: pane, beside: beside),
          ),
        ),
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Under the panel's tab the tool stays alive.
                  Offstage(
                    offstage: pane,
                    child: _tools(off: pane),
                  ),
                  if (pane) _panel(bare: true),
                ],
              ),
            ),
            if (beside) SizedBox(width: kLabSideWidth, child: _panel()),
          ],
        ),
      );
    },
  );

  Widget _panel({bool bare = false}) => LabSide(
    actions: widget.actions,
    recent: _recent,
    tab: _sideTab,
    onTab: (t) => setState(() => _sideTab = t),
    bare: bare,
  );

  Widget _tabs({required bool pane, required bool beside}) => ListenableBuilder(
    listenable: Listenable.merge([widget.resolver, _recent]),
    builder: (context, _) => Row(
      spacing: 2,
      children: [
        for (final t in LabTool.values)
          LabPanelTab(
            glyph: t.glyph,
            label: t.label,
            count: _count(t),
            on: !pane && t == _tool,
            onTap: () => _pick(t),
          ),
        if (!beside)
          for (final (t, glyph, label) in [
            (LabSideTab.probe, Glyphs.eye, 'Probe'),
            (LabSideTab.chapters, Glyphs.book, 'Chapters'),
            (LabSideTab.recent, Glyphs.history, 'Recent'),
          ])
            LabPanelTab(
              glyph: glyph,
              label: label,
              count: t == LabSideTab.recent
                  ? '${_recent.entries.length}'
                  : null,
              on: pane && t == _sideTab,
              onTap: () => setState(() {
                _paneShown = true;
                _sideTab = t;
              }),
            ),
      ],
    ),
  );

  String? _count(LabTool t) => switch (t) {
    LabTool.streams => '$labStreamCount',
    LabTool.resolver => '${widget.resolver.log.length}',
    LabTool.pcm => null,
  };

  @override
  Widget build(BuildContext context) {
    _visited.add(_tool);
    if (widget.stacked) return _column(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(_side),
        Container(height: 1, color: Tokens.line),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _tools()),
              if (_side) ...[
                Container(width: 1, color: Tokens.line),
                SizedBox(width: kLabSideWidth - 1, child: _panel()),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _toolbar(bool sideOn) => Container(
    height: 56,
    padding: const EdgeInsets.only(left: 24, right: 12),
    child: Row(
      spacing: 8,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Semantics(
            header: true,
            child: Text(
              'Lab',
              style: Tokens.body.copyWith(
                fontSize: 20,
                height: 28 / 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: widget.resolver,
          builder: (context, _) => BoardSegments<LabTool>(
            label: 'Lab tools',
            options: [for (final t in LabTool.values) (t, t.label)],
            selected: _tool,
            onPick: _pick,
            lead: (t, on) => GlyphIcon(
              t.glyph,
              size: 16,
              color: on ? Tokens.onAccent : Tokens.onTonal,
            ),
            count: _count,
          ),
        ),
        const Spacer(),
        ToolbarIcon(
          glyph: Glyphs.dock,
          tooltip: sideOn ? 'Hide the side panel' : 'Show the side panel',
          on: sideOn,
          onTap: (_) => setState(() => _side = !sideOn),
        ),
      ],
    ),
  );
}
