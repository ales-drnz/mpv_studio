import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_format.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';
import 'package:mpv_studio/features/engine/engine_status.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/engine_harness.dart';
import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// Engine on a phone does what it does on a desktop: the figures, the
/// path and its settings, Freeze, Copy diagnostics, the buffers' span and
/// the analysis.
void main() {
  setUpAll(loadStudioFonts);

  const state = PlayerState(
    playback: PlaybackState(
      playlist: Playlist([Media('/music/a.flac'), Media('/music/b.flac')]),
      duration: Duration(minutes: 4),
    ),
    file: FileState(
      audioParams: AudioParams(
        codec: 'flac',
        format: Format.s32,
        sampleRate: 96000,
        channelCount: 2,
      ),
    ),
    output: OutputState(
      audioOutParams: AudioParams(format: Format.s32, sampleRate: 48000),
      audioOutputState: AudioOutputState.active,
      currentAo: 'pipewire',
    ),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(412, 915),
  }) => pumpStudio(
    tester,
    Scaffold(body: page),
    size: size,
    input: InputMode.touch,
  );

  testWidgets('shows what the desktop shows', (tester) async {
    await pump(
      tester,
      engineBoardOn(FakePlayer(state)),
      size: const Size(412, 2600),
    );
    for (final t in [
      'Output rate',
      'Requested buffer',
      'Buffer ahead',
      'CPU',
      'Signal path',
      'Source',
      'Decoder',
      'Filter chain',
      'Volume',
      'Conversion',
      'Output',
      'Buffers',
      'Analysis',
      'Integrated',
      'Cache ran dry',
      'Tracks played',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a step opens its setting or its page', (tester) async {
    final opened = <Object>[];
    final player = FakePlayer(state);
    final session = EngineSession(
      player,
      interval: const Duration(hours: 1),
      cpu: () => null,
    );
    await pump(
      tester,
      EngineBoard(
        player: player,
        session: session,
        onSetting: opened.add,
        onLink: opened.add,
      ),
      size: const Size(412, 2600),
    );
    await tester.tap(find.text('Conversion'));
    await tester.tap(find.text('Filter chain'));
    expect(opened, ['sampleRate', EngineLink.effects]);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });

  testWidgets('Freeze holds the figures; Copy says what it copied', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final player = FakePlayer(state);
    await pump(tester, engineBoardOn(player));
    expect(find.text('48'), findsOneWidget);
    await tester.tap(find.byTooltip('Freeze'));
    await tester.pumpAndSettle();
    player
      ..emit(
        (s) => s.copyWith(
          output: s.output.copyWith(
            audioOutParams: const AudioParams(sampleRate: 44100),
          ),
        ),
      )
      ..emitExtra((p) => p.playbackState = MpvPlaybackState.playing);
    await tester.pumpAndSettle();
    expect(find.text('48'), findsOneWidget);
    await tester.tap(find.byTooltip('Freeze'));
    await tester.pumpAndSettle();
    expect(find.text('44.1'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(copied, contains('## Signal path'));
  });

  test('the state has a word when the request and the audio differ', () {
    const asked = PlayerState(playback: PlaybackState(playWhenReady: true));
    expect(engineStateNote(asked, MpvPlaybackState.idle), isNull);
    expect(engineStateNote(asked, MpvPlaybackState.buffering), isNotNull);
    const raw = PlayerState(playback: PlaybackState(playing: true));
    expect(engineStateNote(raw, MpvPlaybackState.playing), isNotNull);
    const cut = PlayerState(
      playback: PlaybackState(completed: true),
      network: NetworkState(readError: true),
    );
    expect(
      engineStateNote(cut, MpvPlaybackState.completed),
      contains('connection dropped'),
    );
  });

  test('the position reads to the tenth, whatever the float', () {
    for (var ms = 0; ms < 60000; ms += 100) {
      final s = (ms ~/ 1000).toString().padLeft(2, '0');
      expect(
        EngineFormat.clock(Duration(milliseconds: ms)),
        '0:$s.${(ms % 1000) ~/ 100}',
      );
    }
  });
}
