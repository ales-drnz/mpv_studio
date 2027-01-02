import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../meta_line.dart';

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
