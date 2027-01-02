import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';

import '../settings/studio_fakes.dart';

/// The real Effects page hands its board the signal around the chain:
/// the rack's ports as the file and the output stand, the normalizer's
/// scan and target for the meter bridge.
void main() {
  const flac = PlayerState(
    playback: PlaybackState(
      playlist: Playlist([Media('/music/a.flac')], index: 0),
    ),
    file: FileState(
      audioParams: AudioParams(
        codecName: 'flac',
        sampleRate: 44100,
        format: Format.s16,
        channelCount: 2,
      ),
    ),
    output: OutputState(
      audioOutParams: AudioParams(sampleRate: 48000),
      currentAo: 'pipewire',
    ),
  );

  test('the ports read as the Input and Output chips write them', () {
    final ports = rackPortsOf(flac);
    expect(ports.input, 'FLAC 44.1k/16');
    expect(ports.inputDetail, '2 ch');
    expect(ports.output, '→ volume → PipeWire 48k');
    expect(ports.rate, 44100);
  });

  test('nothing playing: no input, the output still named', () {
    final ports = rackPortsOf(
      const PlayerState(output: OutputState(currentAo: 'pipewire')),
    );
    expect(ports.input, isNull);
    expect(ports.inputDetail, isNull);
    expect(ports.rate, isNull);
    expect(ports.output, '→ volume → PipeWire');
  });

  testWidgets('the page builds the signal from the player as it plays', (
    tester,
  ) async {
    final h = await SettingsHarness.create();
    BoardSignal? last;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: BoardSignalOf(
          player: h.player,
          normalizer: h.normalizer,
          builder: (context, signal) {
            last = signal;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(last!.ports.input, isNull);
    expect(last!.target, h.normalizer.targetLufs);
    h.player.emit((_) => flac);
    await tester.pump();
    expect(last!.ports, rackPortsOf(flac));
    expect(last!.ports.input, 'FLAC 44.1k/16');
  });
}
