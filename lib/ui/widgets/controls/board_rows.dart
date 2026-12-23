import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../glyphs.dart';
import '../../layout/layout.dart';
import '../../tokens.dart';
import '../button_group.dart';
import '../focus_ring.dart';
import 'phone_rows.dart';
import '../meta_line.dart';

// The settings rows as the design board draws them: a dot for "changed",
// the title and its help, the reset slot, and a column of controls 320
// wide aligned down the page. The rows switch to it when a
// [SettingsBoardRows] is above them; the controls keep their own API.

/// What the board knows of the rows below: which are changed, which wait
/// for a restart, which the search and the filters keep, and how a row
/// goes back to its default.
class SettingsBoardRows extends InheritedWidget {
  const SettingsBoardRows({
    super.key,
    required this.modified,
    required this.needsRestart,
    required this.visible,
    required this.firstVisible,
    required this.defaultText,
    required this.reset,
    required this.query,
    required this.revision,
    required this.sectionKey,
    required this.isFirstSection,
    this.hidesEmpty = false,
    this.reservedBottom = 0,
    this.phone = false,
    this.lastVisible,
    this.sectionLabel,
    required super.child,
  });

  /// The label over a section on a phone, by its name; the plain name
  /// when null.
  final Widget Function(String section)? sectionLabel;

  /// The rows of a phone: the value on the right, opening in place.
  final bool phone;

  /// The last row the filters keep in a section, by the section's name.
  final String? Function(String section)? lastVisible;

  /// How much of the page's bottom something covers (the restart bar):
  /// a menu opens above its field rather than under it.
  final double reservedBottom;

  /// The key of a section's card, for the outline to scroll to it.
  final GlobalKey Function(String section) sectionKey;

  /// Whether a section is the first of what shows (its name is in the
  /// sticky heading).
  final bool Function(String section) isFirstSection;

  /// Whether the search or a filter is on: sections with no row kept
  /// disappear.
  final bool hidesEmpty;

  final bool Function(String id) modified;

  /// Whether the setting is read only when the player starts.
  final bool Function(String id) needsRestart;
  final bool Function(String id) visible;

  /// The first row the filters keep in a section, by the section's name.
  final String? Function(String section) firstVisible;

  /// The default as the row shows it ("60 s"), for the reset's tooltip.
  final String? Function(String id) defaultText;
  final VoidCallback? Function(String id) reset;

  /// The search, to mark in the titles.
  final String query;

  /// Changes whenever a value does, so the rows rebuild.
  final int revision;

  static SettingsBoardRows? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsBoardRows>();

  /// For what shows only inside Settings.
  static SettingsBoardRows of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(SettingsBoardRows old) =>
      old.revision != revision ||
      old.query != query ||
      old.hidesEmpty != hidesEmpty ||
      old.phone != phone ||
      old.reservedBottom != reservedBottom;
}

/// The setting a row stands for: put above it by its anchor.
class SettingRowId extends InheritedWidget {
  const SettingRowId({
    super.key,
    required this.id,
    required this.section,
    required this.description,
    required super.child,
  });

  final String id, section;

  /// The catalog's help line, without the instructions the old rows
  /// carried ("press Enter to apply").
  final String description;

  static SettingRowId? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingRowId>();

  @override
  bool updateShouldNotify(SettingRowId old) => old.id != id;
}

