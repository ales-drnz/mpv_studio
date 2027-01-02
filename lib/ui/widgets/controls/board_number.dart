import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../button_group.dart';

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
