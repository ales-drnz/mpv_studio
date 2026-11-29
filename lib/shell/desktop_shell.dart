import 'package:flutter/material.dart';

import '../ui/commands.dart';
import '../ui/layout/transport_presence.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/resize_handle.dart';
import 'command_palette.dart';
import 'nav_parts.dart';
import 'shell_tools.dart';
import 'sections.dart';
import 'snack_clearance.dart';
import 'ui_memory.dart';

/// The sidebar chrome (expanded windows and up): a tonal sidebar on the
/// left, the section body in a rounded [StagePanel] beside it, and the
/// [miniPlayer], when given, along the bottom under both. There is no
/// drag handle: the sidebar has two widths, full (the search field, the
/// sections grouped under Listen, Process and Tools, Settings at the foot)
/// and collapsed (icons in pill indicators), toggled by the round button
/// at its foot. The theme switch and the shortcut list are commands of
/// the palette. The safe area is applied here; the soft keyboard lifts
/// the whole shell.
class DesktopShell extends StatefulWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  final Widget body;
  final Widget? miniPlayer;

  /// Along the whole foot of the window, under the sidebar too.
  final Widget? statusBar;

  /// The side panel, to the right of the page and above the transport
  /// bar, [dockWidth] wide; its seam drags through [onDockResize].
  final Widget? dock;
  final double dockWidth;
  final ValueChanged<double>? onDockResize;

  const DesktopShell({
    super.key,
    required this.section,
    required this.onSelect,
    required this.body,
    this.miniPlayer,
    this.statusBar,
    this.dock,
    this.dockWidth = 0,
    this.onDockResize,
  });

  /// The sidebar width when open and when collapsed.
  static const double openWidth = 232;
  static const double collapsedWidth = 88;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  /// The grab width of the seam between the page and the side panel.
  static const double _seam = 9;

  /// As the user left it.
  late bool _collapsed =
      UiMemory.recall<bool>(context, 'sidebarCollapsed') ?? false;

  /// Whether the items are laid out narrow. Opening, they stay narrow
  /// until the sidebar has its width, so they never overflow on the way.
  late bool _narrow = _collapsed;

  void _toggle() {
    setState(() {
      _collapsed = !_collapsed;
      if (_collapsed) _narrow = true;
    });
    UiMemory.keep(context, 'sidebarCollapsed', _collapsed);
  }

  @override
  Widget build(BuildContext context) {
    final mini = widget.miniPlayer;
    final status = widget.statusBar;
    // The sidebar covers the left inset, so the stage must not see it;
    // the panel clips the stage, so a full-bleed painter never bleeds over
    // the sidebar.
    final dock = widget.dock;
    Widget stage = withoutLeftInset(
      SafeArea(
        bottom: mini == null && status == null,
        child: StagePanel(
          child: TransportPresence(barShown: mini != null, child: widget.body),
        ),
      ),
    );
    if (dock != null) {
      final width = widget.dockWidth;
      stage = Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: stage),
              SizedBox(
                width: width + Tokens.s8,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    Tokens.s8,
                    Tokens.s8,
                    Tokens.s8,
                  ),
                  child: dock,
                ),
              ),
            ],
          ),
          // The grip sits in the gap between the page and the panel.
          Positioned(
            top: 0,
            bottom: 0,
            right: width + Tokens.s8 + Tokens.s4 - _seam / 2,
            width: _seam,
            child: ResizeHandle(
              axis: Axis.vertical,
              hitThickness: _seam,
              label: 'Side panel width',
              onDelta: (d) => widget.onDockResize?.call(-d),
            ),
          ),
        ],
      );
    }
    // The chrome is the tonal container; the stage panel and the cards
    // in it sit one and two steps away from it. The mini-player sits
    // under the stage, beside the sidebar, as it does beside the rail.
    return ColoredBox(
      color: Tokens.surface2,
      child: liftAboveKeyboard(
        context,
        _withStatus(
          status,
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Toasts float over the stage, beside the sidebar.
              SnackObstacle(
                edge: SnackEdge.left,
                child: _Sidebar(
                  section: widget.section,
                  onSelect: widget.onSelect,
                  collapsed: _collapsed,
                  narrow: _narrow,
                  onWidthSettled: () {
                    if (!_collapsed && _narrow) setState(() => _narrow = false);
                  },
                  onToggle: _toggle,
                ),
              ),
              Expanded(
                child: mini == null
                    ? stage
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: stage),
                          // Toasts float above the mini-player.
                          SnackObstacle(
                            edge: SnackEdge.bottom,
                            child: withoutLeftInset(
                              SafeArea(
                                top: false,
                                bottom: status == null,
                                child: mini,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [content] above the status bar, when there is one.
  Widget _withStatus(Widget? status, Widget content) => status == null
      ? content
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: content),
            SnackObstacle(
              edge: SnackEdge.bottom,
              child: SafeArea(top: false, child: status),
            ),
          ],
        );
}

class _Sidebar extends StatelessWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  final bool collapsed;

  /// Lays the items out for the collapsed width; see
  /// `_DesktopShellState._narrow`.
  final bool narrow;
  final VoidCallback onWidthSettled;
  final VoidCallback onToggle;

  const _Sidebar({
    required this.section,
    required this.onSelect,
    required this.collapsed,
    required this.narrow,
    required this.onWidthSettled,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final layout = narrow ? NavItemLayout.iconOnly : NavItemLayout.inline;
    Widget item(Section s) => Padding(
      padding: const EdgeInsets.only(bottom: Tokens.s4),
      child: SectionDestination(
        section: s,
        active: s == section,
        onTap: () => onSelect(s),
        layout: layout,
        short: false,
      ),
    );
    final toggle = ShellToolButton(
      icon: collapsed
          ? Icons.keyboard_double_arrow_right_rounded
          : Icons.keyboard_double_arrow_left_rounded,
      label: collapsed ? 'Expand the sidebar' : 'Collapse the sidebar',
      onTap: onToggle,
      expanded: false,
    );
    final header = narrow
        ? const Center(child: StudioMark(size: 32))
        : Row(
            children: [
              const StudioMark(size: 32),
              const SizedBox(width: Tokens.s12),
              Expanded(
                child: Text(
                  'MPV Studio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // The sidebar is fixed in width: the name grows up to
                  // 1.3 times, so it stays whole.
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: Tokens.heading.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          );
    return AnimatedContainer(
      duration: Tokens.motion(context, Tokens.motionLong),
      curve: Curves.easeOutCubic,
      onEnd: onWidthSettled,
      // Grows by the left safe-area inset, as the rail does, so the items
      // keep their full width beside a notch.
      width:
          (collapsed ? DesktopShell.collapsedWidth : DesktopShell.openWidth) +
          MediaQuery.paddingOf(context).left,
      child: SafeArea(
        right: false,
        child: Padding(
          // Symmetric: 16 on every side of the sidebar column.
          padding: const EdgeInsets.all(Tokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: narrow ? 0 : Tokens.s4,
                  bottom: Tokens.s8,
                ),
                child: header,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: Tokens.s8),
                child: PaletteSearchField(iconOnly: narrow),
              ),
              // Settings sits at the foot while there is room, and scrolls
              // with the rest when there is not.
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, group) in const [
                            NavGroup.listen,
                            NavGroup.process,
                            NavGroup.tools,
                          ].indexed) ...[
                            if (!narrow)
                              NavGroupLabel(group.label)
                            else if (i > 0)
                              const NavGroupGap()
                            else
                              const SizedBox(height: Tokens.s8),
                            for (final s in Section.inGroup(group)) item(s),
                          ],
                        ],
                      ),
                    ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: Tokens.s16),
                          for (final s in Section.inGroup(NavGroup.system))
                            item(s),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _ToolRow(collapsed: narrow, toggle: toggle),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sidebar toggle, the theme switch and the shortcut list as round
/// tonal buttons at the foot of the sidebar: a row when open, a column
/// when collapsed.
class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.collapsed, required this.toggle});

  final bool collapsed;
  final Widget toggle;

  @override
  Widget build(BuildContext context) {
    final tools = [toggle];
    return collapsed
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final t in tools)
                Padding(
                  padding: const EdgeInsets.only(top: Tokens.s8),
                  child: t,
                ),
            ],
          )
        : Row(
            children: [
              for (final t in tools) ...[t, const SizedBox(width: Tokens.s8)],
            ],
          );
  }
}

