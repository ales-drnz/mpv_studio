import 'package:flutter/material.dart';

import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../ui/layout/transport_presence.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import '../ui/widgets/resize_handle.dart';
import '../studio/app_info.dart';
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
    this.trailing,
  });

  /// What each sidebar item shows on its right (counts, dots, badges).
  final SectionTrailing? trailing;

  /// The sidebar width when open and when collapsed.
  static const double openWidth = 232;
  static const double collapsedWidth = 64;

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
          bottom: mini == null ? Tokens.s8 : 0,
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
                  padding: EdgeInsets.fromLTRB(
                    0,
                    Tokens.s8,
                    Tokens.s8,
                    mini == null ? Tokens.s8 : 0,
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
              quiet: true,
              onDelta: (d) => widget.onDockResize?.call(-d),
            ),
          ),
        ],
      );
    }
    // The chrome is the tonal container; the stage panel and the cards
    // in it sit one and two steps away from it. The transport bar runs
    // along the whole window under the sidebar and the stage, as the
    // board draws it.
    final top = Row(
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
            trailing: widget.trailing,
          ),
        ),
        Expanded(child: stage),
      ],
    );
    return ColoredBox(
      color: Tokens.surface2,
      child: liftAboveKeyboard(
        context,
        _withStatus(
          status,
          mini == null
              ? top
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: top),
                    // Toasts float above the transport bar.
                    SnackObstacle(
                      edge: SnackEdge.bottom,
                      child: SafeArea(
                        top: false,
                        bottom: status == null,
                        child: mini,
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
  final SectionTrailing? trailing;

  const _Sidebar({
    required this.section,
    required this.onSelect,
    required this.collapsed,
    required this.narrow,
    required this.onWidthSettled,
    required this.onToggle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    // Items 4 apart: a selected one never touches a hovered neighbour.
    Widget item(Section s) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SidebarItem(
        section: s,
        active: s == section,
        narrow: narrow,
        onTap: () => onSelect(s),
        trailing: narrow ? null : trailing?.call(context, s),
      ),
    );
    final brand = narrow
        ? const Center(child: StudioMark(size: 32))
        : Row(
            children: [
              const StudioMark(size: 32),
              const SizedBox(width: 10),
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
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
              // The whole version, every figure.
              Text(
                appVersion,
                style: Tokens.numeric.copyWith(
                  fontSize: 11,
                  color: Tokens.fgFaint,
                ),
              ),
            ],
          );
    final toggle = ShellToolButton(
      glyph: collapsed ? Glyphs.collapseRight : Glyphs.collapse,
      icon: collapsed
          ? Icons.keyboard_double_arrow_right_rounded
          : Icons.keyboard_double_arrow_left_rounded,
      label: collapsed ? 'Expand the sidebar' : 'Collapse the sidebar',
      onTap: onToggle,
      expanded: false,
      size: 32,
      tonal: false,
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
        // The right 12 goes inside the scroll view, where its bar runs on
        // a low window; the brand and the search keep it.
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Tokens.s12,
            Tokens.s12,
            0,
            Tokens.s12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: narrow ? 0 : Tokens.s8,
                    right: (narrow ? 0 : 10) + Tokens.scrollGutter,
                  ),
                  child: brand,
                ),
              ),
              // The board's sidebar is a column 2 apart: the brand's 6
              // and the search field's 8 below them each gain those 2.
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(
                  right: Tokens.scrollGutter,
                  bottom: 10,
                ),
                child: PaletteSearchField(iconOnly: narrow),
              ),
              // Settings sits at the foot while there is room, and scrolls
              // with the rest when there is not.
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.only(
                        right: Tokens.scrollGutter,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final group in const [
                              NavGroup.listen,
                              NavGroup.process,
                              NavGroup.tools,
                            ]) ...[
                              // The first group goes without a label.
                              if (group == NavGroup.listen)
                                const SizedBox.shrink()
                              else if (narrow)
                                const NavGroupGap()
                              else
                                SidebarGroupLabel(group.label),
                              for (final s in Section.inGroup(group)) item(s),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.only(
                        right: Tokens.scrollGutter,
                      ),
                      sliver: SliverFillRemaining(
                        hasScrollBody: false,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: Tokens.s16),
                            if (narrow) ...[
                              item(Section.settings),
                              const SizedBox(height: Tokens.s4),
                              Center(child: toggle),
                            ] else
                              Row(
                                children: [
                                  Expanded(child: item(Section.settings)),
                                  const SizedBox(width: Tokens.s4),
                                  toggle,
                                ],
                              ),
                          ],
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
}

/// What a sidebar item shows on its right (a count, a dot, a badge), or
/// null for nothing.
typedef SectionTrailing =
    Widget? Function(BuildContext context, Section section);

/// A group heading of the sidebar: 11.5 semibold in the faint tone.
class SidebarGroupLabel extends StatelessWidget {
  const SidebarGroupLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: Tokens.label.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Tokens.fgFaint,
        ),
      ),
    ),
  );
}

