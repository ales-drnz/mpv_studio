import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/server_loudness.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/loudness_file.dart';
import 'package:mpv_studio/studio/loudness_memory.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';

import '../settings/studio_fakes.dart';

/// A player whose loudness scan the test drives.
class _ScanPlayer extends StudioFakePlayer {
  final scans = StreamController<LoudnessScan?>.broadcast(sync: true);
  final gains = StreamController<double>.broadcast(sync: true);

  final replayGains = StreamController<ReplayGainSettings>.broadcast();

  late final _stream = _ScanStream(this);

  @override
  PlayerStream get stream => _stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final result = super.noSuchMethod(invocation);
    if (invocation.memberName == #setVolumeGain) {
      gains.add(invocation.positionalArguments.single as double);
    }
    if (invocation.memberName == #setReplayGain) {
      final to = invocation.positionalArguments.single as ReplayGainSettings;
      emit((s) => s.copyWith(settings: s.settings.copyWith(replayGain: to)));
      replayGains.add(to);
    }
    return result;
  }

  List<String> get gainCalls => [
    for (final c in calls)
      if (c.startsWith('setVolumeGain ')) c,
  ];
}

class _ScanStream extends FakeStudioStream {
  _ScanStream(this._p) : super(_p);
  final _ScanPlayer _p;

  @override
  Stream<LoudnessScan?> get loudnessScan => _p.scans.stream;

  @override
  Stream<ReplayGainSettings> get replayGain => _p.replayGains.stream;

  @override
  Stream<double> get volumeGain => _p.gains.stream;
}

/// A finished scan with a true peak of [dbtp], told as the engine tells it:
/// linear, 1 at full scale.
LoudnessScan _scan(double integrated, double dbtp) => LoudnessScan(
  state: LoudnessScanState.ready,
  integrated: integrated,
  truePeak: math.pow(10, dbtp / 20).toDouble(),
);

