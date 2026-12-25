import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/server_loudness.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/studio/loudness_normalizer.dart';

import '../settings/studio_fakes.dart';

/// A player whose loudness scan the test drives.
class _ScanPlayer extends StudioFakePlayer {
  final scans = StreamController<LoudnessScan?>.broadcast(sync: true);
  final gains = StreamController<double>.broadcast(sync: true);

  late final _stream = _ScanStream(this);

  @override
  PlayerStream get stream => _stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final result = super.noSuchMethod(invocation);
    if (invocation.memberName == #setVolumeGain) {
      gains.add(invocation.positionalArguments.single as double);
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