/// One section of the sidebar: a 40 high pill with its icon and name, in
/// the accent when it is the open one, and [trailing] on its right.
/// Collapsed, a 40 circle with the icon and the name as its tooltip.
class SidebarItem extends StatelessWidget {
  const SidebarItem({
    super.key,
    required this.section,
    required this.active,
    required this.onTap,
    this.narrow = false,
    this.trailing,
  });

  final Section section;
  final bool active;
  final bool narrow;
  final VoidCallback onTap;
  final Widget? trailing;

  static const double height = 40;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Tokens.onAccent : Tokens.fgDim;
    final icon = GlyphIcon(section.glyph, size: 20, color: fg);
    final shape = narrow ? const CircleBorder() : Tokens.pill;
    Widget body = narrow
        ? SizedBox.square(
            dimension: height,
            child: Center(child: icon),
          )
        : SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: Tokens.s12),
                  Expanded(
                    child: Text(
                      section.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        color: fg,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (trailing != null)
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        color: active
                            ? Tokens.onAccent.withValues(alpha: 0.7)
                            : null,
                      ),
                      child: trailing!,
                    ),
                ],
              ),
            ),
          );
    body = Material(
      color: active ? Tokens.accent : Colors.transparent,
      shape: shape,
      child: InkWell(onTap: onTap, customBorder: shape, child: body),
    );
    if (narrow) {
      body = Center(
        child: Tooltip(message: section.title, child: body),
      );
    }
    return Semantics(
      button: true,
      selected: active,
      label: section.title,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(shape: shape, child: body),
    );
  }
}

/// The count of a sidebar item (the queue's length): mono, faint.
class SidebarCount extends StatelessWidget {
  const SidebarCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    '$count',
    style: Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgFaint),
  );
}

/// The dot of a sidebar item that is changed from its default (Effects
/// with stages on): amber, 6 wide.
class SidebarDot extends StatelessWidget {
  const SidebarDot({super.key, this.tooltip});

  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip ?? '',
    child: Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
    ),
  );
}

/// The badge of a sidebar item that has news (new errors in the Console):
/// an amber pill with the number.
class SidebarBadge extends StatelessWidget {
  const SidebarBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final large = LargeBadges.of(context);
    return Container(
      constraints: BoxConstraints(minWidth: large ? 22 : 20),
      height: large ? 22 : 18,
      padding: EdgeInsets.symmetric(horizontal: large ? 8 : 6),
      decoration: ShapeDecoration(color: Tokens.amber, shape: Tokens.pill),
      alignment: Alignment.center,
      child: Text(
        '$count',
        style: Tokens.numeric.copyWith(
          fontSize: large ? 12 : 11,
          fontWeight: FontWeight.w600,
          color: Palette.logoGraphite,
        ),
      ),
    );
  }
}

/// Draws the [SidebarBadge]s under it at the phone's More size: 22 high,
/// 12 figures.
class LargeBadges extends InheritedWidget {
  const LargeBadges({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LargeBadges>() != null;

  @override
  bool updateShouldNotify(LargeBadges old) => false;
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
    return ValueListenableBuilder<bool>(
      valueListenable: CommandPaletteHost.showing,
      builder: (context, showing, _) => Semantics(
        button: true,
        label: 'Search or run a command',
        hint: keys,
        excludeSemantics: true,
        onTap: open,
        child: FocusRing(
          child: Material(
            key: CommandPaletteHost.anchor,
            color: Tokens.surface3,
            // While the palette shows it grows out of here: outlined.
            shape: showing
                ? StadiumBorder(
                    side: BorderSide(color: Tokens.accent, width: 2),
                  )
                : Tokens.pill,
            child: InkWell(
              onTap: open,
              customBorder: Tokens.pill,
              child: SizedBox(
                height: Tokens.controlH,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      GlyphIcon(
                        Glyphs.search,
                        size: 18,
                        color: showing ? Tokens.fg : Tokens.fgFaint,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Search or run…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 13.5,
                            color: showing ? Tokens.fg : Tokens.fgFaint,
                          ),
                        ),
                      ),
                      KeyCap(keys.replaceAll('+', ' ')),
                    ],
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
