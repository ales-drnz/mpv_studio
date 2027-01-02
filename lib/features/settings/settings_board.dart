import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../shell/status_notes.dart';
import '../../shell/ui_memory.dart';
import '../../ui/layout/layout.dart';
import '../../ui/studio_theme_host.dart';
import '../../ui/tokens.dart';
import '../../ui/undo.dart';
import '../../ui/widgets/controls/board_rows.dart';
import '../../ui/widgets/section_body.dart';
import 'board/settings_licenses_page.dart';
import 'board/settings_outline.dart';
import 'board/settings_panel.dart';
import 'board/settings_phone.dart';
import 'board/settings_toolbar.dart';
import 'licenses_panel.dart';
import 'setting_anchor.dart';
import 'setting_values.dart';
import 'settings_catalog.dart';
import 'settings_filter.dart';
import 'settings_groups.dart';
import 'settings_history.dart';
import 'settings_restart.dart';
import 'settings_scope.dart';

export 'settings_restart.dart';

/// Settings on a desktop, as the design board draws them: the toolbar
/// with undo and redo; the outline of the seven groups with the search,
/// the Modified and Needs restart filters, the sections of the group open
/// (the one shown marked) and the changed counts; each section a page of
/// its own, its cards of rows under a heading naming it; the search and the
/// filters' results across every group; and the restart bar while
/// something waits for one. On a phone, [SettingsPhone].
class SettingsBoard extends StatefulWidget {
  const SettingsBoard({
    super.key,
    required this.group,
    required this.onGroup,
    required this.query,
    required this.searchFocus,
    this.poll = const Duration(milliseconds: 250),
    this.phone = false,
    this.phoneList = false,
    this.onClose,
  });

  /// The phone board: one page at a time, the list of groups
  /// ([phoneList]) or [group]'s, closed with [onClose].
  final bool phone;
  final bool phoneList;
  final VoidCallback? onClose;

  final SettingsGroupId group;
  final ValueChanged<SettingsGroupId> onGroup;
  final TextEditingController query;
  final FocusNode searchFocus;

  /// How often the values are read for "changed", the undo and the note.
  final Duration poll;

  @override
  State<SettingsBoard> createState() => _SettingsBoardState();
}

class _SettingsBoardState extends State<SettingsBoard> {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  Timer? _poll;
  int _revision = 0;

  /// The section shown, as a page; null for the group's first.
  String? _page;
  bool _pageRecalled = false;

  /// The licenses page is open in place of the group's sections.
  bool _licenses = false;

  /// On a phone: the search has the app bar.
  bool _phoneSearch = false;

  /// On a phone: the row open in place.
  final _openRow = ValueNotifier<String?>(null);

  final _licensesFocus = FocusNode(debugLabel: 'licenses');

