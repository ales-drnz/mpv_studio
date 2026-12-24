import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every icon comes from the one drawing in `tool/app_icons.py`.
void main() {
  final script = File('tool/app_icons.py').readAsStringSync();
  String shape(String name) =>
      RegExp('^$name = "([^"]+)"', multiLine: true).firstMatch(script)![1]!;

  test('iOS, macOS and Android carry the shapes of the one drawing', () {
    for (final platform in ['ios', 'macos']) {
      final layers = '$platform/Runner/AppIcon.icon/Assets';
      expect(
        File('$layers/play.svg').readAsStringSync(),
        contains(shape('PLAY')),
        reason: platform,
      );
      expect(
        File('$layers/ring.svg').readAsStringSync(),
        contains(shape('RING')),
        reason: platform,
      );
    }
    final android = File(
      'android/app/src/main/res/drawable/ic_launcher_foreground.xml',
    ).readAsStringSync();
    expect(android, contains(shape('PLAY')));
    expect(android, contains(shape('RING')));
  });

  test("on Apple the grounds are the system's own", () {
    for (final platform in ['ios', 'macos']) {
      final icon =
          jsonDecode(
                File(
                  '$platform/Runner/AppIcon.icon/icon.json',
                ).readAsStringSync(),
              )
              as Map;
      expect(icon['fill-specializations'], [
        {'value': 'system-light'},
        {'appearance': 'dark', 'value': 'system-dark'},
      ], reason: platform);
    }
  });
}
