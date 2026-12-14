/// The settings as they were before "Reset all settings", held for the
/// rest of the session: the reset restarts the player, and the studio it
/// brings up offers to put them back.
abstract final class SettingsRestore {
  static Map<String, Object?>? _held;

  /// Holds [snapshot] for the next studio.
  static void hold(Map<String, Object?> snapshot) => _held = snapshot;

  /// The snapshot held, cleared.
  static Map<String, Object?>? take() {
    final held = _held;
    _held = null;
    return held;
  }
}
