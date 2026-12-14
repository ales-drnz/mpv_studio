import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../layout/layout_scope.dart';
import '../tokens.dart';
import 'focus_ring.dart';

/// Text that turns into a field where it stands: a chain's name, a
/// stage's label, a playlist's title. It replaces a "Rename" dialog.
///
/// A double click, Enter or F2 starts editing (a tap on touch, where
/// there is no double click to discover); Enter or leaving the field
/// commits, Escape restores the old text. [validator] returns an error
/// for text it refuses; the error shows under the field and the old text
/// stays until it is fixed or the edit is cancelled. [onSubmitted] gets
/// the trimmed text when it differs from [value].
class InlineEditableText extends StatefulWidget {
  const InlineEditableText({
    super.key,
    required this.value,
    required this.onSubmitted,
    this.style,
    this.validator,
    this.semanticLabel,
    this.placeholder,
    this.editing = false,
  });

  final String value;
  final ValueChanged<String> onSubmitted;
  final TextStyle? style;
  final String? Function(String text)? validator;

  /// What a screen reader calls the text ("Chain name").
  final String? semanticLabel;

  /// Shown when [value] is empty.
  final String? placeholder;

  /// Starts in editing mode (a "Save as new" that names the copy).
  final bool editing;

  @override
  State<InlineEditableText> createState() => _InlineEditableTextState();
}

