import 'package:flutter/material.dart';

import '../../../shell/command_palette.dart' show KeyCap;
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../command_catalog.dart';
import '../completion_engine.dart';

TextStyle get _fieldStyle => TextStyle(
  fontFamily: Tokens.mono,
  fontSize: 14,
  height: 20 / 14,
  fontWeight: FontWeight.w400,
  color: Tokens.fg,
);

/// The prompt of the command field and what it takes before the text.
const double kPromptInset = 14;

/// The command field: the prompt, the line with the rest of the picked
/// completion after it as ghost text, and Run.
class BoardCommandField extends StatelessWidget {
  const BoardCommandField({
    super.key,
    required this.controller,
    required this.focus,
    required this.ghost,
    required this.onChanged,
    required this.onTap,
    required this.onRun,
    this.textKey,
  });

  final TextEditingController controller;
  final FocusNode focus;

  /// The rest of the suggestion picked, shown after the caret.
  final String ghost;
  final ValueChanged<String> onChanged;
  final VoidCallback onTap;
  final ValueChanged<String> onRun;

  /// On the text, to find where a token starts.
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final style = _fieldStyle;
    return ListenableBuilder(
      listenable: Listenable.merge([focus, controller]),
      builder: (context, _) {
        final text = controller.text;
        final atEnd = controller.selection.baseOffset == text.length;
        return Container(
          height: context.layout.isTouch ? 48 : 44,
          // The ring of the focus takes 2 of it: nothing moves with it.
          padding: focus.hasFocus
              ? const EdgeInsets.only(left: kPromptInset - 2, right: 4)
              : const EdgeInsets.only(left: kPromptInset, right: 6),
          decoration: ShapeDecoration(
            color: focus.hasFocus || !Tokens.palette.isDark
                ? Tokens.surface2
                : Tokens.surface3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: focus.hasFocus
                  ? BorderSide(
                      color: Tokens.accent,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignInside,
                    )
                  : BorderSide.none,
            ),
          ),
          child: Row(
            spacing: 8,
            children: [
              ExcludeSemantics(
                child: Text(
                  '›',
                  style: style.copyWith(
                    color: Tokens.fgFaint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    // An empty line has its hint there.
                    if (text.isNotEmpty &&
                        ghost.isNotEmpty &&
                        atEnd &&
                        focus.hasFocus)
                      ExcludeSemantics(
                        child: Text.rich(
                          TextSpan(
                            style: style,
                            children: [
                              TextSpan(
                                text: text,
                                style: const TextStyle(
                                  color: Colors.transparent,
                                ),
                              ),
                              TextSpan(
                                text: ghost,
                                style: TextStyle(color: Tokens.fgFaint),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                    TextField(
                      key: textKey,
                      controller: controller,
                      focusNode: focus,
                      style: style,
                      cursorColor: Tokens.accent,
                      cursorHeight: 18,
                      cursorWidth: 1.5,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.send,
                      onTapOutside: (_) {},
                      onTap: onTap,
                      onChanged: onChanged,
                      onSubmitted: onRun,
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: 'mpv command, or help',
                        hintStyle: style.copyWith(color: Tokens.fgFaint),
                        labelText: null,
                        semanticCounterText: 'Command',
                      ),
                    ),
                  ],
                ),
              ),
              _RunButton(onTap: text.trim().isEmpty ? null : () => onRun(text)),
            ],
          ),
        );
      },
    );
  }
}

class _RunButton extends StatelessWidget {
  const _RunButton({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: 'Run',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: Tokens.accent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: context.layout.isTouch ? 36 : 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    GlyphIcon(Glyphs.play, size: 15, color: Tokens.onAccent),
                    Text(
                      'Run',
                      style: Tokens.body.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Tokens.onAccent,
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

/// The arguments of [signature], one by one: `<name>`, `[<flags>]`.
List<String> signatureArgs(String signature) => [
  for (final m in RegExp(r'\[[^\]]*\]|<[^>]*>|\S+').allMatches(signature))
    m.group(0)!,
];

/// Under the field: the command typed, its arguments with the one being
/// typed underlined, and what it does.
class SignatureLine extends StatelessWidget {
  const SignatureLine({super.key, required this.command, required this.arg});

  final MpvCommand? command;

  /// The argument the caret is in, from 0; -1 on the command itself.
  final int arg;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.numeric.copyWith(
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w400,
      color: Tokens.fgFaint,
    );
    final c = command;
    final args = c == null ? const <String>[] : signatureArgs(c.signature);
    return Padding(
      padding: const EdgeInsets.only(left: 14, top: 6),
      child: SizedBox(
        height: 16,
        child: c == null
            ? Text(
                'Tab completes, Up recalls earlier lines',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              )
            : Text.rich(
                TextSpan(
                  style: style,
                  children: [
                    TextSpan(
                      text: c.name,
                      style: TextStyle(
                        color: Tokens.fg,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    for (final (i, a) in args.indexed) ...[
                      const TextSpan(text: ' '),
                      TextSpan(
                        text: a,
                        style: i == arg
                            ? TextStyle(
                                color: Tokens.fg,
                                decoration: TextDecoration.underline,
                                decorationColor: Tokens.fg,
                              )
                            : null,
                      ),
                    ],
                    if (c.doc.isNotEmpty) ...[
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: MetaRule(style: style),
                      ),
                      TextSpan(text: c.doc),
                    ],
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
      ),
    );
  }
}

/// What the card knows of a property beyond its name: mpv's type for it
/// and its value now, as said in the card.
typedef PropertyGist = ({String type, String value});

/// The completion as the board's card, at the caret: a kind mark, the
/// name with what is typed in bold, the type and the value now, then the
/// keys. Under touch it takes the width it is given, its rows are a
/// finger tall, with what a command does under its name, and it has no
/// keys.
class CompletionCard extends StatefulWidget {
  const CompletionCard({
    super.key,
    required this.suggestions,
    required this.selected,
    required this.typed,
    required this.gist,
    required this.onTap,
  });

  final List<Suggestion> suggestions;
  final int selected;
  final String typed;
  final PropertyGist? Function(String name) gist;
  final ValueChanged<int> onTap;

  static const double width = 420;
  static const double rowHeight = 32;

  /// A row under a finger.
  static const double touchRowHeight = 52;

  @override
  State<CompletionCard> createState() => _CompletionCardState();
}

class _CompletionCardState extends State<CompletionCard> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(CompletionCard old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keepVisible());
    }
  }

  double get _rowHeight => context.layout.isTouch
      ? CompletionCard.touchRowHeight *
            MediaQuery.textScalerOf(context).scale(1).clamp(1, 2)
      : CompletionCard.rowHeight;

  void _keepVisible() {
    if (!mounted || !_scroll.hasClients) return;
    final h = _rowHeight;
    final top = widget.selected * h;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + h > _scroll.offset + view) {
      _scroll.jumpTo(top + h - view);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.suggestions.length;
    final shown = n.clamp(1, 8);
    final faint = Tokens.body.copyWith(
      fontSize: 11.5,
      height: 16 / 11.5,
      color: Tokens.fgFaint,
    );
    // The card's right 6 is the list's: past eight rows it scrolls, and
    // its rows keep the scroll bar's gutter.
    final scrolls = n > shown;
    final touch = context.layout.isTouch;
    final h = _rowHeight;
    final list = ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.only(right: scrolls ? Tokens.scrollGutter : 6),
      itemExtent: h,
      itemCount: n,
      itemBuilder: (context, i) => _Row(
        suggestion: widget.suggestions[i],
        selected: i == widget.selected,
        typed: widget.typed,
        gist: widget.gist(widget.suggestions[i].label),
        onTap: () => widget.onTap(i),
      ),
    );
    if (touch) {
      return Container(
        constraints: BoxConstraints(maxHeight: shown * h + 12),
        padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
        decoration: ShapeDecoration(
          color: Tokens.popover,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: list,
      );
    }
    return Container(
      width: CompletionCard.width,
      padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
      decoration: ShapeDecoration(
        color: Tokens.popover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: shown * h, child: list),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Container(height: 1, color: Tokens.line),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
            child: DefaultTextStyle(
              style: faint,
              child: Row(
                spacing: 12,
                children: [
                  _Key('Tab', 'complete'),
                  _Key('↑ ↓', 'choose'),
                  _Key('Esc', 'close'),
                  const Spacer(),
                  Text('$shown of $n'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key(this.keys, this.label);

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [KeyCap(keys), Text(label)],
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.suggestion,
    required this.selected,
    required this.typed,
    required this.gist,
    required this.onTap,
  });

  final Suggestion suggestion;
  final bool selected;
  final String typed;
  final PropertyGist? gist;
  final VoidCallback onTap;

  String get _kind => switch (suggestion.kind) {
    SuggestionKind.command => 'C',
    SuggestionKind.property => suggestion.detail == 'option' ? 'O' : 'P',
    SuggestionKind.value => 'V',
  };

  /// [name] over a line saying what it is.
  Widget _named(String under, Widget name) => under.isEmpty
      ? name
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            name,
            Text(
              under,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.body.copyWith(
                fontSize: 12,
                height: 16 / 12,
                color: Tokens.fgDim,
              ),
            ),
          ],
        );

  @override
  Widget build(BuildContext context) {
    final touch = context.layout.isTouch;
    final mono = Tokens.numeric.copyWith(
      fontSize: touch ? 13.5 : 12.5,
      height: touch ? 18 / 13.5 : 16 / 12.5,
      fontWeight: FontWeight.w400,
      color: Tokens.fg,
    );
    final label = suggestion.label;
    final at = typed.isEmpty
        ? -1
        : label.toLowerCase().indexOf(typed.toLowerCase());
    final shape = Tokens.shape(Tokens.rXs);
    final type = switch (suggestion.kind) {
      SuggestionKind.command => suggestion.detail ?? '',
      SuggestionKind.property => gist?.type ?? '',
      SuggestionKind.value => '',
    };
    final under = suggestion.description ?? type;
    final value = suggestion.kind == SuggestionKind.property
        ? gist?.value ?? ''
        : '';
    return Semantics(
      button: true,
      selected: selected,
      label: [label, type, value].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? Tokens.accentWash : Colors.transparent,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          canRequestFocus: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: Tokens.tonal,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      child: Text(
                        _kind,
                        style: mono.copyWith(
                          fontSize: 10,
                          height: 1,
                          fontWeight: FontWeight.w600,
                          color: Tokens.fgFaint,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _named(
                    touch ? under : '',
                    Text.rich(
                      at < 0
                          ? TextSpan(text: label)
                          : TextSpan(
                              children: [
                                TextSpan(text: label.substring(0, at)),
                                TextSpan(
                                  text: label.substring(at, at + typed.length),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                TextSpan(
                                  text: label.substring(at + typed.length),
                                ),
                              ],
                            ),
                      style: mono,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (!touch)
                  SizedBox(
                    width: 96,
                    child: Text(
                      type,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.body.copyWith(
                        fontSize: 12,
                        height: 16 / 12,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ),
                if (!touch) const SizedBox(width: 8),
                if (!touch || value.isNotEmpty)
                  SizedBox(
                    width: 88,
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: mono.copyWith(color: Tokens.fgDim),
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
