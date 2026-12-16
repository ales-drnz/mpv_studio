import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shell/ui_memory.dart';
import '../../ui/layout/layout.dart';
import '../../ui/tokens.dart';
import '../../ui/widgets/focus_ring.dart';
import '../../ui/widgets/lead_tile.dart';
import '../onboarding/onboarding.dart';
import 'restart_banner.dart';
import 'setting_anchor.dart';
import 'settings_board.dart';
import 'settings_catalog.dart';
import 'settings_groups.dart';
import 'settings_scope.dart';
import 'settings_search.dart';

/// The full configuration, in seven groups by purpose ([SettingsGroupId]).
/// Every control writes straight through to the live player; the
/// `AppSettings` observer records each change, so the configuration is
/// restored on the next launch.
///
/// Wide windows show the group list and the open group side by side; narrow
/// ones push the group over the list, and Android back closes it. The
/// search field finds a setting in any group by title, description and
/// keywords, and jumps to it. Settings the player reads only when it is
/// created raise the [RestartBanner].
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// The group open, as the user left it.
  late SettingsGroupId? _open = SettingsGroupId.values
      .where((g) => g.name == UiMemory.recall<String>(context, 'settingsGroup'))
      .firstOrNull;
  final _focus = SettingsFocus();
  final _query = TextEditingController();
  final _searchField = FocusNode(debugLabel: 'settings search');

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    SettingsFocus.requested.addListener(_takeRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeRequest();
    });
  }

  /// Reveals the setting the palette asked for.
  void _takeRequest() {
    final id = SettingsFocus.requested.value;
    if (id == null) return;
    SettingsFocus.requested.value = null;
    final entry = SettingsCatalog.all.where((e) => e.id == id).firstOrNull;
    if (entry != null) _reveal(entry);
  }

  @override
  void dispose() {
    SettingsFocus.requested.removeListener(_takeRequest);
    _focus.dispose();
    _query.dispose();
    _searchField.dispose();
    super.dispose();
  }

  void _openGroup(SettingsGroupId group) {
    setState(() => _open = group);
    UiMemory.keep(context, 'settingsGroup', group.name);
  }

  void _close() {
    setState(() => _open = null);
    UiMemory.keep(context, 'settingsGroup', null);
  }

  /// Opens [entry]'s group and reveals the row. The search field lets go
  /// of the focus, so a soft keyboard closes over the row it jumped to.
  void _reveal(SettingEntry entry) {
    _searchField.unfocus();
    _openGroup(entry.group);
    _focus.value = entry.id;
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScope.fromApp(
      context: context,
      showWelcome: showOnboarding,
      child: SettingsFocusScope(
        focus: _focus,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _searchField.requestFocus,
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
                _searchField.requestFocus,
          },
          // Holds the keyboard focus when nothing inside has it, so the
          // shortcuts above work as soon as the page shows.
          child: Focus(autofocus: true, child: LayoutBuilder(builder: _layout)),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, BoxConstraints c) {
    final layout = context.layout;
    // The design board's page on a phone: one page at a time.
    if (layout.width == WidthClass.compact) {
      return SettingsBoard(
        phone: true,
        phoneList: _open == null,
        group: _open ?? SettingsGroupId.general,
        onGroup: _openGroup,
        onClose: _close,
        query: _query,
        searchFocus: _searchField,
      );
    }
    // The design board's page on a desktop: wide, with a pointer.
    if (TransportPresence.of(context) &&
        layout.isPointer &&
        !layout.width.below(WidthClass.expanded)) {
      return SettingsBoard(
        group: _open ?? SettingsGroupId.general,
        onGroup: _openGroup,
        query: _query,
        searchFocus: _searchField,
      );
    }
    final body = c.maxWidth - layout.pagePadding.horizontal;
    final split = TwoPane.splitsAt(body.clamp(0, Breakpoints.wide));
    // With room for three columns the page grows, and the group's cards
    // go in two columns beside the list.
    final three = split && body >= Breakpoints.threeColumns;
    // Side by side, a group is always open; one at a time, the list shows
    // until the user picks one.
    final open = _open ?? (split ? SettingsGroupId.general : null);
    final pushed = !split && open != null;
    final query = _query.text.trim();

    final list = Padding(
      padding: EdgeInsets.only(right: split ? layout.gap : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrollRoom.fixed(
            child: SettingsSearchField(
              controller: _query,
              focusNode: _searchField,
              onSubmit: () {
                final results = searchSettings(_query.text.trim());
                if (results.isNotEmpty) _reveal(results.first);
              },
            ),
          ),
          const SizedBox(height: Tokens.s12),
          Expanded(
            child: query.isEmpty
                ? _GroupList(selected: split ? open : null, onOpen: _openGroup)
                : SettingsSearchResults(
                    query: query,
                    onOpen: _reveal,
                    onSearch: (word) => _query.value = TextEditingValue(
                      text: word,
                      selection: TextSelection.collapsed(offset: word.length),
                    ),
                  ),
          ),
        ],
      ),
    );

    final detail = open == null
        ? null
        : Padding(
            padding: EdgeInsets.only(left: split ? layout.gap : 0),
            child: _GroupDetail(
              key: ValueKey(open),
              group: open,
              heading: split,
            ),
          );

    return PageFrame(
      title: pushed ? open.title : 'Settings',
      onBack: pushed ? _close : null,
      scrollable: false,
      maxWidth: three ? Breakpoints.full : Breakpoints.wide,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrollRoom.fixed(child: const RestartBanner()),
          Expanded(
            child: TwoPane(list: list, detail: detail, onCloseDetail: _close),
          ),
        ],
      ),
    );
  }
}