/// The first row of a section card: no hairline above it.
class SettingFirstRow extends InheritedWidget {
  const SettingFirstRow({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingFirstRow>() != null;

  @override
  bool updateShouldNotify(SettingFirstRow old) => false;
}

/// Whether the board's rows are on.
bool boardRows(BuildContext context) =>
    SettingsBoardRows.maybeOf(context) != null;

/// The board row: the dot, the title and help, the reset, the controls.
class BoardSettingRow extends StatefulWidget {
  const BoardSettingRow({
    super.key,
    required this.title,
    required this.controls,
    this.description,
    this.enabled = true,
    this.onTap,
    this.toggled,
    this.below,
    this.wash,
    this.titleColor,
    this.footer,
    this.phoneValue,
    this.phoneBody,
    this.phoneMenu = false,
  });

  /// On a phone: the value on the right, and what the row opens to
  /// ([phoneMenu]: choices); without a body the [controls] show.
  final String? phoneValue;
  final Widget? phoneBody;
  final bool phoneMenu;

  /// The row's ground while it asks for something (red for an armed
  /// reset): it takes the hover's place.
  final Color? wash;
  final Color? titleColor;

  /// Under the row, from the title to the right edge (a notice).
  final Widget? footer;

  final String title;
  final String? description;
  final Widget controls;

  /// Under the controls, right-aligned (the text field's hint).
  final Widget? below;
  final bool enabled;
  final VoidCallback? onTap;
  final bool? toggled;

  @override
  State<BoardSettingRow> createState() => _BoardSettingRowState();
}

class _BoardSettingRowState extends State<BoardSettingRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.maybeOf(context)!;
    if (board.phone) {
      return PhoneSettingRow(
        title: widget.title,
        description: widget.description,
        value: widget.phoneValue,
        body: widget.phoneBody,
        menu: widget.phoneMenu,
        trailing: widget.phoneBody == null ? widget.controls : null,
        onTap: widget.onTap,
        toggled: widget.toggled,
        enabled: widget.enabled,
        wash: widget.wash,
        titleColor: widget.titleColor,
        footer: widget.footer,
      );
    }
    final row = SettingRowId.maybeOf(context);
    final id = row?.id;
    if (id != null && !board.visible(id)) return const SizedBox.shrink();
    final modified = id != null && board.modified(id);
    final restart = id != null && board.needsRestart(id);
    final first =
        SettingFirstRow.of(context) ||
        (row != null && board.firstVisible(row.section) == id);
    final reset = id == null || !modified ? null : board.reset(id);
    final lit = _hover || widget.wash != null;
    final description = row?.description ?? widget.description;
    final fg = !widget.enabled
        ? Tokens.fgFaint
        : widget.titleColor ?? Tokens.fg;
    final titleStyle = Tokens.body.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: fg,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: 8,
          children: [
            Flexible(
              child: Text.rich(
                _marked(widget.title, board.query, titleStyle),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (restart) const BoardRestartTag(),
          ],
        ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            description,
            style: Tokens.body.copyWith(
              fontSize: 12.5,
              height: 1.4,
              color: widget.enabled ? Tokens.fgDim : Tokens.fgFaint,
            ),
          ),
        ],
      ],
    );
    final dot = SizedBox(
      width: 20,
      child: modified
          ? Center(
              child: Semantics(
                container: true,
                label: 'Changed',
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: Tokens.amber,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            )
          : null,
    );
    final resetSlot = SizedBox(
      width: 36,
      child: reset == null
          ? null
          : Center(
              child: _ResetButton(
                lit: lit,
                tooltip: board.defaultText(id!) == null
                    ? 'Reset to default'
                    : 'Reset to default: ${board.defaultText(id)}',
                onTap: reset,
              ),
            ),
    );
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(alignment: Alignment.centerRight, child: widget.controls),
        if (widget.below != null) ...[
          const SizedBox(height: 5),
          Align(alignment: Alignment.centerRight, child: widget.below),
        ],
      ],
    );
    final content = LayoutBuilder(
      builder: (context, c) {
        // The board's row is 880 wide; in a narrower panel the controls
        // go under the text instead of crushing it.
        final narrow = c.maxWidth < 600;
        final head = Row(
          children: [
            dot,
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            resetSlot,
            if (!narrow) ...[
              const SizedBox(width: 8),
              SizedBox(width: 320, child: controls),
            ],
          ],
        );
        final footer = widget.footer;
        return Container(
          constraints: BoxConstraints(
            minHeight: widget.below == null ? 56 : 76,
          ),
          padding: footer == null
              ? const EdgeInsets.fromLTRB(8, 8, 16, 8)
              : const EdgeInsets.fromLTRB(8, 8, 16, 10),
          child: footer != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    Padding(
                      padding: const EdgeInsets.only(left: 28, top: 10),
                      child: footer,
                    ),
                  ],
                )
              : narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    head,
                    Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: SizedBox(width: 320, child: controls),
                      ),
                    ),
                  ],
                )
              : head,
        );
      },
    );
    final lineOn = !first && !lit;
    Widget body = Stack(
      children: [
        if (lit)
          Positioned.fill(
            left: 4,
            right: 4,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: widget.wash ?? Tokens.accentWash,
                shape: Tokens.shape(Tokens.rSm),
              ),
            ),
          ),
        if (lineOn)
          Positioned(
            left: 36,
            right: 16,
            top: 0,
            height: 1,
            child: ColoredBox(color: Tokens.line),
          ),
        content,
      ],
    );
    if (widget.onTap != null) {
      body = Semantics(
        button: widget.toggled == null,
        toggled: widget.toggled,
        enabled: widget.enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onTap : null,
          child: body,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: body,
    );
  }

  static TextSpan _marked(String text, String query, TextStyle style) {
    final q = query.trim().toLowerCase();
    final at = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    if (at < 0) return TextSpan(text: text, style: style);
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: text.substring(at, at + q.length),
          style: TextStyle(
            background: Paint()..color = Tokens.amber.withValues(alpha: 0.32),
          ),
        ),
        TextSpan(text: text.substring(at + q.length)),
      ],
    );
  }
}

