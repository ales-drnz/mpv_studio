import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where the measured loudness is kept between two launches.
class LoudnessFile {
  LoudnessFile(this._file);

  final File _file;

  /// Null where the app has no folder of its own.
  static Future<LoudnessFile?> open() async {
    try {
      final folder = await getApplicationSupportDirectory();
      return LoudnessFile(File('${folder.path}/loudness.json'));
    } on Object {
      return null;
    }
  }

  String? read() => _file.existsSync() ? _file.readAsStringSync() : null;

  /// Never half a file in place of a whole one.
  void write(String text) {
    try {
      File('${_file.path}.next')
        ..writeAsStringSync(text)
        ..renameSync(_file.path);
    } on FileSystemException {
      // The tracks are then measured again at the next launch.
    }
  }
}
