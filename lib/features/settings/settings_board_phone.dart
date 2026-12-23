part of 'settings_board.dart';

// Settings on a phone, as the design board draws it: a page pushed from
// More, never a sheet. The list of the seven groups under the search and
// the filters; a group's page of rows with the value on the right, a row
// opening in place; the search filtering the real rows, grouped by
// group and section; the restart bar over the mini player.

extension _PhonePages on _SettingsBoardState {
  bool get _phoneResults => _phoneSearch || _filtering;

  Widget _phone(List<String> pending) {
    final results = _phoneResults;
    final list = widget.phoneList && !results;
    final names = [
      for (final id in pending)
        SettingsCatalog.all.firstWhere((e) => e.id == id).title,
    ];
    final floating = FloatingChrome.of(context);
    final barRoom = pending.isEmpty ? 0.0 : 66.0;
    final Widget body;
    if (list) {
      body = ListView(
        padding: EdgeInsets.fromLTRB(12, 0, 12, PageEnd.of(context) + barRoom),
        children: [
          _PhoneSearchButton(
            count: SettingsCatalog.all.length,
            onTap: _startPhoneSearch,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
            child: _phoneChips(pending),
          ),
          const SizedBox(height: 8),
          for (final g in SettingsGroupId.values)
            _PhoneGroupRow(
              group: g,
              first: g == SettingsGroupId.values.first,
              last: g == SettingsGroupId.values.last,
              changed: SettingsCatalog.all
                  .where((e) => e.group == g && _modified(e.id))
                  .length,
              onTap: () => widget.onGroup(g),
            ),
        ],
      );
    } else {
      final shown = _shownSections;
      final count = SettingsCatalog.all.where((e) => _visible(e.id)).length;
      final groups = {for (final s in shown) SettingsGroupId.of(s)}.length;
      body = SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(12, 0, 12, PageEnd.of(context) + barRoom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (results) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Text(
                      '${count == 1 ? '1 setting' : '$count settings'} in '
                      '${groups == 1 ? '1 group' : '$groups groups'}',
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgDim,
                      ),
                    ),
                    const Spacer(),
                    if (_q.isNotEmpty)
                      Text(
                        'Esc clears',
                        style: Tokens.body.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Tokens.fgFaint,
                        ),
                      ),
                  ],
                ),
              ),
              if (_modifiedOnly || _restartOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
                  child: _phoneChips(pending),
                ),
            ],
            ...results
                ? [
                    for (final g in SettingsGroupId.values)
                      ...settingsSections(g),
                  ]
                : settingsSections(widget.group),
            if (results && count == 0)
              _noResults(
                scrolls: false,
                padding: const EdgeInsets.fromLTRB(12, 48, 12, 16),
              ),
          ],
        ),
      );
    }
    // The system's back steps out as the arrow does; on the list it
    // leaves Settings.
    return PopScope(
      canPop: list && !_phoneSearch && _openRow.value == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _phoneBack();
      },
      child: PhoneOpenRow(
        notifier: _openRow,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _phoneBack,
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _phoneBar(list, results),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: body),
                    if (pending.isNotEmpty)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: floating + 2,
                        child: _PhoneRestartBar(
                          names: names,
                          onRestart: _scope.restart,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phoneChips(List<String> pending) => Row(
    spacing: 6,
    children: [
      _FilterChip(
        label: 'Modified',
        count: kSettingValues.keys.where(_modified).length,
        on: _modifiedOnly,
        lead: const _AmberDot(7),
        onTap: () => _setState(() {
          _modifiedOnly = !_modifiedOnly;
          _revision++;
        }),
      ),
      _FilterChip(
        label: 'Needs restart',
        count: pending.length,
        on: _restartOnly,
        lead: GlyphIcon(
          Glyphs.restart,
          size: 14,
          color: _restartOnly ? Tokens.onAccentContainer : Tokens.fgDim,
        ),
        onTap: () => _setState(() {
          _restartOnly = !_restartOnly;
          _revision++;
        }),
      ),
    ],
  );

  /// The app bar: back, the title and an action; while searching, the
  /// search field in its place.
  Widget _phoneBar(bool list, bool results) {
    if (_phoneSearch) {
      return SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _PhoneSearchField(
            controller: widget.query,
            focus: widget.searchFocus,
            onBack: _endPhoneSearch,
          ),
        ),
      );
    }
    final title = list || results ? 'Settings' : widget.group.title;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 8),
        child: Row(
          spacing: 4,
          children: [
            // On the list the arrow goes back to More, where Settings
            // was opened from; the rail has no More to go back to.
            if (list && !context.layout.isCompact)
              const SizedBox(width: 12)
            else
              _PhoneIconButton(
                glyph: Glyphs.backSys,
                tooltip: list ? 'Back to More' : 'Back',
                onTap: list ? _toMore : _phoneBack,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Tokens.heading.copyWith(fontSize: 22),
                  ),
                ),
              ),
            ),
            if (list)
              ListenableBuilder(
                listenable: _history,
                builder: (context, _) => _PhoneIconButton(
                  glyph: Glyphs.undo,
                  tooltip: 'Undo',
                  onTap: _history.canUndo ? _history.undo : null,
                ),
              )
            else
              _PhoneIconButton(
                glyph: Glyphs.search,
                tooltip: 'Search settings',
                onTap: _startPhoneSearch,
              ),
          ],
        ),
      ),
    );
  }

  /// Opens More again from the list, and goes where it is left for.
  Future<void> _toMore() async {
    // The phone's shell has More in place.
    if (PhoneMoreScope.maybeOf(context) case final open?) {
      open();
      return;
    }
    final shell = StatefulNavigationShell.maybeOf(context);
    final picked = await openMorePage(
      context,
      current: Section.settings,
      sections: Section.phoneMore,
    );
    if (picked != null && picked != Section.settings) {
      shell?.goBranch(picked.index);
    }
  }

  void _startPhoneSearch() {
    _setState(() => _phoneSearch = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.searchFocus.requestFocus();
    });
  }

  void _endPhoneSearch() {
    widget.query.clear();
    widget.searchFocus.unfocus();
    _setState(() {
      _phoneSearch = false;
      _revision++;
    });
  }

  /// Back, or Escape: out of the search (its text first), out of the
  /// filters, then out of the group.
  void _phoneBack() {
    if (_phoneSearch) {
      if (widget.query.text.isNotEmpty) {
        widget.query.clear();
      } else {
        _endPhoneSearch();
      }
      return;
    }
    if (_modifiedOnly || _restartOnly) {
      _setState(() {
        _modifiedOnly = false;
        _restartOnly = false;
        _revision++;
      });
      return;
    }
    if (_openRow.value != null) {
      _openRow.value = null;
      return;
    }
    if (!widget.phoneList) widget.onClose?.call();
  }

  /// The label over a section on a phone: its name, or in the results
  /// the group's icon and "Group › Section".
  Widget _phoneLabel(String section) {
    final g = SettingsGroupId.values
        .where((g) => g.sections.contains(section))
        .firstOrNull;
    if (!_phoneResults || g == null) {
      return Text(
        section,
        style: Tokens.body.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Tokens.fgDim,
        ),
      );
    }
    return Row(
      spacing: 8,
      children: [
        GlyphIcon(_glyphOf(g), size: 14, color: Tokens.fgFaint),
        Text(
          '${g.title} › $section',
          style: Tokens.body.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Tokens.fgFaint,
          ),
        ),
      ],
    );
  }
}

