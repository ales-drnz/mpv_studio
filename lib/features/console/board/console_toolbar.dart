import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../log_search.dart';

/// The levels the Console's row offers; Off, Fatal and Trace are in its
/// ⋯ menu.
const kBoardLevels = [
  LogLevel.error,
  LogLevel.warn,
  LogLevel.info,
  LogLevel.v,
  LogLevel.debug,
];

/// The level's letter in the log and on the row.
String levelLetter(LogLevel l) => switch (l) {
  LogLevel.fatal => 'F',
  LogLevel.error => 'E',
  LogLevel.warn => 'W',
  LogLevel.info => 'I',
  LogLevel.v => 'V',
  LogLevel.debug => 'D',
  LogLevel.trace => 'T',
  LogLevel.off => '',
};

/// The level's name on the row.
String levelName(LogLevel l) => switch (l) {
  LogLevel.fatal => 'Fatal',
  LogLevel.error => 'Error',
  LogLevel.warn => 'Warn',
  LogLevel.info => 'Info',
  LogLevel.v => 'Verbose',
  LogLevel.debug => 'Debug',
  LogLevel.trace => 'Trace',
  LogLevel.off => 'Off',
};

/// A level's mark: its letter in a 16 square, red for errors, amber for
/// warnings, filled for info, quieter below.
class LevelBadge extends StatelessWidget {
  const LevelBadge(this.level, {super.key, this.onAccent = false});

  final LogLevel level;

  /// On the accent of the level picked.
  final bool onAccent;

  @override
  Widget build(BuildContext context) {
    final (Color fill, Color ink, bool outline) = switch (level) {
      LogLevel.fatal ||
      LogLevel.error => (Tokens.red.withValues(alpha: 0.22), Tokens.red, false),
      LogLevel.warn => (
        Tokens.amber.withValues(alpha: 0.22),
        Tokens.amber,
        false,
      ),
      LogLevel.info =>
        onAccent
            ? (Tokens.onAccent.withValues(alpha: 0.15), Tokens.onAccent, false)
            : (Tokens.surface4, Tokens.fg, false),
      _ => (Colors.transparent, Tokens.fgFaint, true),
    };
    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: outline ? Tokens.surface3 : fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      child: Text(
        levelLetter(level),
        style: Tokens.numeric.copyWith(
          fontSize: 10,
          height: 1,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
    );
  }
}

/// The height of the Console's chips and rows: a finger's under touch.
double _chipHeight(BuildContext context) => context.layout.isTouch ? 40 : 32;

/// The log level as the board's connected row: the threshold picked in
/// the accent, the levels it takes in tonal, the ones it leaves out on a
/// fainter fill, each with its count. Alt-click, or a long press under
/// touch, shows that level only.
class ConsoleLevels extends StatelessWidget {
  const ConsoleLevels({
    super.key,
    required this.level,
    required this.only,
    required this.counts,
    required this.onPick,
    required this.onOnly,
    this.compact = false,
  });

  /// The letters and the counts only, the names in tooltips.
  final bool compact;

  final LogLevel level;

  /// The one level shown, after an Alt-click.
  final LogLevel? only;
  final Map<LogLevel, int> counts;
  final ValueChanged<LogLevel> onPick;
  final ValueChanged<LogLevel> onOnly;

  static int _rank(LogLevel l) => kBoardLevels.indexOf(l);

