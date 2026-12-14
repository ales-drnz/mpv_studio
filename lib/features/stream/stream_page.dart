import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shell/sections.dart';
import '../onboarding/onboarding.dart';

import '../../ui/widgets/studio_snack.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/controls.dart';
import '../../ui/widgets/focus_ring.dart';
import '../../shell/ui_memory.dart';
import 'chapters_tab.dart';
import 'library/library_board.dart';
import 'favorites_controller.dart';
import 'lab/lab_board.dart';
import 'lab/lab_parts.dart' show LabRecent;
import 'lab_tab.dart';
import 'library/server_library_tab.dart';
import 'media_server.dart';
import 'pcm_tab.dart';
import 'resolver_tab.dart';
import 'samba/samba_tab.dart'
    if (dart.library.js_interop) 'samba/samba_tab_web.dart';
import 'signed_url_resolver.dart';
import 'stream_actions.dart';
import 'widgets/stream_tab_scope.dart';
import '../../ui/widgets/scroll_fade.dart';

/// The tabs of the Stream page, in order.
enum StreamTab {
  lab('Lab'),
  chapters('Chapters'),
  resolver('Resolver'),
  pcm('Live PCM'),
  jellyfin('Jellyfin'),
  plex('Plex'),
  samba('Samba');

  final String label;
  const StreamTab(this.label);

  /// Whether it browses a source (a server, a share), as opposed to the
  /// tools that show what the engine does with a stream.
  bool get isSource => this == jellyfin || this == plex || this == samba;

  /// The Library section's tabs: the sources to browse.
  static List<StreamTab> get sources => [
    for (final t in values)
      if (t.isSource) t,
  ];

  /// The Lab section's tabs: the engine's stream tools.
  static List<StreamTab> get tools => [
    for (final t in values)
      if (!t.isSource) t,
  ];

  /// The tab called [name] (`lab`, `plex`...), or null for anything else.
  static StreamTab? byName(String? name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// The Stream section: network sources, one tab each. **Lab** plays the
/// reference streams and any URL with its own HTTP options; **Chapters**
/// streams with embedded chapters; **Resolver** shows a source resolver
/// renewing links that expire; **Jellyfin** and **Plex** sign in to a
/// server and browse its songs and albums; **Samba** walks an SMB share;
/// **Live PCM** plays samples made in Dart as they are made.
///
/// Reads the player, the servers and the favourites from the app's
/// [PlayerScope]; [StreamView] is the page itself.
class StreamPage extends StatelessWidget {
  const StreamPage({
    super.key,
    this.initialTab,
    this.tabRequest,
    this.lab = false,
  });

  /// The Lab section (the stream tools) rather than the Library (the
  /// sources).
  final bool lab;

  /// The tab to show, from the route (`/stream?tab=jellyfin`); Lab when
  /// null.
  final StreamTab? initialTab;

  /// The navigation that asked for [initialTab] (see [StreamView.tabRequest]).
  final Object? tabRequest;

  @override
  Widget build(BuildContext context) {
    final issues = PlayerScope.issuesOf(context);
    final settings = PlayerScope.settingsOf(context);
    final view = StreamView(
      actions: StreamActions(
        player: PlayerScope.of(context),
        guard: issues.guard,
        notify: (message) => issues.notify(message, isError: true),
        toast: studioToastFor(context),
      ),
      // The servers live at app scope, so their sessions and the playback
      // reporting outlive this page.
      jellyfin: PlayerScope.serverOf(context, ServerKind.jellyfin),
      plex: PlayerScope.serverOf(context, ServerKind.plex),
      favorites: PlayerScope.favoritesOf(context),
      resolver: SignedUrlResolver.shared,
      hasGlobalUserAgent: () => settings.userAgent.isNotEmpty,
      tabs: lab ? StreamTab.tools : StreamTab.sources,
      title: lab ? 'Lab' : 'Library',
      memoryKey: lab ? 'labTab' : 'streamTab',
      initialTab: initialTab ?? (lab ? StreamTab.lab : StreamTab.jellyfin),
      tabRequest: initialTab == null ? null : tabRequest,
    );
    if (lab) return view;
    // A phone's first run is in its Library.
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) => PhoneWelcomeGate(
        firstRun: !settings.onboarded,
        actions: OnboardingActions.of(context),
        onChosen: () => settings.recordOnboarded(true),
        child: view,
      ),
    );
  }
}

