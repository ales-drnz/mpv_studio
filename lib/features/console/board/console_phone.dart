part of '../console_page.dart';

/// The Console without the desktop's frame: a phone held upright, a
/// tablet, a narrow window. The same log, search, levels, Reference,
/// History and watches as the board, one above the other: the side
/// panel's tabs join the log's, and the command line stays at the foot of
/// them all, above the keyboard.
extension _PhoneConsole on _ConsoleViewState {
  /// From this width the side panel stands beside the log, as on the
  /// board, and there are no tabs.
  static const double _besideAt = 900;

  /// Below this height, a phone on its side or with the keyboard up, the
  /// tabs and the levels share a line.
  static const double _lowAt = 440;

  Widget _column(BuildContext context) {
    final model = _boardModel();
    final sel = _selection(model.lines);
    return LayoutBuilder(
      builder: (context, page) {
        final beside = page.maxWidth >= _besideAt;
        final low = page.maxHeight < _lowAt;
        final pane = !beside && _paneShown;
        _keepWatching(
          (beside || pane) &&
              _tab == ConsoleSideTab.watches &&
              Visibility.of(context),
        );
        final tap = context.layout.minTap;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyL, control: true):
                _clear,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _openSearch,
            const SingleActivator(LogicalKeyboardKey.f3): () => _step(1),
            const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
                _step(-1),
          },
          child: PageFrame(
            title: 'Console',
            onBack: PhoneMoreScope.maybeOf(context),
            scrollable: false,
            maxWidth: beside ? Breakpoints.full : Breakpoints.wide,
            actions: [
              if (!pane) ...[
                FxIconButton(
                  glyph: Glyphs.search,
                  tooltip: _searching ? 'Close the search' : 'Search the log',
                  size: tap,
                  selected: _searching,
                  color: _searching ? Tokens.onAccentContainer : null,
                  fill: _searching ? Tokens.accentContainer : null,
                  onTap: _searching ? _closeSearch : _openSearch,
                ),
                const SizedBox(width: 4),
                FxIconButton(
                  glyph: Glyphs.followLog,
                  tooltip: _autoscroll
                      ? 'Stop following new lines'
                      : 'Follow new lines',
                  size: tap,
                  selected: _autoscroll,
                  color: _autoscroll ? Tokens.onAccentContainer : null,
                  fill: _autoscroll ? Tokens.accentContainer : null,
                  onTap: () {
                    _update(() => _autoscroll = !_autoscroll);
                    _scheduleScrollToEnd();
                  },
                ),
              ],
              Builder(
                builder: (context) => FxIconButton(
                  glyph: Glyphs.moreV,
                  tooltip: 'More',
                  size: tap,
                  onTap: () => _more(context),
                ),
              ),
            ],
            bottom: _head(model, sel, beside: beside, low: low, pane: pane),
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ScrollRoom.fixed(
                    child: _stackedBody(model, sel, pane: pane),
                  ),
                ),
                if (beside)
                  SizedBox(width: kConsoleSideWidth, child: _sidePanel()),
              ],
            ),
          ),
        );
      },
    );
  }

  bool get _searching => _searchOpen || !_find.isEmpty;

  void _openSearch() {
    _update(() {
      _searchOpen = true;
      _paneShown = false;
    });
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _search.clear();
    _searchFocus.unfocus();
    _update(() => _searchOpen = false);
  }

  /// Under the title: the tabs, then the levels and the modules (or what
  /// to do with the lines picked), then the search while it is open.
  Widget _head(
    _BoardModel model,
    (int, int)? sel, {
    required bool beside,
    required bool low,
    required bool pane,
  }) {
    Widget across(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // What does not fit runs to the edge of the screen, not of the
      // page's margin: it reads as going on.
      clipBehavior: Clip.none,
      child: Row(spacing: 8, children: children),
    );
    final tabs = ConsoleTabs(
      withLog: true,
      tab: _paneShown ? _tab : null,
      onTab: (t) => _update(() {
        _paneShown = t != null;
        if (t != null) _tab = t;
      }),
      history: _runs.length,
      watches: _watches.length,
    );
    final filters = [
      ConsoleLevels(
        compact: low,
        level: _level,
        only: _only,
        counts: _counts(),
        onPick: _pickLevel,
        onOnly: _pickOnly,
      ),
      ModuleChip(
        modules: _moduleNames(),
        shown: _modules,
        onChanged: (m) => _update(() => _modules = m),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (!beside && !(low && sel != null && !pane))
            across([tabs, if (low && !pane) ...filters]),
          if (!pane)
            if (sel != null)
              _picked(model.lines, sel)
            else if (beside || !low)
              across(filters),
          if (!pane && _searching)
            LogSearchBox(
              controller: _search,
              focus: _searchFocus,
              search: _find,
              current: model.hit,
              total: model.matches.length,
              onPrevious: () => _step(-1),
              onNext: () => _step(1),
              onCase: _toggleCase,
              onRegex: _toggleRegex,
            ),
        ],
      ),
    );
  }

  /// The lines picked: how many, and what to do with them.
  Widget _picked(List<ConsoleLine> lines, (int, int) sel) {
    final n = sel.$2 - sel.$1 + 1;
    final module = n == 1 ? lines[sel.$1].module : '';
    return SizedBox(
      height: 40,
      child: Row(
        spacing: 8,
        children: [
          FxIconButton(
            glyph: Glyphs.close,
            tooltip: 'Drop the selection',
            size: 40,
            onTap: () => _update(() => _anchor = _extent = null),
          ),
          Expanded(
            child: Text(
              n == 1 ? '1 line' : '$n lines',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tokens.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (module.isNotEmpty)
            Flexible(
              flex: 2,
              child: _PickedAction(
                label: 'Only $module',
                glyph: Glyphs.filter,
                onTap: () => _update(() {
                  _modules = {module};
                  _anchor = _extent = null;
                }),
              ),
            ),
          _PickedAction(
            label: 'Copy',
            glyph: Glyphs.copy,
            onTap: _copySelection,
          ),
        ],
      ),
    );
  }

  /// The log, or the tab picked, with the command line under it.
  Widget _stackedBody(
    _BoardModel model,
    (int, int)? sel, {
    required bool pane,
  }) {
    final lines = model.lines;
    final byLine = <int, List<LogMatch>>{};
    for (final m in model.matches) {
      (byLine[m.line] ??= []).add(m);
    }
    final active = _completion.activeCommand(_input.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            key: _logBoxKey,
            children: [
              Positioned.fill(
                child: pane
                    ? _pane()
                    : Material(
                        color: Tokens.surface,
                        shape: Tokens.shape(Tokens.rLg),
                        clipBehavior: Clip.antiAlias,
                        child: LogTable(
                          stacked: true,
                          lines: lines,
                          controller: _scroll,
                          matches: byLine,
                          current: model.hit == null
                              ? null
                              : model.matches[model.hit!],
                          selected: (i) =>
                              sel != null && i >= sel.$1 && i <= sel.$2,
                          onTapRow: (i) => _pickRow(lines, i),
                          onTapModule: (m) => _update(() => _modules = {m}),
                          wrap: _stackWrap,
                          emptyTitle: _emptyTitle,
                          emptyMessage: _emptyMessage,
                        ),
                      ),
              ),
              // Over the foot of the log, right above the line it
              // completes: it scrolls rather than push the field down.
              if (_result.suggestions.isNotEmpty)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.bottomCenter,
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
                ),
            ],
          ),
        ),
        TapRegion(
          groupId: _inputGroup,
          onTapOutside: (_) => _dismiss(),
          child: Builder(
            builder: (context) => Padding(
              padding: EdgeInsets.only(top: 8, bottom: PageEnd.of(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (active != null && active.signature.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SignatureLine(command: active, arg: _argIndex()),
                    ),
                  _commandField(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// A tap picks a line, a tap on another takes in the lines between; a
  /// tap on the only one picked drops it. There is no Shift on a phone.
  void _pickRow(List<ConsoleLine> lines, int i) {
    final l = lines[i];
    _update(() {
      _autoscroll = false;
      if (_anchor == null) {
        _anchor = _extent = l;
      } else if (_anchor == l) {
        _anchor = _extent = null;
      } else {
        _extent = l;
      }
    });
  }
}

/// A named action on the lines picked.
class _PickedAction extends StatelessWidget {
  const _PickedAction({
    required this.label,
    required this.glyph,
    required this.onTap,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: Tokens.tonal,
      shape: Tokens.pill,
      child: InkWell(
        onTap: onTap,
        customBorder: Tokens.pill,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 16, color: Tokens.onTonal),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tokens.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onTonal,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