  @override
  Widget build(BuildContext context) {
    final picked = only ?? level;
    return BoardSegments<LogLevel>(
      label: 'Log level',
      compact: compact,
      height: _chipHeight(context),
      options: [for (final l in kBoardLevels) (l, levelName(l))],
      selected: kBoardLevels.contains(picked) ? picked : null,
      onPick: onPick,
      onAlt: onOnly,
      lead: (l, on) => LevelBadge(l, onAccent: on),
      count: (l) {
        final n = counts[l] ?? 0;
        return n == 0 ? null : '$n';
      },
      excluded: (l) => only != null
          ? l != only
          : switch (level) {
              LogLevel.off => true,
              LogLevel.fatal => true,
              LogLevel.trace => false,
              _ => _rank(l) > _rank(level),
            },
    );
  }
}

/// The search of the log: a text or a regular expression, the count of
/// the hits and the current one, the way through them, and the case and
/// regex toggles.
class LogSearchBox extends StatelessWidget {
  const LogSearchBox({
    super.key,
    required this.controller,
    required this.focus,
    required this.search,
    required this.current,
    required this.total,
    required this.onPrevious,
    required this.onNext,
    required this.onCase,
    required this.onRegex,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final LogSearch search;

  /// The current hit, from 0, or null.
  final int? current;
  final int total;
  final VoidCallback onPrevious, onNext, onCase, onRegex;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.numeric.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w400,
      color: Tokens.fg,
    );
    return LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: focus,
        // Squeezed below its width, the box drops the step buttons:
        // Enter and F3 step through the hits.
        builder: (context, _) => _box(
          style,
          narrow: box.maxWidth < 312,
          button: context.layout.isTouch ? const Size(36, 40) : null,
        ),
      ),
    );
  }

  /// [button] is the size of the buttons under a finger; null for a
  /// pointer's.
  Widget _box(TextStyle style, {required bool narrow, Size? button}) {
    final active = focus.hasFocus || !search.isEmpty;
    return Container(
      width: 312,
      height: button == null ? 36 : 44,
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: ShapeDecoration(
        color: active || !Tokens.palette.isDark
            ? Tokens.surface2
            : Tokens.surface3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rSm),
          side: active
              ? BorderSide(
                  color: search.invalid ? Tokens.red : Tokens.accent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                )
              : BorderSide.none,
        ),
      ),
      child: Row(
        spacing: 6,
        children: [
          GlyphIcon(Glyphs.search, size: 17, color: Tokens.fgDim),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): onNext,
                const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                    onPrevious,
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  controller.clear();
                  focus.unfocus();
                },
              },
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: style,
                cursorColor: Tokens.accent,
                cursorHeight: 16,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: 'Search the log',
                  hintStyle: style.copyWith(color: Tokens.fgFaint),
                  semanticCounterText: '',
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!search.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Text(
                    search.invalid
                        ? 'bad regex'
                        : total == 0
                        ? '0/0'
                        : '${(current ?? 0) + 1}/$total',
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: search.invalid ? Tokens.red : Tokens.fgDim,
                    ),
                  ),
                ),
              // Narrow, Enter and F3 step through the hits.
              if (!narrow) ...[
                _NavButton(
                  glyph: Glyphs.chevronUp,
                  tooltip: 'Previous match',
                  size: button,
                  onTap: total == 0 ? null : onPrevious,
                ),
                _NavButton(
                  glyph: Glyphs.chevronDown,
                  tooltip: 'Next match',
                  size: button,
                  onTap: total == 0 ? null : onNext,
                ),
              ],
              _Toggle(
                text: 'Aa',
                tooltip: 'Match case',
                size: button,
                on: search.caseSensitive,
                onTap: onCase,
              ),
              _Toggle(
                text: '.*',
                tooltip: 'Regular expression',
                size: button,
                on: search.regex,
                onTap: onRegex,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.glyph,
    required this.tooltip,
    this.onTap,
    this.size,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final Size? size;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(size == null ? 6 : Tokens.rXs);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tooltip,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            canRequestFocus: false,
            child: SizedBox(
              width: size?.width ?? 20,
              height: size?.height ?? 24,
              child: Center(
                child: GlyphIcon(
                  glyph,
                  size: 16,
                  color: onTap == null ? Tokens.fgFaint : Tokens.fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.text,
    required this.tooltip,
    required this.on,
    required this.onTap,
    this.size,
  });

  final Size? size;
  final String text;
  final String tooltip;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
    );
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        label: tooltip,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: on ? Tokens.accentContainer : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            canRequestFocus: false,
            child: Container(
              // Under a finger the lit fill keeps off the field's edge.
              height: size == null ? 24 : size!.height - 8,
              constraints: BoxConstraints(minWidth: size?.width ?? 20),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              alignment: Alignment.center,
              child: Text(
                text,
                style: Tokens.numeric.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: on ? Tokens.onAccentContainer : Tokens.fgFaint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The module filter: a chip naming the modules shown, opening a list of
/// them to tick.
class ModuleChip extends StatefulWidget {
  const ModuleChip({
    super.key,
    required this.modules,
    required this.shown,
    required this.onChanged,
  });

  /// Every module in the log, by name.
  final List<String> modules;

  /// The modules shown; null for all of them.
  final Set<String>? shown;
  final ValueChanged<Set<String>?> onChanged;

  @override
  State<ModuleChip> createState() => _ModuleChipState();
}

class _ModuleChipState extends State<ModuleChip> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  String get _label {
    final shown = widget.shown;
    if (shown == null) return 'All modules';
    if (shown.length == 1) return shown.first;
    return '${shown.length} modules';
  }

  void _toggle(String m) {
    final shown = {...(widget.shown ?? widget.modules.toSet())};
    if (!shown.remove(m)) shown.add(m);
    widget.onChanged(
      shown.length == widget.modules.length || shown.isEmpty ? null : shown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        context.layout.isTouch ? Tokens.rSm : Tokens.rXs,
      ),
    );
    return StudioPopover(
      controller: _popover,
      maxWidth: 240,
      semanticLabel: 'Modules',
      // The right side is the list's: its rows keep the scroll bar's
      // gutter.
      padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
      builder: (context) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(right: Tokens.scrollGutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CheckRow(
                label: 'All modules',
                on: widget.shown == null,
                mono: false,
                onTap: () => widget.onChanged(null),
              ),
              for (final m in widget.modules)
                _CheckRow(
                  label: m,
                  on: widget.shown?.contains(m) ?? true,
                  onTap: () => _toggle(m),
                ),
            ],
          ),
        ),
      ),
      child: Semantics(
        button: true,
        label: 'Modules, $_label',
        excludeSemantics: true,
        onTap: _popover.toggle,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: _popover.toggle,
              customBorder: shape,
              child: Container(
                height: _chipHeight(context),
                padding: const EdgeInsets.only(left: 10, right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    GlyphIcon(Glyphs.filter, size: 15, color: Tokens.fgDim),
                    Text(
                      _label,
                      style: Tokens.numeric.copyWith(
                        fontSize: 12,
                        color: Tokens.fg,
                      ),
                    ),
                    GlyphIcon(
                      Glyphs.chevronDown,
                      size: 15,
                      color: Tokens.fgDim,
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

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.on,
    required this.onTap,
    this.mono = true,
  });

  final String label;
  final bool on;
  final bool mono;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rXs);
    return Semantics(
      button: true,
      checked: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Container(
            height: _chipHeight(context),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              spacing: 8,
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: on
                      ? GlyphIcon(Glyphs.check, size: 16, color: Tokens.fg)
                      : null,
                ),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: mono
                        ? Tokens.numeric.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: Tokens.fg,
                          )
                        : Tokens.body.copyWith(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Follow: the log keeps to its newest line. A toggle with its name.
class FollowToggle extends StatelessWidget {
  const FollowToggle({super.key, required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    final ink = on ? Tokens.onAccentContainer : Tokens.onTonal;
    return Tooltip(
      message: on ? 'Stop following new lines' : 'Follow new lines',
      child: Semantics(
        button: true,
        toggled: on,
        label: 'Follow',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accentContainer : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: 32,
                padding: const EdgeInsets.only(left: 10, right: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    GlyphIcon(Glyphs.followLog, size: 16, color: ink),
                    Text(
                      'Follow',
                      style: Tokens.body.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: ink,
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

/// A round 36 button of the toolbar, filled while [on].
class ToolbarIcon extends StatelessWidget {
  const ToolbarIcon({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.on,
  });

  final Glyph glyph;
  final String tooltip;
  final void Function(BuildContext context)? onTap;

  /// A toggle's state; null for a plain button.
  final bool? on;

  @override
  Widget build(BuildContext context) {
    const shape = CircleBorder();
    final lit = on ?? false;
    void tap() => onTap?.call(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        label: tooltip,
        excludeSemantics: true,
        onTap: onTap == null ? null : tap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: lit ? Tokens.tonal : Colors.transparent,
            shape: shape,
            child: InkWell(
              onTap: onTap == null ? null : tap,
              customBorder: shape,
              child: SizedBox.square(
                dimension: 36,
                child: Center(
                  child: GlyphIcon(
                    glyph,
                    size: 18,
                    color: lit ? Tokens.fg : Tokens.fgDim,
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