/// The Stream page on explicit services: the header, the tab row and the
/// tabs, every tab kept alive so a sign-in, a search or an open folder
/// survives a switch.
class StreamView extends StatefulWidget {
  const StreamView({
    super.key,
    required this.actions,
    required this.jellyfin,
    required this.plex,
    required this.favorites,
    required this.resolver,
    this.hasGlobalUserAgent = _noGlobalUserAgent,
    this.initialTab = StreamTab.lab,
    this.tabRequest,
    this.samba,
    this.tabs = StreamTab.values,
    this.title = 'Stream',
    this.memoryKey = 'streamTab',
    this.labRecent,
  });

  /// The URLs the Lab opened; the app's when null (a test passes its own).
  final LabRecent? labRecent;

  /// The tabs this page shows, in order.
  final List<StreamTab> tabs;

  /// The page's title: Library, Lab.
  final String title;

  /// Where the tab left last is remembered.
  final String memoryKey;

  final StreamActions actions;
  final MediaServer jellyfin;
  final MediaServer plex;
  final FavoritesController favorites;
  final SignedUrlResolver resolver;

  /// Whether Settings, Network sets a user agent for every stream (the Lab
  /// options say so in their hint).
  final bool Function() hasGlobalUserAgent;

  static bool _noGlobalUserAgent() => false;
  final StreamTab initialTab;

  /// The navigation that asked for [initialTab]. The page stays alive, so
  /// a new request (a different object, even for the same tab) moves it
  /// to [initialTab]; a rebuild with the same request, or none, leaves the
  /// tab the user picked alone.
  final Object? tabRequest;

  /// The Samba tab; the real one when null (tests pass one on a fake
  /// share).
  final Widget? samba;

  /// The key of the stack of tabs, whose index is the tab on screen.
  static const tabsKey = ValueKey('stream-tabs');

  @override
  State<StreamView> createState() => _StreamViewState();
}

class _StreamViewState extends State<StreamView> {
  /// The tab a route asked for, else the one left last.
  late StreamTab _tab = _shown(
    widget.tabRequest != null
        ? widget.initialTab
        : _remembered() ?? widget.initialTab,
  );

  /// [tab] when this page shows it, else its first tab.
  StreamTab _shown(StreamTab tab) =>
      widget.tabs.contains(tab) ? tab : widget.tabs.first;

  StreamTab? _remembered() {
    final name = UiMemory.recall<String>(context, widget.memoryKey);
    return widget.tabs.where((t) => t.name == name).firstOrNull;
  }

  void _select(StreamTab tab) {
    setState(() => _tab = tab);
    UiMemory.keep(context, widget.memoryKey, tab.name);
  }

