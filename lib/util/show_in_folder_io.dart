import 'dart:io';

Future<void> Function(String path)? get showInFolder {
  if (Platform.isLinux) {
    return (path) async {
      await Process.run('xdg-open', [File(path).parent.path]);
    };
  }
  if (Platform.isMacOS) {
    return (path) async {
      await Process.run('open', ['-R', path]);
    };
  }
  if (Platform.isWindows) {
    return (path) async {
      await Process.run('explorer', ['/select,', path]);
    };
  }
  return null;
}
