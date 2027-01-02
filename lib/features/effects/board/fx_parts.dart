import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/mono_text.dart';

export '../../../ui/widgets/mono_text.dart' show monoText;

// The small parts of the Effects board: its icon buttons, tags, segments,
// tracks and values, measured as the board's stylesheet has them.

/// A round icon button: 36 (32 small, 28 extra small) with the glyph in
/// the middle; filled or tonal on request, faint when off.
class FxIconButton extends StatelessWidget {
  const FxIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 36,
    this.iconSize = 20,
    this.color,
    this.fill,
    this.selected,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color? color;

  /// The disc behind the glyph (the accent, the tonal fill).
  final Color? fill;

  /// For a toggle: whether it is on, for screen readers.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = off ? Tokens.fgFaint : (color ?? Tokens.fg);
    return Semantics(
      button: true,
      toggled: selected,
      enabled: !off,
      label: tooltip,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: FocusRing(
          shape: const CircleBorder(),
          child: Opacity(
            opacity: off ? 0.55 : 1,
            child: Material(
              color: fill ?? Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: size,
                  child: Center(
                    child: GlyphIcon(glyph, size: iconSize, color: fg),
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

/// The board's tag: 20 high, 7 across, in the tonal fill.
class FxTag extends StatelessWidget {
  const FxTag(this.text, {super.key, this.mono = false, this.leading});

  final String text;
  final bool mono;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Container(
    height: 20,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: ShapeDecoration(color: Tokens.tonal, shape: Tokens.shape(6)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?leading,
        Flexible(
          child: monoText(
            text,
            maxLines: 1,
            style: mono
                ? Tokens.numeric.copyWith(
                    fontSize: 10.5,
                    height: 1,
                    color: Tokens.fgDim,
                  )
                : Tokens.label.copyWith(
                    fontSize: 10.5,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    color: Tokens.fgDim,
                  ),
          ),
        ),
      ],
    ),
  );
}

/// The amber dot of "changed": unsaved, off its default, off its preset.
class ModDot extends StatelessWidget {
  const ModDot({super.key, this.tooltip});

  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
    );
    return tooltip == null
        ? dot
        : Tooltip(
            message: tooltip!,
            child: Semantics(label: tooltip, child: dot),
          );
  }
}

/// The board's small key cap (`kbd2`): 18 high, mono 10.5.
class FxKey extends StatelessWidget {
  const FxKey(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: Tokens.surface4,
        shape: Tokens.shape(5),
      ),
      child: monoText(
        label,
        style: Tokens.numeric.copyWith(
          fontSize: 10.5,
          height: 1,
          color: Tokens.fgDim,
        ),
      ),
    ),
  );
}

/// A row of connected segments (`seg`): 28 high, 2 apart, the one picked
/// in the accent.
class FxSegments<T> extends StatelessWidget {
  const FxSegments({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
    required this.label,
    this.mono = false,
  });

  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T>? onSelect;
  final bool mono;

  /// What the row picks, for screen readers.
  final String label;

  @override
  Widget build(BuildContext context) {
    final n = options.length;
    return Semantics(
      label: label,
      container: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (final (i, (value, text)) in options.indexed)
            _segment(
              value,
              text,
              on: value == selected,
              shape: value == selected
                  ? Tokens.shape(8)
                  : connectedSegmentShape(
                      first: i == 0,
                      last: i == n - 1,
                      outer: 8,
                      inner: 4,
                    ),
            ),
        ],
      ),
    );
  }

  Widget _segment(
    T value,
    String text, {
    required bool on,
    required ShapeBorder shape,
  }) {
    final fg = on ? Tokens.onAccent : Tokens.fgDim;
    final style = mono
        ? Tokens.numeric.copyWith(fontSize: 12, height: 1, color: fg)
        : Tokens.label.copyWith(
            fontSize: 12,
            height: 1,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: fg,
          );
    final tap = onSelect == null ? null : () => onSelect!(value);
    return Semantics(
      button: true,
      selected: on,
      label: text,
      excludeSemantics: true,
      onTap: tap,
      child: FocusRing(
        shape: shape,
        child: Material(
          // A step over the cells it sits in, which are surface 3.
          color: on ? Tokens.accent : Tokens.surface4,
          shape: shape,
          child: InkWell(
            onTap: tap,
            customBorder: shape,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Text(text, style: style),
            ),
          ),
        ),
      ),
    );
  }
}

