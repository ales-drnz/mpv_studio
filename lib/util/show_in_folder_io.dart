import 'dart:io';

/// Shows [path] in the system's file manager, or null on a platform
/// with none. A file manager that is not there (no xdg-open) is no error
/// to show: the button does nothing.
Future<void> Function(String path)? get showInFolder {
  final (String, List<String> Function(String))? how = Platform.isLinux
      ? ('xdg-open', (p) => [File(p).parent.path])
      : Platform.isMacOS
      ? ('open', (p) => ['-R', p])
      : Platform.isWindows
      ? ('explorer', (p) => ['/select,', p])
      : null;
  if (how == null) return null;
  final (command, args) = how;
  return (path) => revealWith(command, args(path));
}

/// Runs [command] with [args], a missing command taken in silence.
Future<void> revealWith(String command, List<String> args) async {
  try {
    await Process.run(command, args);
  } on ProcessException {
    // Not installed: nothing to open.
  }
}
