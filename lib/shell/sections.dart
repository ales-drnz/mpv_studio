import 'package:flutter/material.dart';

/// Top-level navigable sections. The desktop sidebar lists them all; the
/// mobile tab bar shows the [tab] ones and keeps the rest in its More
/// menu. Only the shell chrome differs.
enum Section {
  nowPlaying(
    'Now Playing',
    'Now Playing',
    Icons.play_circle_outline_rounded,
    '/',
    tab: true,
  ),
  queue('Queue', 'Queue', Icons.queue_music_rounded, '/queue', tab: true),
  stream(
    'Library',
    'Library',
    Icons.library_music_outlined,
    '/stream',
    tab: true,
  ),
  effects(
    'Effects',
    'Effects',
    Icons.graphic_eq_rounded,
    '/effects',
    tab: true,
  ),
  engine('Engine', 'Engine', Icons.monitor_heart_outlined, '/engine'),
  settings('Settings', 'Settings', Icons.tune_rounded, '/settings'),
  console('Console', 'Console', Icons.terminal_rounded, '/console'),
  lab('Lab', 'Lab', Icons.science_outlined, '/lab');

  const Section(
    this.title,
    this.shortLabel,
    this.icon,
    this.path, {
    this.tab = false,
  });

  /// Full title used in the desktop sidebar and page headers.
  final String title;

  /// Compact label used under mobile tab-bar icons and in the More menu.
  final String shortLabel;

  final IconData icon;

  /// The filled form of [icon], shown while the section is selected.
  IconData get activeIcon => switch (this) {
    nowPlaying => Icons.play_circle_rounded,
    engine => Icons.monitor_heart_rounded,
    _ => icon,
  };

  /// Route location for this section's branch in the app [GoRouter]. The
  /// enum's declaration order also fixes each branch's index, so it must
  /// match the router's branch order.
  final String path;

  /// Whether the section has its own tab on mobile; the others live in
  /// the More menu.
  final bool tab;

  /// Where the sidebar lists the section: what is played, how it is
  /// processed, the tools to look inside, and Settings at the foot.
  NavGroup get navGroup => switch (this) {
    nowPlaying || queue || stream => NavGroup.listen,
    effects => NavGroup.process,
    engine || console || lab => NavGroup.tools,
    settings => NavGroup.system,
  };

  /// The sections of [group], in order.
  static List<Section> inGroup(NavGroup group) => [
    for (final s in values)
      if (s.navGroup == group) s,
  ];

  /// The tabs of a phone: Now Playing is not one, it opens full screen
  /// from the mini-player.
  static const List<Section> phoneTabs = [stream, queue, effects];

  /// The sections of a phone's More page.
  static const List<Section> phoneMore = [engine, settings, console, lab];

  /// The sections with a tab in the rail of a low window, in order.
  static List<Section> get tabs => [
    for (final s in values)
      if (s.tab) s,
  ];

  /// The sections in the mobile More menu, in order.
  static List<Section> get more => [
    for (final s in values)
      if (!s.tab) s,
  ];
}

/// The groups of the sidebar; [system] (Settings) sits at its foot.
enum NavGroup {
  listen('Listen'),
  process('Process'),
  tools('Tools'),
  system('System');

  const NavGroup(this.label);

  final String label;
}