void main() {
  Future<(_ScanPlayer, AppSettings, LoudnessNormalizer)> open(
    Map<String, Object?> stored,
  ) async {
    final settings = await loadSettings(stored);
    final player = _ScanPlayer();
    settings.attach(player);
    final n = LoudnessNormalizer(player, settings)..restore();
    addTearDown(n.dispose);
    return (player, settings, n);
  }

  test('switched off, a track change leaves the volume gain alone', () async {
    final (player, settings, _) = await open({'volumeGain': 3.0});
    player.scans.add(null);
    player.scans.add(_scan(-10, -1));
    expect(player.gainCalls, isEmpty);
    expect(settings.volumeGain, 3.0);
  });

  test('switching off gives the volume gain back', () async {
    final (player, settings, n) = await open({
      'volumeGain': 3.0,
      'loudnessNormalization': true,
      'loudnessTargetLufs': -18.0,
    });
    player.scans.add(_scan(-10, -1));
    expect(player.gainCalls.last, 'setVolumeGain -8.0');
    expect(settings.volumeGain, 3.0);
    n.setEnabled(false);
    expect(player.gainCalls.last, 'setVolumeGain 3.0');
    expect(n.appliedGainDb, 0);
    expect(settings.volumeGain, 3.0);
  });

  test('a boost stops 1 dB under full scale, a cut is whole', () async {
    final (player, _, n) = await open({
      'loudnessNormalization': true,
      'loudnessTargetLufs': -14.0,
    });
    player.scans.add(_scan(-24, -5)); // wants +10, has 4 to the ceiling
    expect(n.appliedGainDb, closeTo(4, 1e-9));
    player.scans.add(_scan(-20, 0.4)); // already over: no boost
    expect(n.appliedGainDb, 0);
    player.scans.add(_scan(-9, 0.4));
    expect(n.appliedGainDb, -5);
  });

  test('the peak of a scan is linear, true or by the sample', () async {
    final (player, _, n) = await open({
      'loudnessNormalization': true,
      'loudnessTargetLufs': -14.0,
    });
    // Half of full scale is -6.02 dB: 5.02 to the ceiling.
    player.scans.add(
      const LoudnessScan(
        state: LoudnessScanState.ready,
        integrated: -30,
        truePeak: 0.5,
      ),
    );
    expect(n.appliedGainDb, closeTo(5.02, 0.01));
    player.scans.add(
      const LoudnessScan(
        state: LoudnessScanState.ready,
        integrated: -30,
        samplePeak: 0.25,
      ),
    );
    expect(n.appliedGainDb, closeTo(11.04, 0.01));
    // Silence has no peak, and nothing to raise.
    player.scans.add(
      const LoudnessScan(
        state: LoudnessScanState.ready,
        integrated: -70,
        truePeak: 0,
        gatedBlockCount: 0,
      ),
    );
    expect(n.appliedGainDb, 0);
  });

  test('the gain shown is the one the limits let through', () async {
    final (player, _, n) = await open({
      'loudnessNormalization': true,
      'loudnessTargetLufs': -14.0,
      'volumeGainMax': 6.0,
    });
    player.scans.add(_scan(-34, -30));
    expect(n.appliedGainDb, 6);
  });

  group('ReplayGain and the normalizer', () {
    ReplayGain mode(_ScanPlayer p) => p.state.settings.replayGain.mode;

    test('are never on together, and the mode comes back', () async {
      final (player, settings, n) = await open({'rgMode': 'album'});
      await player.setReplayGain(
        const ReplayGainSettings(mode: ReplayGain.album, preamp: 2),
      );
      n.setEnabled(true);
      await pumpEventQueue();
      expect(mode(player), ReplayGain.no);
      expect(n.enabled, isTrue);
      expect(settings.heldReplayGain, ReplayGain.album);
      n.setEnabled(false);
      await pumpEventQueue();
      expect(mode(player), ReplayGain.album);
      expect(player.state.settings.replayGain.preamp, 2);
    });

    test('both on from an older version: the normalizer stays', () async {
      final settings = await loadSettings({
        'loudnessNormalization': true,
        'rgMode': 'track',
      });
      final player = _ScanPlayer();
      await player.setReplayGain(settings.replayGainSettings);
      final n = LoudnessNormalizer(player, settings)..restore();
      addTearDown(n.dispose);
      await pumpEventQueue();
      expect(mode(player), ReplayGain.no);
      expect(n.enabled, isTrue);
    });

    test('ReplayGain turned on elsewhere takes over', () async {
      final (player, _, n) = await open({'loudnessNormalization': true});
      await player.setReplayGain(
        const ReplayGainSettings(mode: ReplayGain.track),
      );
      await pumpEventQueue();
      expect(n.enabled, isFalse);
      expect(mode(player), ReplayGain.track);
    });
  });

  group('a track measured before', () {
    Future<(_ScanPlayer, LoudnessNormalizer)> on(LoudnessMemory memory) async {
      final player = _ScanPlayer();
      final n = LoudnessNormalizer(
        player,
        await loadSettings({
          'loudnessNormalization': true,
          'loudnessTargetLufs': -18.0,
        }),
        servers: ServerLoudnessStore(),
        memory: memory,
      )..restore();
      addTearDown(n.dispose);
      return (player, n);
    }

    Future<void> play(_ScanPlayer player, String uri) async {
      player.emit((s) => s.copyWith(playlist: Playlist([Media(uri)])));
      await pumpEventQueue();
      player.scans.add(null);
    }

    test('starts at its level, before its scan is ready', () async {
      final (player, n) = await on(LoudnessMemory());
      await play(player, 'https://nas/a.flac?api_key=ONE');
      expect(n.appliedGainDb, 0);
      player.scans.add(_scan(-10, -1));
      expect(n.appliedGainDb, -8);
      await play(player, 'https://nas/b.flac');
      expect(n.appliedGainDb, 0);
      // The login changed, the track did not.
      await play(player, 'https://nas/a.flac?api_key=TWO');
      expect(n.appliedGainDb, -8);
      player.scans.add(const LoudnessScan(state: LoudnessScanState.scanning));
      expect(n.appliedGainDb, -8);
      // Another file under the same name: the scan has the last word.
      player.scans.add(_scan(-14, -1));
      expect(n.appliedGainDb, -4);
    });

    test('is still known at the next launch, and by a number', () async {
      final tmp = Directory.systemTemp.createTempSync('loudness');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/loudness.json');
      final first = LoudnessMemory(LoudnessFile(file));
      const media = Media('/music/Secret name.flac');
      first
        ..put(media, const ServerLoudness(integrated: -10.004, peak: -1))
        ..put(const Media('/b'), const ServerLoudness(integrated: -20))
        ..dispose();
      expect(file.readAsStringSync(), isNot(contains('Secret')));
      final next = LoudnessMemory(LoudnessFile(file))..read();
      expect(next.of(media)!.integrated, -10);
      expect(next.of(media)!.peak, -1);
      expect(next.of(const Media('/b'))!.peak, isNull);
      file.writeAsStringSync('{"a":');
      expect((LoudnessMemory(LoudnessFile(file))..read()).of(media), isNull);
    });
  });

  group('a transcode, which the engine cannot scan', () {
    const unavailable = LoudnessScan(state: LoudnessScanState.unavailable);
    late _ScanPlayer player;
    late LoudnessNormalizer n;
    late ServerLoudnessStore servers;

    setUp(() async {
      final settings = await loadSettings({
        'loudnessNormalization': true,
        'loudnessTargetLufs': -14.0,
      });
      player = _ScanPlayer();
      servers = ServerLoudnessStore();
      n = LoudnessNormalizer(player, settings, servers: servers)..restore();
      addTearDown(n.dispose);
    });

    Future<void> play(ServerKind kind, String id) async {
      player.emit(
        (s) => s.copyWith(
          playlist: Playlist([
            Media(
              'https://s/$id',
              extras: {'server': kind.name, 'serverId': id},
            ),
          ], index: 0),
        ),
      );
      await pumpEventQueue();
    }

    test('goes to the target by the loudness Plex measured', () async {
      await play(ServerKind.plex, '1');
      player.scans.add(unavailable);
      expect(n.appliedGainDb, 0);
      // It comes while the track opens. Peak 0.5 is -6 dBFS.
      servers.put(ServerKind.plex, '1', ServerLoudness.fromPlex(-9, 1));
      expect(n.appliedGainDb, -5);
      n.setTargetLufs(-20);
      expect(n.appliedGainDb, -11);
      n.setTargetLufs(-14);

      servers.put(ServerKind.plex, '2', ServerLoudness.fromPlex(-30, 0.5));
      await play(ServerKind.plex, '2');
      expect(n.appliedGainDb, closeTo(5.02, 0.01));
    });

    test('goes to the target by the gain of Jellyfin, to -18', () async {
      servers.put(
        ServerKind.jellyfin,
        'a',
        const ServerLoudness.fromJellyfinGain(-8), // -10 LUFS
      );
      servers.put(
        ServerKind.jellyfin,
        'b',
        const ServerLoudness.fromJellyfinGain(6),
      );
      await play(ServerKind.jellyfin, 'a');
      player.scans.add(unavailable);
      expect(n.appliedGainDb, -4);
      // Quiet, and no peak to say how far a boost can go.
      await play(ServerKind.jellyfin, 'b');
      expect(n.appliedGainDb, 0);
    });

    test('the scan wins where there is one', () async {
      servers.put(ServerKind.plex, '1', ServerLoudness.fromPlex(-9, 1));
      await play(ServerKind.plex, '1');
      player.scans.add(_scan(-10, -1));
      expect(n.appliedGainDb, -4);
      servers.put(ServerKind.plex, '1', ServerLoudness.fromPlex(-8, 1));
      expect(n.appliedGainDb, -4);
    });
  });
}
