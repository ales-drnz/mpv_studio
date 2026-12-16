import 'package:flutter/material.dart';

import '../studio/app_info.dart';
import '../ui/glyphs.dart';
import '../ui/layout/layout.dart';
import '../ui/theme_host.dart';
import '../ui/tokens.dart';
import '../ui/widgets/button_group.dart';
import '../ui/widgets/focus_ring.dart';
import 'desktop_shell.dart' show SectionTrailing, LargeBadges;
import 'sections.dart';
import '../ui/widgets/meta_line.dart';

/// Opens the phone's More in place, from a page under the shell (the
/// Settings list's way back there).
class PhoneMoreScope extends InheritedWidget {
  const PhoneMoreScope({super.key, required this.open, required super.child});

  final VoidCallback open;

  static VoidCallback? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PhoneMoreScope>()?.open;

  @override
  bool updateShouldNotify(PhoneMoreScope old) => false;
}

/// Lets the shell above close the phone's More before anything else
/// takes Back or Escape: More lies over a page that would otherwise
/// close its own detail, hidden, or leave for another tab.
class PhoneMoreHandle {
  /// Set by the phone's shell while it shows.
  bool Function()? closer;

  /// Closes More when it is open; whether it was.
  bool close() => closer?.call() ?? false;
}

/// The phone's More as the design board draws it: a destination of the
/// tab bar, in place over the section (the bar and the mini-player stay),
/// never a sheet. Its big title; the tools (Engine, Console with its
/// errors, Lab) and Settings in rounded groups, each with what it holds;
/// the theme as a connected group; the versions and the licenses.
class PhoneMore extends StatelessWidget {
  const PhoneMore({
    super.key,
    required this.current,
    required this.onSelect,
    this.notes,
    this.trailing,
  });

  /// The section on show, marked when it is one of More's.
  final Section current;

  /// Opens a section.
  final ValueChanged<Section> onSelect;

  /// What a row says under its title, where the app knows better (the
  /// engine's version, output and filters).
  final SectionTrailing? notes;

  /// What a row shows before its arrow (the Console's new errors).
  final SectionTrailing? trailing;

  /// What each section holds, where [notes] gives nothing.
  static String noteOf(Section s) => switch (s) {
    Section.engine => 'Signal path, buffers, versions',
    Section.console => 'Log and mpv commands',
    Section.lab => 'Test streams, chapters, resolver, live PCM',
    Section.settings => 'Playback, sources, appearance, advanced',
    _ => s.title,
  };

  @override
  Widget build(BuildContext context) {
    final tools = [
      for (final s in Section.phoneMore)
        if (s != Section.settings) s,
    ];
    final theme = ThemeController.maybeOf(context);
    Widget row(Section s, {bool first = true, bool last = true}) => _MoreRow(
      section: s,
      first: first,
      last: last,
      current: s == current,
      note: notes?.call(context, s),
      trailing: trailing?.call(context, s),
      onTap: () => onSelect(s),
    );
    return ListView(
      padding: PageEnd.padding(context),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
          child: Semantics(
            header: true,
            child: Text(
              'More',
              style: Tokens.heading.copyWith(
                fontSize: 32,
                // The board's line, not the heading's.
                height: 1.4,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ),
        const _Heading('Tools'),
        _Group(
          children: [
            for (final (i, s) in tools.indexed)
              row(s, first: i == 0, last: i == tools.length - 1),
          ],
        ),
        if (Section.phoneMore.contains(Section.settings))
          _Group(children: [row(Section.settings)]),
        if (theme != null) ...[
          const _Heading('Appearance'),
          _Group(children: [_ThemeControl(theme: theme)]),
        ],
        const _About(),
      ],
    );
  }
}

/// A group's label: 12.5 semibold in the faint tone.
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(28, 4, 28, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Tokens.label.copyWith(
          fontSize: 12.5,
          height: 1.17,
          fontWeight: FontWeight.w600,
          color: Tokens.fgFaint,
        ),
      ),
    ),
  );
}

