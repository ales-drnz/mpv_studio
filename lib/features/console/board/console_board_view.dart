part of '../console_page.dart';

/// What the board's log shows: the lines, the search hits in them and the
/// current one.
typedef _BoardModel = ({
  List<ConsoleLine> lines,
  List<LogMatch> matches,
  int? hit,
});

/// The commands whose first argument is a property.
const _propertyCommands = {
  'set',
  'add',
  'cycle',
  'multiply',
  'del',
  'get',
  'getnode',
};

/// The Console as the design board draws it: one toolbar (levels with
/// their counts, the search, the modules, Follow, ⋯, the side panel),
/// the log in columns, the command line with its completion at the
/// caret, and the side panel's Reference, History and Watches.
extension _Board on _ConsoleViewState {
  // ---- feedback -----------------------------------------------------

  /// Says [message] in the status bar on the board, a snack elsewhere.
  void _say(String message, {VoidCallback? onUndo}) {
    final notes = StatusNotesScope.read(context);
    if (_boardShown && notes != null) {
      notes.show(message, onUndo: onUndo);
    } else {
      showStudioSnack(
        context,
        message,
        duration: Duration(seconds: onUndo == null ? 2 : 4),
        actionLabel: onUndo == null ? null : 'Undo',
        onAction: onUndo,
      );
    }
  }

  // ---- the lines ----------------------------------------------------

  bool _levelShows(ConsoleLine l) {
    if (l.kind != ConsoleLineKind.log) return true;
    final only = _only;
    if (only != null) {
      return logSeverity(l.level).clamp(1, 8) == logSeverity(only);
    }
    if (_level == LogLevel.off) return false;
    return logSeverity(l.level) <= logSeverity(_level);
  }

  _BoardModel _boardModel() {
    final modules = _modules;
    final base = [
      for (final l in _lines)
        if (_levelShows(l) && (modules == null || modules.contains(l.module)))
          l,
    ];
    var lines = base;
    var matches = _find.matchesIn(base);
    if (_onlyMatching && !_find.isEmpty) {
      final keep = {for (final m in matches) m.line};
      lines = [
        for (final (i, l) in base.indexed)
          if (keep.contains(i)) l,
      ];
      matches = _find.matchesIn(lines);
    }
    int? hit;
    if (matches.isNotEmpty) {
      final on = _hitOn;
      final i = on == null
          ? -1
          : matches.indexWhere(
              (m) =>
                  identical(lines[m.line], on.line) &&
                  m.field == on.field &&
                  m.range == on.range,
            );
      hit = i >= 0 ? i : _hit.clamp(0, matches.length - 1);
    }
    return (lines: lines, matches: matches, hit: hit);
  }

  /// The counts and the modules, worked out again only when the lines
  /// changed: the first, the last or how many.
  void _tallyLines() {
    final first = _lines.isEmpty ? null : _lines.first;
    final last = _lines.isEmpty ? null : _lines.last;
    final (n, f, l) = _talliedFor;
    if (n == _lines.length && identical(f, first) && identical(l, last)) {
      return;
    }
    _talliedFor = (_lines.length, first, last);
    final counts = <LogLevel, int>{};
    final modules = <String>{};
    for (final l in _lines) {
      modules.add(l.module);
      if (l.kind != ConsoleLineKind.log) continue;
      final level = l.level == LogLevel.fatal ? LogLevel.error : l.level;
      counts[level] = (counts[level] ?? 0) + 1;
    }
    _tally = counts;
    _modulesSeen = modules.toList()..sort();
  }

  /// The log lines by level, fatal counted with the errors.
  Map<LogLevel, int> _counts() {
    _tallyLines();
    return _tally;
  }

  List<String> _moduleNames() {
    _tallyLines();
    return _modulesSeen;
  }

  void _onFind() {
    if (_search.text == _find.query) return;
    _update(() {
      _find = _find.copyWith(query: _search.text);
      _hit = 0;
      _hitOn = null;
    });
  }

