import 'dart:async';

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/redact.dart';
import '../../util/save_text.dart';
import 'board/log_table.dart' show kLogRowHeight;
import 'command_line_model.dart';
import 'console_line.dart';
import 'console_log.dart';
import 'console_reference.dart';
import 'console_runner.dart';
import 'hook_monitor.dart';
import 'log_follow.dart';
import 'log_view.dart';
import 'property_watches.dart';

/// The tabs of the Console's side panel.
enum ConsoleSideTab { reference, history, watches }

/// Says something to the user, with an undo when there is one.
typedef ConsoleSay = void Function(String message, {VoidCallback? onUndo});

/// The Console behind its two pages, the board's and the phone's: the
/// log, the command line, the Reference and the watches, what crosses
/// them (a line run, the log cleared, copied or saved), and how the page
/// is set. The watches tell their own listeners: they change four times a
/// second, and only their tab shows it.
class ConsoleController extends ChangeNotifier {
  ConsoleController({
    required this.player,
    required ConsoleLog source,
    required LogLevel level,
    required this.say,
    required this.onLevel,
    required int historyMax,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _runner = ConsoleRunner(player),
       reference = ConsoleReference(player),
       watches = PropertyWatches(player, clock: clock),
       log = LogView(level: level) {
    line = CommandLineModel(player, reference: reference, max: historyMax);
    search.addListener(_onSearch);
    log.addAll(source.backlog.map(ConsoleLine.log));
    follow.toEnd();
    for (final part in [log, line, reference]) {
      part.addListener(notifyListeners);
    }
    _subs.addAll([
      source.entries.listen((e) => _add(ConsoleLine.log(e))),
      HookMonitor.of(player).reports.listen((r) => _add(_hookLine(r))),
    ]);
  }

  final PlayerApi player;
  final ConsoleSay say;

  /// Told of a level picked here.
  final ValueChanged<LogLevel> onLevel;
  final DateTime Function() _clock;
  final ConsoleRunner _runner;
  final _subs = <StreamSubscription<dynamic>>[];
  bool _disposed = false;

  final LogView log;
  final follow = LogFollow();
  late final CommandLineModel line;
  final ConsoleReference reference;
  final PropertyWatches watches;

  final search = TextEditingController();
  final searchFocus = FocusNode(debugLabel: 'console search');
  final logFocus = FocusNode(debugLabel: 'console log');
  final historyFilter = TextEditingController();

  /// Shared by the command field and the popup, so a tap on either counts
  /// as inside; a tap on the log closes the popup.
  final inputGroup = Object();
  final logKey = GlobalKey();
  final fieldKey = GlobalKey();

  // ---- how the page is set ------------------------------------------

  /// The page is the board's; else the phone's. Set by the view as it
  /// builds.
  bool board = false;

  /// The side panel: shown, hidden, or as the width decides (null).
  bool? side;
  ConsoleSideTab tab = ConsoleSideTab.reference;

  /// The phone shows [tab] in the log's place.
  bool paneShown = false;

  /// The phone's search line was opened.
  bool _searchOpen = false;

  /// The Reference's help is unfolded.
  bool helpOpen = false;

  /// Long lines wrap: on a phone unless told not to.
  bool get wrap => board ? _wrap : _stackWrap;
  bool _wrap = false, _stackWrap = true;

  void toggleWrap() {
    board ? _wrap = !_wrap : _stackWrap = !_stackWrap;
    notifyListeners();
  }

  void showSide(bool on) {
    side = on;
    notifyListeners();
  }

  void showTab(ConsoleSideTab t) {
    tab = t;
    notifyListeners();
  }

  /// F1: the side panel on the Reference.
  void showReference() {
    side = true;
    showTab(ConsoleSideTab.reference);
  }

  /// On a phone, [t]'s page or the log (null).
  void showPane(ConsoleSideTab? t) {
    paneShown = t != null;
    if (t != null) tab = t;
    notifyListeners();
  }

  void toggleHelp() {
    helpOpen = !helpOpen;
    notifyListeners();
  }

  void toggleFollow() {
    follow.following = !follow.following;
    notifyListeners();
    follow.toEnd();
  }

  // ---- the log ------------------------------------------------------

  void _add(ConsoleLine l) {
    if (_disposed) return;
    log.add(l);
    follow.toEnd();
  }

  static ConsoleLine _hookLine(HookReport r) {
    final hook = 'hook ${r.event.hook.mpvValue} (id ${r.event.id})';
    return r.continued
        ? ConsoleLine(ConsoleLineKind.output, '$hook, continued')
        : ConsoleLine(
            ConsoleLineKind.error,
            '$hook could not be continued; mpv waits for its timeout',
          );
  }

  void pickLevel(LogLevel level) {
    log
      ..only = null
      ..level = level;
    // The display filter alone cannot show lines mpv never sent.
    player.setLogLevel(level);
    onLevel(level);
  }

  /// Shows [level] alone, or every one again.
  void toggleOnly(LogLevel level) =>
      log.only = log.only == level ? null : level;

  /// Picks row [i] by a tap on a phone: the log stays where it is.
  void pickByTouch(int i) {
    follow.following = false;
    log.pickByTouch(i);
  }

  /// Empties the log, with an undo that puts the lines back before the
  /// ones that came since.
  void clear() {
    if (log.isEmpty) return;
    final cleared = log.clear();
    say(
      'Log cleared, ${cleared.length} lines',
      onUndo: () {
        if (!_disposed) log.restore(cleared);
      },
    );
  }

  static String _textOf(List<ConsoleLine> lines) =>
      lines.map((l) => l.plain).join('\n');

  /// Copies [text] and says [said].
  Future<void> copy(String text, String said) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!_disposed) say(said);
  }

