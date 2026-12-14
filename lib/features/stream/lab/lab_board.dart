import 'package:flutter/material.dart';

import '../../../shell/ui_memory.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../console/board/console_toolbar.dart' show ToolbarIcon;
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
    this.memoryKey = 'labTab',
    this.recent,
  });

  final StreamActions actions;
  final SignedUrlResolver resolver;
  final bool Function() hasGlobalUserAgent;

  /// The tab a route asked for: Chapters opens Streams on its filter.
  final StreamTab initialTab;

  /// The navigation that asked for [initialTab] (see the Stream page).
  final Object? tabRequest;
  final String memoryKey;

  /// The URLs opened from the Lab; the app's when null.
  final LabRecent? recent;

  static bool _none() => false;

  /// The key of the stack of tools, whose index is the tool on screen.
  static const toolsKey = ValueKey('lab-tools');

  @override
  State<LabBoard> createState() => _LabBoardState();
}

class _LabBoardState extends State<LabBoard> {
  late LabTool _tool = widget.tabRequest != null
      ? LabTool.of(widget.initialTab)
      : _remembered() ?? LabTool.of(widget.initialTab);
  final _visited = <LabTool>{};
  bool? _side;
  LabSideTab _sideTab = LabSideTab.probe;

  LabRecent get _recent => widget.recent ?? LabRecent.shared;

  LabTool? _remembered() {
    final name = UiMemory.recall<String>(context, widget.memoryKey);
    if (name == null) return null;
    final tab = StreamTab.byName(name);
    return tab == null ? null : LabTool.of(tab);
  }

  void _pick(LabTool tool) {
    setState(() => _tool = tool);
    UiMemory.keep(context, widget.memoryKey, tool.tabName);
  }

  @override
  void didUpdateWidget(LabBoard old) {
    super.didUpdateWidget(old);
    final request = widget.tabRequest;
    if (request != null && !identical(request, old.tabRequest)) {
      _tool = LabTool.of(widget.initialTab);
    }
  }

  Widget _page(LabTool tool) => switch (tool) {
    LabTool.streams => LabStreams(
      actions: widget.actions,
      recent: _recent,
      hasGlobalUserAgent: widget.hasGlobalUserAgent,
      filter: widget.initialTab == StreamTab.chapters
          ? LabFilter.chapters
          : LabFilter.all,
      filterRequest: widget.initialTab == StreamTab.chapters
          ? widget.tabRequest
          : null,
    ),
    LabTool.resolver => LabResolver(
      actions: widget.actions,
      resolver: widget.resolver,
      recent: _recent,
    ),
    LabTool.pcm => PcmTab(actions: widget.actions, board: true),
  };

  @override
  Widget build(BuildContext context) {
    _visited.add(_tool);
    return LayoutBuilder(
      builder: (context, page) {
        final side = _side ?? page.maxWidth >= 1000;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _toolbar(side),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: IndexedStack(
                      key: LabBoard.toolsKey,
                      index: LabTool.values.indexOf(_tool),
                      sizing: StackFit.expand,
                      children: [
                        for (final t in LabTool.values)
                          TickerMode(
                            enabled: t == _tool,
                            child: _visited.contains(t)
                                ? _page(t)
                                : const SizedBox.shrink(),
                          ),
                      ],
                    ),
                  ),
                  if (side) ...[
                    Container(width: 1, color: Tokens.line),
                    SizedBox(
                      width: kLabSideWidth - 1,
                      child: LabSide(
                        actions: widget.actions,
                        recent: _recent,
                        tab: _sideTab,
                        onTab: (t) => setState(() => _sideTab = t),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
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
            count: (t) => switch (t) {
              LabTool.streams => '$labStreamCount',
              LabTool.resolver => '${widget.resolver.log.length}',
              LabTool.pcm => null,
            },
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
