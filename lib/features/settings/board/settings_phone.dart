import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../shell/nav_parts.dart' show openMorePage;
import '../../../shell/phone_more.dart' show PhoneMoreScope;
import '../../../shell/sections.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/undo.dart';
import '../../../ui/widgets/controls/phone_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../settings_catalog.dart';
import '../settings_filter.dart';
import '../settings_groups.dart';
import 'filter_chips.dart';
import 'no_settings.dart';
import 'restart_bar.dart';
import 'settings_outline.dart';

// Settings on a phone, as the design board draws it: a page pushed from
// More, never a sheet.

/// The list of the seven groups under the search and the filters; a
/// group's page of rows with the value on the right, a row opening in
/// place; the search filtering the real rows, grouped by group and
/// section; the restart bar over the mini player.
class SettingsPhone extends StatelessWidget {
  const SettingsPhone({
    super.key,
    required this.filter,
    required this.history,
    required this.group,
    required this.open,
    required this.onGroup,
    required this.onClose,
    required this.searching,
    required this.onSearching,
    required this.searchFocus,
    required this.openRow,
    required this.scroll,
    required this.onRestart,
  });

  final SettingsFilter filter;
  final UndoStack history;

  /// The group picked, on its page when [open]; else the list shows.
  final SettingsGroupId group;
  final bool open;
  final ValueChanged<SettingsGroupId> onGroup;
  final VoidCallback? onClose;

  /// The search has the app bar.
  final bool searching;
  final ValueChanged<bool> onSearching;
  final FocusNode searchFocus;

  /// The row open in place.
  final ValueNotifier<String?> openRow;
  final ScrollController scroll;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final pending = filter.pending();
    final results = searching || filter.on;
    final list = !open && !results;
    final floating = FloatingChrome.of(context);
    final barRoom = pending.isEmpty ? 0.0 : 66.0;
    final Widget body;
    if (list) {
      body = ListView(
        padding: EdgeInsets.fromLTRB(12, 0, 12, PageEnd.of(context) + barRoom),
        children: [
          _PhoneSearchButton(
            count: SettingsCatalog.all.length,
            onTap: _startSearch,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
            child: Row(spacing: 6, children: settingsFilterChips(filter)),
          ),
          const SizedBox(height: 8),
          for (final g in SettingsGroupId.values)
            _PhoneGroupRow(
              group: g,
              first: g == SettingsGroupId.values.first,
              last: g == SettingsGroupId.values.last,
              changed: filter.changedIn(g),
              onTap: () => onGroup(g),
            ),
        ],
      );
    } else {
      final shown = filter.sections(group);
      final count = filter.count;
      final groups = {for (final s in shown) SettingsGroupId.of(s)}.length;
      body = SingleChildScrollView(
        controller: scroll,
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
                    if (filter.text.isNotEmpty)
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
              if (filter.chips)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
                  child: Row(spacing: 6, children: settingsFilterChips(filter)),
                ),
            ],
            ...results
                ? [
                    for (final g in SettingsGroupId.values)
                      ...settingsSections(g),
                  ]
                : settingsSections(group),
            if (results && count == 0)
              NoSettings(
                filter,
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
      canPop: list && !searching && openRow.value == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: PhoneOpenRow(
        notifier: openRow,
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back},
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(context, list, results),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: body),
                    if (pending.isNotEmpty)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: floating + 2,
                        child: PhoneRestartBar(
                          pending: pending,
                          onRestart: onRestart,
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

  /// The app bar: back, the title and an action; while searching, the
  /// search field in its place.
  Widget _bar(BuildContext context, bool list, bool results) {
    if (searching) {
      return SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _PhoneSearchField(
            controller: filter.query,
            focus: searchFocus,
            onBack: _endSearch,
          ),
        ),
      );
    }
    final title = list || results ? 'Settings' : group.title;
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
                onTap: list ? () => _toMore(context) : _back,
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
                listenable: history,
                builder: (context, _) => _PhoneIconButton(
                  glyph: Glyphs.undo,
                  tooltip: 'Undo',
                  onTap: history.canUndo ? history.undo : null,
                ),
              )
            else
              _PhoneIconButton(
                glyph: Glyphs.search,
                tooltip: 'Search settings',
                onTap: _startSearch,
              ),
          ],
        ),
      ),
    );
  }

  /// Opens More again from the list, and goes where it is left for.
  Future<void> _toMore(BuildContext context) async {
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

  void _startSearch() {
    onSearching(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (searchFocus.context != null) searchFocus.requestFocus();
    });
  }

  void _endSearch() {
    filter.query.clear();
    searchFocus.unfocus();
    onSearching(false);
  }

  /// Back, or Escape: out of the search (its text first), out of the
  /// filters, then out of the group.
  void _back() {
    if (searching) {
      if (filter.query.text.isNotEmpty) {
        filter.query.clear();
      } else {
        _endSearch();
      }
      return;
    }
    if (filter.chips) {
      filter.clearChips();
      return;
    }
    if (openRow.value != null) {
      openRow.value = null;
      return;
    }
    if (open) onClose?.call();
  }
}

/// The label over a section on a phone: its name, or in the results the
/// group's icon and "Group › Section".
class PhoneSectionLabel extends StatelessWidget {
  const PhoneSectionLabel(this.section, {super.key, required this.inResults});

  final String section;
  final bool inResults;

  @override
  Widget build(BuildContext context) {
    final g = SettingsGroupId.values
        .where((g) => g.sections.contains(section))
        .firstOrNull;
    if (!inResults || g == null) {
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
        GlyphIcon(settingsGroupGlyph(g), size: 14, color: Tokens.fgFaint),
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
                        settingsGroupGlyph(group),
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
                          const AmberDot(6),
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
