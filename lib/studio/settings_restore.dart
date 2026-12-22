/// The settings as they were before "Reset all settings" or an import, held for the
/// rest of the session: it restarts the player, and the studio it
/// brings up offers to put them back.
abstract final class SettingsRestore {
  static Map<String, Object?>? _held;

  /// What replaced the settings held, as the offer says it.
  static String said = 'Settings reset';

  /// Holds [snapshot] for the next studio, which says [message].
  static void hold(
    Map<String, Object?> snapshot, {
    String message = 'Settings reset',
  }) {
    _held = snapshot;
    said = message;
  }

  /// The snapshot held, cleared.
  static Map<String, Object?>? take() {
    final held = _held;
    _held = null;
    return held;
  }
}
