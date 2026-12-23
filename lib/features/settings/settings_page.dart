import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shell/ui_memory.dart';
import '../../ui/layout/layout.dart';
import '../onboarding/onboarding.dart';
import 'setting_anchor.dart';
import 'settings_board.dart';
import 'settings_catalog.dart';
import 'settings_scope.dart';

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
            // One page at a time: back to the list of groups.
            if (_open != null && !_wide(context))
              const SingleActivator(LogicalKeyboardKey.escape): _close,
          },
          // Holds the keyboard focus when nothing inside has it, so the
          // shortcuts above work as soon as the page shows.
          child: Focus(autofocus: true, child: LayoutBuilder(builder: _layout)),
        ),
      ),
    );
  }

  /// Whether the page is the design board's on a desktop: wide, with a
  /// pointer.
  bool _wide(BuildContext context) =>
      TransportPresence.of(context) &&
      context.layout.isPointer &&
      !context.layout.width.below(WidthClass.expanded);

  Widget _layout(BuildContext context, BoxConstraints c) {
    if (_wide(context)) {
      return SettingsBoard(
        group: _open ?? SettingsGroupId.general,
        onGroup: _openGroup,
        query: _query,
        searchFocus: _searchField,
      );
    }
    // The design board's page on a phone and on a tablet: one page at a
    // time, no wider than its rows read well.
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SettingsBoard(
          phone: true,
          phoneList: _open == null,
          group: _open ?? SettingsGroupId.general,
          onGroup: _openGroup,
          onClose: _close,
          query: _query,
          searchFocus: _searchField,
        ),
      ),
    );
  }
}
