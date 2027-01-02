// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/settings_store.dart';
import 'package:mpv_studio/util/media_import.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_linux/shared_preferences_linux.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../queue/queue_fake.dart';

class _Paths extends PathProviderLinux {
  _Paths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('zz_data'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// The real Linux plugin, its file in [tmp].
  File useRealFile() {
    SharedPreferences.resetStatic();
    PathProviderPlatform.instance = _Paths(tmp.path);
    SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
      // ignore: invalid_use_of_visible_for_testing_member
      ..pathProvider = _Paths(tmp.path);
    return File('${tmp.path}/shared_preferences.json');
  }

  /// Waits for the copy of a good start, which [SettingsStore.load] leaves
  /// to the disk.
  Future<void> copied(File file) async {
    final good = File('${file.path}.good');
    for (var i = 0; i < 500 && !good.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(good.existsSync(), isTrue);
  }

  test('a preferences file cut halfway does not stop the start', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final file = useRealFile();
    final s = await SettingsStore.load();
    s.write('volume', 70.0);
    await s.close();
    final whole = file.readAsStringSync();
    file.writeAsStringSync(whole.substring(0, whole.length ~/ 2));
    useRealFile();
    await expectLater(SettingsStore.load(), completes);
    expect(File('${file.path}.damaged').existsSync(), isTrue);
  });

  test('a cut file gives way to the copy of the last good start', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final file = useRealFile();
    final s = await SettingsStore.load();
    s.write('volume', 70.0);
    await s.close();
    useRealFile();
    await SettingsStore.load();
    await copied(file);
    file.writeAsStringSync('{"flutter.mpv');
    useRealFile();
    expect((await SettingsStore.load()).readDouble('volume', 100), 70);
  });

  for (final (what, spoil) in [
    ('emptied', (List<int> b) => <int>[]),
    ('emptied of its settings', (List<int> b) => utf8.encode('{}')),
    ('cut inside a letter', (List<int> b) => b.sublist(0, b.indexOf(0xC3) + 1)),
  ]) {
    test('a file $what gives way to the last good copy', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final file = useRealFile();
      final s = await SettingsStore.load();
      s.write('volume', 70.0);
      s.write('name', 'Caffè');
      await s.close();
      useRealFile();
      await SettingsStore.load();
      await copied(file);
      file.writeAsBytesSync(spoil(file.readAsBytesSync()));
      // Twice: the damaged file must not become the good copy either.
      for (var start = 0; start < 2; start++) {
        useRealFile();
        final s = await SettingsStore.load();
        await copied(file);
        expect(s.readDouble('volume', 100), 70, reason: 'start $start');
      }
    });
  }

  test('one value JSON cannot hold does not stop every save', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await SettingsStore.load();
    s.write('volumeGain', double.nan);
    s.write('volume', 70.0);
    await s.close();
    final p = await SharedPreferences.getInstance();
    expect(p.getString(SettingsStore.key), contains('70'));
  });

  test('Resume turned off drops the queue from the disk', () async {
    SharedPreferences.setMockInitialValues({});
    final a = await AppSettings.load();
    final p = QueueFakePlayer();
    a.watchQueue(p);
    p.emit((s) => s.copyWith(playlist: const Playlist([Media('/x/a.mp3')])));
    await pumpEventQueue();
    a.recordResumePlayback(false);
    await a.dispose();
    final prefs = await SharedPreferences.getInstance();
    final blob = jsonDecode(prefs.getString(SettingsStore.key)!) as Map;
    expect(blob['queue'], isNull);
  });

  // The disk lists the two links in the order it likes, often the one they
  // were made in, and the file both lead to keeps one name all the same.
  for (final albumFirst in [true, false]) {
    test('a folder scan finds linked files and folders, the album '
        '${albumFirst ? 'first' : 'last'}', () async {
      final far = Directory('${tmp.path}/far')..createSync();
      File('${far.path}/linked.flac').writeAsStringSync('x');
      final music = Directory('${tmp.path}/music')..createSync();
      File('${music.path}/own.flac').writeAsStringSync('x');
      void album() => Link('${music.path}/album').createSync(far.path);
      if (albumFirst) album();
      Link('${music.path}/one.flac').createSync('${far.path}/linked.flac');
      if (!albumFirst) album();
      final names = [
        for (final p in await scanAudioFolder(music.path)) p.split('/').last,
      ];
      expect(names, ['linked.flac', 'own.flac']);
    });
  }
}
