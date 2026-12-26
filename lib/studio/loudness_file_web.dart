/// The browser keeps no file: see `loudness_file.dart`. A page left open
/// remembers the tracks until it closes.
class LoudnessFile {
  static Future<LoudnessFile?> open() async => null;
  String? read() => null;
  void write(String text) {}
}
