import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../shell/command_palette.dart' show KeyCap;
import '../../shell/nav_parts.dart' show openMorePage;
import '../../shell/phone_more.dart' show PhoneMoreScope;
import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/app_settings.dart';
import '../../ui/glyphs.dart';
import '../../ui/layout/layout.dart';
import '../../ui/theme_host.dart';
import '../../ui/tokens.dart';
import '../../ui/undo.dart';
import '../../ui/widgets/controls/board_rows.dart';
import '../../ui/widgets/controls/phone_rows.dart';
import '../../ui/widgets/empty_state.dart';
import '../../ui/widgets/focus_ring.dart';
import 'licenses_panel.dart';
import 'setting_anchor.dart';
import 'setting_values.dart';
import 'settings_catalog.dart';
import 'settings_groups.dart';
import 'settings_scope.dart';

part 'settings_board_phone.dart';

/// The settings read only when the player starts, by entry id.
const Map<RestartSetting, String> kRestartEntries = {
  RestartSetting.resumePlayback: 'resume',
  RestartSetting.watchLaterDir: 'resumeFolder',
  RestartSetting.normalizeDownmix: 'normalizeDownmix',
  RestartSetting.demuxerCacheDir: 'diskCacheFolder',
  RestartSetting.forceSeekable: 'forceSeeking',
};

/// The entries tagged "Restart": the ones above and the engine options.
final Set<String> kRestartIds = {...kRestartEntries.values, 'rawOptions'};

