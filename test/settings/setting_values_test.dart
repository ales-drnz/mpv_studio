import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/settings/setting_values.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_scope.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';
import 'package:mpv_studio/studio/playback_issues.dart' show unguarded;

import 'studio_fakes.dart';

/// Catalog entries that are actions: no value to show, reset or undo.
const _actions = {
  'saveResume',
  'clearResume',
  'addExternal',
  'rescanExternal',
  'reloadOutput',
  'restartPlayer',
  'welcome',
  'reset',
  'about',
  'licenses',
  'exportSettings',
  'importSettings',
};

/// Catalog entries that show a live reading with no fresh-install value:
/// the OS mixer's level and mute, and the current file's audio track.
const _liveReadings = {'systemVolume', 'systemMute', 'audioTrack'};

/// The rows whose value is part of another's: undone and reset with it.
const _parts = {
  'resamplerLength',
  'resamplerCutoff',
  'resamplerWindow',
  'resamplerBeta',
};

/// A [StudioFakePlayer] whose one-argument setters land in its state, as
/// the engine's would: `setNetworkTimeout(v)` sets `networkTimeout`.
class _LivePlayer extends StudioFakePlayer {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final result = super.noSuchMethod(invocation);
    final name = invocation.memberName.toString();
    final member = name.substring(8, name.length - 2); // Symbol("name")
    if (member.startsWith('set') &&
        !refuse.contains(member) &&
        invocation.positionalArguments.length == 1) {
      final field = member[3].toLowerCase() + member.substring(4);
      final value = invocation.positionalArguments.single;
      try {
        emit(
          (s) =>
              Function.apply(s.copyWith, const [], {Symbol(field): value})
                  as PlayerState,
        );
      } on NoSuchMethodError {
        // A setter with no state field of its name (setAudioTrack).
      }
    }
    return result;
  }
}

/// The Settings services of a fresh install: default settings, and a
/// player seeded from them as the launch does.
Future<SettingsScope> _freshScope() async {
  final settings = await loadSettings();
  final player = _LivePlayer();
  await settings.applyTo(player);
  final normalizer = LoudnessNormalizer(player, settings)..restore();
  addTearDown(normalizer.dispose);
  return SettingsScope(
    player: player,
    settings: settings,
    normalizer: normalizer,
    guard: unguarded,
    child: const SizedBox(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every catalog entry has a value, or is an action or a reading', () {
    final ids = {for (final e in SettingsCatalog.all) e.id};
    final missing = [
      for (final id in ids)
        if (!kSettingValues.containsKey(id) &&
            !_actions.contains(id) &&
            !_parts.contains(id) &&
            !_liveReadings.contains(id))
          id,
    ];
    expect(missing, isEmpty);
    // Nothing registered twice over, and nothing the catalog lacks.
    expect(kSettingValues.keys.where(_actions.contains), isEmpty);
    expect(kSettingValues.keys.where(_liveReadings.contains), isEmpty);
    expect(kSettingValues.keys.where((k) => !ids.contains(k)), isEmpty);
    expect(kSettingValues['networkTimeout'], isNotNull);
    expect(kSettingValues['reset'], isNull);
  });

  test('a fresh install has nothing modified', () async {
    final s = await _freshScope();
    final modified = [
      for (final MapEntry(:key, :value) in kSettingValues.entries)
        if (value.modified(s))
          '$key: ${value.show(value.read(s))} '
              'against ${value.show(value.fallback(s))}',
    ];
    expect(modified, isEmpty);
  });

  final samples = <String, Object>{
    'networkTimeout': const Duration(seconds: 30),
    'networkRecovery': const NetworkRecovery(giveUpAfter: null),
    'tlsVerify': false,
    'httpProxy': 'http://proxy:8080',
    'hlsVariant': HlsBitrate.min,
    'replayGainMode': ReplayGain.album,
    'theme': ThemeMode.light,
    'outputBuffer': const Duration(milliseconds: 500),
  };
  for (final MapEntry(key: id, value: v) in samples.entries) {
    test('$id: a change is modified, a reset is not', () async {
      final s = await _freshScope();
      final value = kSettingValues[id]!;
      expect(value.modified(s), isFalse);
      await value.write(s, v);
      expect(value.read(s), v);
      expect(value.modified(s), isTrue);
      await value.reset(s);
      expect(value.modified(s), isFalse);
    });
  }

  test('the read-ahead resets to what the player started with', () async {
    // A phone's, smaller than mpv's own.
    const phone = DemuxerSettings(maxBytes: 64 << 20, maxBackBytes: 16 << 20);
    final player = StudioFakePlayer(
      initial: const PlayerState(settings: PlayerSettings(demuxer: phone)),
    );
    final settings = await loadSettings();
    await settings.applyTo(player);
    expect(settings.engineDemuxer, phone);
  });

  test('the reconnection limits are stored and read back', () async {
    for (final r in const [
      NetworkRecovery.off,
      NetworkRecovery(giveUpAfter: Duration(minutes: 1)),
      NetworkRecovery(),
      NetworkRecovery(giveUpAfter: null),
    ]) {
      final secs = r.enabled ? r.giveUpAfter?.inSeconds ?? -1 : 0;
      final s = await loadSettings({'networkRecoverySecs': secs});
      expect(s.networkRecovery, r);
    }
    expect((await loadSettings()).networkRecovery, const NetworkRecovery());
  });

  test('the comparison', () async {
    final s = await _freshScope();
    final proxy = kSettingValues['httpProxy']!;
    expect(proxy.show(''), 'none');
    // An empty string is no value: not modified against an empty fallback.
    await proxy.write(s, '');
    expect(proxy.modified(s), isFalse);
    final speed = kSettingValues['speed']!;
    await speed.write(s, 1.0 + 1e-12);
    expect(speed.modified(s), isFalse);
    expect(
      kSettingValues['networkTimeout']!.show(const Duration(seconds: 60)),
      '60 s',
    );
  });

  test('a choice reads as its control names it, not its raw value', () {
    expect(kSettingValues['gapless']!.show(Gapless.yes), 'Strict');
    expect(kSettingValues['repeat']!.show(Loop.playlist), 'Queue');
    expect(kSettingValues['replayGainMode']!.show(ReplayGain.no), 'Off');
    expect(kSettingValues['hlsVariant']!.show(HlsBitrate.max), 'Highest');
    expect(kSettingValues['logLevel']!.show(LogLevel.v), 'Verbose');
    expect(
      kSettingValues['fftWindow']!.show(WindowFunction.blackmanHarris),
      'Blackman-Harris',
    );
    expect(kSettingValues['theme']!.show(ThemeMode.system), 'System');
  });
}