class _ResetButton extends StatelessWidget {
  const _ResetButton({
    required this.lit,
    required this.tooltip,
    required this.onTap,
  });

  final bool lit;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: FocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: lit ? Tokens.surface3 : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: GlyphIcon(
                  Glyphs.reset,
                  size: 17,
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

class BoardRestartTag extends StatelessWidget {
  const BoardRestartTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 20,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: ShapeDecoration(
      color: Tokens.amber.withValues(alpha: 0.16),
      shape: Tokens.shape(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        GlyphIcon(
          Glyphs.restart,
          size: 12,
          strokeWidth: 2.4,
          color: Tokens.amber,
        ),
        Text(
          'Restart',
          style: Tokens.label.copyWith(
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: Tokens.amber,
          ),
        ),
      ],
    ),
  );
}

/// The board's switch: 44 by 24, the knob 18.
class BoardSwitch extends StatelessWidget {
  const BoardSwitch({super.key, required this.value, this.enabled = true});

  final bool value;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: enabled ? 1 : 0.5,
      child: AnimatedContainer(
        duration: Tokens.motion(context, Tokens.motionShort),
        width: 44,
        height: 24,
        padding: const EdgeInsets.all(3),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: ShapeDecoration(
          color: value ? Tokens.accent : Tokens.surface4,
          shape: Tokens.pill,
        ),
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: value ? Tokens.onAccent : Tokens.fgDim,
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}

/// A number as the board edits it: a 132 track, the value in a box that
/// takes the wheel (Shift for a tenth) and a double click to type, and
/// − and + as a connected pair.
class BoardNumber extends StatefulWidget {
  const BoardNumber({
    super.key,
    required this.label,
    required this.at,
    required this.text,
    required this.onAt,
    required this.onStep,
    this.unit,
    this.onTyped,
    this.onEnd,
    this.enabled = true,
  });

  final String label;

  /// Where the value sits along its track, 0 to 1.
  final double at;
  final String text;
  final String? unit;
  final ValueChanged<double> onAt;

  /// One step up (+1) or down (−1); a tenth with [fine].
  final void Function(int direction, {bool fine}) onStep;

  /// A value typed: false when it is not one.
  final bool Function(String text)? onTyped;
  final VoidCallback? onEnd;
  final bool enabled;