class _PhoneIconButton extends StatelessWidget {
  const _PhoneIconButton({
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.size = 48,
    this.color,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: GlyphIcon(
                glyph,
                size: 20,
                color: onTap == null ? Tokens.fgFaint : color ?? Tokens.fg,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The search at the head of the list: a pill that opens the search.
class _PhoneSearchButton extends StatelessWidget {
  const _PhoneSearchButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Semantics(
      button: true,
      label: 'Search $count settings',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: Tokens.surface3,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 48,
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                spacing: 12,
                children: [
                  GlyphIcon(Glyphs.search, size: 20, color: Tokens.fgFaint),
                  Text(
                    'Search $count settings',
                    style: Tokens.body.copyWith(
                      fontSize: 15,
                      color: Tokens.fgFaint,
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

/// The search in the app bar's place: back, the words, clear.
class _PhoneSearchField extends StatelessWidget {
  const _PhoneSearchField({
    required this.controller,
    required this.focus,
    required this.onBack,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final style = Tokens.body.copyWith(fontSize: 15, color: Tokens.fg);
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: 4, right: 4),
      decoration: ShapeDecoration(
        color: Tokens.surface2,
        shape: StadiumBorder(
          side: BorderSide(
            color: Tokens.accent,
            width: 2,
            strokeAlign: BorderSide.strokeAlignInside,
          ),
        ),
      ),
      child: Row(
        spacing: 8,
        children: [
          _PhoneIconButton(
            glyph: Glyphs.backSys,
            tooltip: 'Close the search',
            onTap: onBack,
            size: 40,
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              style: style,
              cursorColor: Tokens.accent,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                filled: false,
                hintText: 'Search settings',
                hintStyle: style.copyWith(color: Tokens.fgFaint),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox(width: 40)
                : _PhoneIconButton(
                    glyph: Glyphs.close,
                    tooltip: 'Clear the search',
                    onTap: controller.clear,
                    size: 40,
                    color: Tokens.fgDim,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A group in the list: its icon in a tonal square, its name and what it
/// holds, and how many of its settings are changed.
class _PhoneGroupRow extends StatelessWidget {
  const _PhoneGroupRow({
    required this.group,
    required this.first,
    required this.last,
    required this.changed,
    required this.onTap,
  });

  final SettingsGroupId group;
  final bool first, last;
  final int changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = phoneSegmentShape(first: first, last: last);
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 2),
      child: Semantics(
        button: true,
        label:
            '${group.title}, ${group.summary}'
            '${changed > 0 ? ', $changed changed' : ''}',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          inside: true,
          child: Material(
            color: Tokens.surface,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                child: Row(
                  spacing: 12,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: Tokens.tonal,
                        shape: Tokens.shape(14),
                      ),
                      child: GlyphIcon(
                        _glyphOf(group),
                        size: 20,
                        color: Tokens.onTonal,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            group.title,
                            style: Tokens.body.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: Tokens.fg,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            group.summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.body.copyWith(
                              fontSize: 12.5,
                              color: Tokens.fgDim,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (changed > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          const _AmberDot(6),
                          Text(
                            '$changed',
                            style: Tokens.numeric.copyWith(
                              fontSize: 12,
                              color: Tokens.amber,
                            ),
                          ),
                        ],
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

/// The restart bar of a phone: one line of action over the mini player.
class _PhoneRestartBar extends StatelessWidget {
  const _PhoneRestartBar({required this.names, required this.onRestart});

  final List<String> names;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final n = names.length;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        height: 56,
        padding: const EdgeInsets.only(left: 10, right: 12),
        decoration: ShapeDecoration(
          color: Tokens.surface3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: Row(
          spacing: 10,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: Tokens.amber.withValues(alpha: 0.16),
                shape: Tokens.shape(Tokens.rSm),
              ),
              child: GlyphIcon(Glyphs.restart, size: 18, color: Tokens.amber),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n == 1
                        ? '1 change needs a restart'
                        : '$n changes need a restart',
                    style: Tokens.body.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    names.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(
                      fontSize: 12,
                      color: Tokens.fgDim,
                    ),
                  ),
                ],
              ),
            ),
            _FilledButton(
              label: 'Restart',
              icon: false,
              onTap: onRestart == null ? null : () => onRestart!(),
            ),
          ],
        ),
      ),
    );
  }
}
