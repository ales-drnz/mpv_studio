import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/studio/settings_backup.dart';
import 'package:mpv_studio/studio/settings_store.dart';

void main() {
  Map<String, Object?> settingsIn(String json) =>
      (jsonDecode(json) as Map)['settings'] as Map<String, Object?>;

  test('no secret and no queue leave the device', () {
    final backup = SettingsBackup.encode({
      'schema': settingsSchema,
      'rate': 1.5,
      'queue': {'items': 'https://music.example/a?api_key=QUEUESECRET'},
      'httpProxy': 'http://user:PROXYSECRET@proxy:8080',
      'rawOptions': [
        ['http-header-fields', 'Authorization: Bearer RAWSECRET'],
        ['stream-lavf-o', 'headers=X-Token: RAWSECRET'],
        ['demuxer-lavf-probesize', '1048576'],
      ],
      'rawOptionsText': '# RAWSECRET\ndemuxer-lavf-probesize=1048576',
    }, version: '0.5.4');
    expect(backup.json, isNot(contains('SECRET')));
    final out = settingsIn(backup.json);
    expect(out['rate'], 1.5);
    expect(out['httpProxy'], 'http://proxy:8080');
    expect(out['rawOptions'], [
      ['demuxer-lavf-probesize', '1048576'],
    ]);
    expect(out.containsKey('queue'), isFalse);
    expect(backup.leftOut, ['the proxy login', '2 engine options']);
  });

  test('a backup comes back over what the device keeps', () {
    final backup = SettingsBackup.encode({
      'schema': settingsSchema,
      'rate': 1.5,
      'savedChains': {'Night': []},
    }, version: '0.5.4');
    expect(backup.leftOut, isEmpty);
    final next = SettingsBackup.decode(
      backup.json,
      current: {'rate': 1.0, 'pitch': 2.0, 'queue': 'mine', 'onboarded': true},
    );
    expect(next, {
      'schema': settingsSchema,
      'rate': 1.5,
      'savedChains': {'Night': []},
      'queue': 'mine',
      'onboarded': true,
    });
  });

  test('another file, or a newer one, is refused with the reason', () {
    Object? refused(String text) {
      try {
        SettingsBackup.decode(text, current: const {});
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    for (final t in ['', '[]', '{"a":1}', 'not json']) {
      expect(refused(t), 'This is not an MPV Studio backup', reason: t);
    }
    final newer = {
      'app': 'mpv-studio',
      'format': 1,
      'settings': {'schema': settingsSchema + 1},
    };
    expect(refused(jsonEncode(newer)), contains('newer MPV Studio'));
    expect(refused(jsonEncode({...newer, 'format': 2})), contains('newer'));
  });

  test('the untimed null output of an older version is forgotten', () {
    final out = migrateSettings({'schema': 2, 'audioNullUntimed': true});
    expect(out.containsKey('audioNullUntimed'), isFalse);
    expect(
      migrateSettings({'schema': 3, 'audioNullUntimed': true}),
      containsPair('audioNullUntimed', true),
    );
  });
}