/// The sidebar's way into the command palette: a search field that opens
/// it (it is not a field itself: typing happens in the palette), with the
/// palette's shortcut on its right; a round search button when the
/// sidebar is collapsed.
class PaletteSearchField extends StatelessWidget {
  const PaletteSearchField({super.key, this.iconOnly = false});

  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final registry = CommandScope.maybeOf(context);
    void open() => registry?.invoke(paletteCommandId);
    final keys = shortcutLabel(paletteShortcut);
    if (iconOnly) {
      return Center(
        child: ShellToolButton(
          icon: Icons.search_rounded,
          label: 'Search or run a command ($keys)',
          onTap: open,
          expanded: false,
        ),
      );
    }
    return Semantics(
      button: true,
      label: 'Search or run a command',
      hint: keys,
      excludeSemantics: true,
      onTap: open,
      child: FocusRing(
        child: Material(
          color: Tokens.surface3,
          shape: Tokens.pill,
          child: InkWell(
            onTap: open,
            customBorder: Tokens.pill,
            child: SizedBox(
              height: Tokens.controlH,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Tokens.s12),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: Tokens.iconMd,
                      color: Tokens.fgFaint,
                    ),
                    const SizedBox(width: Tokens.s8),
                    Expanded(
                      child: Text(
                        'Search…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.body.copyWith(color: Tokens.fgFaint),
                      ),
                    ),
                    KeyCap(keys),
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