  @override
  State<BoardNumber> createState() => _BoardNumberState();
}

class _BoardNumberState extends State<BoardNumber> {
  bool _hover = false;
  bool _editing = false;
  final _field = TextEditingController();
  final _focus = FocusNode(debugLabel: 'setting value');

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _apply();
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open() {
    if (widget.onTyped == null || !widget.enabled) return;
    _field.text = widget.text.replaceAll('−', '-');
    _field.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _field.text.length,
    );
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _apply() {
    if (!_editing) return;
    final ok = widget.onTyped?.call(_field.text.trim()) ?? true;
    if (ok) setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(
      fontSize: 13,
      height: 1,
      color: Tokens.fg,
    );
    final unit = widget.unit == null
        ? null
        : Text(
            widget.unit!,
            style: Tokens.numeric.copyWith(
              fontSize: 13,
              height: 1,
              color: Tokens.fgFaint,
            ),
          );
    final box = Container(
      height: 32,
      constraints: const BoxConstraints(minWidth: 76),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(
        color: _hover || _editing ? Tokens.surface3 : Tokens.inset,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: _editing
              ? BorderSide(
                  color: Tokens.accent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                )
              : BorderSide.none,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 4,
        children: [
          if (_hover && !_editing) ...[
            GlyphIcon(Glyphs.scroll, size: 13, color: Tokens.fgFaint),
            const SizedBox(width: 8),
          ],
          if (_editing)
            IntrinsicWidth(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      setState(() => _editing = false),
                },
                child: TextField(
                  controller: _field,
                  focusNode: _focus,
                  style: mono,
                  textAlign: TextAlign.right,
                  cursorColor: Tokens.accent,
                  cursorHeight: 15,
                  onSubmitted: (_) => _apply(),
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            )
          else
            Text(widget.text, style: mono),
          ?unit,
        ],
      ),
    );
    final step = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        _StepButton(
          glyph: Glyphs.minus,
          label: 'Less ${widget.label.toLowerCase()}',
          first: true,
          onTap: widget.enabled
              ? () {
                  widget.onStep(-1, fine: false);
                  widget.onEnd?.call();
                }
              : null,
        ),
        _StepButton(
          glyph: Glyphs.plus,
          label: 'More ${widget.label.toLowerCase()}',
          first: false,
          onTap: widget.enabled
              ? () {
                  widget.onStep(1, fine: false);
                  widget.onEnd?.call();
                }
              : null,
        ),
      ],
    );
    // The stepper's buttons carry the actions; the group says the value.
    return Semantics(
      container: true,
      label: widget.label,
      value: '${widget.text}${widget.unit == null ? '' : ' ${widget.unit}'}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          SizedBox(
            width: 132,
            child: _MiniTrack(
              at: widget.at,
              enabled: widget.enabled,
              onAt: widget.onAt,
              onEnd: widget.onEnd,
            ),
          ),
          MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: Listener(
              onPointerSignal: (e) {
                if (e is PointerScrollEvent && widget.enabled && !_editing) {
                  GestureBinding.instance.pointerSignalResolver.register(e, (
                    _,
                  ) {
                    widget.onStep(
                      e.scrollDelta.dy < 0 ? 1 : -1,
                      fine: HardwareKeyboard.instance.isShiftPressed,
                    );
                    widget.onEnd?.call();
                  });
                }
              },
              child: GestureDetector(onDoubleTap: _open, child: box),
            ),
          ),
          step,
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.glyph,
    required this.label,
    required this.first,
    required this.onTap,
  });

  final Glyph glyph;
  final String label;
  final bool first;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = connectedSegmentShape(first: first, last: !first);
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Tokens.tonal,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: SizedBox(
            width: 30,
            height: 32,
            child: Center(
              child: GlyphIcon(
                glyph,
                size: 15,
                strokeWidth: 2.4,
                color: onTap == null ? Tokens.fgFaint : Tokens.onTonal,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniTrack extends StatelessWidget {
  const _MiniTrack({
    required this.at,
    required this.enabled,
    required this.onAt,
    this.onEnd,
  });

  final double at;
  final bool enabled;
  final ValueChanged<double> onAt;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      void set(Offset p) => onAt((p.dx / c.maxWidth).clamp(0.0, 1.0));
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: enabled ? (d) => set(d.localPosition) : null,
        onHorizontalDragUpdate: enabled ? (d) => set(d.localPosition) : null,
        onHorizontalDragEnd: enabled ? (_) => onEnd?.call() : null,
        onTapUp: enabled
            ? (d) {
                set(d.localPosition);
                onEnd?.call();
              }
            : null,
        child: SizedBox(
          height: 24,
          child: CustomPaint(
            painter: _MiniTrackPainter(at.clamp(0, 1), Tokens.palette, enabled),
          ),
        ),
      );
    },
  );
}

