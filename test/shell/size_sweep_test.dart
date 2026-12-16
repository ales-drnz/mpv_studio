import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_test/flutter_test.dart' as flutter_test;
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_page.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/lab/lab_parts.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_catalog.dart';
import 'package:mpv_studio/features/stream/stream_page.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../console/console_fixture.dart';
import '../now_playing/playback_fake.dart';
import '../queue/queue_fake.dart';
import '../settings/studio_fakes.dart';
import '../stream/stream_fakes.dart';
import '../support/demo_page.dart';
import '../support/fake_engine.dart';
import '../support/fake_player.dart';
import '../support/layout_harness.dart';
import '../support/scroll_gutter.dart';

/// Every page, with content in it, at every window size a user may give
/// it: desktop windows from 640x480 to an ultrawide, touch screens from a
/// small phone to a tablet in landscape, and larger text on some. A page
/// passes when nothing overflows and, with a pointer (on desktop, where
/// every vertical scrollable shows a bar), no scroll bar runs over the
/// content: each area that scrolls keeps `Tokens.scrollGutter` free for
/// it (see `expectScrollGutter`).
void main() {
  setUpAll(loadStudioFonts);

  const pointer = [
    Size(640, 480),
    Size(800, 600),
    Size(900, 700),
    Size(1000, 640),
    Size(1024, 600),
    Size(1100, 700),
    Size(1280, 720),
    Size(1366, 768),
    Size(1600, 900),
    Size(1920, 1080),
    Size(2560, 1440),
    Size(3440, 1440),
  ];
  const touch = [
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(430, 932),
    Size(568, 320),
    Size(844, 390),
    Size(768, 1024),
    Size(1024, 768),
    Size(1280, 800),
  ];

  /// The sizes again with the text 1.3 times larger.
  const large = [Size(1100, 700), Size(1366, 768), Size(390, 844)];

  final cases = [
    for (final s in pointer) (s, InputMode.pointer, 1.0),
    for (final s in touch) (s, InputMode.touch, 1.0),
    for (final s in large)
      (s, s.width < 600 ? InputMode.touch : InputMode.pointer, 1.3),
  ];

  String name(Size s, InputMode i, double t) =>
      '${s.width.round()}x${s.height.round()} ${i.name}'
      '${t == 1 ? '' : ' text ${t}x'}';

  Future<void> pumpPage(
    WidgetTester tester,
    (Size, InputMode, double) at,
    Section section,
    Widget page, {
    FakePlayer? player,
  }) async {
    final (size, input, text) = at;
    await pumpShell(
      tester,
      size: size,
      section: section,
      input: input,
      textScale: text,
      padding: input == InputMode.touch ? phoneInsets(size) : EdgeInsets.zero,
      player: player,
      dock: input == InputMode.pointer && size.width >= 1200,
      page: (s) => s == section ? page : DemoPage(section: s),
    );
    await tester.pumpAndSettle();
  }

  // SWEEP_DUMP=1 leaves the errors to the test framework, which prints
  // each with the widget and the line that made it.
  final dump = Platform.environment['SWEEP_DUMP'] == '1';
  void check(WidgetTester tester, String what) {
    if (dump) return;
    expectNoOverflow(tester, reason: what);
    expectScrollGutter(tester, reason: what);
  }

  final tracks = [
    for (var i = 0; i < 30; i++)
      ServerTrack(
        id: '$i',
        title: 'A track with a long title that runs on, $i',
        artist: 'Juniper Avenue and the Long Names Orchestra',
        album: 'Night Ferry (Deluxe Edition, Remastered)',
        duration: const Duration(minutes: 5),
      ),
  ];

  for (final at in cases) {
    final n = name(at.$1, at.$2, at.$3);
    // A pointer layout runs as on Linux, where the scroll behaviour puts
    // a bar on every vertical scrollable; touch stays on Android.
    final platform = at.$2 == InputMode.pointer
        ? TargetPlatformVariant.only(TargetPlatform.linux)
        : TargetPlatformVariant.only(TargetPlatform.android);
    void testWidgets(String what, WidgetTesterCallback body) =>
        flutter_test.testWidgets(what, body, variant: platform);
    group(n, () {
      testWidgets('Now Playing', (tester) async {
        final player = playingTrack();
        await pumpPage(
          tester,
          at,
          Section.nowPlaying,
          NowPlayingPage(
            player: player,
            onOpenFiles: () {},
            onOpenStream: () {},
          ),
          player: player,
        );
        check(tester, 'now playing');
      });

      testWidgets('Queue', (tester) async {
        final player = QueueFakePlayer(
          PlayerState(
            playback: PlaybackState(
              playlist: Playlist([
                for (var i = 0; i < 40; i++)
                  Media(
                    'https://example.test/a-rather-long-file-name-$i.flac',
                    extras: {
                      'title': 'Track $i with a title long enough to cut',
                      'artist': 'Halvorsen Trio and Friends',
                    },
                  ),
              ], index: 1),
            ),
          ),
        );
        final details = player.details();
        addTearDown(details.dispose);
        await pumpPage(
          tester,
          at,
          Section.queue,
          Scaffold(
            body: QueueView(
              player: player,
              guard: unguarded,
              details: details,
              pickFiles: () async => const [],
              pickFolder: () async => null,
              pickPlaylist: () async => null,
            ),
          ),
        );
        check(tester, 'queue');
      });

      testWidgets('Library: a server\'s songs', (tester) async {
        await pumpPage(
          tester,
          at,
          Section.stream,
          streamView(
            player: StreamPlayer(),
            jellyfin: FakeServer(connected: true, tracks: tracks),
            tab: StreamTab.jellyfin,
          ),
        );
        check(tester, 'library songs');
      });

      testWidgets('Effects: the chain and a stage', (tester) async {
        final rack = RackController(
          FakeEngine([
            for (var i = 0; i < 8; i++) BassEffect(gain: i.toDouble()),
            const AcompressorEffect(ratio: 4),
            const EqualizerEffect(frequency: 1000, gain: 3),
          ]),
        );
        addTearDown(rack.dispose);
        await pumpPage(
          tester,
          at,
          Section.effects,
          Scaffold(
            body: RackEnvironment(
              taps: (_, _, _) => const Stream.empty(),
              pcm: const Stream.empty(),
              spectrum: const SpectrumSettings(),
              loudness: const Stream.empty(),
              child: SignalChainView(rack: rack),
            ),
          ),
        );
        check(tester, 'effects chain');
        rack.open(rack.chain.stages.last.id);
        await tester.pumpAndSettle();
        check(tester, 'effects stage');
      });

      testWidgets('Engine', (tester) async {
        await pumpPage(
          tester,
          at,
          Section.engine,
          Scaffold(
            body: EnginePanel(
              player: FakePlayer(
                const PlayerState(
                  playback: PlaybackState(
                    playlist: Playlist([
                      Media('https://example.test/one.flac'),
                    ]),
                    playing: true,
                  ),
                  settings: PlayerSettings(
                    audioEffects: [BassEffect(gain: 4), LoudnormEffect()],
                  ),
                ),
              ),
              interval: const Duration(hours: 1),
            ),
          ),
        );
        check(tester, 'engine');
      });

      // The design board's page, where the app shows it (EnginePage).
      testWidgets('Engine board', (tester) async {
        final player = playingTrack();
        final session = EngineSession(
          player,
          interval: const Duration(hours: 1),
          cpu: () => null,
        );
        var shown = false;
        await pumpPage(
          tester,
          at,
          Section.engine,
          Scaffold(
            body: LayoutBuilder(
              builder: (context, c) {
                shown = EngineBoard.fits(context, c.maxWidth);
                return shown
                    ? EngineBoard(
                        player: player,
                        session: session,
                        chain: () => const [BassEffect(gain: 4)],
                      )
                    : const SizedBox.shrink();
              },
            ),
          ),
          player: player,
        );
        check(tester, 'engine board');
        expect(find.byType(EngineBoard), shown ? findsOneWidget : findsNothing);
        session.dispose();
      });

      testWidgets('Settings: every group', (tester) async {
        final h = await SettingsHarness.create();
        await pumpPage(
          tester,
          at,
          Section.settings,
          h.wrap(const Scaffold(body: SettingsPage())),
        );
        check(tester, 'settings');
        for (final g in [
          'General',
          'Playback',
          'Loudness',
          'Output',
          'Network',
          'Visuals',
          'Advanced',
        ]) {
          final item = find.text(g);
          if (item.evaluate().isEmpty) continue;
          await tester.ensureVisible(item.first);
          await tester.pumpAndSettle();
          await tester.tap(item.first, warnIfMissed: false);
          await tester.pumpAndSettle();
          check(tester, 'settings $g');
          // On a phone a group opens as a page: back to the list.
          final back = find.byTooltip('Back');
          if (back.evaluate().isNotEmpty) {
            await tester.tap(back.first);
            await tester.pumpAndSettle();
          }
        }
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('Console', (tester) async {
        final player = consolePlayer();
        final log = consoleLog(player);
        await pumpPage(
          tester,
          at,
          Section.console,
          Scaffold(
            body: ConsoleView(player: player, log: log),
          ),
        );
        for (var i = 0; i < 60; i++) {
          player.log.add(
            MpvLogEntry(
              prefix: i.isEven ? 'demux' : 'ao/pipewire',
              level: i % 7 == 0 ? LogLevel.error : LogLevel.info,
              text:
                  'line $i, with a message long enough to run past the '
                  'edge of the narrowest window there is',
            ),
          );
        }
        await tester.pumpAndSettle();
        check(tester, 'console');
      });

      // The palette's list scrolls in its card: its rows keep the bar's
      // gutter too.
      if (at.$2 == InputMode.pointer) {
        testWidgets('Command palette', (tester) async {
          await pumpPage(
            tester,
            at,
            Section.queue,
            const DemoPage(section: Section.queue),
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
          check(tester, 'command palette');
        });
      }

      testWidgets('Lab: every tool', (tester) async {
        final item = labStreams[1].items[2];
        final player = StreamPlayer(
          PlayerState(
            playback: PlaybackState(
              playlist: Playlist([streamMedia(item)], index: 0),
              playing: true,
            ),
            file: const FileState(
              currentDemuxer: 'aac',
              metadata: {'icy-title': 'A very long title of what plays now'},
              audioBitrate: 63800,
            ),
          ),
        );
        final j = FakeServer();
        final p = FakeServer(kind: ServerKind.plex);
        await pumpPage(
          tester,
          at,
          Section.lab,
          Scaffold(
            body: StreamView(
              actions: actionsFor(player),
              jellyfin: j,
              plex: p,
              favorites: FavoritesController({
                ServerKind.jellyfin: j,
                ServerKind.plex: p,
              }),
              resolver: SignedUrlResolver(),
              tabs: StreamTab.tools,
              title: 'Lab',
              memoryKey: 'labTab',
              labRecent: LabRecent(),
            ),
          ),
        );
        check(tester, 'lab');
        for (final tool in ['Resolver', 'Live PCM', 'Chapters']) {
          final tab = find.text(tool);
          if (tab.evaluate().isEmpty) continue;
          await tester.tap(tab.first, warnIfMissed: false);
          await tester.pumpAndSettle();
          check(tester, 'lab $tool');
        }
      });
    });
  }
}