  /// Opens the licenses, the focus in them, so Escape comes back.
  void _openLicenses() {
    setState(() => _licenses = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _licenses) _licensesFocus.requestFocus();
    });
  }

  void _closeLicenses() {
    if (_licenses) setState(() => _licenses = false);
  }

  late SettingsScope _scope;
  late final _history = SettingsHistory(
    scope: _scope,
    write: _write,
    onChanged: _refresh,
  );

  late final _filter = SettingsFilter(
    widget.query,
    modified: _modified,
    pending: () => pendingRestarts(_scope),
  )..addListener(_refresh);

  /// The row asked to be revealed (search, the palette, the Console, More).
  SettingsFocus? _focus;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = SettingsScope.of(context);
    final focus = SettingsFocusScope.maybeOf(context);
    if (focus != _focus) {
      _focus?.removeListener(_onFocus);
      _focus = focus?..addListener(_onFocus);
      if (focus?.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onFocus());
      }
    }
    // The first time it makes the history, which reads the values to
    // compare with.
    _history.scope = _scope;
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(widget.poll, (_) {
      if (!mounted) return;
      // The shell keeps the other pages built, hidden.
      _history.check(shown: _shown, notes: StatusNotesScope.read(context));
    });
  }

  @override
  void didUpdateWidget(SettingsBoard old) {
    super.didUpdateWidget(old);
    if (old.group != widget.group || old.phoneList != widget.phoneList) {
      // A page asked for in the new group (a row revealed) stays.
      if (!settingsPageNames(widget.group).contains(_page)) _page = null;
      _licenses = false;
      _openRow.value = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _focus?.removeListener(_onFocus);
    _scroll.dispose();
    _openRow.dispose();
    _licensesFocus.dispose();
    _history.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() => _revision++);
  }

  /// Whether the page is the one on show.
  bool _shown = true;

  void _write(String id, Object? v) {
    if (id == 'theme' && v is ThemeMode) {
      ThemeController.maybeOf(context)?.mode = v;
    }
    unawaited(_scope.guard(() => kSettingValues[id]!.write(_scope, v)));
  }

  bool _modified(String id) => kSettingValues[id]?.modified(_scope) ?? false;

  GlobalKey _key(String section) => _keys.putIfAbsent(section, GlobalKey.new);

  /// A row asked for: the search and the filters let go, so it shows.
  void _onFocus() {
    final id = _focus?.value;
    if (!mounted || id == null) return;
    _filter.clear();
    if (widget.phone) return;
    // Its section's page, which the group the page opens keeps.
    final entry = SettingsCatalog.byId(id);
    if (entry != null &&
        settingsPageNames(entry.group).contains(entry.section)) {
      _setPage(entry.section);
    }
    _closeLicenses();
  }

  /// The page on show: the one picked, else the one the user left (kept
  /// between launches), else the group's first.
  String get _shownPage {
    final pages = settingsPageNames(widget.group);
    if (!_pageRecalled) {
      _pageRecalled = true;
      _page ??= UiMemory.recall<String>(context, 'settingsSection');
    }
    return pages.contains(_page) ? _page! : pages.first;
  }

  void _setPage(String? section) {
    setState(() => _page = section);
    UiMemory.keep(context, 'settingsSection', section);
  }

  /// Shows [group] at its first section.
  void _openGroup(SettingsGroupId group) {
    _filter.clear();
    _closeLicenses();
    _setPage(null);
    widget.onGroup(group);
  }

  /// Shows [section]'s page, in place of the licenses if they are open;
  /// where the whole group shows, its card.
  void _goTo(String section) {
    _closeLicenses();
    _setPage(section);
    if (!_columns) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _keys[section]?.currentContext?.findRenderObject();
      if (!mounted || card == null || !_scroll.hasClients) return;
      final view = RenderAbstractViewport.of(card);
      final at = _scroll.position;
      final top = view.getOffsetToReveal(card, 0).offset;
      final foot = view.getOffsetToReveal(card, 1).offset;
      // Whole in view already: nothing moves.
      if (at.pixels <= top && at.pixels >= foot) return;
      final to = top.clamp(at.minScrollExtent, at.maxScrollExtent).toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(to);
      } else {
        _scroll.animateTo(
          to,
          duration: Tokens.motionMedium,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  /// The panel has room for two columns of cards: the group shows whole.
  bool _columns = false;

  static bool _fitsColumns(double panel) =>
      panel - 48 >= 2 * kSettingsColumn + kSettingsGap;

  /// Enter in the search: the first row the results show opens on its
  /// section's page, the keyboard on its control.
  void _openFirstResult() {
    if (!_filter.on) return;
    for (final g in SettingsGroupId.values) {
      for (final section in settingsPageNames(g)) {
        final id = _filter.firstVisible(section);
        if (id == null) continue;
        widget.searchFocus.unfocus();
        SettingsFocus.requested.value = id;
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _shown = Visibility.of(context);
    final page = widget.phone ? null : _shownPage;
    final current = _licenses ? SettingsSections.about : page;
    return LayoutBuilder(
      builder: (context, c) {
        // The outline and its line take 265.
        _columns =
            !widget.phone &&
            !_filter.on &&
            _fitsColumns(c.maxWidth - 265) &&
            settingsPageNames(widget.group).length > 1;
        return _board(page, current);
      },
    );
  }

  Widget _board(String? page, String? current) {
    final sections = _filter.sections(widget.group);
    return UndoShortcuts(
      stack: _history.undo,
      child: SettingsBoardRows(
        revision: _revision,
        query: _filter.text,
        hidesEmpty: _filter.on,
        reservedBottom: _filter.pending().isEmpty ? 0 : 92,
        modified: _modified,
        needsRestart: kRestartIds.contains,
        visible: _filter.visible,
        firstVisible: _filter.firstVisible,
        lastVisible: _filter.lastVisible,
        phone: widget.phone,
        sectionLabel: widget.phone
            ? (s) => PhoneSectionLabel(s, inResults: _phoneSearch || _filter.on)
            : null,
        isFirstSection: (s) =>
            !_columns &&
            // The results name each section, the first one too.
            (widget.phone || !_filter.on) &&
            s == (page == null || _filter.on ? sections.firstOrNull : page),
        sectionKey: _key,
        defaultText: (id) {
          final v = kSettingValues[id];
          return v?.show(v.fallback(_scope));
        },
        reset: (id) {
          final v = kSettingValues[id];
          if (v == null) return null;
          return () => _write(id, v.fallback(_scope));
        },
        child: widget.phone
            ? SettingsPhone(
                filter: _filter,
                history: _history.undo,
                group: widget.group,
                open: !widget.phoneList,
                onGroup: widget.onGroup,
                onClose: widget.onClose,
                searching: _phoneSearch,
                onSearching: (on) => setState(() {
                  _phoneSearch = on;
                  _revision++;
                }),
                searchFocus: widget.searchFocus,
                openRow: _openRow,
                scroll: _scroll,
                onRestart: _scope.restart,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsToolbar(history: _history.undo, onMore: _more),
                  Container(height: 1, color: Tokens.line),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 264,
                          child: SettingsOutline(
                            filter: _filter,
                            group: widget.group,
                            current: current,
                            licenses: _licenses,
                            searchFocus: widget.searchFocus,
                            onFirstResult: _openFirstResult,
                            onGroup: _openGroup,
                            onSection: _goTo,
                          ),
                        ),
                        Container(width: 1, color: Tokens.line),
                        Expanded(
                          child: _licenses
                              ? SettingsLicensesPage(
                                  versions: _scope.player.state.versions,
                                  focus: _licensesFocus,
                                  onClose: _closeLicenses,
                                )
                              : OpenLicenses(
                                  open: _openLicenses,
                                  child: SettingsPanel(
                                    filter: _filter,
                                    group: widget.group,
                                    page: page!,
                                    columns: _columns,
                                    scroll: _scroll,
                                    onRestart: _scope.restart,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _more(Rect at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: const [
        StudioMenuItem(
          value: 'reset',
          label: 'Reset all settings…',
          icon: Icons.restart_alt_rounded,
        ),
        StudioMenuItem(
          value: 'licenses',
          label: 'Open source licenses',
          icon: Icons.description_outlined,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    _openGroup(SettingsGroupId.advanced);
    if (picked == 'licenses') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openLicenses();
      });
      return;
    }
    SettingsFocus.requested.value = picked;
  }
}
