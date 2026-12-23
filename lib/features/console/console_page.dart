import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/phone_more.dart';
import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/player_scope.dart';
import '../../ui/glyphs.dart';
import '../../ui/undo.dart' show isEditingText;
import '../settings/setting_anchor.dart';
import '../settings/settings_catalog.dart';
import 'board/command_line.dart';
import 'board/console_side.dart';
import 'board/console_toolbar.dart';
import 'board/log_table.dart';
import 'command_catalog.dart';
import 'console_tokenizer.dart';
import 'log_search.dart';
import 'property_reference.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../util/reactive.dart';
import '../../util/save_text.dart';
import '../effects/board/fx_parts.dart' show FxIconButton;
import 'completion_engine.dart';
import 'console_log.dart';
import 'console_runner.dart';
import 'hook_monitor.dart';
import 'console_line.dart';
import '../../ui/widgets/studio_snack.dart';
import '../../ui/widgets/meta_line.dart';

part 'board/console_board_view.dart';
part 'board/console_phone.dart';

/// The engine console of the app's player.
class ConsolePage extends StatelessWidget {
  const ConsolePage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = PlayerScope.settingsOf(context);
    // One log level for the app: the setting's, recorded from here too,
    // and followed when Settings changes it.
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) => ConsoleView(
        player: PlayerScope.of(context),
        log: PlayerScope.consoleLogOf(context),
        level: settings.logLevel,
        onLevel: settings.recordLogLevel,
        onSetting: (id) {
          SettingsFocus.requested.value = id;
          StatefulNavigationShell.maybeOf(
            context,
          )?.goBranch(Section.settings.index);
        },
      ),
    );
  }
}

/// The engine console: the live mpv and library log with a command line.
/// Type a raw mpv command (`seek 30`), `get`, `getnode` or `set` a
/// property, `hooks on`, or `help`; answers land inline. Commands that
/// change what plays go through the Player API (see [ConsoleRunner]).
///
/// The command line completes from mpv's own model ([CompletionEngine]):
/// commands, then properties and options, then values. The level filter
/// also raises mpv's runtime log level, so the log can show everything
/// from errors down to trace.
class ConsoleView extends StatefulWidget {
  const ConsoleView({
    super.key,
    required this.player,
    required this.log,
    this.level = LogLevel.info,
    this.onLevel,
    this.onSetting,
    this.clock,
  });

  final PlayerApi player;

  /// The log captured since launch, so the Console starts with it.
  final ConsoleLog log;

  /// The log level to start at: the one the engine runs at.
  final LogLevel level;

  /// Records a level picked here, the app's single log level setting.
  final ValueChanged<LogLevel>? onLevel;

  /// Opens a setting by its id: the Reference's link to the setting that
  /// changes a property.
  final ValueChanged<String>? onSetting;

  /// The time of the commands and their answers; now when not given.
  final DateTime Function()? clock;

  /// The most commands the history keeps.
  static const historyMax = 200;

  @override
  State<ConsoleView> createState() => _ConsoleViewState();
}