/// Rows on a card with 24 corners, a hairline between them.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Material(
      // On the chrome: the card tone, which in light is not the white.
      color: Tokens.cardOnChrome,
      shape: Tokens.shape(24),
      clipBehavior: Clip.antiAlias,
      // The rows to the card's edges: a row's fill on hover or press is
      // the card's own shape at the ends, no band of card around it.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) Container(height: 1, color: Tokens.line),
            c,
          ],
        ],
      ),
    ),
  );
}

/// A section's row: its icon on a tonal square, its title over what it
/// holds, the [trailing] and an arrow.
class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.section,
    required this.current,
    required this.onTap,
    required this.first,
    required this.last,
    this.note,
    this.trailing,
  });

  final Section section;
  final bool current;

  /// The row's ink takes the card's corners at its ends.
  final bool first, last;
  final VoidCallback onTap;
  final Widget? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final noteStyle = Tokens.body.copyWith(fontSize: 12.5, color: Tokens.fgDim);
    // The card's corners at the ends, square between rows (the hairline
    // parts them).
    final shape = stackedSegmentShape(
      top: first ? 24 : 0,
      bottom: last ? 24 : 0,
    );
    return Semantics(
      button: true,
      selected: current,
      child: FocusRing(
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Container(
            // The 4 the card no longer pads with, in the row.
            padding: EdgeInsets.only(top: first ? 4 : 0, bottom: last ? 4 : 0),
            height: 68 + (first ? 4 : 0) + (last ? 4 : 0),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 16,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: ShapeDecoration(
                      color: current ? Tokens.accent : Tokens.tonal,
                      shape: Tokens.shape(14),
                    ),
                    child: Center(
                      child: GlyphIcon(
                        section.glyph,
                        size: 20,
                        color: current ? Tokens.onAccent : Tokens.onTonal,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          section.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Tokens.fg,
                          ),
                        ),
                        DefaultTextStyle(
                          style: noteStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child:
                              note ??
                              Text(
                                PhoneMore.noteOf(section),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: noteStyle,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (trailing case final t?) LargeBadges(child: t),
                  GlyphIcon(
                    Glyphs.chevronRight,
                    size: 20,
                    color: Tokens.fgFaint,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The theme as a connected group of three, 40 high: System, Light and
/// Dark, the chosen one a pill in the accent.
class _ThemeControl extends StatelessWidget {
  const _ThemeControl({required this.theme});

  final ThemeController theme;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Theme',
            style: Tokens.body.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Tokens.fg,
            ),
          ),
        ),
        ListenableBuilder(
          listenable: theme,
          builder: (context, _) => Row(
            spacing: 2,
            children: [
              for (final (i, (mode, glyph, label)) in const [
                (ThemeMode.system, Glyphs.themeSystem, 'System'),
                (ThemeMode.light, Glyphs.sun, 'Light'),
                (ThemeMode.dark, Glyphs.moon, 'Dark'),
              ].indexed)
                _Segment(
                  glyph: glyph,
                  label: label,
                  selected: theme.mode == mode,
                  first: i == 0,
                  last: i == 2,
                  onTap: () => theme.mode = mode,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.glyph,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final Glyph glyph;
  final String label;
  final bool selected;
  final bool first, last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = selected
        ? Tokens.pill
        : connectedSegmentShape(first: first, last: last, outer: 20, inner: 6);
    final ink = selected ? Tokens.onAccent : Tokens.onTonal;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Theme: $label',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: selected ? Tokens.accent : Tokens.tonal,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: SizedBox(
                height: 40,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    GlyphIcon(glyph, size: 16, color: ink),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.body.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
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

/// The versions in mono, the licenses at the end.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      color: Tokens.fgFaint,
    );
    void open() => showLicensePage(
      context: context,
      applicationName: appName,
      applicationVersion: appVersion,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 20, 0),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: MetaLine(
              ['$appName $appVersion', 'mpv_audio_kit $kitVersion'],
              maxLines: 2,
              overflow: TextOverflow.clip,
              style: mono,
            ),
          ),
          // A target the finger finds, the text where the board puts it.
          Semantics(
            container: true,
            button: true,
            label: 'Open source licenses',
            excludeSemantics: true,
            onTap: open,
            child: FocusRing(
              child: InkWell(
                onTap: open,
                customBorder: Tokens.pill,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: context.layout.minTap),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        'Licenses',
                        style: Tokens.body.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgDim,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