/// Settings on a desktop, as the design board draws them: the toolbar
/// with undo and redo; the outline of the seven groups with the search,
/// the Modified and Needs restart filters, the sections of the group open
/// (the one in view marked as the page scrolls) and the changed counts;
/// the sections as cards of rows, a sticky heading over them; and the
/// restart bar while something waits for one.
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
  final _history = UndoStack(limit: 200);
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  final _snap = <String, Object?>{};
  Timer? _poll, _seal;
  int _revision = 0;
  bool _modifiedOnly = false, _restartOnly = false;
  String? _current;

  /// The licenses page is open in place of the group's sections.
  bool _licenses = false;

  /// On a phone: the search has the app bar.
  bool _phoneSearch = false;

  /// On a phone: the row open in place.
  final _openRow = ValueNotifier<String?>(null);

  void _setState(VoidCallback f) => setState(f);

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
    if (_snap.isEmpty) {
      for (final MapEntry(:key, :value) in kSettingValues.entries) {
        _snap[key] = value.read(_scope);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(widget.poll, (_) => _check());
    _history.addListener(_noteFollows);
    _scroll.addListener(_spy);
    widget.query.addListener(_refresh);
  }

  /// Whether the pointer is on the outline.
  bool _inOutline = false;

  /// The groups opened while the pointer was on the outline: they stay
  /// open until it leaves, so the group clicked does not move up under
  /// it when one above it closes.
  final _lingering = <SettingsGroupId>{};

  /// Whether the group at [index] of the outline is the open one, in its
  /// frame.
  bool _framed(int index) =>
      index >= 0 &&
      index < SettingsGroupId.values.length &&
      !_filtering &&
      SettingsGroupId.values[index] == widget.group;

  void _leaveOutline() {
    _inOutline = false;
    if (_lingering.isNotEmpty) setState(_lingering.clear);
  }

  @override
  void didUpdateWidget(SettingsBoard old) {
    super.didUpdateWidget(old);
    if (old.group != widget.group && _inOutline) _lingering.add(old.group);
    _lingering.remove(widget.group);
    if (old.group != widget.group || old.phoneList != widget.phoneList) {
      _current = null;
      _licenses = false;
      _openRow.value = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _seal?.cancel();
    _focus?.removeListener(_onFocus);
    // The note's Undo is this board's: it goes with it.
    if (_note != null && identical(_notes?.note, _note)) _notes!.clear();
    _scroll.dispose();
    _openRow.dispose();
    _licensesFocus.dispose();
    _history.dispose();
    widget.query.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() => _revision++);
  }

  /// Whether the page is the one on show (the shell keeps the others
  /// built, hidden).
  bool _shown = true;

  /// The status bar's note this board showed, and the entry its Undo
  /// takes back.
  StatusNotes? _notes;
  StatusNote? _note;
  UndoEntry? _noted;

  /// Undo and redo write a value the player shows a moment later: until
  /// it does (or [_settle] passes) the poll leaves that row alone, so the
  /// old value is not taken for a new change.
  final _writes = <String, ({Object? value, DateTime until})>{};
  static const _settle = Duration(seconds: 2);

  /// The note goes once its change is no longer the one to undo (undone
  /// from the toolbar, or with Ctrl+Z).
  void _noteFollows() {
    if (_noted == null || identical(_history.latest, _noted)) return;
    _noted = null;
    if (_note != null && identical(_notes?.note, _note)) _notes!.clear();
    _note = null;
  }

  /// Reads every value: a change is recorded for undo and said in the
  /// status bar.
  void _check() {
    if (!mounted) return;
    var changed = false;
    for (final MapEntry(:key, :value) in kSettingValues.entries) {
      final now = value.read(_scope);
      final before = _snap[key];
      if (_writes[key] case final w?) {
        if (sameSettingValue(now, w.value)) {
          _writes.remove(key);
        } else if (DateTime.now().isBefore(w.until)) {
          continue;
        } else {
          // Never landed (refused): the value stays as the player has it.
          _writes.remove(key);
          _snap[key] = now;
          continue;
        }
      }
      if (sameSettingValue(now, before)) continue;
      _snap[key] = now;
      // Changed elsewhere (the transport's shuffle, the speed) while
      // Settings is hidden: not its change to record or to say.
      if (!_shown) continue;
      changed = true;
      final entry = SettingsCatalog.all.firstWhere((e) => e.id == key);
      void put(Object? v) {
        _snap[key] = v;
        _writes[key] = (value: v, until: DateTime.now().add(_settle));
        _write(key, value, v);
      }

      final change = _change(value.show(before), value.show(now));
      _history.push(
        UndoEntry(
          label: '${entry.title} $change',
          undo: () => put(before),
          redo: () => put(now),
          coalesceKey: key,
        ),
      );
      _seal?.cancel();
      _seal = Timer(const Duration(milliseconds: 700), _history.seal);
      final pushed = _history.latest;
      final notes = StatusNotesScope.read(context);
      notes?.show(
        '${entry.title} $change',
        onUndo: () {
          // Only this change, and only while it is still the latest.
          if (mounted && identical(_history.latest, pushed)) _history.undo();
        },
      );
      _notes = notes;
      _note = notes?.note;
      _noted = pushed;
    }
    if (changed) _refresh();
  }

  /// "60 → 30 s": the unit once when both share it.
  static String _change(String a, String b) {
    final ua = RegExp(r'\s(\S+)$').firstMatch(a)?.group(1);
    final ub = RegExp(r'\s(\S+)$').firstMatch(b)?.group(1);
    if (ua != null && ua == ub) {
      return '${a.substring(0, a.length - ua.length - 1)} → $b';
    }
    return '$a → $b';
  }

  void _write(String id, SettingValue value, Object? v) {
    if (id == 'theme' && v is ThemeMode) {
      ThemeController.maybeOf(context)?.mode = v;
    }
    unawaited(_scope.guard(() => value.write(_scope, v)));
  }

  bool _modified(String id) => kSettingValues[id]?.modified(_scope) ?? false;

  List<String> get _pending => [
    for (final s in RestartSetting.pending(
      _scope.settings,
      _scope.player.configuration,
    ))
      ?kRestartEntries[s],
    if (_scope.settings.rawOptionsPending) 'rawOptions',
  ];

  String get _q => widget.query.text.trim();

  bool get _filtering => _q.isNotEmpty || _modifiedOnly || _restartOnly;

  bool _visible(String id) {
    final e = SettingsCatalog.all.where((e) => e.id == id).firstOrNull;
    if (e == null) return true;
    if (_q.isNotEmpty && e.score(_q) == 0) return false;
    if (_modifiedOnly && !_modified(id)) return false;
    if (_restartOnly && !_pending.contains(id)) return false;
    return true;
  }

  /// The sections that show: the group's, or every group's while the
  /// search or a filter is on.
  List<String> get _sections => _filtering
      ? [for (final g in SettingsGroupId.values) ...g.sections]
      : widget.group.sections;

  String? _firstVisible(String section) => SettingsCatalog.all
      .where((e) => e.section == section && _visible(e.id))
      .map((e) => e.id)
      .firstOrNull;

  String? _lastVisible(String section) => SettingsCatalog.all
      .where((e) => e.section == section && _visible(e.id))
      .map((e) => e.id)
      .lastOrNull;

  List<String> get _shownSections => [
    for (final s in _sections)
      if (!_filtering || _firstVisible(s) != null) s,
  ];

  GlobalKey _key(String section) => _keys.putIfAbsent(section, GlobalKey.new);

  /// The section at the top of the view.
  void _spy() {
    final sections = _shownSections;
    String? best = sections.firstOrNull;
    for (final s in sections) {
      final ctx = _keys[s]?.currentContext;
      final box = ctx?.findRenderObject() as RenderBox?;
      final view =
          _scroll.position.context.notificationContext?.findRenderObject()
              as RenderBox?;
      if (box == null || view == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
      if (top <= 24) best = s;
    }
    if (best != _current) setState(() => _current = best);
  }

  /// A row asked for: the search and the filters let go, so it shows.
  void _onFocus() {
    if (!mounted || _focus?.value == null) return;
    _unfilter();
  }

  /// Clears the search and both filters.
  void _unfilter() {
    widget.query.clear();
    if (_modifiedOnly || _restartOnly) {
      setState(() {
        _modifiedOnly = false;
        _restartOnly = false;
        _revision++;
      });
    }
  }

  /// Shows [group], at [section] when one is given.
  void _openGroup(SettingsGroupId group, {String? section}) {
    _unfilter();
    widget.onGroup(group);
    if (section != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(section);
      });
    }
  }

  void _goTo(String section) {
    if (_licenses) {
      setState(() => _licenses = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(section);
      });
      return;
    }
    final ctx = _keys[section]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: Tokens.motion(context, Tokens.motionMedium),
      curve: Curves.easeOutCubic,
    );
    setState(() => _current = section);
  }

  @override
  Widget build(BuildContext context) {
    _shown = Visibility.of(context);
    final sections = _shownSections;
    final current = _licenses
        ? SettingsSections.about
        : _current ?? sections.firstOrNull;
    final pending = _pending;
    return UndoShortcuts(
      stack: _history,
      child: SettingsBoardRows(
        revision: _revision,
        query: _q,
        hidesEmpty: _filtering,
        reservedBottom: pending.isEmpty ? 0 : 92,
        modified: _modified,
        needsRestart: kRestartIds.contains,
        visible: _visible,
        firstVisible: _firstVisible,
        lastVisible: _lastVisible,
        phone: widget.phone,
        sectionLabel: widget.phone ? _phoneLabel : null,
        isFirstSection: (s) => s == sections.firstOrNull,
        sectionKey: _key,
        defaultText: (id) {
          final v = kSettingValues[id];
          return v?.show(v.fallback(_scope));
        },
        reset: (id) {
          final v = kSettingValues[id];
          if (v == null) return null;
          return () => _write(id, v, v.fallback(_scope));
        },
        child: widget.phone
            ? _phone(pending)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _toolbar(),
                  Container(height: 1, color: Tokens.line),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: 264, child: _outline(current, pending)),
                        Container(width: 1, color: Tokens.line),
                        Expanded(
                          child: _licenses
                              ? _licensesPage()
                              : OpenLicenses(
                                  open: _openLicenses,
                                  child: _content(sections, current, pending),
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

  Widget _toolbar() => ListenableBuilder(
    listenable: _history,
    builder: (context, _) => SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 24, right: 12),
        child: Row(
          spacing: 4,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Settings',
                  style: Tokens.heading.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            _IconButton(
              glyph: Glyphs.undoFx,
              tooltip: _history.latest == null
                  ? 'Undo'
                  : 'Undo: ${_history.latest!.label}',
              onTap: _history.canUndo ? _history.undo : null,
            ),
            _IconButton(
              glyph: Glyphs.redo,
              tooltip: _history.nextRedo == null
                  ? 'Redo'
                  : 'Redo: ${_history.nextRedo!.label}',
              onTap: _history.canRedo ? _history.redo : null,
            ),
            Builder(
              builder: (context) => _IconButton(
                glyph: Glyphs.moreV,
                tooltip: 'More',
                onTap: () => _more(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _more(BuildContext button) async {
    final box = button.findRenderObject() as RenderBox?;
    final picked = await showStudioMenu<String>(
      context,
      position: box?.localToGlobal(box.size.bottomCenter(Offset.zero)),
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

  /// The licenses as a page in the panel: the outline, the transport and
  /// the status bar stay; back or Escape returns to Advanced.
  Widget _licensesPage() {
    final versions = _scope.player.state.versions;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _closeLicenses,
      },
      child: Focus(
        focusNode: _licensesFocus,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 47,
              padding: const EdgeInsets.symmetric(horizontal: 32),
              alignment: Alignment.centerLeft,
              child: LicensesCrumb(onBack: _closeLicenses),
            ),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 32, 16),
                child: LicensesPanel(
                  versions: {
                    if (versions.mpvVersion.isNotEmpty)
                      'mpv': _bare(versions.mpvVersion),
                    if (versions.ffmpegVersion.isNotEmpty)
                      'FFmpeg': _bare(versions.ffmpegVersion),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "0.42.0" of "mpv 0.42.0-dirty", "8.0" of "n8.0".
  static String _bare(String v) {
    final m = RegExp(r'\d+(?:\.\d+)+').firstMatch(v);
    return m?.group(0) ?? v;
  }

  Widget _outline(String? current, List<String> pending) {
    final modifiedCount = kSettingValues.keys.where(_modified).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SearchField(
            controller: widget.query,
            focus: widget.searchFocus,
            count: SettingsCatalog.all.length,
          ),
          const SizedBox(height: 10),
          // Two lines rather than past the edge, with larger text.
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _FilterChip(
                label: 'Modified',
                count: modifiedCount,
                on: _modifiedOnly,
                lead: const _AmberDot(7),
                onTap: () => setState(() {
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
                onTap: () => setState(() {
                  _restartOnly = !_restartOnly;
                  _revision++;
                }),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: MouseRegion(
              onEnter: (_) => _inOutline = true,
              onExit: (_) => _leaveOutline(),
              child: ListView(
                key: const ValueKey('settings-outline'),
                padding: EdgeInsets.zero,
                children: [
                  for (final (i, g) in SettingsGroupId.values.indexed) ...[
                    // Groups 4 apart, as the sidebar's items; the open
                    // group's frame takes its padding from the gaps
                    // around it, so no header moves as groups open.
                    SizedBox(height: _framed(i) || _framed(i - 1) ? 0 : 4),
                    _OpenGroup(
                      open: _framed(i),
                      children: [
                        _GroupItem(
                          group: g,
                          current: !_filtering && g == widget.group,
                          changed: SettingsCatalog.all
                              .where((e) => e.group == g && _modified(e.id))
                              .length,
                          onTap: () => _openGroup(g),
                        ),
                        if (!_filtering &&
                            (g == widget.group || _lingering.contains(g)))
                          for (final s in g.sections) ...[
                            const SizedBox(height: 2),
                            _SectionItem(
                              label: s,
                              current: g == widget.group && s == current,
                              changed: SettingsCatalog.all.any(
                                (e) => e.section == s && _modified(e.id),
                              ),
                              onTap: () => g == widget.group
                                  ? _goTo(s)
                                  : _openGroup(g, section: s),
                            ),
                          ],
                      ],
                    ),
                  ],
                  SizedBox(
                    height: _framed(SettingsGroupId.values.length - 1) ? 0 : 4,
                  ),
                ],
              ),
            ),
          ),
          // The licenses change nothing: no word on undo under them.
          if (!_licenses)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Changes apply as you make them.\n'),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: KeyCap(_apple(context) ? 'Cmd Z' : 'Ctrl Z'),
                    ),
                    const TextSpan(text: ' undoes the last one.'),
                  ],
                ),
                style: Tokens.body.copyWith(
                  fontSize: 12,
                  height: 1.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static bool _apple(BuildContext context) {
    final p = Theme.of(context).platform;
    return p == TargetPlatform.macOS || p == TargetPlatform.iOS;
  }

  /// What the search and the filters say when they leave no setting: the
  /// app's empty state, its words after what emptied the list.
  Widget _noResults({bool scrolls = true, EdgeInsetsGeometry? padding}) {
    final (icon, title, message) = _q.isNotEmpty
        ? (
            Icons.search_off_rounded,
            'No setting matches',
            _modifiedOnly || _restartOnly
                ? 'Nothing the filters keep matches "$_q".'
                : 'Nothing in Settings matches "$_q".',
          )
        : _restartOnly
        ? (
            Icons.restart_alt_rounded,
            'Nothing waits for a restart',
            'Every change so far already applies.',
          )
        : (
            Icons.tune_rounded,
            'No setting changed',
            'Every setting is at its default.',
          );
    return Semantics(
      liveRegion: true,
      child: EmptyState(
        key: const ValueKey('settings-no-results'),
        compact: true,
        scrolls: scrolls,
        padding: padding,
        icon: icon,
        title: title,
        message: message,
      ),
    );
  }

  Widget _content(
    List<String> sections,
    String? current,
    List<String> pending,
  ) {
    final count = SettingsCatalog.all.where((e) => _visible(e.id)).length;
    final inGroup = SettingsCatalog.all
        .where((e) => e.group == widget.group)
        .length;
    final heading = _filtering
        ? Row(
            spacing: 10,
            children: [
              Text('Results', style: Tokens.heading.copyWith(fontSize: 18)),
              const Spacer(),
              Text(
                count == 1 ? '1 setting' : '$count settings',
                style: Tokens.body.copyWith(
                  fontSize: 12.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ],
          )
        // The crumb on the left, the counts at the right edge, what the two
        // leave free between them; narrow, the counts give way first.
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              Flexible(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    Text(
                      widget.group.title,
                      style: Tokens.heading.copyWith(fontSize: 18),
                    ),
                    GlyphIcon(
                      Glyphs.chevronRight,
                      size: 16,
                      color: Tokens.fgFaint,
                    ),
                    if (current != null)
                      Flexible(
                        child: Text(
                          current,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  '${widget.group.sections.length} sections · '
                  '$inGroup settings',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ],
          );
    final body = _filtering
        ? [for (final g in SettingsGroupId.values) ...settingsSections(g)]
        : settingsSections(widget.group);
    final names = [
      for (final id in pending)
        SettingsCatalog.all.firstWhere((e) => e.id == id).title,
    ];
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 47,
              padding: const EdgeInsets.symmetric(horizontal: 32),
              alignment: Alignment.centerLeft,
              child: Semantics(header: true, child: heading),
            ),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FocusTraversalGroup(
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(
                          24,
                          0,
                          32,
                          pending.isEmpty ? PageEnd.of(context) : 104,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: body,
                        ),
                      ),
                    ),
                  ),
                  // Nothing left: said in the middle of the panel, over
                  // the hidden sections that stay built.
                  if (_filtering && count == 0)
                    Positioned.fill(child: _noResults()),
                ],
              ),
            ),
          ],
        ),
        if (pending.isNotEmpty) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 96,
            child: IgnorePointer(child: CustomPaint(painter: _Fade(Tokens.bg))),
          ),
          Positioned(
            left: 24,
            right: 32,
            bottom: 16,
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: _RestartBar(
                  names: names,
                  onReview: () => setState(() {
                    _restartOnly = true;
                    _revision++;
                  }),
                  onRestart: _scope.restart,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.glyph,
    required this.tooltip,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: tooltip,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: FocusRing(
          shape: const CircleBorder(),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 36,
                child: Center(
                  child: GlyphIcon(glyph, size: 18, color: Tokens.fgDim),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _AmberDot extends StatelessWidget {
  const _AmberDot(this.size);

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: Tokens.amber, shape: BoxShape.circle),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.count,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final int count;

  @override
  Widget build(BuildContext context) {
    final apple =
        Theme.of(context).platform == TargetPlatform.macOS ||
        Theme.of(context).platform == TargetPlatform.iOS;
    final style = Tokens.body.copyWith(fontSize: 13.5);
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12, right: 8),
      decoration: ShapeDecoration(
        color: Tokens.surface3,
        shape: Tokens.shape(Tokens.rSm),
      ),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(Glyphs.search, size: 18, color: Tokens.fgFaint),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  controller.clear();
                  focus.unfocus();
                },
              },
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: style,
                cursorColor: Tokens.accent,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: 'Search $count settings',
                  hintStyle: style.copyWith(color: Tokens.fgFaint),
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? ExcludeSemantics(child: KeyCap(apple ? 'Cmd F' : 'Ctrl F'))
                : _IconButton(
                    glyph: Glyphs.close,
                    tooltip: 'Clear the search',
                    onTap: controller.clear,
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.on,
    required this.lead,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool on;
  final Widget lead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rXs),
      side: on
          ? BorderSide.none
          : BorderSide(
              color: Tokens.line2,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
    );
    final fg = on ? Tokens.onAccentContainer : Tokens.fgDim;
    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: on ? Tokens.accentContainer : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 30,
              padding: const EdgeInsets.only(left: 10, right: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  lead,
                  // The count in mono on the label's baseline, as text
                  // runs on, not centred on its own box.
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: 6,
                    children: [
                      Text(
                        label,
                        style: Tokens.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                      Text(
                        '$count',
                        style: Tokens.numeric.copyWith(
                          fontSize: 11.5,
                          color: on ? Tokens.onAccentContainer : Tokens.fg,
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
    );
  }
}

Glyph _glyphOf(SettingsGroupId g) => switch (g) {
  SettingsGroupId.general => Glyphs.toggle,
  SettingsGroupId.playback => Glyphs.playCircle,
  SettingsGroupId.loudness => Glyphs.loudBars,
  SettingsGroupId.output => Glyphs.speaker,
  SettingsGroupId.network => Glyphs.cloud,
  SettingsGroupId.visuals => Glyphs.visuals,
  SettingsGroupId.advanced => Glyphs.wrench,
};

class _GroupItem extends StatelessWidget {
  const _GroupItem({
    required this.group,
    required this.current,
    required this.changed,
    required this.onTap,
  });

  final SettingsGroupId group;
  final bool current;
  final int changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    final fg = current ? Tokens.fg : Tokens.fgDim;
    return Semantics(
      container: true,
      button: true,
      selected: current,
      label: changed == 0 ? group.title : '${group.title}, $changed changed',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 12,
                children: [
                  GlyphIcon(_glyphOf(group), size: 18, color: fg),
                  Expanded(
                    child: Text(
                      group.title,
                      style: Tokens.body.copyWith(
                        fontWeight: current ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (changed > 0) ...[
                    const _AmberDot(6),
                    Text(
                      '$changed',
                      style: Tokens.numeric.copyWith(
                        fontSize: 11.5,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The open group in the outline: its row and its sections held in a
/// light box, so they read as one place; a closed group is its row.
class _OpenGroup extends StatelessWidget {
  const _OpenGroup({required this.open, required this.children});

  final bool open;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (!open) return column;
    return Container(
      key: const ValueKey('open-group'),
      // 4 in all, with the 1 of the line: the gaps around the frame.
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        color: Tokens.fg.withValues(alpha: 0.04),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: Tokens.line,
            strokeAlign: BorderSide.strokeAlignInside,
          ),
        ),
      ),
      child: column,
    );
  }
}

class _SectionItem extends StatelessWidget {
  const _SectionItem({
    required this.label,
    required this.current,
    required this.changed,
    required this.onTap,
  });

  final String label;
  final bool current, changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(10);
    return Semantics(
      container: true,
      button: true,
      selected: current,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: current ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: SizedBox(
              height: 32,
              child: Stack(
                children: [
                  if (current)
                    Positioned(
                      left: 30,
                      top: 9,
                      bottom: 9,
                      width: 3,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: Tokens.accent,
                          shape: Tokens.shape(1.5),
                        ),
                      ),
                    ),
                  // The label centred in the row, on the bar's middle.
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 42, right: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body.copyWith(
                                fontSize: 13,
                                fontWeight: current
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: current ? Tokens.fg : Tokens.fgFaint,
                              ),
                            ),
                          ),
                          if (changed) const _AmberDot(6),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RestartBar extends StatelessWidget {
  const _RestartBar({
    required this.names,
    required this.onReview,
    required this.onRestart,
  });

  final List<String> names;
  final VoidCallback onReview;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final n = names.length;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        height: 60,
        padding: const EdgeInsets.only(left: 12, right: 10),
        decoration: ShapeDecoration(
          color: Tokens.surface3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Tokens.line2),
          ),
        ),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: ShapeDecoration(
                color: Tokens.amber.withValues(alpha: 0.16),
                shape: Tokens.shape(Tokens.rSm),
              ),
              alignment: Alignment.center,
              child: GlyphIcon(Glyphs.restart, size: 20, color: Tokens.amber),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n == 1
                        ? '1 change applies after a player restart'
                        : '$n changes apply after a player restart',
                    style: Tokens.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${names.join(' · ')} · the queue and position are kept',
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
            BoardTextButton(label: 'Review', onTap: onReview),
            _FilledButton(
              label: 'Restart player',
              onTap: onRestart == null ? null : () => onRestart!(),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilledButton extends StatelessWidget {
  const _FilledButton({
    required this.label,
    required this.onTap,
    this.icon = true,
  });

  final String label;
  final VoidCallback? onTap;

  /// The restart arrow before the label.
  final bool icon;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: FocusRing(
      child: Material(
        color: Tokens.accent,
        shape: Tokens.pill,
        child: InkWell(
          onTap: onTap,
          customBorder: Tokens.pill,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (icon)
                  GlyphIcon(Glyphs.restart, size: 16, color: Tokens.onAccent),
                Text(
                  label,
                  style: Tokens.body.copyWith(
                    fontSize: 13,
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
  );
}

/// The page fading into the panel under the restart bar.
class _Fade extends CustomPainter {
  _Fade(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color],
          stops: const [0, 0.7],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Fade old) => old.color != color;
}
