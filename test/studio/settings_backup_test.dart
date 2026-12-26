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

  test('an import adds its chains to the saved ones', () {
    Map<String, Object?> chain(double gain) => {
      'version': 2,
      'chain': [
        {
          'filter': 'bass',
          'params': {'gain': gain},
        },
      ],
    };
    String file(Map<String, Object?> chains) => SettingsBackup.encode({
      'schema': settingsSchema,
      'savedChains': ?chains.isEmpty ? null : chains,
    }, version: '0.6.3').json;
    final mine = {
      'savedChains': {'Night': chain(1), 'Club': chain(2)},
    };
    // A file with no chains takes none away.
    var next = SettingsBackup.decode(file({}), current: mine);
    expect(next['savedChains'], mine['savedChains']);
    expect(SettingsBackup.addedChains(mine, next), 0);

    final other = file({'Night': chain(5), 'Club': chain(2), 'Car': chain(3)});
    next = SettingsBackup.decode(other, current: mine);
    expect(next['savedChains'], {
      'Night': chain(1),
      'Club': chain(2),
      'Night (imported)': chain(5),
      'Car': chain(3),
    });
    expect(SettingsBackup.addedChains(mine, next), 2);
    // The same file again adds nothing.
    final again = SettingsBackup.decode(other, current: next);
    expect(again['savedChains'], next['savedChains']);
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

  test('the old network defaults follow the new ones, a choice stays', () {
    const old = {
      'schema': 3,
      'networkTimeoutSecs': 60,
      'demuxerMaxBytes': 150 << 20,
      'demuxerMaxBackBytes': 50 << 20,
      'demuxerReadaheadMs': 1000,
    };
    expect(migrateSettings(old).keys, ['schema']);
    final chosen = migrateSettings({
      ...old,
      'networkTimeoutSecs': 30,
      'demuxerMaxBytes': 300 << 20,
    });
    expect(chosen['networkTimeoutSecs'], 30);
    expect(chosen['demuxerMaxBytes'], 300 << 20);
    expect(chosen['demuxerMaxBackBytes'], 50 << 20);
    // Chosen since: 60 s is a choice now.
    expect(
      migrateSettings({...old, 'schema': 4}),
      containsPair('networkTimeoutSecs', 60),
    );
  });
}