/// The seven groups, each with its summary.
class _GroupList extends StatelessWidget {
  const _GroupList({required this.selected, required this.onOpen});

  /// The group shown beside the list, highlighted; null when one at a time.
  final SettingsGroupId? selected;
  final ValueChanged<SettingsGroupId> onOpen;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      child: ListView(
        padding: PageEnd.padding(context),
        children: [
          for (final g in SettingsGroupId.values)
            Padding(
              // Gaps between the tiles only: the last one ends at the
              // page end.
              padding: EdgeInsets.only(top: g.index > 0 ? Tokens.s8 : 0),
              child: _GroupTile(
                group: g,
                selected: g == selected,
                pushes: selected == null,
                onTap: () => onOpen(g),
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.group,
    required this.selected,
    required this.pushes,
    required this.onTap,
  });

  final SettingsGroupId group;
  final bool selected;

  /// Opening it covers the list (shows a chevron).
  final bool pushes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? Tokens.onAccentContainer : null;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? Tokens.accentContainer : Tokens.surface,
        shape: Tokens.shape(Tokens.rLg),
        child: FocusRing(
          shape: Tokens.shape(Tokens.rLg),
          inside: true,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.shape(Tokens.rLg),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: context.layout.minTap + Tokens.s16,
              ),
              child: Padding(
                padding: const EdgeInsets.all(Tokens.s16),
                child: LeadTile(
                  icon: group.icon,
                  title: group.title,
                  subtitle: group.summary,
                  color: ink,
                  selected: selected,
                  trailing: pushes
                      ? Icon(
                          Icons.chevron_right_rounded,
                          color: ink ?? Tokens.fgFaint,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The section cards of one group, scrolling on their own. [heading] shows
/// the group's title on top (beside the list, where the page title says
/// "Settings").
class _GroupDetail extends StatelessWidget {
  const _GroupDetail({super.key, required this.group, required this.heading});

  final SettingsGroupId group;
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final sections = settingsSections(group);
    // Gaps between the cards only: the last one ends at the page end.
    Widget column(Iterable<Widget> cards) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, section) in cards.indexed) ...[
          if (i > 0) const SizedBox(height: Tokens.s24),
          section,
        ],
      ],
    );
    return FocusTraversalGroup(
      child: LayoutBuilder(
        builder: (context, c) {
          final gap = context.layout.gap;
          final two =
              sections.length > 1 &&
              c.maxWidth >= 2 * Breakpoints.cardColumn + gap;
          // Two columns read down the first, then the second, in the
          // group's order.
          final half = (sections.length + 1) ~/ 2;
          return SingleChildScrollView(
            padding: PageEnd.padding(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (heading)
                  Padding(
                    // Inset like the rows of the cards below.
                    padding: const EdgeInsets.fromLTRB(
                      Tokens.s16,
                      Tokens.s8,
                      Tokens.s16,
                      Tokens.s8,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(group.title, style: Tokens.titleSm),
                    ),
                  ),
                if (two)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A traversal group per column: Tab reads down the
                      // first, then the second, not across the rows.
                      Expanded(
                        child: FocusTraversalGroup(
                          child: column(sections.take(half)),
                        ),
                      ),
                      SizedBox(width: gap),
                      Expanded(
                        child: FocusTraversalGroup(
                          child: column(sections.skip(half)),
                        ),
                      ),
                    ],
                  )
                else
                  column(sections),
              ],
            ),
          );
        },
      ),
    );
  }
}
