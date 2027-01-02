import 'package:material_ui/material_ui.dart';

import '../studio/app_info.dart';
import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../ui/tokens.dart';
import '../ui/widgets/focus_ring.dart';
import 'command_palette_host.dart';
import 'desktop_shell.dart';
import 'nav_parts.dart';
import 'sections.dart';
import 'shell_tool_button.dart';

/// The sidebar: the app's name, the search field, the sections in their
/// groups, and Settings with the collapse button at the foot.
class Sidebar extends StatelessWidget {
  final Section section;
  final ValueChanged<Section> onSelect;
  final bool collapsed;

  /// Lays the items out for the collapsed width; see
  /// [DesktopShell].
  final bool narrow;
  final VoidCallback onWidthSettled;
  final VoidCallback onToggle;
  final SectionTrailing? trailing;

  const Sidebar({
    super.key,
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
            // While the palette shows it grows out of here: lit.
            color: showing ? Tokens.selected : Tokens.surface3,
            shape: Tokens.pill,
            child: InkWell(
              onTap: open,
              customBorder: Tokens.pill,
              child: SizedBox(
                height: Tokens.controlH,
                child: Padding(
                  padding: const EdgeInsets.only(left: 14, right: 11),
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
