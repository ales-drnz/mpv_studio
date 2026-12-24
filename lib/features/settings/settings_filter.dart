import 'package:flutter/widgets.dart';

import 'setting_values.dart';
import 'settings_catalog.dart';

/// What Settings shows: every row of a group, or the rows the search, the
/// Modified and the Needs restart filters keep across all of them.
class SettingsFilter extends ChangeNotifier {
  SettingsFilter(this.query, {required this.modified, required this.pending}) {
    query.addListener(notifyListeners);
  }

  /// What is searched for.
  final TextEditingController query;

  /// Whether the setting of an id is away from its default.
  final bool Function(String id) modified;

  /// The settings that wait for a restart.
  final List<String> Function() pending;

  bool get modifiedOnly => _modifiedOnly;
  bool _modifiedOnly = false;

  bool get restartOnly => _restartOnly;
  bool _restartOnly = false;

  String get text => query.text.trim();

  /// Whether the results show in place of a group.
  bool get on => text.isNotEmpty || chips;

  /// Whether one of the two filters is on, whatever is searched.
  bool get chips => _modifiedOnly || _restartOnly;

  void toggleModified() {
    _modifiedOnly = !_modifiedOnly;
    notifyListeners();
  }

  void toggleRestart() {
    _restartOnly = !_restartOnly;
    notifyListeners();
  }

  /// The settings that wait for a restart, with what else is searched.
  void showPending() {
    _restartOnly = true;
    notifyListeners();
  }

  void clearChips() {
    if (!chips) return;
    _modifiedOnly = _restartOnly = false;
    notifyListeners();
  }

  /// Clears the search and both filters.
  void clear() {
    query.clear();
    clearChips();
  }

  bool visible(String id) {
    final e = SettingsCatalog.byId(id);
    return e == null || _keeps(e);
  }

  bool _keeps(SettingEntry e) {
    if (text.isNotEmpty && e.score(text) == 0) return false;
    if (_modifiedOnly && !modified(e.id)) return false;
    return !_restartOnly || pending().contains(e.id);
  }

  Iterable<SettingEntry> get _kept => SettingsCatalog.all.where(_keeps);

  /// How many settings the results have.
  int get count => _kept.length;

  Iterable<String> _keptIn(String section) =>
      _kept.where((e) => e.section == section).map((e) => e.id);

  String? firstVisible(String section) => _keptIn(section).firstOrNull;
  String? lastVisible(String section) => _keptIn(section).lastOrNull;

  /// The sections that show: [group]'s, or every group's with a row kept.
  List<String> sections(SettingsGroupId group) => !on
      ? group.sections
      : [
          for (final g in SettingsGroupId.values)
            for (final s in g.sections)
              if (firstVisible(s) != null) s,
        ];

  /// How many settings are away from their default.
  int get changed => kSettingValues.keys.where(modified).length;

  int changedIn(SettingsGroupId group) => SettingsCatalog.all
      .where((e) => e.group == group && modified(e.id))
      .length;

  bool sectionChanged(String section) =>
      SettingsCatalog.all.any((e) => e.section == section && modified(e.id));

  @override
  void dispose() {
    query.removeListener(notifyListeners);
    super.dispose();
  }
}
