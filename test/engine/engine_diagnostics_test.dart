import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/engine/engine_diagnostics.dart';
import 'package:mpv_studio/features/engine/engine_format.dart';
import 'package:mpv_studio/features/engine/engine_frame.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';

import '../support/fake_player.dart';

class _Still extends Stopwatch {
  @override
  int get elapsedMicroseconds => 0;

  @override
  Duration get elapsed => Duration.zero;
}

/// The text Copy diagnostics copies.
void main() {
  const state = PlayerState(
    playback: PlaybackState(playlist: Playlist([Media('/music/a.flac')])),
    settings: PlayerSettings(volume: 100, audioExclusive: true),
    file: FileState(
      audioParams: AudioParams(
        codec: 'flac',
        format: Format.s32,
        sampleRate: 48000,
      ),
    ),
    output: OutputState(
      audioOutParams: AudioParams(format: Format.s32, sampleRate: 48000),
      audioOutputState: AudioOutputState.active,
      exclusive: ExclusiveOutput.active,
    ),
  );
  late EngineSession session;

  setUp(() {
    session = EngineSession(
      FakePlayer(state),
      interval: const Duration(hours: 1),
      clock: _Still.new,
      cpu: () => null,
    );
    session.debugSeed(
      age: const Duration(hours: 2, minutes: 14),
      stalls: 2,
      stalledFor: 1.25,
      underruns: 3,
      readErrors: 1,
      tracksPlayed: 7,
    );
  });
  tearDown(() => session.dispose());

  EngineFrame frame({List<AudioEffect> chain = const []}) => EngineFrame(
    state,
    session,
    MpvPlaybackState.playing,
    null,
    null,
    chain: chain,
  );

  test('Markdown: the state, the path and the session', () {
    final text = diagnosticsMarkdown(frame());
    expect(text, startsWith('# MPV Studio diagnostics\n\n- State: Playing\n'));
    expect(text, contains('- Up: 2 h 14 m\n'));
    expect(text, contains('## Signal path\n\nBit-perfect\n- Source: '));
    expect(text, contains('- Cache ran dry: 3×\n'));
    expect(text, contains('- Paused for cache: 2×, 1.3 s\n'));
    expect(text, contains('- Tracks played: 7\n'));
  });

  test('JSON: the same, to read by program', () {
    final json =
        jsonDecode(diagnosticsJson(frame(chain: const [BassEffect(gain: 3)])))
            as Map<String, Object?>;
    expect(json['state'], 'Playing');
    expect(json['uptimeSeconds'], 8040);
    expect(json['underruns'], 3);
    expect(json['stalledSeconds'], 1.25);
    final path = (json['path']! as List).cast<Map<String, Object?>>();
    expect(path.map((n) => n['step']), [
      'Source',
      'Decoder',
      'Filter chain',
      'Volume',
      'Conversion',
      'Output',
    ]);
    expect(path[2]['quality'], 'Altered, DSP');
  });

  test('a frame holds what it saw', () {
    final f = frame();
    session.debugSeed(age: const Duration(hours: 3), underruns: 9);
    expect(f.underruns, 3);
    expect(f.uptime, const Duration(hours: 2, minutes: 14));
  });

  test('the readouts', () {
    expect(EngineFormat.kilohertz(48000), '48');
    expect(EngineFormat.kilohertz(44100), '44.1');
    expect(EngineFormat.kilohertz(0), EngineFormat.kilohertz(null));
    expect(EngineFormat.uptime(const Duration(seconds: 9)), '9 s');
    expect(EngineFormat.uptime(const Duration(minutes: 14)), '14 m');
    expect(
      EngineFormat.sampleFormat(Format.auto),
      EngineFormat.sampleFormat(null),
    );
  });
}
