import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// The file `shared_preferences` writes on Linux and Windows; null on the
/// systems that keep the preferences themselves.
Future<File?> _file() async {
  if (defaultTargetPlatform != TargetPlatform.linux &&
      defaultTargetPlatform != TargetPlatform.windows) {
    return null;
  }
  final folder = await getApplicationSupportDirectory();
  final file = File('${folder.path}/shared_preferences.json');
  return await file.exists() ? file : null;
}

File _good(File file) => File('${file.path}.good');

/// Whether [file] holds the settings under [key]; null when it cannot be
/// read at all: empty, cut short, or cut inside a letter.
bool? _holds(File file, String key) {
  try {
    final json = jsonDecode(file.readAsStringSync());
    return json is Map ? json.containsKey('flutter.$key') : null;
  } on Object {
    return null;
  }
}

/// Puts the last good copy in the place of a settings file that lost its
/// contents. The preferences read an empty file as one with no settings,
/// so nothing else would notice.
Future<void> repairSettings(String key) async {
  try {
    final file = await _file();
    if (file == null) return;
    final holds = _holds(file, key);
    if (holds ?? false) return;
    // A whole file without the settings is wrong only if they were there.
    if (holds == false && _holds(_good(file), key) != true) return;
    await setDamagedSettingsAside();
  } on Object {
    // The file is then read as it is.
  }
}

/// Copies the settings file, which has just been read whole.
Future<void> keepGoodSettings(String key) async {
  try {
    final file = await _file();
    if (file == null || _holds(file, key) != true) return;
    // Never half a copy in place of a whole one, nor of a file that this
    // isolate is writing: it does one at a time.
    file.copySync('${file.path}.next').renameSync(_good(file).path);
  } on Object {
    // Without a copy the settings work as before.
  }
}

/// Moves a settings file that cannot be read out of the way, kept as
/// `.damaged`, and puts the last good copy in its place, once.
Future<void> setDamagedSettingsAside() async {
  final file = await _file();
  if (file == null) return;
  final good = _good(file), path = file.path;
  await file.rename('$path.damaged');
  if (await good.exists()) await good.rename(path);
}