/// The board's switch (`sw`): 36 by 20, the knob 14.
class FxSwitch extends StatelessWidget {
  const FxSwitch({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Tokens.motion(context, Tokens.motionShort),
    width: 36,
    height: 20,
    padding: const EdgeInsets.all(3),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: ShapeDecoration(
      color: on ? Tokens.accent : Tokens.surface4,
      shape: Tokens.pill,
    ),
    child: Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: on ? Tokens.onAccent : Tokens.fgDim,
        shape: BoxShape.circle,
      ),
    ),
  );
}

/// The board's slider (`trk`): a 4 px track, the fill in the accent from
/// [center] (0 for a plain one, the middle for a bipolar one), a 4 by 16
/// thumb, the 0 mark of a bipolar track and the default as a small
/// triangle below. Drags and clicks set [value] in 0..1.
class FxTrack extends StatelessWidget {
  const FxTrack({
    super.key,
    required this.value,
    required this.label,
    this.center,
    this.defaultAt,
    this.onStart,
    this.onChanged,
    this.onEnd,
    this.onStep,
    this.step = 0.01,
    this.height = 16,
    this.spoken,
    this.onReset,
  });

  /// How high the part that takes the pointer is; the track is drawn in
  /// its middle.
  final double height;

  /// The value at a place of the thumb, for screen readers: a percentage
  /// of the track without it.
  final String Function(double at)? spoken;

  /// Back to the default, on a double click.
  final VoidCallback? onReset;

  /// Where the thumb is, 0 to 1.
  final double value;

  /// The bipolar track's 0, 0 to 1.
  final double? center;

  /// Where the default is, 0 to 1.
  final double? defaultAt;

  static DateTime _lastTap = DateTime(0);
  static Object? _lastTrack;

  final ValueChanged<double>? onChanged;

  /// A drag begins, and a change is over.
  final VoidCallback? onStart, onEnd;
  final String label;

  /// An arrow key, up (+1) or down (−1), for a value that rounds its own
  /// steps; [step] along the track without it.
  final void Function(int direction, {bool fine})? onStep;

  /// An arrow key's step, 0 to 1.
  final double step;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    void nudge(int dir, {bool fine = false}) {
      if (onStep case final own?) return own(dir, fine: fine);
      change?.call((value + dir * step * (fine ? 0.1 : 1)).clamp(0.0, 1.0));
      onEnd?.call();
    }

