import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../features/now_playing/widgets/info_sheet.dart';
import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../ui/layout/layout.dart';
import '../ui/theme_host.dart';
import '../ui/tokens.dart';
import 'command_palette.dart';
import 'desktop_shell.dart';
import 'inspector_dock.dart';
import 'ui_memory.dart';
import 'sections.dart';
import 'shell_frame.dart';
import 'phone_more.dart';
import 'snack_clearance.dart';
import 'status_notes.dart';

/// The navigation behaviour of the app around the routed section bodies
/// ([navigationShell]): section switching (also Ctrl+1 to Ctrl+8, which
/// put the focus in the page), the re-tap of the active section, the
/// system back button and Escape, and the root [Scaffold] that hosts
/// SnackBars. The chrome itself is [ShellFrame].
///
/// It owns the app's [CommandRegistry]: the section commands, the theme
/// switch and whatever [commands] adds (the playback commands), bound to
/// their keys and searchable in the command palette (Ctrl+K).
///
/// It needs no player, so tests run it with any [miniPlayer].
class StudioShell extends StatefulWidget {
  const StudioShell({
    super.key,
    required this.navigationShell,
    this.miniPlayer,
    this.commands,
    this.paletteSources,
    this.statusBar,
    this.dock,
    this.sidebarTrailing,
    this.moreNotes,
    this.onStart,
  });

  /// What the phone's More says under a row's title, where the app knows
  /// better than the fixed words (the engine's version and output).
  final SectionTrailing? moreNotes;

  /// Called once the shell is on screen, with the status bar's notes (null
  /// where there is no status bar): what a restart left to say.
  final void Function(BuildContext context, StatusNotes? notes)? onStart;

  /// What each sidebar item shows on its right (the queue's length, a
  /// dot on Effects, the Console's new errors).
  final SectionTrailing? sidebarTrailing;

  final StatefulNavigationShell navigationShell;

  /// Builds the mini-player, shown on every section but Now Playing.
  final MiniPlayerBuilder? miniPlayer;

  /// More commands for the registry, built once the shell is in the tree.
  final List<StudioCommand> Function(BuildContext context)? commands;

  /// What the palette searches beside the commands (the library, the
  /// settings, mpv), built once the shell is in the tree.
  final List<PaletteSource> Function(BuildContext context)? paletteSources;

  /// Builds the status bar of the sidebar layout.
  final WidgetBuilder? statusBar;

  /// Builds the side panel of wide windows, on the shell's controller.
  final Widget Function(BuildContext context, DockController dock)? dock;

