import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shell/status_notes.dart';
import '../../../studio/app_settings.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../engine_options_check.dart';
import '../setting_anchor.dart';
import '../setting_values.dart';
import '../settings_catalog.dart';
import '../settings_scope.dart';
import 'anchored_rows.dart';

/// Where mpv's options are documented.
const kMpvOptionsUrl = 'https://mpv.io/manual/stable/#options';

/// Says [message] in the status bar where there is one, else as a toast.
void saySetting(BuildContext context, String message) {
  final notes = StatusNotesScope.read(context);
  if (notes != null) {
    notes.show(message);
  } else {
    showSettingsMessage(context, message);
  }
}

/// The rows that set [name] and are changed from their default, as
/// "Output › Output buffer (0.20 s)"; null when none does.
String? optionSetElsewhere(SettingsScope scope, String name) {
  for (final MapEntry(key: id, value: option) in kRowOptions.entries) {
    if (option != name) continue;
    final value = kSettingValues[id];
    if (value == null || !value.modified(scope)) continue;
    final entry = SettingsCatalog.all.where((e) => e.id == id).firstOrNull;
    if (entry == null) continue;
    return '${entry.group.title} › ${entry.title} '
        '(${value.show(value.read(scope))})';
  }
  return null;
}

/// The raw engine options as the design board draws them: a code editor
/// with line numbers, each line checked as it is typed (an error in red
/// with its reason on the line, a setting Settings already makes in
/// amber), and under it the counts, what keeps the options from applying,
/// Revert and Apply on restart.
class EngineOptionsEditor extends StatefulWidget {
  const EngineOptionsEditor({super.key});

  @override
  State<EngineOptionsEditor> createState() => _EngineOptionsEditorState();
}

