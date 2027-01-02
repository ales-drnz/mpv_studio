import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../../tool/showcase/still_stopwatch.dart' show ClockStopwatch;
import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// The Engine page of the design board: the signal path and its verdict,
/// the session's counts, Freeze, Copy diagnostics and the links.
void main() {
  setUpAll(loadStudioFonts);

  const playing = PlayerState(
    playback: PlaybackState(
      playlist: Playlist([Media('/music/a.flac'), Media('/music/b.flac')]),
    ),
    settings: PlayerSettings(volume: 100, audioExclusive: true),
    file: FileState(
      audioParams: AudioParams(
        codec: 'flac',
        format: Format.s32,
        sampleRate: 48000,
        channelCount: 2,
      ),
    ),
    output: OutputState(
      audioOutParams: AudioParams(format: Format.s32, sampleRate: 48000),
      audioOutputState: AudioOutputState.active,
      currentAo: 'pipewire',
      exclusive: ExclusiveOutput.active,
    ),
  );

  group('the signal path', () {
    test('bit-perfect: lossless, no DSP, unity, same rate', () {
      final p = SignalPath.of(playing, chain: const []);
      expect(p.verdict, 'Bit-perfect');
      expect(p.nodes.map((n) => n.grade).toSet(), {Quality.exact});
    });

    test('without the exclusive mode it asked for, says so', () {
      for (final (state, line) in [
        (ExclusiveOutput.inUse, 'shared · device in use'),
        (ExclusiveOutput.refused, 'shared · no exclusive mode'),
      ]) {
        final p = SignalPath.of(
          playing.copyWith(output: playing.output.copyWith(exclusive: state)),
          chain: const [],
        );
        expect(p.exclusive, isFalse);
        expect(p.nodes.last.lines.last, line);
        expect(p.nodes.last.quality, 'Active, system mixer');
      }
    });

    test('says why not: DSP, gain (cubic), resampling', () {
      final s = playing.copyWith(
        settings: const PlayerSettings(volume: 79.4),
        output: playing.output.copyWith(
          audioOutParams: const AudioParams(
            format: Format.s32,
            sampleRate: 44100,
          ),
        ),
      );
      final p = SignalPath.of(s, chain: const [BassEffect(gain: 3)]);
      expect(p.verdict, 'Not bit-perfect: DSP, gain, resampling');
      expect(p.nodes[3].main, '−6.0 dB');
      expect(p.nodes[4].main, '48 → 44.1 kHz');
    });

    test('shared, the system mixer comes after: it promises less', () {
      final p = SignalPath.of(
        playing.copyWith(
          settings: const PlayerSettings(volume: 100),
          output: playing.output.copyWith(exclusive: ExclusiveOutput.off),
        ),
        chain: const [],
      );
      expect(p.verdict, 'Unaltered by the player');
    });

    test('speed, pitch, mute, channels and fewer bits count too', () {
      final p = SignalPath.of(
        playing.copyWith(
          settings: const PlayerSettings(
            volume: 100,
            rate: 1.25,
            pitch: 0.9,
            mute: true,
          ),
          output: playing.output.copyWith(
            audioOutParams: const AudioParams(
              format: Format.s16,
              sampleRate: 48000,
              channelCount: 6,
            ),
          ),
        ),
        chain: const [],
      );
      expect(
        p.verdict,
        'Not bit-perfect: speed, pitch, mute, channel mix, fewer bits',
      );
      expect(p.nodes[4].grade, Quality.altered);
    });

    test('24 bits in a 32-bit integer fit a 32-bit float', () {
      final p = SignalPath.of(
        playing.copyWith(
          output: playing.output.copyWith(
            audioOutParams: const AudioParams(
              format: Format.float32,
              sampleRate: 48000,
            ),
          ),
        ),
        chain: const [],
      );
      expect(p.verdict, 'Bit-perfect');
    });

    test('a bypassed chain counts its stages and alters nothing', () {
      final p = SignalPath.of(
        playing,
        chain: const [BassEffect(gain: 3), LoudnormEffect()],
        bypassed: true,
      );
      expect(p.verdict, 'Bit-perfect');
      expect(p.nodes[2].quality, 'Bypassed');
      expect(p.nodes[2].grade, Quality.exact);
      expect(p.nodes[2].lines.first, '2 stages · bypassed');
    });

    test('a lossy source is red', () {
      final s = playing.copyWith(
        file: const FileState(
          audioParams: AudioParams(codec: 'mp3', sampleRate: 48000),
        ),
      );
      final p = SignalPath.of(s, chain: const []);
      expect(p.verdict, 'Lossy source');
      expect(p.nodes.first.grade, Quality.lossy);
    });
  });

  group('the session', () {
    testWidgets('counts pauses, underruns, tracks; reads the CPU', (
      tester,
    ) async {
      final player = FakePlayer(playing);
      var used = 0;
      final session = EngineSession(
        player,
        clock: () => ClockStopwatch(() => tester.binding.clock.now()),
        cpu: () => (used: Duration(milliseconds: used += 250), cores: 2),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(session.tracksPlayed, 1);
      expect(session.cpu, closeTo(25, 0.5));
      player.emit(
        (_) => playing.copyWith(
          network: const NetworkState(
            pausedForCache: true,
            demuxerCacheState: DemuxerCacheState(underrun: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      player.emit(
        (_) => playing.copyWith(
          playback: playing.playback.copyWith(
            playlist: Playlist(playing.playback.playlist.items, index: 1),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(session.stalls, 1);
      expect(session.underruns, 1);
      expect(session.stalledFor, greaterThan(0.4));
      expect(session.tracksPlayed, 2);
      expect(session.changes, hasLength(1));
      session.dispose();
    });
  });

  group('the board', () {
    late FakePlayer player;
    late EngineSession session;
    late List<String> said, opened;
    var chain = <AudioEffect>[];
    var bypass = false;

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1440, 900),
      PlayerState state = playing,
      double? page,
    }) async {
      chain = [];
      bypass = false;
      player = FakePlayer(state);
      session = EngineSession(
        player,
        clock: () => ClockStopwatch(() => tester.binding.clock.now()),
        cpu: () => null,
      );
      said = [];
      opened = [];
      await pumpStudio(
        tester,
        Scaffold(
          // As under the desktop's transport bar.
          body: SizedBox(
            width: page,
            child: TransportPresence(
              barShown: true,
              child: EngineBoard(
                player: player,
                session: session,
                onSay: said.add,
                onSetting: opened.add,
                onLink: (l) => opened.add(l.name),
                chain: () => chain,
                bypassed: () => bypass,
              ),
            ),
          ),
        ),
        size: size,
      );
    }

    Future<void> end(WidgetTester tester) async {
      session.dispose();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('F freezes the figures; F again follows', (tester) async {
      await pump(tester);
      expect(find.text('48'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      player.emit(
        (_) => playing.copyWith(
          output: playing.output.copyWith(
            audioOutParams: const AudioParams(
              format: Format.s32,
              sampleRate: 96000,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('48'), findsOneWidget);
      expect(find.text('Frozen'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('96'), findsOneWidget);
      await end(tester);
    });

    testWidgets('Freeze holds the chain with the rest', (tester) async {
      await pump(tester);
      expect(find.textContaining('Bit-perfect'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      // An effect added while frozen: the board still says what it saw.
      chain = [const BassEffect(gain: 3)];
      player.emit((s) => s.copyWith());
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Bit-perfect'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Bit-perfect'), findsNothing);
      await end(tester);
    });

    testWidgets('Copy diagnostics copies Markdown and says so', (tester) async {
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
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Copy diagnostics'));
      await tester.pump();
      expect(copied, startsWith('# MPV Studio diagnostics'));
      expect(copied, contains('Bit-perfect'));
      expect(said.single, startsWith('Diagnostics copied: Markdown, '));
      await end(tester);
    });

    testWidgets('the rack bypassed: the path and the copy say so', (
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
      await pump(tester);
      chain = [const BassEffect(gain: 3)];
      bypass = true;
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Not bit-perfect'), findsNothing);
      expect(find.text('Bypassed'), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Copy diagnostics'));
      await tester.pump();
      expect(copied, contains('Bit-perfect'));
      expect(copied, contains('1 stage, bypassed'));
      expect(copied, isNot(contains('DSP')));
      await end(tester);
    });

    testWidgets('a step opens its setting', (tester) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Output settings'));
      await tester.tap(find.bySemanticsLabel('Prefetch settings'));
      await tester.tap(find.bySemanticsLabel('Open Effects'));
      expect(opened, ['device', 'prefetch', 'effects']);
      await end(tester);
    });

    testWidgets('the prefetch link keeps to the end beside the next track', (
      tester,
    ) async {
      await pump(
        tester,
        state: playing.copyWith(
          playback: const PlaybackState(
            playlist: Playlist([
              Media('/music/a.flac'),
              Media('/music/b.flac'),
            ], index: 0),
          ),
        ),
      );
      expect(find.textContaining('Next: '), findsOneWidget);
      final link = tester.getRect(find.bySemanticsLabel('Prefetch settings'));
      // The link ends at the card's far side, under the window buttons,
      // not in the middle of the card.
      final windows = tester.getRect(find.text('10 min'));
      expect(link.right, moreOrLessEquals(windows.right, epsilon: 24));
      await end(tester);
    });

    testWidgets('the verdict is as wide as its text', (tester) async {
      await pump(tester);
      final text = find.textContaining('it-perfect').first;
      final tag = find.ancestor(of: text, matching: find.byType(Container));
      expect(
        tester.getSize(tag.first).width,
        closeTo(tester.getSize(text).width + 14, 1),
      );
      await end(tester);
    });

    testWidgets('a narrow window: the figures and steps take two rows', (
      tester,
    ) async {
      await pump(tester, size: const Size(1000, 900));
      final source = tester.getRect(find.text('Source'));
      final volume = tester.getRect(find.text('Volume'));
      final output = tester.getRect(find.text('Output'));
      // Volume starts the second row, under Source.
      expect(volume.top, greaterThan(source.bottom + 60));
      expect(volume.left, moreOrLessEquals(source.left, epsilon: 1));
      expect(output.top, moreOrLessEquals(volume.top, epsilon: 1));
      // The names read whole: each label as wide as its text.
      for (final name in ['Filter chain', 'Conversion', 'Decoder']) {
        final t = tester.renderObject<RenderParagraph>(find.text(name));
        expect(t.didExceedMaxLines, isFalse, reason: name);
      }
      final rate = tester.getRect(find.text('Output rate'));
      final runs = tester.getRect(find.text('Cache ran dry'));
      expect(runs.top, greaterThan(rate.bottom + 40));
      expect(tester.takeException(), isNull);
      await end(tester);
    });

    testWidgets('the Buffers line reads whole on a 1024 window\'s page', (
      tester,
    ) async {
      // The page of a 1024 by 700 window, beside the sidebar.
      await pump(tester, size: const Size(1024, 900), page: 784);
      final line = tester.renderObject<RenderParagraph>(
        find.textContaining('last '),
      );
      expect(line.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
      await end(tester);
    });

    testWidgets('a wide window keeps one row of each', (tester) async {
      await pump(tester);
      final source = tester.getRect(find.text('Source'));
      final volume = tester.getRect(find.text('Volume'));
      expect(volume.top, moreOrLessEquals(source.top, epsilon: 1));
      expect(
        tester.getRect(find.text('Cache ran dry')).top,
        moreOrLessEquals(tester.getRect(find.text('Output rate')).top),
      );
      await end(tester);
    });
  });
}
