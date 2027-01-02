import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_parts.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_ruler.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/media_server.dart' show ServerKind;
import 'package:mpv_studio/features/stream/plex_transcode_session_manager.dart';
import 'package:mpv_studio/shell/dock_info.dart';
import 'package:mpv_studio/shell/studio_status_bar.dart';
import 'package:mpv_studio/ui/app_theme.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/util/delivery.dart';

import '../now_playing/playback_fake.dart';
import '../now_playing/playback_harness.dart';
import '../support/fake_player.dart';
import '../support/finders.dart';
import '../support/layout_harness.dart';
import '../support/find_tooltip.dart';

/// What the design board's Now Playing does beyond drawing: following the
/// playhead, the loop button and the repeat count, the clip lights, the
/// live loudness, the side panel's report and its copy, and how a track
/// is delivered.
void main() {
  setUpAll(loadStudioFonts);
  final desktop = studioSize('1440x900');

  WaveformRulerPainter ruler(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((c) => c.painter)
      .whereType<WaveformRulerPainter>()
      .single;

  testWidgets('the loop button sets A at the playhead, then clears it', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: desktop);
    await tester.tap(find.byTooltip('Loop from here'));
    await tester.pump();
    expect(player.calls, contains('setAbLoopA 123000'));

    player.emit(
      (s) => s.copyWith(
        abLoopA: const Duration(minutes: 1),
        abLoopB: const Duration(minutes: 2),
      ),
    );
    await tester.pump();
    player.calls.clear();
    await tester.tap(find.byTooltip('Clear the loop'));
    await tester.pump();
    expect(player.calls, contains('setAbLoopA null'));
  });

  testWidgets('the loop bar sets how many times the loop repeats', (
    tester,
  ) async {
    final player = playingTrack()
      ..emit(
        (s) => s.copyWith(
          abLoopA: const Duration(minutes: 1),
          abLoopB: const Duration(minutes: 2),
        ),
      );
    await pumpPlayback(tester, player, size: desktop);
    await tester.tap(find.text('∞'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Once'));
    await tester.pumpAndSettle();
    expect(player.calls, contains('setAbLoopCount 1'));
  });

  testWidgets('zoomed in, the view follows the playhead until told not to', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: desktop);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
    }
    // The zoom glides to its end.
    await tester.pump(const Duration(milliseconds: 300));
    double startOf() => ruler(tester).view.viewStartAbs;
    bool shows(Duration at) {
      final v = ruler(tester).view;
      final t = at.inMicroseconds / 1e6;
      return t >= v.viewStartAbs && t <= v.viewStartAbs + v.visibleSecs;
    }

    const late = Duration(minutes: 5, seconds: 20);
    player.emit((s) => s.copyWith(position: late));
    await tester.pump();
    await tester.pump();
    expect(shows(late), isTrue);

    await tester.tap(find.byTooltip('Follow the playhead'));
    await tester.pump();
    final before = startOf();
    player.emit((s) => s.copyWith(position: const Duration(seconds: 5)));
    await tester.pump();
    await tester.pump();
    expect(startOf(), before);
    expect(shows(const Duration(seconds: 5)), isFalse);
  });

  testWidgets('a full-scale sample lights the clip light; a click clears it', (
    tester,
  ) async {
    final loud = Float32List(512);
    for (var i = 0; i < 256; i++) {
      loud[2 * i] = 0.3 * math.sin(i / 10);
      loud[2 * i + 1] = i == 100 ? 1.0 : 0.2;
    }
    final frames = StreamController<PcmFrame>.broadcast(sync: true);
    addTearDown(frames.close);
    final player = playingTrack()..pcmSource = () => frames.stream;
    await pumpPlayback(tester, player, size: desktop);
    frames.add(
      PcmFrame(
        samples: loud,
        timestamp: Duration.zero,
        sampleRate: 48000,
        channels: 2,
      ),
    );
    // The meter ticks from the next frame on.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final ppm = find.byType(BoardPpm);
    expect(tester.getSemantics(ppm).value, contains('clipped'));
    await tester.tap(ppm);
    await tester.pump(const Duration(milliseconds: 50));
    // Let the bars fall back to rest before the test ends.
    await tester.pump(const Duration(seconds: 10));
    expect(tester.getSemantics(ppm).value, isNot(contains('clipped')));
  });

  testWidgets('a peak of −10 dB or lower reads on one line', (tester) async {
    final quiet = Float32List(512);
    for (var i = 0; i < 256; i++) {
      quiet[2 * i] = 0.3;
      quiet[2 * i + 1] = 0.3;
    }
    final frames = StreamController<PcmFrame>.broadcast(sync: true);
    addTearDown(frames.close);
    final player = playingTrack()..pcmSource = () => frames.stream;
    await pumpPlayback(tester, player, size: desktop);
    frames.add(
      PcmFrame(
        samples: quiet,
        timestamp: Duration.zero,
        sampleRate: 48000,
        channels: 2,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // 0.3 is −10.5 dBFS: five characters in a narrow column.
    final readout = find.descendant(
      of: find.byType(MeterCard),
      matching: find.textContaining('−10.5'),
    );
    expect(readout, findsAtLeast(2));
    for (final e in readout.evaluate()) {
      expect((e.renderObject! as RenderBox).size.height, lessThan(24));
    }
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the loudness card reads the live meter', (tester) async {
    final player = playingTrack()
      ..loudness = const Loudness(momentary: -12.8, shortTerm: -13.9);
    await pumpPlayback(tester, player, size: desktop);
    await tester.pump();
    expect(find.textContaining('−12.8'), findsOneWidget);
    expect(find.textContaining('−13.9'), findsOneWidget);
  });

  testWidgets('the panel report says lossless and resampled, and copies', (
    tester,
  ) async {
    final player = FakePlayer(
      const PlayerState(
        playback: PlaybackState(
          playlist: Playlist([Media('file:///music/a.flac')]),
        ),
        file: FileState(
          fileFormat: 'flac',
          audioParams: AudioParams(codec: 'flac', sampleRate: 96000),
        ),
        output: OutputState(
          audioOutParams: AudioParams(
            format: Format.float32,
            sampleRate: 48000,
          ),
          currentAo: 'pipewire',
        ),
      ),
    );
    final key = GlobalKey<DockInfoState>();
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
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.of(Palette.dark),
        home: Scaffold(
          body: DockInfo(key: key, player: player),
        ),
      ),
    );
    expect(find.text('lossless'), findsOneWidget);
    expect(find.text('resampled'), findsOneWidget);
    expect(find.text('96 000 Hz'), findsOneWidget);
    expect(findMeta(['PipeWire', 'Auto']), findsOneWidget);
    await key.currentState!.copy();
    expect(copied, contains('Sample rate: 96 000 Hz'));
    expect(copied, contains('Output  resampled'));
  });

  testWidgets('with nothing playing the panel says so, no rows of dashes', (
    tester,
  ) async {
    final player = FakePlayer(
      const PlayerState(
        output: OutputState(
          currentAo: 'pipewire',
          audioDevice: Device(name: 'pipewire', description: 'Built-in Audio'),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.of(Palette.dark),
        home: Scaffold(body: DockInfo(player: player)),
      ),
    );
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('Source'), findsNothing);
    expect(find.text('Loudness'), findsNothing);
    // The output is there with or without a track.
    expect(find.text('Output'), findsOneWidget);
  });

  test('a file is direct; a server says whether it transcodes', () {
    expect(deliveryOf(const Media('/music/a.flac')), Delivery.direct);
    expect(deliveryOf(const Media('smb://nas/a.flac')), Delivery.direct);
    expect(
      deliveryOf(
        const Media(
          'https://jf/Audio/1/stream.flac?static=true',
          extras: {'server': 'jellyfin'},
        ),
      ),
      Delivery.direct,
    );
    expect(
      deliveryOf(
        const Media(
          'https://jf/Audio/1/universal?container=opus',
          extras: {'server': 'jellyfin'},
        ),
      ),
      Delivery.transcoded,
    );
    expect(
      deliveryOf(const Media('plex-transcode://x', extras: {'server': 'plex'})),
      Delivery.transcoded,
    );
    // Direct play goes through the same marker: its session says so.
    Media plex(bool transcode) => Media(
      'plex-transcode://x',
      extras: {
        'server': 'plex',
        'plexSession': PlexTranscodeSessionManager.sessionExtras(
          ratingKey: '1',
          codec: 'flac',
          transcode: transcode,
        ),
      },
    );
    expect(deliveryOf(plex(false)), Delivery.direct);
    expect(deliveryOf(plex(true)), Delivery.transcoded);
    expect(deliveryOf(const Media('https://radio.test/live')), isNull);
  });

  testWidgets('a server track has a heart that toggles its favourite', (
    tester,
  ) async {
    final favorites = FavoritesController(const {});
    final player = playingTrack()
      ..emit(
        (s) => s.copyWith(
          playlist: const Playlist([
            Media(
              'https://jf/Audio/1/stream.flac?static=true',
              extras: {'server': 'jellyfin', 'serverId': 'one'},
            ),
          ]),
        ),
      );
    await pumpPlayback(tester, player, size: desktop, favorites: favorites);
    await tester.tap(find.byTooltip('Add to favourites'));
    await tester.pump();
    expect(favorites.resolved(ServerKind.jellyfin, 'one', false), isTrue);
    expect(find.byTooltip('Remove from favourites'), findsOneWidget);
  });

  testWidgets('a local file has no heart', (tester) async {
    await pumpPlayback(
      tester,
      playingTrack(),
      size: desktop,
      favorites: FavoritesController(const {}),
    );
    expect(findTooltip('Add to favourites'), findsNothing);
  });

  testWidgets('the status bar shows the memory in use', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.of(Palette.dark),
        home: Scaffold(
          body: StudioStatusBar(
            player: FakePlayer(),
            unseenErrors: ValueNotifier(0),
            memoryBytes: () => 96 << 20,
          ),
        ),
      ),
    );
    expect(find.text('96 MB'), findsOneWidget);
  });
}