class _EngineOptionsEditorState extends State<EngineOptionsEditor> {
  late final _OptionsController _text = _OptionsController()
    ..addListener(_changed);
  final _focus = FocusNode(debugLabel: 'engine options');
  final _scroll = ScrollController();
  String _saved = '';
  Object? _loadedFrom;
  List<OptionIssue> _issues = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = SettingsScope.of(context).settings;
    if (identical(settings, _loadedFrom)) {
      _check();
      return;
    }
    (_loadedFrom as AppSettings?)?.changes.removeListener(_external);
    _loadedFrom = settings;
    settings.changes.addListener(_external);
    _saved = settings.rawOptionsText;
    _text.text = _saved;
  }

  /// The options changed another way (an undo, a reset): the editor
  /// follows unless it holds an edit of its own.
  void _external() {
    final settings = _loadedFrom as AppSettings?;
    if (settings == null || !mounted) return;
    final now = settings.rawOptionsText;
    if (now == _saved) return;
    final clean = !_dirty;
    _saved = now;
    if (clean) {
      _text.text = now;
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    (_loadedFrom as AppSettings?)?.changes.removeListener(_external);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(_check);
  }

  void _check() {
    final scope = SettingsScope.of(context);
    _issues = checkEngineOptions(
      _text.text,
      setElsewhere: (name) => optionSetElsewhere(scope, name),
    );
    _text.issues = _issues;
  }

  List<int> get _errorLines => [
    for (final i in _issues)
      if (i.error) i.line,
  ];

  bool get _dirty => _text.text != _saved;

  void _revert() => _text.text = _saved;

  void _apply() {
    final scope = SettingsScope.of(context);
    final options = parseEngineOptions(_text.text);
    scope.settings.recordRawOptionsText(_text.text, options);
    // The page's watch says the change, with its undo.
    setState(() => _saved = _text.text);
  }

  @override
  Widget build(BuildContext context) {
    final errors = _errorLines;
    final warnings = _issues.length - errors.length;
    final lines = _text.text.split('\n');
    final caret = _focus.hasFocus && _text.selection.isValid
        ? '\n'
              .allMatches(_text.text.substring(0, _text.selection.baseOffset))
              .length
        : -1;
    final canApply = _dirty && errors.isEmpty;
    final count = engineOptionLines(_text.text);
    final mono = Tokens.numeric.copyWith(fontSize: 12);
    final phone = SettingsBoardRows.maybeOf(context)?.phone ?? false;
    final hintStyle = Tokens.body.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Each line's message at its end when it fits after the code;
        // under the editor otherwise, never over what was typed.
        final inner = box.maxWidth - (phone ? 24 : 52);
        final scale = MediaQuery.textScalerOf(context);
        double width(String text, TextStyle style) => (TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scale,
          maxLines: 1,
        )..layout()).width;
        final inline = <OptionIssue>[];
        final under = <OptionIssue>[];
        for (final issue in _issues) {
          if (!_firstOn(issue)) continue;
          final line = issue.line - 1 < lines.length
              ? lines[issue.line - 1]
              : '';
          final room = inner - 58 - width(line, _codeStyle()) - 16 - 12;
          (width(issue.message, hintStyle) <= room ? inline : under).add(issue);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              margin: phone
                  ? const EdgeInsets.fromLTRB(12, 0, 12, 0)
                  : const EdgeInsets.fromLTRB(36, 4, 16, 0),
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                color: Tokens.inset,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Tokens.line),
                ),
              ),
              child: Stack(
                children: [
                  Column(
                    children: [
                      for (var i = 0; i < lines.length; i++)
                        _LineBack(issue: _issueOn(i + 1), current: i == caret),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 58 to the code as the board has it: the field sets
                      // its text 4 in.
                      SizedBox(
                        width: 54,
                        child: Column(
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              _Gutter(
                                n: i + 1,
                                issue: _issueOn(i + 1),
                                current: i == caret,
                              ),
                          ],
                        ),
                      ),
                      Expanded(child: _field()),
                    ],
                  ),
                  for (final issue in inline)
                    Positioned(
                      top: (issue.line - 1) * _lineH,
                      right: 12,
                      height: _lineH,
                      child: IgnorePointer(
                        child: Center(
                          child: Text(
                            issue.message,
                            maxLines: 1,
                            style: hintStyle.copyWith(
                              color: issue.error ? Tokens.red : Tokens.amber,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final issue in under)
              Padding(
                padding: phone
                    ? const EdgeInsets.fromLTRB(12, 6, 12, 0)
                    : const EdgeInsets.fromLTRB(36, 6, 16, 0),
                child: Text(
                  'Line ${issue.line} · ${issue.message}',
                  style: hintStyle.copyWith(
                    color: issue.error ? Tokens.red : Tokens.amber,
                  ),
                ),
              ),
            Padding(
              padding: phone
                  ? const EdgeInsets.fromLTRB(12, 8, 12, 0)
                  : const EdgeInsets.fromLTRB(36, 8, 16, 8),
              child: () {
                final counts = Wrap(
                  spacing: 12,
                  children: [
                    Text(count == 1 ? '1 line' : '$count lines', style: mono),
                    if (errors.isNotEmpty)
                      Text(
                        errors.length == 1
                            ? '1 error'
                            : '${errors.length} errors',
                        style: mono.copyWith(color: Tokens.red),
                      ),
                    if (warnings > 0)
                      Text(
                        warnings == 1 ? '1 warning' : '$warnings warnings',
                        style: mono.copyWith(color: Tokens.amber),
                      ),
                  ],
                );
                final fix = errors.isEmpty
                    ? null
                    : Text(
                        fixLinesText(errors),
                        maxLines: phone ? null : 1,
                        overflow: phone ? null : TextOverflow.ellipsis,
                        style: Tokens.body.copyWith(
                          fontSize: 12.5,
                          color: Tokens.fgFaint,
                        ),
                      );
                final buttons = [
                  BoardTextButton(
                    label: 'Revert',
                    onTap: _dirty ? _revert : null,
                  ),
                  BoardTextButton(
                    label: 'Apply on restart',
                    tonal: true,
                    onTap: canApply ? _apply : null,
                  ),
                ];
                // A phone has the width for one of the two lines at a time.
                if (phone) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      counts,
                      ?fix,
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        spacing: 10,
                        children: buttons,
                      ),
                    ],
                  );
                }
                // The counts on the left, the reason and the buttons at the
                // field's right edge: what the two leave free goes between.
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 10,
                  children: [
                    Flexible(child: counts),
                    Flexible(
                      flex: 3,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 10,
                        children: [
                          if (fix != null) Flexible(child: fix),
                          ...buttons,
                        ],
                      ),
                    ),
                  ],
                );
              }(),
            ),
          ],
        );
      },
    );
  }

  static const double _lineH = 24;

  OptionIssue? _issueOn(int line) =>
      _issues.where((i) => i.line == line).firstOrNull;

  bool _firstOn(OptionIssue issue) => identical(_issueOn(issue.line), issue);

  Widget _field() {
    final style = _codeStyle();
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: IntrinsicWidth(
            child: Semantics(
              label: SettingsCatalog.rawOptions.title,
              child: TextField(
                controller: _text,
                focusNode: _focus,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                autocorrect: false,
                enableSuggestions: false,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                style: style,
                strutStyle: StrutStyle(
                  fontFamily: Tokens.mono,
                  fontSize: 13,
                  height: _lineH / 13,
                  forceStrutHeight: true,
                ),
                cursorColor: Tokens.accent,
                cursorWidth: 1.5,
                cursorHeight: 16,
                decoration: const InputDecoration(
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  filled: false,
                ),
                onTapOutside: (_) => _focus.unfocus(),
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp('\t')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle _codeStyle() => TextStyle(
  fontFamily: Tokens.mono,
  fontSize: 13,
  fontWeight: FontWeight.w400,
  height: 24 / 13,
  color: Tokens.fg,
);

/// The line's ground: red under an error, amber under a warning, a
/// shade under the caret's line; a bar on the left for the first two.
class _LineBack extends StatelessWidget {
  const _LineBack({required this.issue, required this.current});

  final OptionIssue? issue;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final mark = issue == null
        ? null
        : issue!.error
        ? Tokens.red
        : Tokens.amber;
    final ground = mark != null
        ? mark.withValues(alpha: issue!.error ? 0.09 : 0.10)
        : current
        ? Tokens.fg.withValues(alpha: 0.035)
        : Colors.transparent;
    return SizedBox(
      height: 24,
      child: ColoredBox(
        color: ground,
        child: Row(
          children: [
            Container(width: 3, color: mark ?? Colors.transparent),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// The line number, and the mark of what is wrong with the line.
class _Gutter extends StatelessWidget {
  const _Gutter({required this.n, required this.issue, required this.current});

  final int n;
  final OptionIssue? issue;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final mark = issue == null
        ? null
        : issue!.error
        ? Tokens.red
        : Tokens.amber;
    return SizedBox(
      height: 24,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                '$n',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: Tokens.mono,
                  fontSize: 12,
                  color: mark ?? (current ? Tokens.fg : Tokens.fgFaint),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 14,
            child: issue == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: GlyphIcon(
                      issue!.error ? Glyphs.lineError : Glyphs.lineWarn,
                      size: 14,
                      color: mark!,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Colours the options as code: the name in medium weight, the value
/// dimmer, comments faint and italic, the part at fault underlined in a
/// wave.
class _OptionsController extends TextEditingController {
  List<OptionIssue> issues = const [];

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    for (final (i, line) in lines.indexed) {
      if (i > 0) spans.add(const TextSpan(text: '\n'));
      final issue = issues.where((e) => e.line == i + 1).firstOrNull;
      spans.addAll(_line(line, issue));
    }
    return TextSpan(style: style, children: spans);
  }

  List<InlineSpan> _line(String line, OptionIssue? issue) {
    if (line.trim().startsWith('#')) {
      return [
        TextSpan(
          text: line,
          style: TextStyle(color: Tokens.fgFaint, fontStyle: FontStyle.italic),
        ),
      ];
    }
    // Each character's style: name, "=", value; then the wave over the
    // part at fault.
    final eq = line.indexOf('=');
    TextStyle base(int at) => eq < 0
        ? const TextStyle()
        : at < eq
        ? const TextStyle(fontWeight: FontWeight.w500)
        : at == eq
        ? const TextStyle()
        : TextStyle(color: Tokens.fgFaint);
    final mark = issue == null
        ? null
        : (issue.error ? Tokens.red : Tokens.amber);
    TextStyle at(int i) {
      final s = base(i);
      if (mark == null || i < issue!.start || i >= issue.end) return s;
      return s.copyWith(
        decoration: TextDecoration.underline,
        decorationStyle: TextDecorationStyle.wavy,
        decorationColor: mark,
      );
    }

    final out = <InlineSpan>[];
    var from = 0;
    for (var i = 1; i <= line.length; i++) {
      if (i == line.length || at(i) != at(from)) {
        out.add(TextSpan(text: line.substring(from, i), style: at(from)));
        from = i;
      }
    }
    return out;
  }
}

/// The engine options row on the board: the title with its Restart tag,
/// the link to mpv's option reference, and the editor.
class EngineOptionsBoardRow extends StatelessWidget {
  const EngineOptionsBoardRow({super.key});

  @override
  Widget build(BuildContext context) {
    final entry = SettingsCatalog.rawOptions;
    return SettingAnchor(
      entry: entry,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BoardSettingRow(
            title: entry.title,
            description: entry.description,
            phoneValue: () {
              final n = SettingsScope.of(context).settings.rawOptions.length;
              return n == 1 ? '1 option' : '$n options';
            }(),
            phoneBody: const EngineOptionsEditor(),
            controls: BoardTextButton(
              label: 'mpv option reference',
              glyph: Glyphs.book,
              onTap: () async {
                await Clipboard.setData(
                  const ClipboardData(text: kMpvOptionsUrl),
                );
                if (context.mounted) {
                  saySetting(context, 'Link to the mpv options copied');
                }
              },
            ),
          ),
          if (!(SettingsBoardRows.maybeOf(context)?.phone ?? false))
            const EngineOptionsEditor(),
        ],
      ),
    );
  }
}