  Future<void> copyLog() async {
    final lines = log.shown.lines;
    if (lines.isEmpty) {
      say('Nothing to copy');
      return;
    }
    await copy(_textOf(lines), 'Log copied, ${lines.length} lines');
  }

  Future<void> copyPicked() async {
    final lines = log.picked;
    if (lines.isEmpty) return;
    await copy(
      _textOf(lines),
      lines.length == 1 ? 'Line copied' : 'Copied ${lines.length} lines',
    );
  }

  Future<void> saveLog() async {
    final lines = log.shown.lines;
    if (lines.isEmpty) {
      say('Nothing to save');
      return;
    }
    final SaveOutcome done;
    try {
      done = await saveText(
        name: 'mpv-studio-log.txt',
        contents: '${_textOf(lines)}\n',
        type: const XTypeGroup(label: 'Text', extensions: ['txt', 'log']),
        mimeType: 'text/plain',
      );
    } catch (e) {
      // A folder it may not write in, a full disk: said, not thrown.
      if (!_disposed) say('Could not save the log: $e');
      return;
    }
    if (!_disposed && done == SaveOutcome.saved) {
      say('Log saved, ${lines.length} lines');
    }
  }

  // ---- the search ---------------------------------------------------

  /// The phone's search line shows.
  bool get searching => _searchOpen || !log.search.isEmpty;

  void _onSearch() {
    if (search.text == log.search.query) return;
    log.search = log.search.copyWith(query: search.text);
  }

  void toggleCase() => log.search = log.search.copyWith(
    caseSensitive: !log.search.caseSensitive,
  );

  void toggleRegex() =>
      log.search = log.search.copyWith(regex: !log.search.regex);

  void openSearch() {
    _searchOpen = true;
    paneShown = false;
    notifyListeners();
    searchFocus.requestFocus();
  }

  void closeSearch() {
    search.clear();
    searchFocus.unfocus();
    _searchOpen = false;
    notifyListeners();
  }

  /// Moves to the next hit ([delta] 1) or the previous one (-1), and
  /// brings its line into view.
  void step(int delta) {
    final at = log.step(delta);
    if (at == null) return;
    follow.following = false;
    notifyListeners();
    follow.reveal(at, rowHeight: board && !wrap ? kLogRowHeight : null);
  }

  // ---- commands -----------------------------------------------------

  /// Runs [raw]: the line and its answers in the log, without the
  /// credentials a URL in them carries, and in the history.
  Future<void> run(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    // Its answer comes in the log.
    paneShown = false;
    final at = _clock();
    _add(ConsoleLine(ConsoleLineKind.input, redactSecrets(text), at: at));
    line.sent(text);
    final results = await _runner.run(text);
    for (final r in results) {
      _add(
        ConsoleLine(
          switch (r.kind) {
            ConsoleResultKind.output => ConsoleLineKind.output,
            ConsoleResultKind.routed => ConsoleLineKind.routed,
            ConsoleResultKind.error => ConsoleLineKind.error,
          },
          redactSecrets(r.text),
          at: _clock(),
        ),
      );
    }
    if (_disposed) return;
    line.history.record(text, at, results);
    reference.expire();
    notifyListeners();
  }

  void togglePin(String command) {
    line.history.togglePin(command);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    log.dispose();
    follow.dispose();
    line.dispose();
    reference.dispose();
    watches.dispose();
    search.dispose();
    searchFocus.dispose();
    logFocus.dispose();
    historyFilter.dispose();
    super.dispose();
  }
}
