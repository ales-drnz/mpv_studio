import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart'
    show ExclusiveOutput, MpvAudioKit, Spdif;
import 'package:mpv_studio/audio/resampler.dart';
import 'package:mpv_studio/features/queue/queue_controller.dart';
import 'package:mpv_studio/features/settings/sections/backup_section.dart';
import 'package:mpv_studio/features/settings/sections/device_section.dart';
import 'package:mpv_studio/features/settings/sections/driver_section.dart';
import 'package:mpv_studio/features/settings/sections/files_section.dart';
import 'package:mpv_studio/features/settings/sections/resampler_section.dart';
import 'package:mpv_studio/features/settings/setting_values.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_scope.dart';
import 'package:mpv_studio/features/stream/library/server_quality.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/playback_shortcuts.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/control_steps.dart';
import 'package:mpv_studio/studio/engine_setting.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';
import 'package:mpv_studio/studio/playback_issues.dart' show unguarded;
import 'package:mpv_studio/studio/settings_restore.dart';
import 'package:mpv_studio/util/media_import.dart';

import '../support/layout_harness.dart';
import 'studio_fakes.dart';

void main() {
  tearDown(() {
    ControlSteps.now.value = const ControlSteps();
    QueueController.wholeFolder = false;
    SettingsRestore.take();
  });

  Future<(StudioFakePlayer, AppSettings)> pump(
    WidgetTester tester,
    Widget section, {
    Future<void> Function()? restart,
  }) async {
    final player = StudioFakePlayer();
    final settings = await loadSettings();
    final normalizer = LoudnessNormalizer(player, settings);
    addTearDown(normalizer.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: SettingsScope(
          player: player,
          settings: settings,
          normalizer: normalizer,
          guard: unguarded,
          restart: restart,
          child: settingsRows(SingleChildScrollView(child: section)),
        ),
      ),
    );
    return (player, settings);
  }

  testWidgets('on Android passthrough offers what the output takes', (
    tester,
  ) async {
    PassthroughSection.debugCodecs = () async => {Spdif.ac3};
    addTearDown(
      () => PassthroughSection.debugCodecs = MpvAudioKit.passthroughCodecs,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester, const PassthroughSection());
    await tester.pumpAndSettle();
    expect(find.text(Spdif.ac3.mpvValue), findsOneWidget);
    expect(find.text(Spdif.dts.mpvValue), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('exclusive mode says why the player does not have it', (
    tester,
  ) async {
    final (player, _) = await pump(tester, const DeviceSection());
    final plain = find.text(SettingsCatalog.exclusive.description);
    final inUse = find.text(
      'Playing in shared mode: another app or player has the device',
    );
    player.emit((s) => s.copyWith(audioExclusive: true));
    await tester.pumpAndSettle();
    expect(plain, findsOneWidget);
    player.emit(
      (s) => s.copyWith(
        output: s.output.copyWith(exclusive: ExclusiveOutput.inUse),
      ),
    );
    await tester.pumpAndSettle();
    expect(inUse, findsOneWidget);
    // Nothing to say once it is not asked for.
    player.emit((s) => s.copyWith(audioExclusive: false));
    await tester.pumpAndSettle();
    expect(inUse, findsNothing);
    expect(plain, findsOneWidget);
  });

  testWidgets('the fallback row sets the fallback, not the untimed output', (
    tester,
  ) async {
    final (player, settings) = await pump(tester, const DriverSection());
    await tester.tap(find.text('Fallback to null output'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(
      player.calls,
      contains('setRawProperty audio-fallback-to-null no'),
      reason: 'on in the player from the start, so the switch turns it off',
    );
    expect(player.calls.where((c) => c.contains('Untimed')), isEmpty);
    expect(settings.engineValue(EngineSetting.nullFallback), 'no');
  });

  testWidgets('a quality sets the filter, and the length makes it custom', (
    tester,
  ) async {
    final (player, settings) = await pump(tester, const ResamplerSection());
    ResamplerSettings now() =>
        ResamplerSettings.parse(settings.engineValue(EngineSetting.resampler));
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(now(), ResamplerSettings.high);
    expect(
      player.calls,
      contains(
        'setRawProperty audio-swresample-o filter_size=128,cutoff=0.9700',
      ),
    );
    expect(find.text('Custom'), findsNothing);
    await tester.tap(find.text('64'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(now().length, 64);
    expect(find.text('Custom'), findsOneWidget);
  });

  test('languages are codes, in order', () {
    expect(FilesSection.languages('IT, en  ja'), 'it,en,ja');
    expect(FilesSection.languages(' '), '');
    expect(FilesSection.languages('pt-br'), 'pt-br');
    expect(FilesSection.languages('italiano'), isNull);
  });

  test('the launch applies what was kept, and only that', () async {
    final settings = await loadSettings();
    final player = StudioFakePlayer();
    await settings.applyTo(player);
    for (final e in EngineSetting.values) {
      expect(player.calls.where((c) => c.contains(' ${e.option} ')), isEmpty);
    }
    settings.recordEngineValue(EngineSetting.audioLanguages, 'it');
    settings.recordControlSteps(
      const ControlSteps(seek: Duration(seconds: 15)),
    );
    ControlSteps.now.value = const ControlSteps();
    await settings.applyTo(player);
    expect(player.calls, contains('setRawProperty alang it'));
    expect(PlaybackShortcuts.seekStep, const Duration(seconds: 15));
    expect(
      playbackShortcutList.map((e) => e.$2),
      contains(startsWith('Seek 15 s back')),
    );
  });

  test('a value the engine refuses is not kept', () async {
    final settings = await loadSettings();
    final player = StudioFakePlayer()..refuse.add('setRawProperty');
    final normalizer = LoudnessNormalizer(player, settings);
    addTearDown(normalizer.dispose);
    final scope = SettingsScope(
      player: player,
      settings: settings,
      normalizer: normalizer,
      guard: unguarded,
      child: const SizedBox(),
    );
    await expectLater(
      writeEngineSetting(scope, EngineSetting.rtspTransport, 'udp'),
      throwsA(anything),
    );
    expect(settings.engineValue(EngineSetting.rtspTransport), 'tcp');
  });

  test('the server qualities are those of the servers', () {
    expect(
      ServerQuality.read(ServerKind.plex, null).protocol,
      StreamProtocol.dash,
    );
    expect(
      ServerQuality.read(ServerKind.jellyfin, 'broken').protocol,
      StreamProtocol.hls,
    );
  });

  testWidgets('export, then import: replaced, restarted, and kept to restore', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    String? file;
    var restarts = 0;
    final (_, settings) = await pump(
      tester,
      BackupSection(
        save: (_, json) async {
          file = json;
          return true;
        },
        open: () async => file,
      ),
      restart: () async => restarts++,
    );
    settings.recordEngineValue(EngineSetting.audioLanguages, 'it');
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    settings.recordEngineValue(EngineSetting.audioLanguages, 'ja');
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(settings.engineValue(EngineSetting.audioLanguages), 'it');
    expect(restarts, 1);
    expect(SettingsRestore.said, 'Settings imported');
    expect(SettingsRestore.take(), containsPair('engine.audioLanguages', 'ja'));

    file = 'something else';
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(restarts, 1);
    expect(find.text('This is not an MPV Studio backup'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    debugDefaultTargetPlatformOverride = null;
  });

  group('one opened file', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<List<String>> opened({
      required bool whole,
      required List<String> paths,
    }) async {
      final player = StudioFakePlayer();
      final queue = QueueController(
        player: player,
        guard: unguarded,
        besideOf: (p) async => ['/m/1.flac', '/m/2.flac', '/m/3.flac'],
      );
      addTearDown(queue.dispose);
      QueueController.wholeFolder = whole;
      await queue.enqueue(paths, picked: true);
      return player.calls;
    }

    test('brings its folder and plays first', () async {
      final calls = await opened(whole: true, paths: ['/m/2.flac']);
      expect(calls.single, allOf(contains('/m/1.flac'), contains('/m/3.flac')));
      expect(calls.single, contains('index=1'));
    });

    test('comes alone when off, or with others', () async {
      expect(
        (await opened(whole: false, paths: ['/m/2.flac'])).single,
        isNot(contains('/m/1.flac')),
      );
      expect(
        (await opened(whole: true, paths: ['/m/2.flac', '/m/3.flac'])).single,
        isNot(contains('/m/1.flac')),
      );
    });

    test('the folder is listed, audio only, itself included', () async {
      final dir = Directory.systemTemp.createTempSync('beside');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (final n in ['b.mp3', 'a.flac', 'cover.jpg']) {
        File('${dir.path}/$n').createSync();
      }
      expect(await audioBeside('${dir.path}/b.mp3'), [
        '${dir.path}/a.flac',
        '${dir.path}/b.mp3',
      ]);
      expect(await audioBeside('/nowhere/x.mp3'), ['/nowhere/x.mp3']);
    });
  });
}