class _MiniTrackPainter extends CustomPainter {
  _MiniTrackPainter(this.at, this.palette, this.enabled);

  final double at;
  final Palette palette;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final w = size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y - 2, w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = palette.trackOff,
    );
    final color = enabled ? palette.accent : palette.fgFaint;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y - 2, w * at, 4),
        const Radius.circular(2),
      ),
      Paint()..color = color,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(math.max(0, w * at - 2), y - 8, 4, 16),
        const Radius.circular(2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_MiniTrackPainter old) =>
      old.at != at || old.palette != palette || old.enabled != enabled;
}

/// [text] with its middle left out when it is wider than [width].
String middleCut(String text, TextStyle style, double width, TextScaler scale) {
  final line = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: scale,
    maxLines: 1,
  );
  bool fits(String s) {
    line
      ..text = TextSpan(text: s, style: style)
      ..layout();
    return line.width <= width;
  }

  String cut(int kept) {
    final head = (kept / 2).ceil();
    final chars = text.characters;
    return '${chars.take(head)}…${chars.takeLast(kept - head)}';
  }

  try {
    if (width <= 0 || fits(text)) return text;
    var low = 0, high = text.characters.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      fits(cut(mid)) ? low = mid : high = mid - 1;
    }
    return cut(low);
  } finally {
    line.dispose();
  }
}

/// A text value committed as a whole: the field turns dirty with ✕ and ✓
/// while it differs; Enter or leaving it applies, Esc reverts.
class BoardTextField extends StatefulWidget {
  const BoardTextField({
    super.key,
    required this.value,
    required this.label,
    this.hint,
    this.onSubmitted,
    this.onChanged,
    this.monospace = true,
    this.enabled = true,
    this.trailing,
  });

  final String value, label;
  final String? hint;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool monospace, enabled;

  /// Beside the field (a "Choose…" button).
  final Widget? trailing;

  @override
  State<BoardTextField> createState() => _BoardTextFieldState();
}

class _BoardTextFieldState extends State<BoardTextField> {
  late final _text = TextEditingController(text: widget.value);
  final _focus = FocusNode(debugLabel: 'setting text');