    String say(double t) =>
        spoken?.call(t.clamp(0, 1)) ?? '${(t.clamp(0, 1) * 100).round()}%';
    return Semantics(
      slider: true,
      label: label,
      value: say(value),
      increasedValue: say(value + step),
      decreasedValue: say(value - step),
      onIncrease: change == null ? null : () => nudge(1),
      onDecrease: change == null ? null : () => nudge(-1),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          void at(Offset p) => change?.call((p.dx / w).clamp(0.0, 1.0));
          return FocusRing(
            shape: Tokens.shape(6),
            child: Focus(
              canRequestFocus: change != null,
              onKeyEvent: (node, e) {
                if (change == null || e is KeyUpEvent) {
                  return KeyEventResult.ignored;
                }
                final k = e.logicalKey;
                final fine = HardwareKeyboard.instance.isShiftPressed;
                if (k == LogicalKeyboardKey.arrowRight ||
                    k == LogicalKeyboardKey.arrowUp) {
                  nudge(1, fine: fine);
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.arrowLeft ||
                    k == LogicalKeyboardKey.arrowDown) {
                  nudge(-1, fine: fine);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) {
                  onStart?.call();
                  at(d.localPosition);
                },
                onHorizontalDragUpdate: (d) => at(d.localPosition),
                onHorizontalDragEnd: (_) => onEnd?.call(),
                onHorizontalDragCancel: () => onEnd?.call(),
                onTapUp: (d) {
                  // Told apart here: a double tap recognizer would hold
                  // every single one back.
                  final now = DateTime.now();
                  final twice =
                      onReset != null &&
                      _lastTrack == label &&
                      now.difference(_lastTap) < kDoubleTapTimeout;
                  _lastTap = twice ? DateTime(0) : now;
                  _lastTrack = label;
                  if (twice) return onReset!();
                  at(d.localPosition);
                  onEnd?.call();
                },
                child: MouseRegion(
                  cursor: change == null
                      ? MouseCursor.defer
                      : SystemMouseCursors.click,
                  child: SizedBox(
                    height: height,
                    width: w,
                    child: CustomPaint(
                      painter: _TrackPainter(
                        value: value,
                        center: center,
                        defaultAt: defaultAt,
                        palette: Tokens.palette,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.value,
    required this.center,
    required this.defaultAt,
    required this.palette,
  });

  final double value;
  final double? center, defaultAt;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    // The track in the middle, the thumb over it.
    final top = (size.height - 4) / 2;
    final w = size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, w, 4),
        const Radius.circular(2),
      ),
      Paint()..color = palette.trackOff,
    );
    if (center case final c?) {
      canvas.drawRect(
        Rect.fromLTWH(w * c - 0.75, top - 4, 1.5, 12),
        Paint()..color = palette.lineRef,
      );
    }
    final from = w * (center ?? 0);
    final to = w * value;
    if ((to - from).abs() > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            from < to ? from : to,
            top,
            from < to ? to : from,
            top + 4,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = palette.accent,
      );
    }
    if (defaultAt case final d?) {
      final x = w * d;
      canvas.drawPath(
        Path()
          ..moveTo(x - 3, top + 11)
          ..lineTo(x + 3, top + 11)
          ..lineTo(x, top + 7)
          ..close(),
        Paint()..color = palette.fgFaint,
      );
    }
    final thumb = RRect.fromRectAndRadius(
      Rect.fromLTWH(to - 2, top - 6, 4, 16),
      const Radius.circular(2),
    );
    canvas.drawRRect(thumb.inflate(3), Paint()..color = palette.surface);
    canvas.drawRRect(thumb, Paint()..color = palette.accent);
  }

  @override
  bool shouldRebuildSemantics(_TrackPainter oldDelegate) => false;

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.value != value ||
      old.center != center ||
      old.defaultAt != defaultAt ||
      old.palette != palette;
}

/// A value that edits in place (`ev`): mono 13 in a 26 high inset chip
/// with its unit; a double click (a tap on touch, or Enter with the focus
/// on it) opens it as a field, Enter applies, Esc cancels, the arrows step it (Shift for
/// a tenth of a step) and so does the wheel.
class EditableValue extends StatefulWidget {
  const EditableValue({
    super.key,
    required this.text,
    required this.label,
    this.unit,
    this.onSubmit,
    this.onStep,
    this.onEditing,
    this.free = false,
    this.opener,
  });

  /// Opens the field when it notifies: another control asks to type.
  final Listenable? opener;

  /// Whether it is a line of text, as wide as it is given, rather than a
  /// number as wide as it is.
  final bool free;

  /// The value as shown.
  final String text;
  final String? unit;

  /// What the value is, for screen readers.
  final String label;

  /// A typed value; false when it is not one, which keeps the field open.
  final bool Function(String text)? onSubmit;

  /// One step up (+1) or down (−1); a tenth of one with Shift.
  final void Function(int direction, {bool fine})? onStep;

  /// Whether the field is open, for the cell to show its hint.
  final ValueChanged<bool>? onEditing;

  @override
  State<EditableValue> createState() => _EditableValueState();
}

class _EditableValueState extends State<EditableValue> {
  bool _editing = false;
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'editable value');

  @override
  void initState() {
    super.initState();
    widget.opener?.addListener(_open);
    _field.addListener(() {
      if (!_field.hasFocus && _editing) _close();
    });
  }

  @override
  void didUpdateWidget(EditableValue old) {
    super.didUpdateWidget(old);
    if (old.opener == widget.opener) return;
    old.opener?.removeListener(_open);
    widget.opener?.addListener(_open);
  }

