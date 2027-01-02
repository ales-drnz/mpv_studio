import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../ui/commands.dart';
import '../ui/glyphs.dart';
import '../util/apple_platform.dart';
import 'dock_controller.dart';
import 'sections.dart';

const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
];

/// A command to go to each section of the sidebar, on Ctrl+1 to Ctrl+7
/// (Cmd on Apple platforms) in its order.
List<StudioCommand> sectionCommands(ValueChanged<Section> select) => [
  for (final (i, section) in Section.sidebar.indexed)
    StudioCommand(
      id: 'section.${section.name}',
      label: 'Go to ${section.title}',
      group: 'Go to',
      icon: section.icon,
      glyph: section.glyph,
      shortcut: i < _digits.length
          ? SingleActivator(_digits[i], control: !onApple, meta: onApple)
          : null,
      keywords: [section.shortLabel],
      run: () => select(section),
    ),
];

/// The side panel's commands: shown or hidden, and one for each tab.
/// [visible] says whether the window has room for it.
List<StudioCommand> dockCommands(
  DockController dock, {
  required bool Function() visible,
}) => [
  StudioCommand(
    id: 'view.dock',
    label: 'Show or hide the side panel',
    group: 'View',
    icon: Icons.view_sidebar_outlined,
    glyph: Glyphs.dock,
    shortcut: SingleActivator(
      LogicalKeyboardKey.keyI,
      control: !onApple,
      meta: onApple,
    ),
    keywords: ['inspector', 'dock', 'panel'],
    run: dock.toggle,
    isEnabled: visible,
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
      run: () => dock.show(t),
      isEnabled: visible,
    ),
];

/// The command that goes to the next theme.
StudioCommand themeCommand(VoidCallback cycle) => StudioCommand(
  id: 'app.theme',
  label: 'Switch the theme (system, light, dark)',
  group: 'App',
  icon: Icons.contrast_rounded,
  glyph: Glyphs.themeSystem,
  keywords: ['dark', 'light', 'appearance'],
  run: cycle,
);