  @override
  void didUpdateWidget(StreamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The page stays alive, so a later route asking for a tab (the
    // welcome screen's "Connect a server") moves to it here.
    final request = widget.tabRequest;
    if (request != null && !identical(request, oldWidget.tabRequest)) {
      _tab = _shown(widget.initialTab);
    }
  }

  /// The tabs opened so far. A tab is built on its first visit and kept
  /// alive after, so opening the page on Lab does not reconnect to Samba
  /// or page through both server libraries.
  final _visited = <StreamTab>{};

  Widget _body(StreamTab tab) => switch (tab) {
    StreamTab.lab => LabTab(
      actions: widget.actions,
      hasGlobalUserAgent: widget.hasGlobalUserAgent,
    ),
    StreamTab.chapters => ChaptersTab(actions: widget.actions),
    StreamTab.pcm => PcmTab(actions: widget.actions),
    StreamTab.resolver => ResolverTab(
      actions: widget.actions,
      resolver: widget.resolver,
    ),
    StreamTab.jellyfin => ServerLibraryTab(
      server: widget.jellyfin,
      actions: widget.actions,
      favorites: widget.favorites,
    ),
    StreamTab.plex => ServerLibraryTab(
      server: widget.plex,
      actions: widget.actions,
      favorites: widget.favorites,
    ),
    StreamTab.samba => widget.samba ?? SambaTab(actions: widget.actions),
  };

  /// The Library (the sources, not the Lab's tools) on a desktop, the
  /// board's column of sources beside the open one, or on a phone, its
  /// row of sources over the open one.
  bool get _board =>
      widget.tabs.every((t) => t.isSource) &&
      (context.layout.isCompact ||
          TransportPresence.of(context) && context.layout.isPointer);

  /// The Lab's tools on a desktop with a pointer and the transport bar,
  /// wide enough for the board.
  bool get _labBoard {
    final layout = context.layout;
    return widget.tabs.every((t) => !t.isSource) &&
        TransportPresence.of(context) &&
        layout.isPointer &&
        !layout.width.below(WidthClass.expanded);
  }

  @override
  Widget build(BuildContext context) {
    if (_labBoard) {
      return LabBoard(
        actions: widget.actions,
        resolver: widget.resolver,
        hasGlobalUserAgent: widget.hasGlobalUserAgent,
        initialTab: widget.initialTab,
        tabRequest: widget.tabRequest,
        memoryKey: widget.memoryKey,
        recent: widget.labRecent,
      );
    }
    if (_board) {
      return LibraryBoard(
        jellyfin: widget.jellyfin,
        plex: widget.plex,
        actions: widget.actions,
        favorites: widget.favorites,
        samba: widget.samba ?? SambaTab(actions: widget.actions),
        sambaPlace: widget.samba == null ? savedSambaPlace : null,
        hasGlobalUserAgent: widget.hasGlobalUserAgent,
        onManage: (_) => GoRouter.maybeOf(context)?.go(Section.settings.path),
        requested: widget.tabRequest == null
            ? null
            : switch (widget.initialTab) {
                StreamTab.plex => LibrarySource.plex,
                StreamTab.samba => LibrarySource.samba,
                _ => LibrarySource.jellyfin,
              },
        request: widget.tabRequest,
      );
    }
    final layout = context.layout;
    final selected = _tab;
    _visited.add(selected);
    return LayoutBuilder(
      builder: (context, page) => PageFrame(
        title: widget.title,
        scrollable: false,
        // Libraries are dense: a grid of covers, an album beside it; with
        // room for three columns the page grows further.
        maxWidth:
            page.maxWidth - layout.pagePadding.horizontal >=
                Breakpoints.threeColumns
            ? Breakpoints.full
            : Breakpoints.wide,
        // The tabs scroll themselves, each with the gutter at its sides and
        // under its last item; the header and the tab row share it.
        padding: layout.pagePadding.copyWith(top: 0),
        bottom: StreamTabRow(
          selected: selected,
          onSelect: _select,
          tabs: widget.tabs,
        ),
        body: IndexedStack(
          key: StreamView.tabsKey,
          index: widget.tabs.indexOf(selected),
          sizing: StackFit.expand,
          children: [
            for (final tab in widget.tabs)
              StreamTabScope(
                active: tab == selected,
                child: TickerMode(
                  enabled: tab == selected,
                  child: _visited.contains(tab)
                      ? _body(tab)
                      : const SizedBox.shrink(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The Stream page's tabs: a row of pills, the selected one in the
/// accent, in two groups: the tools that show what the engine does with
/// a stream, then the sources to browse, past a rule. It scrolls sideways
/// when the window is too narrow for all of them, and brings the selected
/// pill into view.
class StreamTabRow extends StatefulWidget {
  const StreamTabRow({
    super.key,
    required this.selected,
    required this.onSelect,
    this.tabs = StreamTab.values,
  });

  /// The tabs, in order.
  final List<StreamTab> tabs;

  final StreamTab selected;
  final ValueChanged<StreamTab> onSelect;

  @override
  State<StreamTabRow> createState() => _StreamTabRowState();
}

class _StreamTabRowState extends State<StreamTabRow> {
  final _keys = {for (final t in StreamTab.values) t: GlobalKey()};

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(StreamTabRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _reveal();
  }

  /// Centres the selected pill in the row (as far as the row scrolls)
  /// after this frame.
  void _reveal({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pill = _keys[widget.selected]!.currentContext;
      if (!mounted || pill == null) return;
      Scrollable.ensureVisible(
        pill,
        alignment: 0.5,
        duration: animate
            ? Tokens.motion(context, Tokens.motionMedium)
            : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Tokens.s4, bottom: Tokens.s8),
      // On a phone the pills run past the edges: the fade says so.
      child: ScrollFade(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, t) in widget.tabs.indexed) ...[
                if (i > 0 && t.isSource && !widget.tabs[i - 1].isSource)
                  const _GroupRule()
                else if (i > 0)
                  const SizedBox(width: Tokens.s8),
                _TabPill(
                  key: _keys[t],
                  label: t.label,
                  selected: t == widget.selected,
                  onTap: () => widget.onSelect(t),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: AnimatedContainer(
              duration: Tokens.motion(context, Tokens.motionMedium),
              curve: Curves.easeOutCubic,
              // At least a control tall; large text grows it.
              constraints: BoxConstraints(minHeight: controlHeightOf(context)),
              padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: selected ? Tokens.accent : Tokens.surface,
                shape: Tokens.pill,
              ),
              child: Text(
                label,
                maxLines: 1,
                style: Tokens.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: selected ? Tokens.onAccent : Tokens.fgDim,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The rule between the tool tabs and the source tabs.
class _GroupRule extends StatelessWidget {
  const _GroupRule();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
    child: SizedBox(
      width: 1,
      height: Tokens.s24,
      child: ColoredBox(color: Tokens.lineRef),
    ),
  );
}