class _ConsoleViewState extends State<ConsoleView>
    with StreamListenerState<ConsoleView> {
  static const _max = 2000;

  late final CompletionEngine _completion;
  late final ConsoleRunner _runner;

  final _lines = Queue<ConsoleLine>();

  /// What [_lines] held when the board last counted them, and the counts.
  (int, ConsoleLine?, ConsoleLine?) _talliedFor = (-1, null, null);
  Map<LogLevel, int> _tally = const {};
  List<String> _modulesSeen = const [];
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _search = TextEditingController();
  late final DateTime Function() _clock = widget.clock ?? DateTime.now;

  // ---- the board's state -----------------------------------------
  final _searchFocus = FocusNode(debugLabel: 'console search');
  final _logFocus = FocusNode(debugLabel: 'console log');
  LogSearch _find = LogSearch.none;
  int _hit = 0;

  /// The hit stepped to, by its line: it stays when old lines drop off
  /// the top and the hits' numbers move.
  ({ConsoleLine line, LogField field, TextRange range})? _hitOn;
  bool _onlyMatching = false;
  bool _wrap = false;

  /// The phone's own: long lines wrap there unless told not to.
  bool _stackWrap = true;

  /// The phone's search line is open.
  bool _searchOpen = false;

  /// The phone shows [_tab] in the log's place.
  bool _paneShown = false;
  Set<String>? _modules;
  LogLevel? _only;
  ConsoleLine? _anchor;
  ConsoleLine? _extent;

  /// The side panel: shown, hidden, or as the width decides (null).
  bool? _side;
  ConsoleSideTab _tab = ConsoleSideTab.reference;
  bool _help = false;
  final _runs = <HistoryItem>[];
  final _pinned = <String>[];
  final _historyFilter = TextEditingController();
  final _gists = <String, PropertyGist>{};
  ReferenceInfo? _reference;
  String? _referenceFor;
  int _referenceSeq = 0;
  final _watches = <String>[
    'time-pos',
    'audio-params',
    'demuxer-cache-duration',
    'cache-buffering-state',
    'volume',
  ];
  final _watched = <String, ({String value, double? fraction, DateTime at})>{};
  Timer? _watchTimer;

  /// A reading of the watches is on its way: the next tick waits for it.
  bool _watchReading = false;
  final _fieldKey = GlobalKey();
  final _logBoxKey = GlobalKey();
  bool _boardShown = false;
  late final FocusNode _inputFocus = FocusNode(onKeyEvent: _onKey);

  // Shared by the command field and the popup so a tap on either counts
  // as inside; a tap on the log closes the popup.
  final _inputGroup = Object();

  /// The selected verbosity: the level asked of mpv and the display floor.
  /// Starts at the engine's configured level.
  late LogLevel _level = widget.level;
  bool _autoscroll = true;
  bool _scrollScheduled = false;

  CompletionResult _result = CompletionResult.empty;
  int _selected = 0;
  int _computeSeq = 0;

  /// Earlier lines, recalled with Up and Down when the popup is closed:
  /// each once, the newest [historyMax].
  final _history = <String>[];

  /// `_history.length` stands for the line being typed.
  int _historyIndex = 0;

  /// The line being typed when Up went into the history, back on Down.
  String _draft = '';

  /// Whether the popup came from typing: then Up and Down move in it.
  /// A popup from a click or a recalled line leaves them to the history.
  bool _typed = false;

  void _takeRequest() {
    final line = ConsoleRequest.pending.value;
    if (line == null) return;
    ConsoleRequest.pending.value = null;
    _run(line);
  }

  @override
  void onSubscribe() {
    _completion = CompletionEngine(widget.player)..warmUp();
    _runner = ConsoleRunner(widget.player);
    ConsoleRequest.pending.removeListener(_takeRequest);
    ConsoleRequest.pending.addListener(_takeRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeRequest();
    });
    _search.addListener(_onFind);
    for (final e in widget.log.backlog) {
      _lines.addLast(ConsoleLine.log(e));
    }
    _scheduleScrollToEnd();
    listen(widget.log.entries, (e) => _add(ConsoleLine.log(e)));
    listen(
      HookMonitor.of(widget.player).reports,
      (r) => _add(
        r.continued
            ? ConsoleLine(
                ConsoleLineKind.output,
                'hook ${r.event.hook.mpvValue} (id ${r.event.id}), continued',
              )
            : ConsoleLine(
                ConsoleLineKind.error,
                'hook ${r.event.hook.mpvValue} (id ${r.event.id}) could not '
                'be continued; mpv waits for its timeout',
              ),
      ),
    );
  }

  @override
  void didUpdateWidget(ConsoleView old) {
    super.didUpdateWidget(old);
    // The level changed in Settings while the Console stayed alive.
    if (old.level != widget.level && widget.level != _level) {
      setState(() => _level = widget.level);
    }
  }

  @override
  void dispose() {
    ConsoleRequest.pending.removeListener(_takeRequest);
    _scroll.dispose();
    _input.dispose();
    _search.dispose();
    _inputFocus.dispose();
    _searchFocus.dispose();
    _logFocus.dispose();
    _historyFilter.dispose();
    _watchTimer?.cancel();
    super.dispose();
  }

  // ---- log buffer --------------------------------------------------

  void _add(ConsoleLine line) {
    if (!mounted) return;
    setState(() {
      _lines.addLast(line);
      while (_lines.length > _max) {
        _lines.removeFirst();
      }
    });
    _scheduleScrollToEnd();
  }

  /// Jumps to the newest line after the next frame, once per frame however
  /// many lines arrive in it.
  void _scheduleScrollToEnd() {
    if (!_autoscroll || _scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      _jumpToEnd(3);
    });
  }

  /// Jumps to the end of the log. The lazy list only estimates its length
  /// until the rows near the end are laid out, and a wrapped row is taller
  /// than the estimate, so the jump repeats on the next frames (up to
  /// [tries] times) until it lands on the real end and the last line sits
  /// above the card's padding, not under the edge.
  void _jumpToEnd(int tries) {
    if (!mounted || !_autoscroll || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent) return;
    _scroll.jumpTo(position.maxScrollExtent);
    if (tries > 1) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jumpToEnd(tries - 1),
      );
    }
  }

  /// Updates the board's state; for the part's extension.
  void _update(VoidCallback f) {
    if (mounted) setState(f);
  }

  void _setLevel(LogLevel level) {
    setState(() => _level = level);
    // The display filter alone cannot show lines mpv never sent.
    widget.player.setLogLevel(level);
    widget.onLevel?.call(level);
  }

  /// Empties the log, with an undo that puts the lines back before the
  /// ones that came since.
  void _clear() {
    if (_lines.isEmpty) return;
    final cleared = List.of(_lines);
    setState(() {
      _lines.clear();
      _anchor = _extent = null;
    });
    _say(
      'Log cleared, ${cleared.length} lines',
      onUndo: () {
        if (!mounted) return;
        setState(() {
          final since = List.of(_lines);
          _lines
            ..clear()
            ..addAll(cleared)
            ..addAll(since);
          while (_lines.length > _max) {
            _lines.removeFirst();
          }
        });
      },
    );
  }

  Future<void> _copyAll() async {
    final lines = _boardModel().lines;
    final text = lines.map((l) => l.plain).join('\n');
    if (text.isEmpty) {
      _say('Nothing to copy');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _say('Log copied, ${lines.length} lines');
  }

  // ---- commands ----------------------------------------------------

  Future<void> _run(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    // Its answer comes in the log.
    _paneShown = false;
    _add(ConsoleLine(ConsoleLineKind.input, text, at: _clock()));
    _history
      ..remove(text)
      ..add(text);
    if (_history.length > ConsoleView.historyMax) {
      _history.removeRange(0, _history.length - ConsoleView.historyMax);
    }
    _historyIndex = _history.length;
    _input.clear();
    _closePopup();
    _inputFocus.requestFocus();
    final at = _clock();
    final results = await _runner.run(text);
    for (final r in results) {
      _add(
        ConsoleLine(
          switch (r.kind) {
            ConsoleResultKind.output => ConsoleLineKind.output,
            ConsoleResultKind.routed => ConsoleLineKind.routed,
            ConsoleResultKind.error => ConsoleLineKind.error,
          },
          r.text,
          at: _clock(),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _record(text, at, results));
  }

  // ---- completion --------------------------------------------------

  Future<void> _recompute({
    bool acceptSingle = false,
    VoidCallback? onNone,
  }) async {
    final text = _input.text;
    final cursor = _input.selection.baseOffset < 0
        ? text.length
        : _input.selection.baseOffset;
    final seq = ++_computeSeq;
    // Empty input is valid: it lists every command.
    final result = await _completion.compute(text, cursor);
    if (!mounted || seq != _computeSeq) return; // a newer keystroke won
    _fetchGists(result);
    _follow(text, cursor, result);
    if (onNone != null && result.suggestions.isEmpty) {
      onNone();
      return;
    }
    if (acceptSingle && result.suggestions.length == 1) {
      _result = result;
      _accept(0);
      return;
    }
    setState(() {
      _result = result;
      if (_selected >= result.suggestions.length || _selected < 0) {
        _selected = 0;
      }
    });
  }

  void _closePopup() {
    if (_result.isEmpty) return;
    setState(() {
      _result = CompletionResult.empty;
      _selected = 0;
    });
  }

  /// A tap outside the field and the popup: close the popup and drop the
  /// focus.
  void _dismiss() {
    _closePopup();
    if (_inputFocus.hasFocus) _inputFocus.unfocus();
  }

  void _moveSelection(int delta) {
    final n = _result.suggestions.length;
    if (n == 0) return;
    setState(() => _selected = (_selected + delta) % n);
    _follow(_input.text, _input.selection.baseOffset, _result);
  }

  void _accept(int index) {
    final s = _result.suggestions[index];
    final text = _input.text;
    // Values usually end the line; commands and properties get a space so
    // the next argument can be typed (or completed) straight away.
    final trailing = s.kind == SuggestionKind.value ? '' : ' ';
    final prefix = text.substring(0, _result.tokenStart);
    final suffix = text.substring(_result.tokenEnd);
    final composed = '$prefix${s.insertText}$trailing$suffix';
    final caret = prefix.length + s.insertText.length + trailing.length;
    _input.value = TextEditingValue(
      text: composed,
      selection: TextSelection.collapsed(offset: caret),
    );
    _inputFocus.requestFocus();
    _recompute();
  }

  void _recallHistory(int delta) {
    if (_history.isEmpty) return;
    final next = (_historyIndex + delta).clamp(0, _history.length);
    if (next == _historyIndex) return;
    if (_historyIndex == _history.length) _draft = _input.text;
    _historyIndex = next;
    _typed = false;
    final text = next == _history.length ? _draft : _history[next];
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    // The hint and the side panel follow the recalled command.
    _recompute();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final popupOpen = _result.suggestions.isNotEmpty;
    if (key == LogicalKeyboardKey.tab) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        return KeyEventResult.ignored;
      }
      if (popupOpen) {
        _accept(_selected);
      } else if (_input.text.trim().isEmpty) {
        // An empty line has nothing to complete: Tab moves on.
        node.nextFocus();
      } else {
        // Nothing to complete: Tab moves on, like everywhere else.
        _recompute(acceptSingle: true, onNone: node.nextFocus);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && popupOpen) {
      _closePopup();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter && popupOpen) {
      // Enter runs the line; the suggestions are not picked by it.
      _closePopup();
      return KeyEventResult.ignored;
    }
    final inPopup = popupOpen && _typed;
    if (key == LogicalKeyboardKey.arrowDown) {
      inPopup ? _moveSelection(1) : _recallHistory(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      inPopup ? _moveSelection(-1) : _recallHistory(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space &&
        HardwareKeyboard.instance.isControlPressed) {
      // The full list on demand, to move through with the arrows.
      _typed = true;
      _recompute();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- build -------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    // The design board's page: wide, with a pointer.
    _boardShown = layout.isPointer && !layout.width.below(WidthClass.expanded);
    return _boardShown ? _board(context) : _column(context);
  }
}

/// A line for the Console to run, from elsewhere (the command palette's
/// ">" commands): the Console runs it, in its history and its log, as
/// soon as it shows.
abstract final class ConsoleRequest {
  static final pending = ValueNotifier<String?>(null);
}