  bool get _dirty => _text.text != widget.value;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _focus.addListener(() {
      if (!_focus.hasFocus && _dirty) _apply();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(BoardTextField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _apply() {
    if (!_dirty) return;
    widget.onSubmitted?.call(_text.text);
    widget.onChanged?.call(_text.text);
  }

  void _revert() => _text.text = widget.value;

  /// The field at rest shows a value too long for it by its two ends (a
  /// path's file, a server's port), whole in a tooltip.
  Widget _resting(TextStyle style, Widget Function(TextStyle) field) =>
      LayoutBuilder(
        builder: (context, box) {
          final text = _text.text;
          final scaler = MediaQuery.textScalerOf(context);
          final cut = _focus.hasFocus || text.isEmpty
              ? text
              : middleCut(text, style, box.maxWidth - 2, scaler);
          if (cut == text) return field(style);
          return Tooltip(
            message: text,
            child: Stack(
              children: [
                field(style.copyWith(color: Colors.transparent)),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Text(
                        cut,
                        maxLines: 1,
                        softWrap: false,
                        style: style,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final dirty = _dirty;
    final style = widget.monospace
        ? Tokens.numeric.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: Tokens.fg,
          )
        : Tokens.body.copyWith(fontSize: 13.5);
    Widget mini(Glyph g, String label, bool ok, VoidCallback onTap) =>
        Semantics(
          container: true,
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: onTap,
          child: Material(
            color: ok ? Tokens.accent : Tokens.surface4,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 26,
                child: Center(
                  child: GlyphIcon(
                    g,
                    size: 15,
                    strokeWidth: 2.4,
                    color: ok ? Tokens.onAccent : Tokens.fg,
                  ),
                ),
              ),
            ),
          ),
        );
    final field = Container(
      height: 36,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: ShapeDecoration(
        color: dirty ? Tokens.surface2 : Tokens.surface3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rSm),
          side: dirty
              ? BorderSide(
                  color: Tokens.accent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                )
              : BorderSide.none,
        ),
      ),
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  _revert();
                  _focus.unfocus();
                },
              },
              child: _resting(
                style,
                (style) => TextField(
                  controller: _text,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  style: style,
                  cursorColor: Tokens.accent,
                  autocorrect: !widget.monospace,
                  enableSuggestions: !widget.monospace,
                  onSubmitted: (_) => _apply(),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: widget.hint,
                    hintStyle: style.copyWith(color: Tokens.fgFaint),
                  ),
                ),
              ),
            ),
          ),
          if (dirty) ...[
            mini(Glyphs.close, 'Revert ${widget.label}', false, _revert),
            mini(Glyphs.check, 'Apply ${widget.label}', true, () {
              _apply();
              _focus.unfocus();
            }),
          ],
        ],
      ),
    );
    final row = SizedBox(
      width: 320,
      child: Row(
        spacing: 4,
        children: [
          Expanded(child: field),
          ?widget.trailing,
        ],
      ),
    );
    if (!dirty) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 5,
      children: [row, const BoardFieldHint()],
    );
  }
}

/// The hint under a dirty text field.
class BoardFieldHint extends StatelessWidget {
  const BoardFieldHint({super.key});

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerRight,
    child: MetaLine.text(
      'Enter or leaving the field applies${metaSeparator}Esc reverts',
      overflow: TextOverflow.clip,
      style: Tokens.numeric.copyWith(fontSize: 11, color: Tokens.fgFaint),
    ),
  );
}

/// A text button of the board (`tbtn`): 32 high, the glyph and the label.
class BoardTextButton extends StatelessWidget {
  const BoardTextButton({
    super.key,
    required this.label,
    required this.onTap,
    this.glyph,
    this.trailingGlyph,
    this.tonal = false,
    this.height = 32,
  });

  final double height;