  @override
  void dispose() {
    widget.opener?.removeListener(_open);
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  void _open() {
    if (widget.onSubmit == null) return;
    _text.text = widget.free
        ? widget.text
        : widget.text.replaceAll('−', '-').replaceAll('+', '');
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
    setState(() => _editing = true);
    widget.onEditing?.call(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  void _close() {
    if (!_editing) return;
    setState(() => _editing = false);
    widget.onEditing?.call(false);
  }

  void _apply() {
    if (widget.onSubmit?.call(_text.text.trim()) ?? true) _close();
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (_editing) {
      if (k == LogicalKeyboardKey.escape) {
        _close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _open();
      return KeyEventResult.handled;
    }
    final fine = HardwareKeyboard.instance.isShiftPressed;
    if (k == LogicalKeyboardKey.arrowUp) {
      widget.onStep?.call(1, fine: fine);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      widget.onStep?.call(-1, fine: fine);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final style = Tokens.numeric.copyWith(
      fontSize: 13,
      height: 1,
      fontWeight: FontWeight.w400,
      color: Tokens.fg,
    );
    final unit = widget.unit == null
        ? null
        : Text(
            widget.unit!,
            style: Tokens.numeric.copyWith(
              fontSize: 11.5,
              height: 1,
              color: Tokens.fgFaint,
            ),
          );
    final shape = Tokens.shape(6);
    final touch = context.layout.isTouch;
    final free = widget.free;
    Widget sized(Widget field) =>
        free ? Expanded(child: field) : IntrinsicWidth(child: field);
    final Widget body;
    if (_editing) {
      body = Container(
        height: 26,
        padding: const EdgeInsets.only(left: 8, right: 8),
        decoration: ShapeDecoration(
          color: Tokens.surface2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: Tokens.accent,
              width: 2,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: free ? MainAxisSize.max : MainAxisSize.min,
          spacing: 4,
          children: [
            sized(
              TextField(
                controller: _text,
                focusNode: _field,
                style: style,
                cursorColor: Tokens.accent,
                cursorHeight: 15,
                cursorWidth: 1.5,
                textAlign: free ? TextAlign.left : TextAlign.right,
                keyboardType: free
                    ? TextInputType.text
                    : const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                onSubmitted: (_) => _apply(),
                decoration: fxBareField,
              ),
            ),
            ?unit,
          ],
        ),
      );
    } else {
      body = FocusRing(
        shape: shape,
        child: Material(
          color: free ? Tokens.surface3 : Tokens.inset,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            // A tap on touch, as the phone board opens it.
            onTap: widget.onSubmit == null || !(touch || free) ? null : _open,
            onDoubleTap: widget.onSubmit == null || touch || free
                ? null
                : _open,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: free ? MainAxisSize.max : MainAxisSize.min,
                // The unit stands on the figures' line.
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 4,
                children: [
                  if (free)
                    Expanded(
                      child: Text(
                        widget.text.isEmpty ? 'not set' : widget.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: widget.text.isEmpty
                            ? style.copyWith(color: Tokens.fgFaint)
                            : style,
                      ),
                    )
                  else
                    Text(widget.text, style: style),
                  ?unit,
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      label: widget.label,
      value: '${widget.text}${widget.unit == null ? '' : ' ${widget.unit}'}',
      hint: widget.onSubmit == null ? null : 'Double tap to type a value',
      child: Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && !_editing) {
            // Shift turns some wheels sideways.
            final d = e.scrollDelta.dy != 0
                ? e.scrollDelta.dy
                : e.scrollDelta.dx;
            if (d == 0) return;
            GestureBinding.instance.pointerSignalResolver.register(e, (_) {
              widget.onStep?.call(
                d < 0 ? 1 : -1,
                fine: HardwareKeyboard.instance.isShiftPressed,
              );
            });
          }
        },
        child: Focus(onKeyEvent: _key, canRequestFocus: !_editing, child: body),
      ),
    );
  }
}

/// A label in the board's `lbl`: 12, semibold.
TextStyle fxLabel([Color? color]) => Tokens.label.copyWith(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
  height: 16 / 12,
  color: color ?? Tokens.fgDim,
);

/// A caption in the board's `cap`: 11.5, faint; mono for figures.
TextStyle fxCap({bool mono = false}) => mono
    ? Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgFaint)
    : Tokens.label.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        color: Tokens.fgFaint,
      );

/// A minus sign the board's way (U+2212) for [v] with [digits].
String signed(double v, int digits, {bool plus = true}) {
  final s = v.abs().toStringAsFixed(digits);
  if (double.parse(s) == 0) return s;
  return v < 0 ? '−$s' : (plus ? '+$s' : s);
}

/// A field with nothing drawn around it: the board draws its own box.
const fxBareField = InputDecoration(
  isCollapsed: true,
  contentPadding: EdgeInsets.zero,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  filled: false,
);