  @override
  State<StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<StudioShell> {
  StatefulNavigationShell get _shell => widget.navigationShell;

  /// The section body's focus: a section switch puts the focus here, so
  /// Tab goes on into the page and the page's own keys (Ctrl+F) work.
  final _page = FocusNode(debugLabel: 'section page', skipTraversal: true);

  final _registry = CommandRegistry();
  late final DockController _dock;

  /// The status bar's note, with its Undo.
  final _notes = StatusNotes();

  /// What the Queue page has picked, for the side panel.
  final _queueSelection = QueueSelection();

  /// The next launch opens the panel as this one left it.
  void _keepDock() {
    UiMemory.keep(context, 'dockOpen', _dock.isOpen);
    UiMemory.keep(context, 'dockTab', _dock.tab.name);
    UiMemory.keep(context, 'dockWidth', _dock.width);
  }

  final _removers = <VoidCallback>[];
  bool _extras = false;

  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _dock = DockController(
      open: UiMemory.recall<bool>(context, 'dockOpen') ?? false,
      tab:
          DockTab.values.asNameMap()[UiMemory.recall<String>(
            context,
            'dockTab',
          )] ??
          DockTab.upNext,
      width:
          UiMemory.recall<double>(context, 'dockWidth') ??
          DockController.defaultWidth,
    )..addListener(_keepDock);
    for (final (i, section) in Section.sidebar.indexed) {
      _removers.add(
        _registry.register(
          StudioCommand(
            id: 'section.${section.name}',
            label: 'Go to ${section.title}',
            group: 'Go to',
            icon: section.icon,
            glyph: section.glyph,
            shortcut: i < _digits.length
                ? SingleActivator(_digits[i], control: !_apple, meta: _apple)
                : null,
            keywords: [section.shortLabel],
            run: () => _select(section),
          ),
        ),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_extras) return;
    _extras = true;
    final start = widget.onStart;
    if (start != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) start(context, widget.statusBar == null ? null : _notes);
      });
    }
    if (widget.dock != null) {
      for (final c in [
        StudioCommand(
          id: 'view.dock',
          label: 'Show or hide the side panel',
          group: 'View',
          icon: Icons.view_sidebar_outlined,
          glyph: Glyphs.dock,
          shortcut: SingleActivator(
            LogicalKeyboardKey.keyI,
            control: !_apple,
            meta: _apple,
          ),
          keywords: ['inspector', 'dock', 'panel'],
          run: _dock.toggle,
          isEnabled: () => _dockVisible,
        ),
        for (final t in DockTab.values)
          StudioCommand(
            id: 'view.dock.${t.name}',
            label: 'Side panel: ${t.label}',
            group: 'View',
            icon: switch (t) {
              DockTab.upNext => Icons.queue_music_rounded,
              DockTab.info => Icons.info_outline_rounded,
              DockTab.chapters => Icons.bookmarks_outlined,
            },
            glyph: switch (t) {
              DockTab.upNext => Glyphs.queue,
              DockTab.info => Glyphs.notice,
              DockTab.chapters => Glyphs.chapters,
            },
            keywords: [
              if (t == DockTab.info) 'track info',
              if (t == DockTab.upNext) 'queue',
            ],
            run: () => _dock.show(t),
            isEnabled: () => _dockVisible,
          ),
      ]) {
        _removers.add(_registry.register(c));
      }
    }
    final theme = ThemeController.maybeOf(context);
    if (theme != null) {
      _removers.add(
        _registry.register(
          StudioCommand(
            id: 'app.theme',
            label: 'Switch the theme (system, light, dark)',
            group: 'App',
            icon: Icons.contrast_rounded,
            glyph: Glyphs.themeSystem,
            keywords: ['dark', 'light', 'appearance'],
            run: theme.cycle,
          ),
        ),
      );
    }
    for (final c in widget.commands?.call(context) ?? const <StudioCommand>[]) {
      _removers.add(_registry.register(c));
    }
    for (final source
        in widget.paletteSources?.call(context) ?? const <PaletteSource>[]) {
      _removers.add(_registry.registerSource(source));
    }
  }

  @override
  void dispose() {
    for (final remove in _removers) {
      remove();
    }
    _registry.dispose();
    _dock.dispose();
    _notes.dispose();
    _queueSelection.dispose();
    _page.dispose();
    super.dispose();
  }

  /// Puts the focus in the section once the switch is built: in its
  /// navigator's scope, which gives it back to what had it in that
  /// section, or lets the page's autofocus take it on a first visit (as
  /// Settings' Ctrl+F needs). Never on a control the user did not pick,
  /// which Space would press.
  void _focusPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The top route's scope, under the navigator's own node.
      final scope = _branchNavigator(
        _shell.currentIndex,
      )?.focusNode.children.whereType<FocusScopeNode>().lastOrNull;
      (scope ?? _page).requestFocus();
    });
  }

  @override
  void didUpdateWidget(StudioShell old) {
    super.didUpdateWidget(old);
    // Every way to another section (the sidebar, the keys, the
    // mini-player, Show log, the system back) moves the focus there.
    if (old.navigationShell.currentIndex != _shell.currentIndex) {
      final left = Section.values[old.navigationShell.currentIndex];
      if (left != Section.nowPlaying) _cameFrom = left;
      if (Section.phoneTabs.contains(left)) _lastTab = left;
      _focusPage();
    }
  }

  /// The section the phone's full-screen Now Playing goes back to: the
  /// last other one shown, the first tab at first.
  Section _cameFrom = Section.phoneTabs.first;

  /// The last phone tab shown: Back on a More section goes there.
  Section _lastTab = Section.phoneTabs.first;

  /// Whether the side panel can show in this window.
  bool get _dockVisible => ShellFrame.dockFits(context);

  bool get _phone => context.layout.navigation == ShellNavigation.bottomBar;

  /// Closes the phone's More, for Back and Escape.
  final _more = PhoneMoreHandle();

  void _closeNowPlaying() => _shell.goBranch(_cameFrom.index);

  /// Escape closes the open section's detail when nothing below took it.
  /// (Ctrl+1 to Ctrl+8, Cmd on Apple platforms, are section commands.)
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape &&
        !keys.isControlPressed &&
        !keys.isMetaPressed &&
        !keys.isAltPressed &&
        !keys.isShiftPressed) {
      if (_more.close()) return KeyEventResult.handled;
      // Only when there is something to close: the rest (a tooltip) is
      // left to the app.
      final nav = _branchNavigator(_shell.currentIndex);
      if (nav == null || !nav.canPop()) return KeyEventResult.ignored;
      nav.maybePop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
  ];

  Section get _section => Section.values[_shell.currentIndex];

  NavigatorState? _branchNavigator(int index) =>
      _shell.route.branches[index].navigatorKey.currentState;

  Future<void> _select(Section section) async {
    if (section.index == _shell.currentIndex) {
      // Re-tapping the active section acts as Back within it: it closes the
      // branch's pushed detail (a route, or a TwoPane detail) if any, else
      // resets the branch to its first location.
      final nav = _branchNavigator(section.index);
      if (nav != null && await nav.maybePop()) return;
      _shell.goBranch(section.index, initialLocation: true);
      return;
    }
    _shell.goBranch(section.index);
  }

  /// The system back (Android back button, the predictive back gesture):
  /// close a menu or popover, else close the section's detail, else go
  /// back to Now Playing, else let the system leave the app.
  Future<bool> _onBack() async {
    final root = Navigator.maybeOf(context, rootNavigator: true);
    if (root != null && root.canPop()) {
      await root.maybePop();
      return true;
    }
    // The phone's More lies over the page: it closes first.
    if (_more.close()) return true;
    final branch = _branchNavigator(_shell.currentIndex);
    if (branch != null && await branch.maybePop()) return true;
    // On a phone Now Playing is a screen over the tabs: back closes it,
    // and back on a tab leaves the app.
    if (_phone) {
      if (Section.phoneMore.contains(_section)) {
        _shell.goBranch(_lastTab.index);
        return true;
      }
      if (_section != Section.nowPlaying) return false;
      _closeNowPlaying();
      return true;
    }
    if (_section != Section.nowPlaying) {
      _shell.goBranch(Section.nowPlaying.index);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final section = _section;
    final mini = widget.miniPlayer;
    // Android's predictive back only reaches the app when the framework
    // has told the system it handles back; otherwise the system closes the
    // app at once. Off Now Playing the shell always handles it (back goes to
    // Now Playing), so this scope blocks the pop there, which is what reports
    // it. Menus and pushed details report themselves.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: PopScope(
        canPop: _phone
            ? Section.phoneTabs.contains(section)
            : section == Section.nowPlaying,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onBack();
        },
        child: BackButtonListener(
          onBackButtonPressed: _onBack,
          // A root Scaffold gives ScaffoldMessenger a surface to host SnackBars
          // on (the shells themselves are custom, not Scaffolds). The shells
          // handle the soft keyboard themselves, so it must not resize. The
          // clearance host floats the SnackBars above the shell chrome.
          child: Actions(
            actions: {
              ShowTrackInfoIntent: _ShowTrackInfo(
                () => widget.dock != null && _dockVisible,
                () => _dock.show(DockTab.info),
              ),
            },
            child: StatusNotesScope(
              notes: widget.statusBar == null ? null : _notes,
              child: QueueSelectionScope(
                selection: widget.dock == null ? null : _queueSelection,
                child: StatusNoteShortcuts(
                  notes: _notes,
                  child: DockScope(
                    controller: widget.dock == null ? null : _dock,
                    child: CommandScope(
                      registry: _registry,
                      child: CommandShortcuts(
                        registry: _registry,
                        child: CommandPaletteHost(
                          registry: _registry,
                          child: SnackClearanceHost(
                            child: Scaffold(
                              backgroundColor: Tokens.bg,
                              resizeToAvoidBottomInset: false,
                              body: ShellFrame(
                                section: section,
                                onSelect: _select,
                                body: Focus(focusNode: _page, child: _shell),
                                // Now Playing shows the full transport on phones and
                                // tablets; on a desktop the bar stays, invariant.
                                miniPlayer:
                                    section == Section.nowPlaying &&
                                        context.layout.navigation !=
                                            ShellNavigation.sidebar
                                    ? null
                                    : mini,
                                statusBar: widget.statusBar,
                                onCloseNowPlaying: _closeNowPlaying,
                                sidebarTrailing: widget.sidebarTrailing,
                                moreNotes: widget.moreNotes,
                                more: _more,
                                dock: widget.dock == null
                                    ? null
                                    : (context) => widget.dock!(context, _dock),
                              ),
                            ),
                          ),
                        ),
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

/// Shows the track report in the side panel, when it can show.
class _ShowTrackInfo extends Action<ShowTrackInfoIntent> {
  _ShowTrackInfo(this._can, this._show);

  final bool Function() _can;
  final VoidCallback _show;

  @override
  bool isEnabled(ShowTrackInfoIntent intent) => _can();

  @override
  Object? invoke(ShowTrackInfoIntent intent) {
    _show();
    return true;
  }
}