  final String label;
  final Glyph? glyph, trailingGlyph;
  final VoidCallback? onTap;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    // Off, a tonal button goes grey and a text button faint.
    final off = onTap == null;
    final fg = off
        ? Tokens.fgFaint
        : tonal
        ? Tokens.onTonal
        : Tokens.fg;
    return Semantics(
      container: true,
      button: true,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: !tonal
              ? Colors.transparent
              : off
              ? Tokens.surface3
              : Tokens.tonal,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (glyph != null) GlyphIcon(glyph!, size: 16, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (trailingGlyph != null)
                    GlyphIcon(trailingGlyph!, size: 16, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice of a [BoardDropdown]: its label, a line under it, and its
/// value as mpv names it.
typedef BoardChoice<T> = ({T value, String label, String? detail, String? raw});

/// A dropdown as the board draws it: a 36 high field, and a menu anchored
/// to it, as wide, with two-line choices and mpv's value on the right; it
/// opens above when there is no room below.
class BoardDropdown<T> extends StatefulWidget {
  const BoardDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onPick,
    this.heading,
    this.hint,
    this.enabled = true,
  });

  final String label;
  final T? value;
  final List<BoardChoice<T>> choices;
  final ValueChanged<T> onPick;

  /// Over the choices ("Pick a rendition by bitrate").
  final String? heading;
  final String? hint;
  final bool enabled;

  @override
  State<BoardDropdown<T>> createState() => _BoardDropdownState<T>();
}

class _BoardDropdownState<T> extends State<BoardDropdown<T>> {
  final _menu = OverlayPortalController();
  final _link = LayerLink();
  int? _hover;

  void _toggle() =>
      setState(() => _menu.isShowing ? _menu.hide() : _menu.show());

  void _pick(T v) {
    _menu.hide();
    setState(() {});
    widget.onPick(v);
  }

  @override
  Widget build(BuildContext context) {
    final open = _menu.isShowing;
    final current = widget.choices
        .where((c) => c.value == widget.value)
        .firstOrNull;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rSm),
    );
    final field = Semantics(
      container: true,
      button: true,
      expanded: open,
      label: '${widget.label}: ${current?.label ?? widget.hint ?? ''}',
      excludeSemantics: true,
      onTap: widget.enabled ? _toggle : null,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: open ? Tokens.selected : Tokens.surface3,
          shape: shape,
          child: InkWell(
            onTap: widget.enabled ? _toggle : null,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 10),
              child: Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: Text(
                      current?.label ?? widget.hint ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 13.5,
                        color: current == null ? Tokens.fgFaint : Tokens.fg,
                      ),
                    ),
                  ),
                  GlyphIcon(
                    open ? Glyphs.chevronUp : Glyphs.chevronDown,
                    size: 18,
                    color: open ? Tokens.fg : Tokens.fgDim,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _menu,
        overlayChildBuilder: (context) => _overlay(context),
        child: SizedBox(width: 320, child: field),
      ),
    );
  }

  Widget _overlay(BuildContext context) {
    final box = this.context.findRenderObject() as RenderBox?;
    // The floor: the bottom of the scrolling page, less what covers it.
    var floor = MediaQuery.sizeOf(context).height;
    final view = Scrollable.maybeOf(this.context)?.context.findRenderObject();
    if (view is RenderBox && view.hasSize) {
      floor = view.localToGlobal(Offset(0, view.size.height)).dy;
    }
    floor -= SettingsBoardRows.maybeOf(this.context)?.reservedBottom ?? 0;
    final below = box == null
        ? true
        : box.localToGlobal(Offset.zero).dy + 36 + 8 + _height < floor;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(_menu.hide),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: below ? Alignment.bottomLeft : Alignment.topLeft,
          followerAnchor: below ? Alignment.topLeft : Alignment.bottomLeft,
          offset: Offset(0, below ? 4 : -4),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(_menu.hide),
            },
            child: Focus(
              autofocus: true,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: 320,
                  padding: const EdgeInsets.all(6),
                  decoration: ShapeDecoration(
                    color: Tokens.popover,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Tokens.rMd),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.heading != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                          child: Text(
                            widget.heading!,
                            style: Tokens.label.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                              color: Tokens.fgFaint,
                            ),
                          ),
                        ),
                      for (final (i, c) in widget.choices.indexed) _item(i, c),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  double get _height =>
      12 +
      (widget.heading == null ? 0 : 28) +
      widget.choices.fold<double>(
        0,
        (h, c) => h + (c.detail == null ? 40 : 52),
      );

  Widget _item(int i, BoardChoice<T> c) {
    final selected = c.value == widget.value;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: c.label,
      excludeSemantics: true,
      onTap: () => _pick(c.value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = i),
        onExit: (_) => setState(() => _hover = null),
        child: GestureDetector(
          onTap: () => _pick(c.value),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: ShapeDecoration(
              color: selected
                  ? Tokens.accentWash
                  : _hover == i
                  ? Tokens.surface3
                  : Colors.transparent,
              shape: Tokens.shape(10),
            ),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 24,
                  child: selected
                      ? GlyphIcon(Glyphs.check, size: 18, color: Tokens.fg)
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c.label,
                        style: Tokens.body.copyWith(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (c.detail != null)
                        Text(
                          c.detail!,
                          style: Tokens.body.copyWith(
                            fontSize: 12,
                            color: Tokens.fgFaint,
                          ),
                        ),
                    ],
                  ),
                ),
                if (c.raw != null)
                  Text(
                    c.raw!,
                    style: Tokens.numeric.copyWith(
                      fontSize: 11.5,
                      color: Tokens.fgFaint,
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

/// Connected segments as the board draws them (`group sm`): 32 high, the
/// one picked in the accent.
///
/// The Console's level row is the same control with more on it: a [lead]
/// mark before each label, a [count] after it, the options [excluded]
/// on a fainter fill, and an Alt-click ([onAlt]) beside the click.
class BoardSegments<T> extends StatelessWidget {
  const BoardSegments({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onPick,
    this.enabled = true,
    this.lead,
    this.count,
    this.excluded,
    this.onAlt,
    this.compact = false,
    this.height = 32,
  });

  final String label;
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T> onPick;
  final bool enabled;

  /// A mark before the label, drawn for the segment picked or not.
  final Widget Function(T value, bool on)? lead;

  /// A figure after the label, or none.
  final String? Function(T value)? count;

  /// The options left out: a fainter fill and text.
  final bool Function(T value)? excluded;

  /// An Alt-click on an option, or a long press under touch.
  final ValueChanged<T>? onAlt;

  /// With a [lead], the names left to it, a tooltip and the screen
  /// reader: a narrow page's row.
  final bool compact;

  /// The segments' height.
  final double height;

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final n = options.length;
    final rich = lead != null || count != null;
    return Semantics(
      container: true,
      label: label,
      child: FittedBox(
        // Squeezed, the segments shrink rather than overflow.
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            for (final (i, (v, text)) in options.indexed)
              Builder(
                builder: (context) {
                  final on = v == selected;
                  final out = !on && (excluded?.call(v) ?? false);
                  final shape = on
                      ? Tokens.pill
                      : connectedSegmentShape(
                          first: i == 0,
                          last: i == n - 1,
                          outer: height / 2,
                        );
                  void tap() {
                    if (onAlt != null &&
                        HardwareKeyboard.instance.isAltPressed) {
                      onAlt!(v);
                    } else {
                      onPick(v);
                    }
                  }

                  final figure = count?.call(v);
                  final segment = Semantics(
                    container: true,
                    button: true,
                    selected: on,
                    label: figure == null ? text : '$text, $figure',
                    excludeSemantics: true,
                    onTap: enabled ? tap : null,
                    child: Material(
                      color: on
                          ? Tokens.accent
                          : out
                          ? Tokens.inset
                          : Tokens.tonal,
                      shape: shape,
                      child: InkWell(
                        onTap: enabled ? tap : null,
                        onLongPress: enabled && touch && onAlt != null
                            ? () => onAlt!(v)
                            : null,
                        customBorder: shape,
                        child: Container(
                          height: height,
                          padding: rich
                              ? EdgeInsets.only(
                                  left: i == 0 ? 12 : 9,
                                  right: i == n - 1 ? 12 : 9,
                                )
                              : const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              ?lead?.call(v, on),
                              if (!(compact && lead != null))
                                Text(
                                  text,
                                  style: Tokens.body.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: on
                                        ? Tokens.onAccent
                                        : out
                                        ? Tokens.fgFaint
                                        : Tokens.onTonal,
                                  ),
                                ),
                              if (figure != null)
                                Text(
                                  figure,
                                  style: Tokens.numeric.copyWith(
                                    fontSize: 11.5,
                                    color: on
                                        ? Tokens.onAccent.withValues(
                                            alpha: 0.75,
                                          )
                                        : Tokens.fgDim,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  return compact && lead != null
                      ? Tooltip(message: text, child: segment)
                      : segment;
                },
              ),
          ],
        ),
      ),
    );
  }
}