  void _toggleCase() => _update(() {
    _find = _find.copyWith(caseSensitive: !_find.caseSensitive);
    _hit = 0;
    _hitOn = null;
  });

  void _toggleRegex() => _update(() {
    _find = _find.copyWith(regex: !_find.regex);
    _hit = 0;
    _hitOn = null;
  });

  String get _emptyTitle =>
      _lines.isEmpty ? 'No log output yet' : 'No line shows';

  String get _emptyMessage => _lines.isEmpty
      ? 'Type help to start.'
      : 'The level, the modules or the search leave every line out.';

  /// Moves to the next hit ([delta] 1) or the previous one (-1), and
  /// brings its line into view.
  void _step(int delta) {
    final model = _boardModel();
    final n = model.matches.length;
    if (n == 0) return;
    final next = ((model.hit ?? 0) + delta) % n;
    final m = model.matches[next];
    _update(() {
      _hit = next;
      _hitOn = (line: model.lines[m.line], field: m.field, range: m.range);
      _autoscroll = false;
    });
    _reveal(model.matches[next].line);
  }

  void _reveal(int line) {
    if (!_boardShown || _wrap) {
      _revealTall(line);
      return;
    }
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final top = 4 + line * kLogRowHeight;
    if (top >= p.pixels &&
        top + kLogRowHeight <= p.pixels + p.viewportDimension) {
      return;
    }
    _scroll.jumpTo(
      (top - p.viewportDimension / 2 + kLogRowHeight / 2).clamp(
        0,
        p.maxScrollExtent,
      ),
    );
  }