class _InlineEditableTextState extends State<InlineEditableText> {
  late bool _editing = widget.editing;
  late final TextEditingController _text = TextEditingController(
    text: widget.value,
  );
  final _field = FocusNode(debugLabel: 'InlineEditableText field');
  final _idle = FocusNode(debugLabel: 'InlineEditableText');
  String? _error;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _field.addListener(_onFieldFocus);
    if (_editing) _select();
  }

  @override
  void didUpdateWidget(InlineEditableText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && widget.value != oldWidget.value) {
      _text.text = widget.value;
    }
    if (widget.editing && !oldWidget.editing && !_editing) _start();
  }

  @override
  void dispose() {
    _field.removeListener(_onFieldFocus);
    _field.dispose();
    _idle.dispose();
    _text.dispose();
    super.dispose();
  }

  void _select() {
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _field.requestFocus();
    });
  }

  void _start() {
    setState(() {
      _editing = true;
      _error = null;
      _text.text = widget.value;
    });
    _select();
  }

  void _onFieldFocus() {
    if (!_field.hasFocus && _editing && _appActive) _commit(leaving: true);
  }

  void _commit({bool leaving = false}) {
    final text = _text.text.trim();
    final error = widget.validator?.call(text);
    if (error != null) {
      if (leaving) {
        // Leaving with invalid text: nothing changes.
        _cancel(refocus: false);
      } else {
        setState(() => _error = error);
      }
      return;
    }
    setState(() {
      _editing = false;
      _error = null;
    });
    if (text != widget.value) widget.onSubmitted(text);
    if (!leaving) _idle.requestFocus();
  }

  void _cancel({bool refocus = true}) {
    setState(() {
      _editing = false;
      _error = null;
      _text.text = widget.value;
    });
    if (refocus) _idle.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? Tokens.heading;
    if (_editing) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _cancel,
            },
            child: IntrinsicWidth(
              child: TextField(
                controller: _text,
                focusNode: _field,
                style: style,
                cursorColor: Tokens.accent,
                onSubmitted: (_) => _commit(),
                // Enter commits without leaving the field first, so an
                // error can show while the field stays open.
                onEditingComplete: () {},
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: Tokens.surface2,
                  constraints: const BoxConstraints(minWidth: 120),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: Tokens.s8,
                    vertical: Tokens.s4,
                  ),
                  enabledBorder: _border(
                    _error == null ? Tokens.accent : Tokens.red,
                  ),
                  focusedBorder: _border(
                    _error == null ? Tokens.accent : Tokens.red,
                  ),
                  semanticCounterText: '',
                  labelText: null,
                  hintText: widget.placeholder,
                ),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Tokens.s4, left: Tokens.s8),
              child: Text(
                _error!,
                style: Tokens.label.copyWith(color: Tokens.red),
              ),
            ),
        ],
      );
    }
    final empty = widget.value.isEmpty;
    final touch = context.layout.isTouch;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      value: widget.value,
      hint: 'Rename',
      excludeSemantics: true,
      onTap: _start,
      child: FocusableActionDetector(
        focusNode: _idle,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.f2): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _start();
              return null;
            },
          ),
        },

        mouseCursor: SystemMouseCursors.text,
        child: _Hover(
          onHover: (h) => setState(() => _hover = h),
          child: FocusRing(
            shape: Tokens.shape(Tokens.rXs),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: touch ? _start : null,
              onDoubleTap: touch ? null : _start,
              child: AnimatedContainer(
                duration: Tokens.motion(context, Tokens.motionShort),
                constraints: BoxConstraints(
                  minHeight: touch ? context.layout.minTap : 0,
                ),
                alignment: touch ? AlignmentDirectional.centerStart : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: Tokens.s8,
                  vertical: Tokens.s4,
                ),
                decoration: ShapeDecoration(
                  color: _hover ? Tokens.accentWash : Colors.transparent,
                  shape: Tokens.shape(Tokens.rXs),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        empty ? widget.placeholder ?? '' : widget.value,
                        style: empty
                            ? style.copyWith(color: Tokens.fgFaint)
                            : style,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_hover || touch) ...[
                      const SizedBox(width: Tokens.s8),
                      Icon(
                        Icons.edit_rounded,
                        size: Tokens.iconSm,
                        color: Tokens.fgFaint,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static InputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Tokens.rXs),
    borderSide: BorderSide(color: color, width: 2),
  );
}

/// A number you can set without a slider: a parameter's readout in a
/// rack, a setting's value. It shows the value in mono with its [unit];
/// the mouse wheel (or the arrow keys while focused) steps it by [step],
/// by [fineStep] with Shift held; a double click (a tap on touch), Enter
/// or F2 types a new one; Ctrl or Cmd click (or Delete while focused)
/// sets [defaultValue]. A dot marks a value that is not the default.
///
/// [onChanged] follows every step; [onChangeEnd] comes once a gesture is
/// over (a typed value, a reset, the wheel or keys at rest for a moment),
/// for undo to record one entry per change.
class EditableValue extends StatefulWidget {
  const EditableValue({
    super.key,
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
    required this.step,
    this.fineStep,
    this.defaultValue,
    this.unit = '',
    this.decimals = 1,
    this.onChangeEnd,
    this.semanticLabel,
    this.format,
  }) : assert(min < max),
       assert(step > 0);

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final double step;
  final double? fineStep;
  final double? defaultValue;
  final String unit;
  final int decimals;
  final String? semanticLabel;

  /// Formats the number for display and editing; [decimals] fixed places
  /// by default.
  final String Function(double value)? format;

  /// How long the wheel or the keys rest before [onChangeEnd].
  static const Duration settle = Duration(milliseconds: 400);

  @override
  State<EditableValue> createState() => _EditableValueState();
}

class _EditableValueState extends State<EditableValue> {
  final _focus = FocusNode(debugLabel: 'EditableValue');
  final _field = FocusNode(debugLabel: 'EditableValue field');
  final _text = TextEditingController();
  bool _editing = false;
  bool _hover = false;
  bool _invalid = false;
  Timer? _settle;
  late double _pending = widget.value;

  bool get _enabled => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _field.addListener(() {
      if (!_field.hasFocus && _editing && _appActive) {
        _commitText(leaving: true);
      }
    });
  }

  @override
  void didUpdateWidget(EditableValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_settle == null) _pending = widget.value;
  }

  @override
  void dispose() {
    if (_settle?.isActive ?? false) {
      _settle!.cancel();
      // After the frame: the tree is locked while it is torn down, and
      // the callback may rebuild its owner (an undo entry).
      final end = widget.onChangeEnd;
      final value = _pending;
      if (end != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) => end(value));
      }
    }
    _focus.dispose();
    _field.dispose();
    _text.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      widget.format?.call(v) ?? v.toStringAsFixed(widget.decimals);

  double _clamp(double v) => v.clamp(widget.min, widget.max).toDouble();

  void _set(double v, {bool end = false}) {
    if (!_enabled) return;
    final next = _clamp(v);
    _pending = next;
    if (next != widget.value) widget.onChanged!(next);
    _settle?.cancel();
    if (end) {
      _settle = null;
      widget.onChangeEnd?.call(next);
    } else {
      _settle = Timer(EditableValue.settle, () {
        _settle = null;
        widget.onChangeEnd?.call(_pending);
      });
    }
  }

  void _nudge(int direction, {required bool fine}) {
    final step = fine ? widget.fineStep ?? widget.step / 10 : widget.step;
    // To the next point of the step grid that way, so a value typed off
    // the grid steps back onto it and a press always moves.
    final base = _settle == null ? widget.value : _pending;
    final k = base / step;
    const eps = 1e-6;
    final n = direction > 0
        ? (k + eps).floorToDouble() + 1
        : (k - eps).ceilToDouble() - 1;
    final next = _clamp(n * step);
    if ((next - base).abs() < step * eps) return;
    _set(next);
  }

  void _reset() {
    final d = widget.defaultValue;
    if (d != null) _set(d, end: true);
  }

  void _startTyping() {
    if (!_enabled) return;
    setState(() {
      _editing = true;
      _invalid = false;
      _text.text = _fmt(widget.value);
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _field.requestFocus();
    });
  }

  void _commitText({bool leaving = false}) {
    final raw = _text.text.trim().replaceAll(',', '.');
    final unit = widget.unit.trim();
    final number = double.tryParse(
      unit.isNotEmpty && raw.toLowerCase().endsWith(unit.toLowerCase())
          ? raw.substring(0, raw.length - unit.length).trim()
          : raw,
    );
    if (number == null) {
      if (leaving) {
        _stopTyping();
      } else {
        setState(() => _invalid = true);
      }
      return;
    }
    _stopTyping(refocus: !leaving);
    _set(number, end: true);
  }

  void _stopTyping({bool refocus = true}) {
    setState(() {
      _editing = false;
      _invalid = false;
    });
    // After the rebuild: the value cannot take focus while typing.
    if (refocus) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_editing) _focus.requestFocus();
      });
    }
  }

  bool get _modifier {
    final keys = HardwareKeyboard.instance;
    return keys.isControlPressed || keys.isMetaPressed;
  }

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final modified =
        widget.defaultValue != null &&
        (widget.value - widget.defaultValue!).abs() > widget.step / 1000;
    final shape = Tokens.shape(Tokens.rXs);
    final readout =
        '${_fmt(widget.value)}${widget.unit.isEmpty ? '' : ' ${widget.unit}'}';
    final Widget body;
    if (_editing) {
      body = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _stopTyping,
        },
        child: SizedBox(
          width: math.max(72, readout.length * 9.0 + Tokens.s24),
          child: TextField(
            controller: _text,
            focusNode: _field,
            style: Tokens.numericLg,
            cursorColor: Tokens.accent,
            textAlign: TextAlign.end,
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            onSubmitted: (_) => _commitText(),
            onEditingComplete: () {},
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Tokens.surface2,
              suffixText: widget.unit.isEmpty ? null : widget.unit,
              suffixStyle: Tokens.numeric,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: Tokens.s8,
                vertical: Tokens.s4,
              ),
              enabledBorder: _border(_invalid ? Tokens.red : Tokens.accent),
              focusedBorder: _border(_invalid ? Tokens.red : Tokens.accent),
            ),
          ),
        ),
      );
    } else {
      body = AnimatedContainer(
        duration: Tokens.motion(context, Tokens.motionShort),
        constraints: BoxConstraints(
          minHeight: touch ? context.layout.minTap : 0,
        ),
        alignment: touch ? Alignment.center : null,
        padding: const EdgeInsets.symmetric(
          horizontal: Tokens.s8,
          vertical: Tokens.s4,
        ),
        decoration: ShapeDecoration(
          color: _hover ? Tokens.surface4 : Tokens.inset,
          shape: shape,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (modified) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: Tokens.amber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: Tokens.s8),
            ],
            Text(
              readout,
              style: Tokens.numericLg.copyWith(
                color: _enabled ? Tokens.fg : Tokens.fgFaint,
              ),
            ),
          ],
        ),
      );
    }
    final step = widget.step;
    return Semantics(
      slider: true,
      enabled: _enabled,
      label: widget.semanticLabel,
      value: readout,
      increasedValue: _fmt(_clamp(widget.value + step)),
      decreasedValue: _fmt(_clamp(widget.value - step)),
      onIncrease: _enabled ? () => _set(widget.value + step, end: true) : null,
      onDecrease: _enabled ? () => _set(widget.value - step, end: true) : null,
      excludeSemantics: !_editing,
      child: FocusableActionDetector(
        focusNode: _focus,
        enabled: _enabled && !_editing,
        mouseCursor: _enabled
            ? SystemMouseCursors.resizeUpDown
            : MouseCursor.defer,

        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowUp): _Nudge(1, false),
          SingleActivator(LogicalKeyboardKey.arrowRight): _Nudge(1, false),
          SingleActivator(LogicalKeyboardKey.arrowDown): _Nudge(-1, false),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _Nudge(-1, false),
          SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): _Nudge(
            1,
            true,
          ),
          SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): _Nudge(
            1,
            true,
          ),
          SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): _Nudge(
            -1,
            true,
          ),
          SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): _Nudge(
            -1,
            true,
          ),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.f2): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.delete): _ResetIntent(),
          SingleActivator(LogicalKeyboardKey.backspace): _ResetIntent(),
        },
        actions: {
          _Nudge: CallbackAction<_Nudge>(
            onInvoke: (i) {
              _nudge(i.direction, fine: i.fine);
              return null;
            },
          ),
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _startTyping();
              return null;
            },
          ),
          _ResetIntent: CallbackAction<_ResetIntent>(
            onInvoke: (_) {
              _reset();
              return null;
            },
          ),
        },
        child: FocusRing(
          shape: shape,
          child: Listener(
            onPointerSignal: (event) {
              if (!_enabled || _editing || event is! PointerScrollEvent) {
                return;
              }
              GestureBinding.instance.pointerSignalResolver.register(event, (
                e,
              ) {
                final dy = (e as PointerScrollEvent).scrollDelta.dy;
                if (dy == 0) return;
                _nudge(
                  dy < 0 ? 1 : -1,
                  fine: HardwareKeyboard.instance.isShiftPressed,
                );
              });
            },
            child: Listener(
              // On the press, not the tap: a tap waits for a possible
              // double click.
              onPointerDown: (event) {
                if (_editing || !_enabled) return;
                if (_modifier) {
                  _reset();
                } else if (!touch) {
                  _focus.requestFocus();
                }
              },
              child: _Hover(
                onHover: (h) => setState(() => _hover = h),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _editing || !touch || _modifier ? null : _startTyping,
                  onDoubleTap: _editing || touch ? null : _startTyping,
                  child: body,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static InputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Tokens.rXs),
    borderSide: BorderSide(color: color, width: 2),
  );
}

class _Nudge extends Intent {
  const _Nudge(this.direction, this.fine);
  final int direction;
  final bool fine;
}

class _ResetIntent extends Intent {
  const _ResetIntent();
}

/// A destructive button that asks for a second press instead of a
/// confirmation dialog: the first press arms it (red, [armedLabel], a
/// countdown), a second press within [window] runs [onConfirmed]; the
/// countdown running out, Escape or moving focus away disarms it.
///
/// Use it for the few actions an Undo cannot take back (reset every
/// setting); anything undoable runs at once with an Undo instead.
class InlineConfirm extends StatefulWidget {
  const InlineConfirm({
    super.key,
    required this.label,
    required this.armedLabel,
    required this.onConfirmed,
    this.icon,
    this.window = const Duration(seconds: 6),
  });

  final String label;

  /// What the armed button says ("Click again to reset").
  final String armedLabel;
  final VoidCallback? onConfirmed;
  final IconData? icon;
  final Duration window;

  @override
  State<InlineConfirm> createState() => _InlineConfirmState();
}

class _InlineConfirmState extends State<InlineConfirm> {
  Timer? _tick;
  int _left = 0;
  final _focus = FocusNode(debugLabel: 'InlineConfirm');

  bool get _armed => _left > 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _disarm();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _press() {
    if (widget.onConfirmed == null) return;
    if (_armed) {
      _disarm();
      widget.onConfirmed!();
      return;
    }
    setState(() => _left = math.max(1, widget.window.inSeconds));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) _disarm();
    });
  }

  void _disarm() {
    _tick?.cancel();
    _tick = null;
    if (_left != 0 && mounted) setState(() => _left = 0);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onConfirmed != null;
    final fill = _armed ? Tokens.red : Tokens.tonal;
    final fg = !enabled
        ? Tokens.fgFaint
        : _armed
        ? Tokens.palette.isDark
              ? Tokens.onAccent
              : Tokens.surface
        : Tokens.onTonal;
    final text = _armed ? '${widget.armedLabel} · ${_left}s' : widget.label;
    // Screen readers hear the armed label once, not every second.
    final spoken = _armed ? widget.armedLabel : widget.label;
    final height = math.max(Tokens.controlH, context.layout.minTap);
    return Semantics(
      button: true,
      enabled: enabled,
      label: spoken,
      liveRegion: _armed,
      excludeSemantics: true,
      onTap: _press,
      child: CallbackShortcuts(
        // Only while armed: otherwise Escape goes on up (closing the
        // popover the button sits in).
        bindings: {
          if (_armed) const SingleActivator(LogicalKeyboardKey.escape): _disarm,
        },
        child: FocusRing(
          child: Material(
            color: fill,
            shape: Tokens.pill,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              focusNode: _focus,
              onTap: enabled ? _press : null,
              customBorder: Tokens.pill,
              child: AnimatedSize(
                duration: Tokens.motion(context, Tokens.motionShort),
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null || _armed) ...[
                          Icon(
                            _armed ? Icons.warning_amber_rounded : widget.icon,
                            size: Tokens.iconMd,
                            color: fg,
                          ),
                          const SizedBox(width: Tokens.s8),
                        ],
                        Text(text, style: Tokens.labelLg.copyWith(color: fg)),
                      ],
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

/// The place between two items of a list where a new one goes in (a
/// stage between two stages). With a pointer it is a thin gap that opens
/// on hover or focus into a line with a "+" and [label]; on touch it is
/// always a small "+" row. Tapping it calls [onInsert].
class InsertionSlot extends StatefulWidget {
  const InsertionSlot({super.key, required this.onInsert, required this.label});

  final VoidCallback? onInsert;

  /// What the slot does ("Insert a stage here"), shown when open and read
  /// by screen readers.
  final String label;

  /// The gap's height at rest and open.
  static const double closedHeight = Tokens.s8;
  static const double openHeight = Tokens.s32;

  @override
  State<InsertionSlot> createState() => _InsertionSlotState();
}

class _InsertionSlotState extends State<InsertionSlot> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final open = touch || _hover || _focused;
    final height = touch
        ? context.layout.minTap
        : open
        ? InsertionSlot.openHeight
        : InsertionSlot.closedHeight;
    return Semantics(
      button: true,
      enabled: widget.onInsert != null,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onInsert,
      child: FocusableActionDetector(
        enabled: widget.onInsert != null,

        onFocusChange: (f) => setState(() => _focused = f),
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onInsert?.call();
              return null;
            },
          ),
        },
        child: _Hover(
          onHover: (h) => setState(() => _hover = h),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onInsert,
            child: AnimatedContainer(
              duration: Tokens.motion(context, Tokens.motionShort),
              curve: Curves.easeOutCubic,
              height: height,
              child: AnimatedOpacity(
                duration: Tokens.motion(context, Tokens.motionShort),
                opacity: open ? 1 : 0,
                child: Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: ShapeDecoration(
                        color: _focused || _hover
                            ? Tokens.accent
                            : Tokens.tonal,
                        shape: const CircleBorder(),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        size: Tokens.iconSm,
                        color: _focused || _hover
                            ? Tokens.onAccent
                            : Tokens.onTonal,
                      ),
                    ),
                    const SizedBox(width: Tokens.s8),
                    Expanded(
                      child: Container(
                        height: 2,
                        decoration: ShapeDecoration(
                          color: Tokens.line2,
                          shape: Tokens.pill,
                        ),
                      ),
                    ),
                    if (!touch || _focused) ...[
                      const SizedBox(width: Tokens.s8),
                      Text(widget.label, style: Tokens.label),
                    ],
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

/// Whether the app is in the foreground: a window going inactive takes
/// the focus from a field, which is not the user leaving it.
bool get _appActive {
  final state = SchedulerBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

/// Reports a mouse over [child], whatever the focus highlight mode.
class _Hover extends StatelessWidget {
  const _Hover({required this.onHover, required this.child});

  final ValueChanged<bool> onHover;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => onHover(true),
    onExit: (_) => onHover(false),
    child: child,
  );
}
