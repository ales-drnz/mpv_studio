import 'package:material_ui/material_ui.dart';

/// What the board knows of the rows below: which are changed, which wait
/// for a restart, which the search and the filters keep, and how a row
/// goes back to its default.
class SettingsBoardRows extends InheritedWidget {
  const SettingsBoardRows({
    super.key,
    required this.modified,
    required this.needsRestart,
    required this.visible,
    required this.firstVisible,
    required this.defaultText,
    required this.reset,
    required this.query,
    required this.revision,
    required this.sectionKey,
    required this.isFirstSection,
    this.hidesEmpty = false,
    this.reservedBottom = 0,
    this.phone = false,
    this.lastVisible,
    this.sectionLabel,
    required super.child,
  });

  /// The label over a section on a phone, by its name; the plain name
  /// when null.
  final Widget Function(String section)? sectionLabel;

  /// The rows of a phone: the value on the right, opening in place.
  final bool phone;

  /// The last row the filters keep in a section, by the section's name.
  final String? Function(String section)? lastVisible;

  /// How much of the page's bottom something covers (the restart bar):
  /// a menu opens above its field rather than under it.
  final double reservedBottom;

  /// The key of a section's card, for the outline to scroll to it.
  final GlobalKey Function(String section) sectionKey;

  /// Whether a section is the first of what shows (its name is in the
  /// sticky heading).
  final bool Function(String section) isFirstSection;

  /// Whether the search or a filter is on: sections with no row kept
  /// disappear.
  final bool hidesEmpty;

  final bool Function(String id) modified;

  /// Whether the setting is read only when the player starts.
  final bool Function(String id) needsRestart;
  final bool Function(String id) visible;

  /// The first row the filters keep in a section, by the section's name.
  final String? Function(String section) firstVisible;

  /// The default as the row shows it ("60 s"), for the reset's tooltip.
  final String? Function(String id) defaultText;
  final VoidCallback? Function(String id) reset;

  /// The search, to mark in the titles.
  final String query;

  /// Changes whenever a value does, so the rows rebuild.
  final int revision;

  static SettingsBoardRows? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsBoardRows>();

  /// For what shows only inside Settings.
  static SettingsBoardRows of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(SettingsBoardRows old) =>
      old.revision != revision ||
      old.query != query ||
      old.hidesEmpty != hidesEmpty ||
      old.phone != phone ||
      old.reservedBottom != reservedBottom;
}

/// The setting a row stands for: put above it by its anchor.
class SettingRowId extends InheritedWidget {
  const SettingRowId({
    super.key,
    required this.id,
    required this.section,
    required this.description,
    required super.child,
  });

  final String id, section;

  /// The catalog's help line, without the instructions the old rows
  /// carried ("press Enter to apply").
  final String description;

  static SettingRowId? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingRowId>();

  @override
  bool updateShouldNotify(SettingRowId old) =>
      old.id != id || old.description != description;
}

/// The first row of a section card: no hairline above it.
class SettingFirstRow extends InheritedWidget {
  const SettingFirstRow({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingFirstRow>() != null;

  @override
  bool updateShouldNotify(SettingFirstRow old) => false;
}

/// Whether the board's rows are on.
bool boardRows(BuildContext context) =>
    SettingsBoardRows.maybeOf(context) != null;