  /// Brings [line] into view among rows of any height: where a row is
  /// off the screen is known once it is laid out, so this nears it by the
  /// rows it sees, a frame at a time, up to [tries].
  void _revealTall(int line, {int tries = 12}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      final list = _rowsOf(p.context.storageContext.findRenderObject());
      final first = list?.firstChild, last = list?.lastChild;
      if (list == null || first == null || last == null) return;
      final from = list.indexOf(first), to = list.indexOf(last);
      void jump(double to) => _scroll.jumpTo(to.clamp(0, p.maxScrollExtent));
      if (line >= from && line <= to) {
        var row = first;
        while (list.indexOf(row) < line) {
          row = list.childAfter(row)!;
        }
        final top = (list.childScrollOffset(row) ?? 0) + 4;
        final h = row.size.height;
        if (top < p.pixels || top + h > p.pixels + p.viewportDimension) {
          jump(top - (p.viewportDimension - h) / 2);
        }
        return;
      }
      if (tries == 0) return;
      final span =
          (list.childScrollOffset(last) ?? 0) -
          (list.childScrollOffset(first) ?? 0) +
          last.size.height;
      jump(p.pixels + (line - (from + to) / 2) * span / (to - from + 1));
      _revealTall(line, tries: tries - 1);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  static RenderSliverMultiBoxAdaptor? _rowsOf(RenderObject? at) {
    if (at is RenderSliverMultiBoxAdaptor) return at;
    RenderSliverMultiBoxAdaptor? found;
    at?.visitChildren((c) => found ??= _rowsOf(c));
    return found;
  }

  void _tapRow(List<ConsoleLine> lines, int i) {
    _logFocus.requestFocus();
    final l = lines[i];
    _update(() {
      if (HardwareKeyboard.instance.isShiftPressed && _anchor != null) {
        _extent = l;
      } else if (_anchor == l && _extent == l) {
        _anchor = _extent = null;
      } else {
        _anchor = _extent = l;
      }
    });
  }

  /// The rows selected, as indices in [lines].
  (int, int)? _selection(List<ConsoleLine> lines) {
    if (_anchor == null) return null;
    final a = lines.indexOf(_anchor!);
    final b = lines.indexOf(_extent ?? _anchor!);
    if (a < 0 || b < 0) return null;
    return a <= b ? (a, b) : (b, a);
  }

  Future<void> _copySelection() async {
    final lines = _boardModel().lines;
    final sel = _selection(lines);
    if (sel == null) return;
    final picked = lines.sublist(sel.$1, sel.$2 + 1);
    await Clipboard.setData(
      ClipboardData(text: picked.map((l) => l.plain).join('\n')),
    );
    if (!mounted) return;
    _say(picked.length == 1 ? 'Line copied' : 'Copied ${picked.length} lines');
  }

  void _pickLevel(LogLevel l) {
    _update(() => _only = null);
    _setLevel(l);
  }

  void _pickOnly(LogLevel l) => _update(() => _only = _only == l ? null : l);

  // ---- the ⋯ menu ---------------------------------------------------

  Future<void> _more(BuildContext anchor) async {
    final picked = await showStudioMenu<String>(
      anchor,
      items: [
        const StudioMenuItem(
          value: 'copy',
          label: 'Copy visible lines',
          icon: Icons.copy_rounded,
        ),
        // A phone has no save dialog: there the log is copied.
        if (savesToFile)
          const StudioMenuItem(
            value: 'save',
            label: 'Save as file…',
            icon: Icons.save_alt_rounded,
          ),
        StudioMenuItem(
          value: 'clear',
          label: 'Clear the log',
          icon: Icons.delete_outline_rounded,
          enabled: _lines.isNotEmpty,
          destructive: true,
        ),
        StudioMenuItem(
          value: 'matching',
          label: 'Only matching lines',
          icon: _onlyMatching ? Icons.check_rounded : Icons.filter_list_rounded,
        ),
        StudioMenuItem(
          value: 'wrap',
          label: 'Wrap long lines',
          icon: (_boardShown ? _wrap : _stackWrap)
              ? Icons.check_rounded
              : Icons.wrap_text_rounded,
        ),
        for (final l in const [LogLevel.off, LogLevel.fatal, LogLevel.trace])
          StudioMenuItem(
            value: 'level:${l.mpvValue}',
            label: 'Level: ${levelName(l)}',
            icon: _level == l && _only == null
                ? Icons.check_rounded
                : Icons.tune_rounded,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'copy':
        await _copyAll();
      case 'save':
        await _saveLog();
      case 'clear':
        _clear();
      case 'matching':
        _update(() => _onlyMatching = !_onlyMatching);
      case 'wrap':
        _update(() => _boardShown ? _wrap = !_wrap : _stackWrap = !_stackWrap);
      default:
        final value = picked.substring('level:'.length);
        _pickLevel(LogLevel.values.firstWhere((l) => l.mpvValue == value));
    }
  }

  Future<void> _saveLog() async {
    final lines = _boardModel().lines;
    if (lines.isEmpty) {
      _say('Nothing to save');
      return;
    }
    final SaveOutcome done;
    try {
      done = await saveText(
        name: 'mpv-studio-log.txt',
        contents: '${lines.map((l) => l.plain).join('\n')}\n',
        type: const XTypeGroup(label: 'Text', extensions: ['txt', 'log']),
        mimeType: 'text/plain',
      );
    } catch (e) {
      // A folder it may not write in, a full disk: said, not thrown.
      if (mounted) _say('Could not save the log: $e');
      return;
    }
    if (mounted && done == SaveOutcome.saved) {
      _say('Log saved, ${lines.length} lines');
    }
  }

  // ---- history -------------------------------------------------------

  void _record(String line, DateTime at, List<ConsoleResult> results) {
    final failed = results.any((r) => r.kind == ConsoleResultKind.error);
    final first = results.isEmpty ? 'done' : _gist(results.first);
    _runs.insert(
      0,
      HistoryItem(
        line: line,
        at: at,
        ok: !failed,
        summary: results.length > 1
            ? '$first (+${results.length - 1} lines)'
            : first,
      ),
    );
    if (_runs.length > 200) _runs.removeLast();
    _referenceFor = null;
  }

  /// A command's answer in a few words: a structured value by its size,
  /// the engine's refusal of a filter by where to go instead.
  static String _gist(ConsoleResult r) {
    if (r.kind == ConsoleResultKind.error &&
        r.text.contains('owned by the effects chain')) {
      return 'Refused by the engine: use Effects';
    }
    final value = RegExp(r'^\S+ = (.*)$', dotAll: true).firstMatch(r.text);
    if (value != null) {
      try {
        final node = jsonDecode(value.group(1)!);
        if (node is Map) return 'returned a map, ${node.length} keys';
        if (node is List) return 'returned a list, ${node.length} items';
      } on FormatException {
        // Plain text: said as it is.
      }
    }
    return r.text;
  }

  void _putLine(String line) {
    _historyIndex = _history.length;
    _input.value = TextEditingValue(
      text: line,
      selection: TextSelection.collapsed(offset: line.length),
    );
    _inputFocus.requestFocus();
    _typed = false;
    _recompute();
  }

  void _pin(String line) => _update(() {
    if (!_pinned.remove(line)) _pinned.add(line);
  });

  // ---- what mpv says of a property ------------------------------------

  Future<String?> _raw(String name) async {
    try {
      return await widget.player.getRawProperty(name);
    } catch (_) {
      return null;
    }
  }

  void _fetchGists(CompletionResult result) {
    final names = [
      for (final s in result.suggestions.take(12))
        if (s.kind == SuggestionKind.property) s.label,
    ];
    for (final name in names) {
      unawaited(() async {
        final type = await _raw('option-info/$name/type') ?? '';
        final raw = await _raw(name);
        if (!mounted) return;
        _update(
          () => _gists[name] = (type: type, value: _gistValue(name, type, raw)),
        );
      }());
    }
  }

  static String _gistValue(String name, String type, String? raw) {
    if (raw == null) return '—';
    if (raw.isEmpty) {
      return type.startsWith('Key/value') || type == 'Object' ? '—' : '""';
    }
    final zero = kPropertyDocs[name]?.zero;
    if (zero != null && num.tryParse(raw) == 0) return '0 ($zero)';
    return _number(raw);
  }

  /// A number as the board writes it: groups of three past four digits,
  /// no trailing zeros.
  static String _number(String raw) {
    final v = num.tryParse(raw.trim());
    if (v == null) return raw;
    if (v == v.roundToDouble() && v.abs() < 1e15) {
      final digits = v.round().abs().toString();
      if (digits.length <= 4) return v.round().toString();
      final groups = <String>[];
      for (var end = digits.length; end > 0; end -= 3) {
        groups.insert(0, digits.substring(end - 3 < 0 ? 0 : end - 3, end));
      }
      return '${v < 0 ? '-' : ''}${groups.join(' ')}';
    }
    var s = v.toStringAsFixed(3);
    while (s.endsWith('0')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  // ---- the Reference ---------------------------------------------------

  /// Points the Reference at the word under the caret, or at the
  /// suggestion picked while the completion shows.
  void _follow(String text, int cursor, CompletionResult result) {
    final at = cursor < 0 ? text.length : cursor.clamp(0, text.length);
    String? property;
    String? kindWord;
    MpvCommand? command;
    final list = result.suggestions;
    if (list.isNotEmpty) {
      final s = list[_selected.clamp(0, list.length - 1)];
      switch (s.kind) {
        case SuggestionKind.property:
          property = s.label;
          kindWord = s.detail;
        case SuggestionKind.command:
          command = _commandNamed(s.label);
        case SuggestionKind.value:
          break;
      }
    }
    if (property == null && command == null) {
      final tokens = scanConsoleLine(text, lenient: true);
      var skip = 0;
      while (skip < tokens.length &&
          kCommandPrefixes.contains(tokens[skip].value)) {
        skip++;
      }
      final words = tokens.sublist(skip);
      final under = words.indexWhere((t) => t.start <= at && at <= t.end);
      if (words.length > 1 &&
          _propertyCommands.contains(words.first.value) &&
          under != 0) {
        property = words[1].value;
      } else if (words.isNotEmpty) {
        command = _commandNamed(words.first.value);
      }
    }
    final key = property != null
        ? 'p:$property'
        : command != null
        ? 'c:${command.name}'
        : null;
    if (key == _referenceFor) return;
    _referenceFor = key;
    final seq = ++_referenceSeq;
    if (key == null) {
      _update(() => _reference = null);
      return;
    }
    if (command != null) {
      final c = command;
      _update(
        () => _reference = ReferenceInfo(
          name: c.name,
          kind: [
            'command',
            '${c.name} ${c.signature}'.trim(),
          ].join(metaSeparator),
          doc: c.doc.isEmpty ? null : c.doc,
        ),
      );
      return;
    }
    unawaited(_describe(property!, kindWord ?? 'property', seq));
  }

  MpvCommand? _commandNamed(String name) {
    final verb = kConsoleVerbs[name];
    if (verb != null) return MpvCommand(name, verb.$1, verb.$2);
    for (final c in kMpvCommands) {
      if (c.name == name) return c;
    }
    return null;
  }

  Future<void> _describe(String name, String kindWord, int seq) async {
    final doc = kPropertyDocs[name];
    final type = await _raw('option-info/$name/type');
    final min = await _raw('option-info/$name/min');
    final max = await _raw('option-info/$name/max');
    final value = await _raw(name);
    final effective = doc?.effective == null
        ? null
        : await _raw(doc!.effective!);
    if (!mounted || seq != _referenceSeq) return;
    final active = _completion.activeCommand(_input.text);
    final unit = doc?.unit ?? '';
    final facts = <(String, String)>[
      if (type != null && type.isNotEmpty) ('Type', type),
      if (min != null && max != null && min.isNotEmpty && max.isNotEmpty)
        (
          'Range',
          '${_number(min)} – ${_number(max)}${unit.isEmpty ? '' : ' $unit'}',
        ),
      if (value != null)
        (
          'Now',
          [
            if (doc?.zero != null && num.tryParse(value) == 0)
              '0 (${doc!.zero})'
            else
              value.isEmpty ? '""' : _number(value),
            if (effective != null && effective.isNotEmpty && effective != value)
              _number(effective),
          ].join(' → '),
        ),
    ];
    final entry = doc?.setting == null
        ? null
        : SettingsCatalog.all.where((e) => e.id == doc!.setting).firstOrNull;
    _update(
      () => _reference = ReferenceInfo(
        name: name,
        kind: [
          kindWord,
          active == null
              ? 'set <name> <value>'
              : '${active.name} ${active.signature}'.trim(),
        ].join(metaSeparator),
        doc: doc?.doc,
        facts: facts,
        example:
            doc?.example ??
            (value == null || value.isEmpty ? null : 'set $name $value'),
        link: entry == null ? null : '${entry.group.title} › ${entry.title}',
      ),
    );
  }

  // ---- watches ---------------------------------------------------------

  void _keepWatching(bool on) {
    if (on && _watchTimer == null) {
      _watchTimer = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _pollWatches(),
      );
      unawaited(_pollWatches());
    } else if (!on && _watchTimer != null) {
      _watchTimer!.cancel();
      _watchTimer = null;
    }
  }

  Future<void> _pollWatches() async {
    if (_watchReading) return;
    _watchReading = true;
    try {
      await _readWatches();
    } finally {
      _watchReading = false;
    }
  }

  Future<void> _readWatches() async {
    final now = _clock();
    final next = <String, ({String value, double? fraction, DateTime at})>{};
    for (final name in List.of(_watches)) {
      final raw = await _raw(name);
      double? fraction;
      if (name == 'demuxer-cache-duration') {
        final ahead = double.tryParse(
          await _raw('demuxer-readahead-secs') ?? '',
        );
        final v = double.tryParse(raw ?? '');
        if (ahead != null && ahead > 0 && v != null) fraction = v / ahead;
      }
      final value = _watchValue(name, raw);
      final before = _watched[name];
      next[name] = (
        value: value,
        fraction: fraction,
        at: before == null
            ? DateTime(0)
            : before.value == value
            ? before.at
            : now,
      );
    }
    if (!mounted) return;
    _update(() {
      _watched
        ..clear()
        ..addAll(next);
    });
  }

  static String _watchValue(String name, String? raw) {
    if (raw == null) return '—';
    switch (name) {
      case 'time-pos':
        final s = double.tryParse(raw);
        if (s == null || !s.isFinite) return raw;
        // Rounded to the hundredth first: 59.999 is 1:00.00, not 0:60.00.
        final cs = (s * 100).round();
        final m = cs ~/ 6000;
        final rest = (cs % 6000) / 100;
        return '$m:${rest.toStringAsFixed(2).padLeft(5, '0')}';
      case 'audio-params' || 'audio-out-params':
        try {
          final p = jsonDecode(raw) as Map<String, Object?>;
          final rate = p['samplerate'] as num?;
          return [
            ?p['format'] as String?,
            if (rate != null) '${_number('${rate / 1000}')} kHz',
            if (p['channel-count'] != null) '${p['channel-count']}ch',
          ].join(' ');
        } catch (_) {
          return raw;
        }
      case 'demuxer-cache-duration':
        final v = double.tryParse(raw);
        return v == null ? raw : '${v.toStringAsFixed(1)} s';
      case 'cache-buffering-state':
        return '$raw %';
    }
    return raw.isEmpty ? '""' : _number(raw);
  }

  Future<void> _watchMenu(String name, Offset at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: const [
        StudioMenuItem(
          value: 'copy',
          label: 'Copy the value',
          icon: Icons.copy_rounded,
        ),
        StudioMenuItem(
          value: 'set',
          label: 'Set it…',
          icon: Icons.edit_rounded,
        ),
        StudioMenuItem(
          value: 'remove',
          label: 'Stop watching',
          icon: Icons.visibility_off_rounded,
          destructive: true,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'copy':
        final v = _watched[name]?.value ?? '';
        await Clipboard.setData(ClipboardData(text: v));
        if (mounted) _say('Copied $name');
      case 'set':
        _putLine('set $name ');
      case 'remove':
        _update(() {
          _watches.remove(name);
          _watched.remove(name);
        });
    }
  }

  // ---- build -----------------------------------------------------------

  Widget _board(BuildContext context) {
    final model = _boardModel();
    final lines = model.lines;
    final sel = _selection(lines);
    final byLine = <int, List<LogMatch>>{};
    for (final m in model.matches) {
      (byLine[m.line] ??= []).add(m);
    }
    final current = model.hit == null ? null : model.matches[model.hit!];
    return LayoutBuilder(
      builder: (context, page) {
        final side = _side ?? page.maxWidth >= 1000;
        // Hidden (the shell keeps the page built behind another): no
        // reading four times a second of what nobody sees.
        _keepWatching(
          side && _tab == ConsoleSideTab.watches && Visibility.of(context),
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyL, control: true):
                _clear,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _searchFocus.requestFocus,
            const SingleActivator(LogicalKeyboardKey.f3): () => _step(1),
            const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
                _step(-1),
            const SingleActivator(LogicalKeyboardKey.f1): () => _update(() {
              _side = true;
              _tab = ConsoleSideTab.reference;
            }),
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _toolbar(model, side, page.maxWidth),
              Container(height: 1, color: Tokens.line),
              Expanded(
                child: Builder(
                  builder: (context) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _logColumn(lines, byLine, current, sel),
                        ),
                        if (side) ...[
                          Container(width: 1, color: Tokens.line),
                          SizedBox(
                            width: kConsoleSideWidth - 1,
                            child: _sidePanel(),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _toolbar(_BoardModel model, bool sideOn, double width) {
    // A narrow page gives the search a line of its own under the bar,
    // where it has the room to be typed in.
    final lowSearch = width < 900;
    final search = LogSearchBox(
      controller: _search,
      focus: _searchFocus,
      search: _find,
      current: model.hit,
      total: model.matches.length,
      onPrevious: () => _step(-1),
      onNext: () => _step(1),
      onCase: _toggleCase,
      onRegex: _toggleRegex,
    );
    final bar = Container(
      height: 56,
      padding: const EdgeInsets.only(left: 24, right: 12),
      child: Row(
        spacing: 8,
        children: [
          // The left group gives way first: the search narrows when the
          // levels and their counts need the room.
          Expanded(
            child: Row(
              spacing: 8,
              children: [
                // A narrow page leaves its name to the sidebar, the room
                // to the search.
                if (width >= 1100)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Console',
                      style: Tokens.body.copyWith(
                        fontSize: 20,
                        height: 28 / 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ConsoleLevels(
                  compact: width < 1000,
                  level: _level,
                  only: _only,
                  counts: _counts(),
                  onPick: _pickLevel,
                  onOnly: _pickOnly,
                ),
                if (!lowSearch) Flexible(child: search),
                ModuleChip(
                  modules: _moduleNames(),
                  shown: _modules,
                  onChanged: (m) => _update(() => _modules = m),
                ),
              ],
            ),
          ),
          FollowToggle(
            on: _autoscroll,
            onTap: () {
              _update(() => _autoscroll = !_autoscroll);
              _scheduleScrollToEnd();
            },
          ),
          ToolbarIcon(glyph: Glyphs.more, tooltip: 'More', onTap: _more),
          ToolbarIcon(
            glyph: Glyphs.dock,
            tooltip: sideOn ? 'Hide the side panel' : 'Show the side panel',
            on: sideOn,
            onTap: (_) => _update(() => _side = !sideOn),
          ),
        ],
      ),
    );
    if (!lowSearch) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Padding(
          // The whole line, its right edge under the bar's last button.
          padding: const EdgeInsets.fromLTRB(24, 0, 12, 10),
          child: search,
        ),
      ],
    );
  }

  Widget _logColumn(
    List<ConsoleLine> lines,
    Map<int, List<LogMatch>> byLine,
    LogMatch? current,
    (int, int)? sel,
  ) {
    final showPopup = _result.suggestions.isNotEmpty;
    final active = _completion.activeCommand(_input.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => Stack(
              key: _logBoxKey,
              children: [
                Positioned.fill(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.keyC,
                        control: true,
                      ): () {
                        if (!isEditingText()) _copySelection();
                      },
                      const SingleActivator(LogicalKeyboardKey.escape): () =>
                          _update(() => _anchor = _extent = null),
                    },
                    child: Focus(
                      focusNode: _logFocus,
                      child: LogTable(
                        lines: lines,
                        controller: _scroll,
                        matches: byLine,
                        current: current,
                        selected: (i) =>
                            sel != null && i >= sel.$1 && i <= sel.$2,
                        onTapRow: (i) => _tapRow(lines, i),
                        onTapModule: (m) => _update(() => _modules = {m}),
                        wrap: _wrap,
                        emptyTitle: _emptyTitle,
                        emptyMessage: _emptyMessage,
                      ),
                    ),
                  ),
                ),
                if (showPopup)
                  Positioned(
                    left: _cardLeft(c.maxWidth),
                    bottom: 3,
                    child: TapRegion(
                      groupId: _inputGroup,
                      onTapOutside: (_) => _dismiss(),
                      child: CompletionCard(
                        suggestions: _result.suggestions,
                        selected: _selected,
                        typed: _result.tokenSoFar,
                        gist: (name) => _gists[name],
                        onTap: _accept,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(height: 1, color: Tokens.line),
        TapRegion(
          groupId: _inputGroup,
          onTapOutside: (_) => _dismiss(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _commandField(),
                SignatureLine(command: active, arg: _argIndex()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _commandField() => BoardCommandField(
    key: const ValueKey('console-input'),
    textKey: _fieldKey,
    controller: _input,
    focus: _inputFocus,
    ghost: _ghost(),
    onTap: () {
      _typed = false;
      _recompute();
    },
    onChanged: (_) {
      _typed = true;
      _recompute();
    },
    onRun: _run,
  );

  /// The rest of the suggestion picked, after what is typed.
  String _ghost() {
    final list = _result.suggestions;
    if (list.isEmpty) return '';
    final s = list[_selected.clamp(0, list.length - 1)];
    final typed = _result.tokenSoFar;
    if (_input.selection.baseOffset != _result.tokenEnd) return '';
    if (!s.insertText.toLowerCase().startsWith(typed.toLowerCase())) return '';
    return s.insertText.substring(typed.length);
  }

  /// The argument the caret is in: -1 on the command, then 0, 1…
  int _argIndex() {
    final text = _input.text;
    final at = _input.selection.baseOffset < 0
        ? text.length
        : _input.selection.baseOffset;
    final tokens = scanConsoleLine(text, lenient: true);
    var skip = 0;
    while (skip < tokens.length &&
        kCommandPrefixes.contains(tokens[skip].value)) {
      skip++;
    }
    final words = tokens.sublist(skip);
    for (final (i, t) in words.indexed) {
      if (t.start <= at && at <= t.end) return i - 1;
    }
    return words.where((t) => t.end < at).length - 1;
  }

  /// Where the completion card starts: by the token being completed.
  double _cardLeft(double width) {
    final style = TextStyle(
      fontFamily: Tokens.mono,
      fontSize: 14,
      fontWeight: FontWeight.w400,
    );
    double measure(String s, [FontWeight? w]) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: style.copyWith(fontWeight: w),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final out = p.width;
      p.dispose();
      return out;
    }

    final start = _result.tokenStart.clamp(0, _input.text.length);
    final x =
        24 +
        kPromptInset +
        measure('›', FontWeight.w600) +
        8 +
        measure(_input.text.substring(0, start));
    return (x - 22).clamp(8, math.max(8, width - CompletionCard.width - 8));
  }

  Widget _sidePanel() => ConsoleSide(
    tab: _tab,
    onTab: (t) => _update(() => _tab = t),
    history: _runs.length,
    watches: _watches.length,
    child: _pane(),
  );

  /// The page of the tab picked.
  Widget _pane() => switch (_tab) {
    ConsoleSideTab.reference => ReferencePane(
      info: _reference,
      onCopy: (text) async {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) _say('Copied: $text');
      },
      onLink: () {
        final p = _referenceFor;
        final id = p == null || !p.startsWith('p:')
            ? null
            : kPropertyDocs[p.substring(2)]?.setting;
        if (id != null) widget.onSetting?.call(id);
      },
      helpOpen: _help,
      onHelp: () => _update(() => _help = !_help),
    ),
    ConsoleSideTab.history => HistoryPane(
      items: _runs,
      pinned: _pinned,
      filter: _historyFilter,
      onPick: _putLine,
      onRun: _run,
      onPin: _pin,
    ),
    ConsoleSideTab.watches => WatchesPane(
      items: [
        for (final name in _watches)
          WatchItem(
            name: name,
            value: _watched[name]?.value ?? '…',
            fraction: _watched[name]?.fraction,
            changed: () {
              final at = _watched[name]?.at;
              if (at == null || at.year == 0) return false;
              return _clock().difference(at) <
                  const Duration(milliseconds: 600);
            }(),
          ),
      ],
      onAdd: (name) {
        if (_watches.contains(name)) return;
        _update(() => _watches.add(name));
        unawaited(_pollWatches());
      },
      onMenu: _watchMenu,
    ),
  };
}
