import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/studio/app_info.dart';

void main() {
  test('appVersion is the version of pubspec.yaml', () {
    final version = RegExp(
      r'^version: (\S+)$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())?.group(1);
    expect(version, isNotNull);
    expect(appVersion, version!.split('+').first);
  });

  test('the newest release of the Linux metainfo is this version', () {
    final info = File(
      'linux/packaging/studio.mpv.mpv_studio.metainfo.xml',
    ).readAsStringSync();
    final version = RegExp(r'<release version="([^"]+)"').firstMatch(info);
    expect(version?.group(1), appVersion);
  });

  test('kitVersion is the locked mpv_audio_kit', () {
    final lock = File('pubspec.lock').readAsStringSync();
    final at = lock.indexOf('\n  mpv_audio_kit:');
    expect(at, isNot(-1));
    final version = RegExp(
      r'version: "([^"]+)"',
    ).firstMatch(lock.substring(at))?.group(1);
    expect(kitVersion, version);
  });
}
