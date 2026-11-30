import 'dart:io';

/// From `/proc/self/stat` on Linux and Android: user and system time, in
/// clock ticks of 1/100 s (the kernel's USER_HZ everywhere it runs).
({Duration used, int cores})? Function()? get cpuTime =>
    Platform.isLinux || Platform.isAndroid ? _proc : null;

({Duration used, int cores})? _proc() {
  try {
    final stat = File('/proc/self/stat').readAsStringSync();
    // The name in brackets may hold spaces: count from after it.
    final rest = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
    // Fields 14 and 15 of the line, 12 and 13 after the name and state.
    final ticks = int.parse(rest[11]) + int.parse(rest[12]);
    return (
      used: Duration(milliseconds: ticks * 10),
      cores: Platform.numberOfProcessors,
    );
  } on Object {
    return null;
  }
}
