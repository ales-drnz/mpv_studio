import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/console/console_log.dart';
import 'package:mpv_studio/features/console/console_page.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_parts.dart';
import 'package:mpv_studio/features/effects/board/stage_browser.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/effects/stage_curve.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/onboarding/onboarding.dart';
import 'package:mpv_studio/features/queue/queue_details.dart';
import 'package:mpv_studio/features/queue/queue_page.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/lab/lab_board.dart';
import 'package:mpv_studio/features/stream/lab/lab_parts.dart';
import 'package:mpv_studio/features/stream/library/library_board.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_actions.dart';
import 'package:mpv_studio/features/stream/stream_catalog.dart';
import 'package:mpv_studio/features/stream/stream_page.dart';
import 'package:mpv_studio/shell/desktop_shell.dart';
import 'package:mpv_studio/shell/inspector_dock.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/palette_sources.dart';
import 'package:mpv_studio/shell/playback_shortcuts.dart';
import 'package:mpv_studio/shell/router.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/shell/shell_commands.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/shell/studio_shell.dart';
import 'package:mpv_studio/shell/studio_status_bar.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/studio/playback_issues.dart';
import 'package:mpv_studio/ui/app_theme.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/ui/studio_theme_host.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';
import 'package:mpv_studio/util/home_folder.dart';

import '../../tool/showcase/still_stopwatch.dart' show ClockStopwatch;
import '../now_playing/playback_fake.dart';
import '../settings/studio_fakes.dart';
import '../stream/stream_fakes.dart';
import '../support/demo_page.dart';
import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'board_data.dart';
import 'board_signal.dart';

/// The design board's screens rendered by the app with the board's own
/// data, for comparing them side by side: written to the folder named by
/// STUDIO_BOARD, as `STUDIO_BOARD=/dir flutter test --update-goldens
/// test/board/board_scenes_test.dart`. STUDIO_BOARD_SIZE=2560x1300 sets
/// the desktop ones in another window.
void main() {
  final out = Platform.environment['STUDIO_BOARD'];
  if (out == null) {
    test('renders only with STUDIO_BOARD set', () {}, skip: true);
    return;
  }
  setUpAll(loadStudioFonts);
  final asked = Platform.environment['STUDIO_BOARD_SIZE']?.split('x');
  final desktop = asked == null
      ? const Size(1440, 900)
      : Size(double.parse(asked[0]), double.parse(asked[1]));

  const queue = [
    ('Glass Harbour', 'Mara Okafor', 'Glass Harbour', 228),
    ('Rue des Cascades', 'Ines Calder', 'Quiet Rooms', 178),
    ('North Window', 'Aurora Lind', 'Nordlys', 306),
    ('Paper Lanterns', 'Halvorsen Trio', 'Portrait in Jazz', 337),
    ('Kveld', 'Aurora Lind', 'Nordlys', 252),
    ('Departures', 'Juniper Avenue', 'Night Ferry', 562),
    ('Low Tide Hours', 'Juniper Avenue', 'Night Ferry', 365),
    ('Glass Harbour II', 'Mara Okafor', 'Glass Harbour', 228),
    ('Slow Orbit', 'Tessellate', 'Field Lines', 351),
    ('Copper Sky', 'Tessellate', 'Field Lines', 267),
    ('Wintering', 'Halvorsen Trio', 'Portrait in Jazz', 434),
    ('Small Hours (live)', 'Halvorsen Trio', 'Portrait in Jazz', 482),
    ('Paper Moon Waltz', 'Ines Calder', 'Quiet Rooms', 211),
  ];

  const spectrumSettings = SpectrumSettings(
    fftSize: 4096,
    bandCount: 160,
    minDb: -72,
    maxDb: 0,
  );

  PlaybackFake boardPlayer() {
    final fake = PlaybackFake(
      PlayerState(
        playback: PlaybackState(
          playlist: Playlist([
            for (final (i, (t, a, al, s)) in queue.indexed)
              // Jellyfin tracks, played as they are, as on the board.
              Media(
                'https://jellyfin.home.lan:8096/Audio/9f2c${i}e41/stream.flac?static=true',
                extras: {
                  'server': 'jellyfin',
                  'serverId': '9f2c${i}e41',
                  'title': t,
                  'artist': a,
                  'album': al,
                  'durationMs': s * 1000,
                },
              ),
          ], index: 3),
          duration: const Duration(minutes: 5, seconds: 37),
          position: const Duration(minutes: 2, seconds: 3, milliseconds: 418),
          seekable: true,
          playWhenReady: true,
          playing: true,
          currentChapter: 1,
          loop: Loop.playlist,
          abLoopA: const Duration(minutes: 1, seconds: 2, milliseconds: 310),
          abLoopB: const Duration(minutes: 2, seconds: 10),
        ),
        settings: const PlayerSettings(
          volume: 79.4,
          volumeMax: 130,
          spectrum: spectrumSettings,
          replayGain: ReplayGainSettings(mode: ReplayGain.track),
        ),
        file: const FileState(
          metadata: {
            'date': '2019',
            'track': '3',
            'REPLAYGAIN_TRACK_GAIN': '-6.10 dB',
          },
          playlistPath: '/music/road-trip.m3u',
          streamPath:
              'https://jellyfin.home.lan:8096/Audio/9f2c…e41/stream.flac?static=true',
          fileFormat: 'flac',
          audioBitrate: 3412000,
          audioParams: AudioParams(
            codec: 'flac',
            format: Format.s32,
            sampleRate: 96000,
            hrChannels: 'stereo',
          ),
          chapters: [
            Chapter(time: Duration.zero, title: 'Intro'),
            Chapter(time: Duration(minutes: 1, seconds: 24), title: 'Theme'),
            Chapter(
              time: Duration(minutes: 3, seconds: 2),
              title: 'Solo · piano',
            ),
            Chapter(time: Duration(minutes: 4, seconds: 40), title: 'Coda'),
          ],
        ),
        output: const OutputState(
          audioOutParams: AudioParams(
            format: Format.float32,
            sampleRate: 48000,
            hrChannels: 'stereo',
          ),
          audioOutputState: AudioOutputState.active,
          currentAo: 'pipewire',
          audioDevice: Device(name: 'pipewire', description: 'Built-in'),
        ),
      ),
    );
    fake.waveform = boardWaveform(const Duration(minutes: 5, seconds: 37));
    fake.spectrum = boardSpectrum();
    fake.loudnessScan = const LoudnessScan(
      state: LoudnessScanState.ready,
      integrated: -14.2,
      range: 7.8,
      truePeak: 0.9016,
    );
    fake.loudness = const Loudness(
      momentary: -12.8,
      shortTerm: -13.9,
      integrated: -14.2,
    );
    // The meter's peaks, then its level: as the board reads, held at
    // −1.8 and −2.3 dB with the bars lower.
    fake.pcmSource = () {
      var n = 0;
      return Stream.periodic(const Duration(milliseconds: 40), (_) {
        final early = n++ < 3;
        return stereoFrame(early ? -1.8 : -4.5, early ? -2.3 : -8);
      });
    };
    return fake;
  }

  Future<void> pumpBoard(
    WidgetTester tester, {
    required Section section,
    required Palette palette,
    bool dock = true,
    String dockTab = 'upNext',
    Size? size,
    PlaybackFake? given,
    QueueDetails? details,
    Widget? Function(Section s, PlaybackFake player, RackController rack)?
    pageFor,
    List<AudioEffect>? stages,
    Map<String, Object> memory = const {},
    List<StudioCommand> Function(PlaybackFake player)? commands,
    List<PaletteSource> Function(PlaybackFake player)? sources,
    InputMode input = InputMode.pointer,
    EdgeInsets padding = EdgeInsets.zero,
    int errors = 2,
    bool firstRun = false,
    bool themeHost = false,
  }) async {
    setStudioView(tester, size ?? desktop, padding: padding);
    usePalette(palette);
    final player = given ?? boardPlayer();
    final rack = RackController(
      FakeEngine(
        stages ??
            const [
              BassEffect(gain: 4.5, frequency: 120),
              AcompressorEffect(ratio: 4),
              TrebleEffect(gain: -1.5, frequency: 8000),
            ],
      ),
    );
    addTearDown(rack.dispose);
    final router = createAppRouter(
      initialSection: section,
      shell: (navigationShell) => PlaybackShortcuts(
        player: player,
        child: StudioShell(
          navigationShell: navigationShell,
          commands: commands == null ? null : (_) => commands(player),
          paletteSources: sources == null ? null : (_) => sources(player),
          miniPlayer: (context, variant) =>
              MiniPlayer(player: player, rack: rack, variant: variant),
          dock: (context, controller) => InspectorDock(
            controller: controller,
            player: player,
            details: details?.details,
            onOpenQueue: () {},
          ),
          statusBar: (context) => StudioStatusBar(
            player: player,
            firstRun: firstRun,
            unseenErrors: ValueNotifier(errors),
            activeFilters: () => 3,
            onShowLog: () {},
            memoryBytes: () => 96 << 20,
          ),
          // As the app's: no count for an empty queue, no dot without
          // effects, no badge without errors.
          // As the app's: the engine's version, output and filters.
          moreNotes: (context, s) => s == Section.engine
              ? Text(engineLine(player.state, rack.chain.stages.length))
              : null,
          sidebarTrailing: (context, s) => switch (s) {
            Section.queue when player.state.playback.playlist.items.isEmpty =>
              null,
            Section.queue => SidebarCount(
              player.state.playback.playlist.items.length,
            ),
            Section.effects when rack.chain.stages.isEmpty => null,
            Section.effects => const SidebarDot(),
            Section.console when errors == 0 => null,
            Section.console => SidebarBadge(errors),
            _ => null,
          },
        ),
      ),
      page: (s) =>
          pageFor?.call(s, player, rack) ??
          (s == Section.nowPlaying
              ? NowPlayingPage(
                  player: player,
                  favorites: FavoritesController(const {}),
                  onOpenFiles: () {},
                  onOpenStream: () {},
                )
              : s == Section.queue && details != null
              ? QueueView(player: player, guard: unguarded, details: details)
              : DemoPage(section: s)),
    );
    addTearDown(router.dispose);
    Widget app(Palette p) => MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.of(p, input: input),
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      builder: (context, child) => LayoutScope(inputMode: input, child: child!),
    );
    await tester.pumpWidget(
      MapUiMemory(
        values: {'dockOpen': dock, 'dockTab': dockTab, ...memory},
        child: themeHost
            ? StudioThemeHost(
                controller: ThemeController(
                  initial: palette.isDark ? ThemeMode.dark : ThemeMode.light,
                ),
                builder: (context, p) => app(p),
              )
            : app(palette),
      ),
    );
    // Playing: the meters move for ever, so fixed frames, no settling.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> shot(String name) => expectLater(
    find.byType(WidgetsApp).first,
    matchesGoldenFile(Uri.file('$out/$name.png')),
  );

  testWidgets('now playing dark', (tester) async {
    await pumpBoard(tester, section: Section.nowPlaying, palette: Palette.dark);
    await shot('now-playing-desktop-dark');
  });

  testWidgets('queue dark: the table, a selection, the panel on it', (
    tester,
  ) async {
    final home = homeFolder() ?? '/home/user';
    // The board's rows: road-trip.m3u's, then Jellyfin's recently added.
    const local = [
      ('Kveld', 'Aurora Lind', 'Nordlys', 'flac', 252, 'FLAC 44.1/16'),
      ('Departures', 'Juniper Avenue', 'Night Ferry', 'mp3', 562, 'MP3 320'),
      (
        'Low Tide Hours',
        'Juniper Avenue',
        'Night Ferry',
        'mp3',
        365,
        'MP3 320',
      ),
      (
        'Paper Lanterns',
        'Halvorsen Trio',
        'Portrait in Jazz',
        'flac',
        337,
        'FLAC 96',
      ),
      (
        'Glass Harbour',
        'Mara Okafor',
        'Glass Harbour',
        'opus',
        228,
        'Opus 160',
      ),
      ('Slow Orbit', 'Tessellate', 'Field Lines', 'flac', 351, 'FLAC 44.1/16'),
      ('Copper Sky', 'Tessellate', 'Field Lines', 'flac', 267, 'FLAC 44.1/16'),
      (
        'Wintering',
        'Halvorsen Trio',
        'Portrait in Jazz',
        'flac',
        434,
        'FLAC 96',
      ),
      (
        'Small Hours (live)',
        'Halvorsen Trio',
        'Portrait in Jazz',
        'flac',
        482,
        'FLAC 96',
      ),
      ('Paper Moon Waltz', 'Ines Calder', 'Quiet Rooms', 'm4a', 211, 'AAC 256'),
      ('Rue des Cascades', 'Ines Calder', 'Quiet Rooms', 'flac', 178, ''),
      ('North Window', 'Aurora Lind', 'Nordlys', 'flac', 306, 'FLAC 44.1/16'),
    ];
    const remote = [
      ('Harbour Lights', 'Mara Okafor', 'Glass Harbour', 280),
      ('Fieldwork', 'Tessellate', 'Field Lines', 372),
      ('Kite Season', 'Ines Calder', 'Quiet Rooms', 244),
      ('Low Sun', 'Aurora Lind', 'Nordlys', 301),
    ];
    final items = [
      for (final (t, a, al, ext, secs, _) in local)
        Media(
          '$home/Music/$a/$al/$t.$ext',
          extras: {
            'title': t,
            'artist': a,
            'album': al,
            'durationMs': secs * 1000,
          },
        ),
      for (var i = 0; i < 300; i++)
        Media(
          'https://jellyfin.home.lan:8096/Audio/7c1e$i/stream.opus?static=true',
          extras: {
            'title': remote[i % 4].$1,
            'artist': remote[i % 4].$2,
            'album': remote[i % 4].$3,
            'durationMs': remote[i % 4].$4 * 1000,
            'server': 'jellyfin',
            'serverId': '7c1e$i',
            'context': 'Recently added',
          },
        ),
    ];
    final player = boardPlayer()
      ..emit(
        (s) => s.copyWith(
          playlist: Playlist(items, index: 3),
          playlistPath: '$home/Music/Playlists/road-trip.m3u',
        ),
      );
    // What the engine read of each entry as it played, and the 404.
    final playlist = StreamController<Playlist>.broadcast(sync: true);
    final loaded = StreamController<void>.broadcast(sync: true);
    final ended = StreamController<MpvFileEndedEvent>.broadcast(sync: true);
    final errors = StreamController<PlayerError>.broadcast(sync: true);
    var audio = const AudioParams();
    double? bitrate;
    final details = QueueDetails(
      playlist: playlist.stream,
      loaded: loaded.stream,
      changes: const [],
      snapshot: () => (
        metadata: const {},
        mediaTitle: '',
        duration: Duration.zero,
        audio: audio,
        bitrate: bitrate,
      ),
      endFile: ended.stream,
      errors: errors.stream,
    );
    addTearDown(details.dispose);
    for (final (i, row) in local.indexed) {
      playlist.add(Playlist(items, index: i));
      final f = row.$6;
      if (f.isEmpty) {
        ended.add(
          const MpvFileEndedEvent(reason: MpvEndFileReason.error, error: -13),
        );
        errors.add(
          const EndFileError(
            reason: MpvEndFileReason.error,
            code: -13,
            message: 'HTTP error 404 Not Found',
          ),
        );
        continue;
      }
      final parts = f.split(' ');
      final rate = parts[1].split('/');
      audio = AudioParams(
        codec: switch (parts[0]) {
          'MP3' => 'mp3',
          'Opus' => 'opus',
          'AAC' => 'aac',
          _ => 'flac',
        },
        sampleRate: parts[0] == 'FLAC'
            ? (double.parse(rate[0]) * 1000).round()
            : 44100,
        format: rate.length > 1 ? Format.s16 : Format.s32,
      );
      bitrate = parts[0] == 'FLAC' ? null : double.parse(rate[0]) * 1000;
      loaded.add(null);
      if (i != 3) {
        ended.add(
          const MpvFileEndedEvent(reason: MpvEndFileReason.stop, error: 0),
        );
      }
    }
    playlist.add(Playlist(items, index: 3));
    await pumpBoard(
      tester,
      section: Section.queue,
      palette: Palette.dark,
      dockTab: 'info',
      given: player,
      details: details,
    );
    // Rows 6, 7 and 9 picked; the pointer over row 8.
    Finder row(String title) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(title),
    );
    await tester.tap(row('Slow Orbit'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('Copper Sky'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(row('Small Hours (live)'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 400));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(row('Wintering')));
    await mouse.moveTo(tester.getCenter(row('Wintering')));
    StatusNotesScope.read(
      tester.element(find.byType(QueueView)),
    )!.show('Removed 2 tracks from the queue', onUndo: () {});
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('queue-desktop-dark');
  });

  testWidgets('library dark: albums, lossless, the account popover', (
    tester,
  ) async {
    final (jellyfin, plex) = boardLibrary();
    final player = boardPlayer();
    await pumpBoard(
      tester,
      section: Section.stream,
      palette: Palette.dark,
      dock: false,
      given: player,
      pageFor: (s, _, _) => s != Section.stream
          ? null
          : LibraryBoard(
              lab: ({required stacked, urlRequest}) => const SizedBox(),
              jellyfin: jellyfin,
              plex: plex,
              actions: StreamActions(player: player, guard: unguarded),
              favorites: FavoritesController(const {}),
              samba: const SizedBox(),
              sambaPlace: () async => 'smb://nas/music',
              onManage: (_) {},
            ),
      memory: const {
        'librarySource': 'jellyfin',
        'libraryView.jellyfin': 'albums',
        'libraryQuality.jellyfin': 'direct|aac|256|fmp4|hls',
      },
    );
    await tester.tap(find.text('Lossless'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('home-server').last);
    await tester.pump(const Duration(milliseconds: 300));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final tile = tester.getCenter(find.text('Portrait in Jazz'));
    await mouse.addPointer(location: tile - const Offset(0, 80));
    await mouse.moveTo(tile - const Offset(0, 80));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('library-desktop-dark');
  });

  testWidgets('lab dark: streams, a row hovered, the probe', (tester) async {
    final item = labStreams[1].items[2];
    final player = PlaybackFake(
      PlayerState(
        playback: PlaybackState(
          playlist: Playlist([streamMedia(item)], index: 0),
          playWhenReady: true,
          playing: true,
          duration: const Duration(minutes: 5, seconds: 37),
          position: const Duration(minutes: 2, seconds: 3),
        ),
        settings: const PlayerSettings(
          volume: 79.4,
          demuxer: DemuxerSettings(readahead: Duration(seconds: 10)),
        ),
        file: const FileState(
          currentDemuxer: 'aac',
          metadata: {
            'icy-name': 'Radiomast reference',
            'icy-title': 'Radiomast reference tone',
          },
          audioBitrate: 63800,
          audioParams: AudioParams(
            codecName: 'aac',
            format: Format.float32Planar,
            sampleRate: 48000,
            channelCount: 2,
          ),
          currentAudioTrack: MpvTrack(
            id: 1,
            type: 'audio',
            selected: true,
            codec: 'aac',
            codecProfile: 'HE-AACv2',
            sampleRate: 48000,
            channelCount: 2,
          ),
        ),
        network: const NetworkState(
          bufferDuration: Duration(milliseconds: 8200),
          demuxerViaNetwork: true,
          cacheSpeed: 16000,
          cacheBufferingState: 100,
        ),
        output: const OutputState(
          audioOutParams: AudioParams(
            format: Format.float32,
            sampleRate: 48000,
            hrChannels: 'stereo',
          ),
          audioOutputState: AudioOutputState.active,
          currentAo: 'pipewire',
        ),
      ),
    );
    await pumpBoard(
      tester,
      section: Section.stream,
      palette: Palette.dark,
      dock: false,
      given: player,
      pageFor: (s, _, _) => s != Section.stream
          ? null
          : LabBoard(
              actions: StreamActions(player: player, guard: unguarded),
              resolver: SignedUrlResolver(),
              recent: LabRecent(),
            ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final row = tester.getCenter(find.text('HE-AAC v1 64k Stereo (SBR)'));
    await mouse.addPointer(location: row);
    await mouse.moveTo(row);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('lab-desktop-dark');
    // The HTTP options open, a header with a space in its name.
    await tester.tap(find.text('HTTP options'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Add a header'));
    await tester.pump();
    await tester.enterText(find.byType(EditableText).at(1), 'X-Debug');
    await tester.pump(const Duration(milliseconds: 300));
    await shot('lab-http-desktop-dark');
    await tester.tap(find.text('Resolver'));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('lab-resolver-desktop-dark');
    await tester.tap(find.text('Live PCM'));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('lab-pcm-desktop-dark');
  });

  testWidgets('command palette dark, "loud"', (tester) async {
    final server = FakeServer(
      connected: true,
      host: 'http://jellyfin.home.lan:8096',
      info: const ServerInfo(serverName: 'home-server'),
      albums: const [
        ServerAlbum(
          id: 'ls',
          title: 'Loud Silence',
          artist: 'Halvorsen Trio',
          year: 2017,
          trackCount: 9,
        ),
      ],
      tracks: const [
        ServerTrack(
          id: 't1',
          title: 'Loudly, Softly',
          artist: 'Ines Calder',
          album: 'Quiet Rooms',
          duration: Duration(minutes: 3, seconds: 12),
        ),
      ],
      formats: const {
        'ls': ServerFormat(codec: 'flac', sampleRate: 96000, bitDepth: 24),
      },
    );
    await pumpBoard(
      tester,
      section: Section.nowPlaying,
      palette: Palette.dark,
      commands: (player) => loudnessCommands(
        player: player,
        guard: unguarded,
        normalizing: () => false,
        setNormalizing: (_) {},
        toggleMeters: () {},
      ),
      sources: (player) => [
        LibraryPaletteSource(
          servers: [server],
          playAlbum: (_, _) {},
          queueAlbum: (_, _) {},
          playTrack: (_, _) {},
          queueTrack: (_, _) {},
        ),
        SettingsPaletteSource(
          open: (_) {},
          valueOf: (id) => switch (id) {
            'normalizeTarget' => '−14 LUFS',
            'replayGainMode' => 'track',
            _ => null,
          },
        ),
        MpvPaletteSource(run: (_) {}),
      ],
    );
    await tester.tap(find.text('Search or run…'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField).last, 'loud');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('command-palette-dark');
    // Close it, so its listeners go before the tree.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  testWidgets('effects dark: the chain, Bass open', (tester) async {
    final shelf = stageResponse(const BassEffect(gain: 4.5, frequency: 120))!;
    Stream<PcmFrame> taps(AudioFilter f, int i, TapSide side) =>
        switch ((f, side)) {
          (AudioFilter.bass, TapSide.pre) => boardTap(
            level: (-9, -10),
            hold: (-4.1, -4.6),
          ),
          (AudioFilter.bass, TapSide.post) => boardTap(
            level: (-7.5, -8.2),
            hold: (-3.2, -3.6),
            eq: shelf,
          ),
          (AudioFilter.acompressor, TapSide.pre) => boardTap(
            level: (-7.5, -8.2),
            hold: (-3.2, -3.6),
          ),
          (AudioFilter.acompressor, TapSide.post) => boardTap(
            level: (-10.7, -11.4),
            hold: (-6.4, -6.8),
          ),
          (AudioFilter.treble, _) => boardTap(
            level: (-11, -12.2),
            hold: (-6.6, -7),
          ),
          _ => const Stream.empty(),
        };
    await pumpBoard(
      tester,
      section: Section.effects,
      palette: Palette.dark,
      dock: false,
      stages: const [
        BassEffect(gain: 4.5, frequency: 120, width: 0.71),
        AcompressorEffect(ratio: 4),
        CrossfeedEffect(enabled: false, strength: 0.2),
        Ebur128Effect(metadata: true),
        TrebleEffect(gain: -1.5, frequency: 8000),
      ],
      pageFor: (s, player, rack) => s != Section.effects
          ? null
          : RackEnvironment(
              taps: taps,
              pcm: boardTap(level: (-7.5, -8.2), hold: (-3.2, -3.6), eq: shelf),
              spectrum: const SpectrumSettings(),
              loudness: Stream.value(
                const Loudness(
                  momentary: -15.8,
                  shortTerm: -16.4,
                  integrated: -16.9,
                  range: 6.2,
                ),
              ),
              child: SignalChainView(
                rack: rack,
                chains: MemoryChainLibrary(
                  initial: {
                    'Night listening': const [
                      BassEffect(gain: 3, frequency: 120, width: 0.71),
                      AcompressorEffect(ratio: 4),
                      CrossfeedEffect(enabled: false, strength: 0.2),
                      Ebur128Effect(metadata: true),
                      TrebleEffect(gain: -1.5, frequency: 8000),
                    ],
                  },
                ),
                signal: BoardSignal(
                  ports: const RackPorts(
                    input: 'FLAC 96k/24',
                    inputDetail: '2 ch · float',
                    output: '→ volume → PipeWire 48k',
                    rate: 96000,
                  ),
                  target: -16,
                  scan: LoudnessScan(
                    state: LoudnessScanState.ready,
                    integrated: -11.2,
                    range: 7.4,
                    truePeak: math.pow(10, 0.4 / 20).toDouble(),
                  ),
                  onResetIntegrated: () {},
                ),
              ),
            ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // Warm lift, then the gain raised: the preset shows changed.
    await tester.tap(find.bySemanticsLabel(RegExp('^Stage preset')));
    await tester.pump(const Duration(seconds: 1));
    Navigator.of(tester.element(find.text('Warm lift').last)).pop(
      tester
          .widget<PopupMenuItem<Object?>>(
            find.ancestor(
              of: find.text('Warm lift').last,
              matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
            ),
          )
          .value,
    );
    await tester.pump(const Duration(seconds: 1));
    Future<void> type(String label, String text, {bool apply = true}) async {
      final value = find.byWidgetPredicate(
        (w) => w is EditableValue && w.label.split(',').first == label,
      );
      await tester.tap(value);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(value);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, text);
      if (apply) await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await type('Gain', '4.5');
    await type('Frequency', '150', apply: false);
    // The pointer between Compressor and Crossfeed: the insertion slot.
    final crossfeed = tester.getRect(
      find.ancestor(
        of: find.text('Crossfeed'),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.height == 52,
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final at = Offset(crossfeed.center.dx, crossfeed.top - 3);
    await mouse.addPointer(location: at);
    await mouse.moveTo(at);
    StatusNotesScope.read(
      tester.element(find.byType(SignalChainView)),
    )!.show('Moved Treble to 04', onUndo: () {});
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('effects-desktop-dark');
  });

  testWidgets('effects light: Compressor on B, Crossfeed removed, naming', (
    tester,
  ) async {
    final shelf = stageResponse(const BassEffect(gain: 4.5, frequency: 120))!;
    Stream<PcmFrame> taps(AudioFilter f, int i, TapSide side) =>
        switch ((f, side)) {
          (AudioFilter.bass, TapSide.pre) => boardTap(
            level: (-9, -10),
            hold: (-4.1, -4.6),
          ),
          (AudioFilter.bass, TapSide.post) => boardTap(
            level: (-8, -9),
            hold: (-3.9, -4.4),
            eq: shelf,
          ),
          (AudioFilter.acompressor, TapSide.pre) => boardTap(
            level: (-8, -9),
            hold: (-3.9, -4.4),
          ),
          (AudioFilter.acompressor, TapSide.post) => boardTap(
            level: (-8.2, -9.2),
            hold: (-5.6, -6.1),
          ),
          (AudioFilter.treble, _) => boardTap(
            level: (-9.5, -10.2),
            hold: (-5.6, -6.1),
          ),
          _ => const Stream.empty(),
        };
    const night = [
      BassEffect(gain: 4.5, frequency: 120, width: 0.71),
      AcompressorEffect(threshold: 0.125, ratio: 2),
      CrossfeedEffect(enabled: false, strength: 0.2),
      Ebur128Effect(metadata: true),
      TrebleEffect(gain: -1.5, frequency: 8000),
    ];
    await pumpBoard(
      tester,
      section: Section.effects,
      palette: Palette.light,
      dock: false,
      stages: night,
      pageFor: (s, player, rack) => s != Section.effects
          ? null
          : RackEnvironment(
              taps: taps,
              pcm: boardTap(level: (-7.5, -8.2), hold: (-3.2, -3.6)),
              spectrum: const SpectrumSettings(),
              loudness: Stream.value(
                const Loudness(
                  momentary: -15.8,
                  shortTerm: -16.4,
                  integrated: -16.9,
                  range: 6.2,
                ),
              ),
              child: SignalChainView(
                rack: rack,
                chains: MemoryChainLibrary(
                  initial: {
                    'Late jazz': const [BassEffect(gain: 2)],
                    'Podcast': const [AcompressorEffect(ratio: 3)],
                    'Flat': const [],
                    'Car': const [TrebleEffect(gain: 2)],
                    'Vinyl warmth': const [BassEffect(gain: 3)],
                    'Night listening': night,
                  },
                ),
                signal: BoardSignal(
                  ports: const RackPorts(
                    input: 'FLAC 96k/24',
                    inputDetail: '2 ch · float',
                    output: '→ volume → PipeWire 48k',
                    rate: 96000,
                  ),
                  target: -16,
                  scan: LoudnessScan(
                    state: LoudnessScanState.ready,
                    integrated: -11.2,
                    range: 7.4,
                    truePeak: math.pow(10, 0.4 / 20).toDouble(),
                  ),
                  onResetIntegrated: () {},
                ),
              ),
            ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Compressor'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.bySemanticsLabel('Compare: setting B'));
    await tester.pump(const Duration(milliseconds: 300));
    Future<void> pick(Future<void> Function() open, String item) async {
      await open();
      await tester.pump(const Duration(seconds: 1));
      Navigator.of(tester.element(find.text(item).last)).pop(
        tester
            .widget<PopupMenuItem<Object?>>(
              find.ancestor(
                of: find.text(item).last,
                matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
              ),
            )
            .value,
      );
      await tester.pump(const Duration(seconds: 1));
    }

    await pick(
      () => tester.tap(find.bySemanticsLabel(RegExp('^Stage preset'))),
      'Gentle glue',
    );
    Future<void> type(String label, String text) async {
      final value = find.byWidgetPredicate(
        (w) => w is EditableValue && w.label.split(',').first == label,
      );
      await tester.tap(value);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(value);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await type('Ratio', '4');
    await type('Makeup', '3');
    await pick(() async {
      final g = await tester.startGesture(
        tester.getCenter(find.text('Crossfeed')),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await g.up();
    }, 'Remove');
    await tester.tap(find.bySemanticsLabel('Save as a new chain'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byType(TextField).last,
      'Night listening · sofa',
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('effects-desktop-light');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('effects dark: the stage browser at 02, "comp"', (tester) async {
    recentStages.value = const ['bass', 'alimiter', 'firequalizer', 'haas'];
    addTearDown(() => recentStages.value = const []);
    Stream<PcmFrame> taps(AudioFilter f, int i, TapSide side) =>
        switch ((f, side)) {
          (AudioFilter.bass, TapSide.pre) => boardTap(
            level: (-9, -10),
            hold: (-4.1, -4.6),
          ),
          (AudioFilter.bass, _) => boardTap(
            level: (-7.5, -8.2),
            hold: (-3.2, -3.6),
          ),
          _ => const Stream.empty(),
        };
    await pumpBoard(
      tester,
      section: Section.effects,
      palette: Palette.dark,
      dock: false,
      stages: const [
        BassEffect(gain: 4.5, frequency: 120, width: 0.71),
        CrossfeedEffect(enabled: false, strength: 0.2),
        Ebur128Effect(metadata: true),
        TrebleEffect(gain: -1.5, frequency: 8000),
      ],
      pageFor: (s, player, rack) => s != Section.effects
          ? null
          : RackEnvironment(
              taps: taps,
              pcm: boardTap(level: (-7.5, -8.2), hold: (-3.2, -3.6)),
              spectrum: const SpectrumSettings(),
              loudness: Stream.value(
                const Loudness(
                  momentary: -15.8,
                  shortTerm: -16.4,
                  integrated: -16.9,
                  range: 6.2,
                ),
              ),
              child: SignalChainView(
                rack: rack,
                chains: MemoryChainLibrary(
                  initial: {
                    'Night listening': const [
                      BassEffect(gain: 3, frequency: 120, width: 0.71),
                    ],
                  },
                ),
                signal: const BoardSignal(
                  ports: RackPorts(
                    input: 'FLAC 96k/24',
                    inputDetail: '2 ch · float',
                    output: '→ volume → PipeWire 48k',
                    rate: 96000,
                  ),
                  target: -16,
                ),
              ),
            ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final bass = tester.getRect(
      find.ancestor(
        of: find.text('Bass'),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.height == 52,
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(bass.center.dx, bass.bottom + 3));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Insert a stage here'));
    await tester.pump(const Duration(milliseconds: 300));
    await mouse.moveTo(Offset.zero);
    await tester.enterText(find.byType(TextField).last, 'comp');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('effects-add-stage-dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 9));
  });

  Future<void> engineScene(WidgetTester tester, {bool phone = false}) async {
    final base = boardPlayer();
    final st = base.state;
    final pos = st.playback.position;
    final player = PlaybackFake(
      st.copyWith(
        settings: st.settings.copyWith(
          replayGain: const ReplayGainSettings(),
          audioBuffer: const Duration(milliseconds: 42),
          cache: const CacheSettings(secs: Duration(seconds: 120)),
          demuxer: const DemuxerSettings(
            maxBytes: 64 << 20,
            readahead: Duration(seconds: 10),
          ),
          prefetchPlaylist: true,
          audioEffects: const [
            BassEffect(gain: 4.5, frequency: 120, width: 0.71),
            AcompressorEffect(ratio: 4),
            CrossfeedEffect(enabled: false, strength: 0.2),
            TrebleEffect(gain: -1.5, frequency: 8000),
          ],
        ),
        file: st.file.copyWith(
          fileSize: 41200000,
          audioBitrate: 2900000.0,
          audioParams: const AudioParams(
            codec: 'flac',
            format: Format.s32,
            sampleRate: 96000,
            channelCount: 2,
            hrChannels: 'stereo',
          ),
        ),
        output: st.output.copyWith(
          audioOutParams: const AudioParams(
            format: Format.s32,
            sampleRate: 48000,
            channelCount: 2,
            hrChannels: 'stereo',
          ),
          audioDevice: const Device(
            name: 'pipewire',
            description: 'Built-in Analog Stereo',
          ),
        ),
        network: NetworkState(
          bufferDuration: const Duration(milliseconds: 12400),
          cacheSpeed: 2.4e6,
          demuxerCacheState: DemuxerCacheState(
            seekableRanges: [
              CacheRange(
                pos - const Duration(seconds: 64),
                const Duration(minutes: 3, seconds: 12, milliseconds: 400),
              ),
            ],
            rawInputRate: 2.4e6,
          ),
        ),
        versions: const LibraryVersions(
          mpvVersion: 'mpv 0.41.0',
          ffmpegVersion: 'n7.1.1',
        ),
      ),
    );
    player
      ..playbackState = MpvPlaybackState.playing
      ..prefetchState = PrefetchState.ready
      ..waveform = base.waveform
      ..loudnessScan = LoudnessScan(
        state: LoudnessScanState.ready,
        integrated: -11.2,
        range: 7.4,
        truePeak: math.pow(10, 0.4 / 20).toDouble(),
        samplePeak: math.pow(10, -0.1 / 20).toDouble(),
      );
    var ticks = 0;
    final session = EngineSession(
      player,
      clock: () => ClockStopwatch(() => tester.binding.clock.now()),
      cpu: () => (used: Duration(milliseconds: (ticks += 31) * 16), cores: 16),
    );
    final rnd = math.Random(7);
    session.debugSeed(
      age: const Duration(hours: 2, minutes: 14),
      cores: 16,
      stalls: 1,
      stalledFor: 1.6,
      tracksPlayed: 23,
      changes: (now) => [now - 104],
      marks: (now) => [
        (t: now - 130, state: PrefetchState.ready),
        (t: now - 104, state: PrefetchState.idle),
        (t: now - 44, state: PrefetchState.loading),
        (t: now - 31, state: PrefetchState.ready),
      ],
      samples: (now) => [
        for (var t = -120.0; t <= 0; t += 0.5)
          (
            t: now + t,
            ahead: t < -96
                ? 11.5 + rnd.nextDouble() * 0.8 - 0.4
                : t < -92
                ? math.max(0.2, 11.5 - (t + 96) * 3.2)
                : t < -88
                ? 0.3 + (t + 92) * 0.4
                : t < -60
                ? math.min(12.8, 1.9 + (t + 88) * 0.42)
                : 12.4 + rnd.nextDouble() * 0.9 - 0.5,
            paused: t >= -93 && t < -89,
            speed:
                (t >= -93 && t < -70
                    ? 5.2 + rnd.nextDouble() - 0.5
                    : t >= -44 && t < -31
                    ? 3.8 + rnd.nextDouble() - 0.5
                    : rnd.nextBool()
                    ? 0.4 + rnd.nextDouble() * 0.5
                    : 0.15) *
                1e6,
            cpu: 2.6 + rnd.nextDouble() * 1.4 - 0.5,
          ),
      ],
    );
    await pumpBoard(
      tester,
      section: Section.engine,
      palette: Palette.dark,
      dock: false,
      size: phone ? const Size(412, 915) : null,
      padding: phone
          ? const EdgeInsets.only(top: 32, bottom: 12)
          : EdgeInsets.zero,
      input: phone ? InputMode.touch : InputMode.pointer,
      given: player,
      pageFor: (s, p, rack) => s != Section.engine
          ? null
          : EngineBoard(
              player: p,
              session: session,
              onSetting: (_) {},
              onLink: (_) {},
            ),
    );
    StatusNotesScope.read(
      tester.element(find.byType(EngineBoard)),
    )!.show('Diagnostics copied: Markdown, 3.2 KB');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (phone) {
      await shot('phone-engine-dark');
      final page = find
          .descendant(
            of: find.byType(EngineBoard),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(page, const Offset(0, -560));
      await tester.pump(const Duration(milliseconds: 400));
      await shot('phone-engine-dark-b');
      await tester.drag(page, const Offset(0, -2000));
      await tester.pump(const Duration(milliseconds: 400));
      await shot('phone-engine-dark-c');
    } else {
      await shot('engine-desktop-dark');
    }
    await tester.pump(const Duration(seconds: 9));
    session.dispose();
  }

  testWidgets(
    'engine dark: figures, signal path, buffers',
    (tester) => engineScene(tester),
  );

  testWidgets(
    'phone engine dark: the same in a column',
    (tester) => engineScene(tester, phone: true),
  );

  testWidgets('settings dark: Network, a field dirty, the HLS menu', (
    tester,
  ) async {
    final h = await SettingsHarness.create(live: true);
    h.settings
      ..recordForceSeekable(true)
      ..recordDemuxerCacheDir('/home/user/.cache/mpv-studio')
      ..recordThemeMode(ThemeMode.system);
    await h.player.setPrefetchPlaylist(true);
    await h.player.setAudioBuffer(const Duration(milliseconds: 250));
    await pumpBoard(
      tester,
      section: Section.settings,
      palette: Palette.dark,
      dock: false,
      pageFor: (s, player, rack) =>
          s != Section.settings ? null : h.wrap(const SettingsPage()),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Network')).first);
    await tester.pump(const Duration(milliseconds: 400));
    // The timeout changed: the note says so, with its undo.
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(BoardTextField),
            matching: find.byType(TextField),
          )
          .at(1),
      'http://10.0.0.2:3128',
    );
    await tester.pump(const Duration(milliseconds: 200));
    final timeout = tester.getRect(
      find.ancestor(
        of: find.text('Network timeout'),
        matching: find.byType(BoardSettingRow),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(timeout.left + 200, timeout.center.dy));
    await tester.pump(const Duration(milliseconds: 200));
    // The HLS menu is on the Streaming page: a section is a page of its
    // own.
    await tester.tap(find.text('Streaming').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byWidgetPredicate((w) => w is BoardDropdown));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('settings-desktop-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  for (final group in SettingsGroupId.values) {
    testWidgets('settings pages dark: ${group.title}', (tester) async {
      final h = await SettingsHarness.create(live: true);
      await pumpBoard(
        tester,
        section: Section.settings,
        palette: Palette.dark,
        dock: false,
        pageFor: (s, player, rack) =>
            s != Section.settings ? null : h.wrap(const SettingsPage()),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^${group.title}')).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot('settings-group-${group.name}');
      await tester.pump(const Duration(seconds: 9));
    });
  }

  testWidgets('settings light: Advanced, the options checked, reset armed', (
    tester,
  ) async {
    // The two options the player started with: what the editor adds
    // is not applied yet.
    final h = await SettingsHarness.create(
      live: true,
      stored: {
        'rawOptions': [
          ['audio-pitch-correction', 'yes'],
          ['demuxer-max-bytes', '256MiB'],
        ],
      },
    );
    h.settings.recordThemeMode(ThemeMode.system);
    await h.player.setPrefetchPlaylist(true);
    await h.player.setAudioBuffer(const Duration(milliseconds: 300));
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await h.player.setHlsBitrate(HlsBitrate.min);
    await pumpBoard(
      tester,
      section: Section.settings,
      palette: Palette.light,
      dock: false,
      pageFor: (s, player, rack) =>
          s != Section.settings ? null : h.wrap(const SettingsPage()),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(
      find.byType(EditableText).last,
      '# Applied on every launch, before the queue opens\n'
      'audio-pitch-correction=yes\n'
      'demuxer-max-bytes=256MiB\n'
      'volume-max 150\n'
      'audio-buffer=0.25\n'
      'replaygain-clip=maybe\n',
    );
    await tester.pump(const Duration(milliseconds: 300));
    // Armed, three seconds of six gone, the caret still on line 7.
    await tester.tap(find.bySemanticsLabel('Reset'));
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await shot('settings-desktop-light');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('settings light: the licenses inside the panel', (tester) async {
    addTearDown(LicenseRegistry.reset);
    LicenseRegistry.reset();
    const lgpl =
        'GNU LESSER GENERAL PUBLIC LICENSE\nVersion 2.1, February 1999\n\n'
        'Copyright (C) 1991, 1999 Free Software Foundation, Inc.\n'
        '51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA\n'
        'Everyone is permitted to copy and distribute verbatim copies of '
        'this license document, but changing it is not allowed.\n\n'
        '[This is the first released version of the Lesser GPL. It also '
        'counts as the successor of the GNU Library Public License, '
        'version 2, hence the version number 2.1.]';
    const bsd =
        'Redistribution and use in source and binary forms, with or without '
        'modification, are permitted provided that the following conditions '
        'are met: ... Neither the name of the copyright holder nor the '
        'names of its contributors may be used to endorse or promote '
        'products derived from this software without specific prior '
        'written permission.';
    const mit =
        'Permission is hereby granted, free of charge, to any person '
        'obtaining a copy of this software...';
    LicenseRegistry.addLicense(
      () => Stream.fromIterable([
        const LicenseEntryWithLineBreaks([
          'mpv',
        ], 'mpv: LGPL-2.1-or-later\n\n$lgpl'),
        const LicenseEntryWithLineBreaks(
          ['FFmpeg'],
          'This build of FFmpeg is licensed under the GNU Lesser General '
          'Public License, version 2.1 or later. It is configured without '
          'GPL or nonfree components; the configure line is in Engine › '
          'Versions.\n\n$lgpl',
        ),
        const LicenseEntryWithLineBreaks(['libsmb2'], lgpl),
        const LicenseEntryWithLineBreaks([
          'OpenSSL',
        ], 'Apache License\nVersion 2.0, January 2004'),
        const LicenseEntryWithLineBreaks(
          ['zlib'],
          "This software is provided 'as-is', without any express or "
          'implied warranty.',
        ),
        const LicenseEntryWithLineBreaks(['PipeWire'], mit),
        for (final p in boardDartPackages)
          LicenseEntryWithLineBreaks([p], p == 'desktop_drop' ? mit : bsd),
      ]),
    );
    final h = await SettingsHarness.create(
      live: true,
      stored: {
        'rawOptions': [
          ['demuxer-max-bytes', '256MiB'],
        ],
      },
      initial: const PlayerState(
        versions: LibraryVersions(
          mpvVersion: 'mpv 0.42.0',
          ffmpegVersion: 'n8.0',
        ),
      ),
    );
    h.settings.recordThemeMode(ThemeMode.system);
    await h.player.setAudioBuffer(const Duration(milliseconds: 300));
    await h.player.setPrefetchPlaylist(true);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await h.player.setHlsBitrate(HlsBitrate.min);
    await pumpBoard(
      tester,
      section: Section.settings,
      palette: Palette.light,
      dock: false,
      pageFor: (s, player, rack) =>
          s != Section.settings ? null : h.wrap(const SettingsPage()),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('View'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('View'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('settings-desktop-light-licenses');
  });

  /// A phone of the boards: 412 × 915, the system's status bar 32 high
  /// and its gesture bar 12.
  Future<SettingsHarness> pumpSettingsPhone(
    WidgetTester tester, {
    bool restart = true,
  }) async {
    final h = await SettingsHarness.create(live: true);
    h.settings.recordThemeMode(ThemeMode.system);
    // Board A waits for a restart; B and C do not.
    if (restart) {
      h.settings
        ..recordForceSeekable(true)
        ..recordDemuxerCacheDir('/home/user/.cache/mpv-studio');
    }
    await h.player.setAudioBuffer(const Duration(milliseconds: 300));
    await h.player.setPrefetchPlaylist(true);
    await h.player.setNetworkTimeout(const Duration(seconds: 30));
    await pumpBoard(
      tester,
      section: Section.settings,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      pageFor: (s, player, rack) =>
          s != Section.settings ? null : h.wrap(const SettingsPage()),
    );
    return h;
  }

  testWidgets('settings phone A: the groups', (tester) async {
    await pumpSettingsPhone(tester);
    await shot('settings-phone-dark-a');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('settings phone B: Network, the HLS variant open', (
    tester,
  ) async {
    await pumpSettingsPhone(tester, restart: false);
    await tester.tap(find.bySemanticsLabel(RegExp('^Network')).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('HLS variant'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('settings-phone-dark-b');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('settings phone C: the search, the output buffer open', (
    tester,
  ) async {
    await pumpSettingsPhone(tester, restart: false);
    await tester.tap(find.bySemanticsLabel(RegExp('^Search')).first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(EditableText).first, 'buffer');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('Audio queued at the device'));
    await tester.pump(const Duration(milliseconds: 100));
    // The caret back in the search, at its end.
    await tester.showKeyboard(find.byType(EditableText).first);
    tester
        .widget<EditableText>(find.byType(EditableText).first)
        .controller
        .selection = const TextSelection.collapsed(
      offset: 6,
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('settings-phone-dark-c');
    await tester.pump(const Duration(seconds: 9));
  });

  /// The Console board's player: what mpv answers about the audio
  /// properties the board completes and explains.
  PlaybackFake consolePlayer() {
    final p = boardPlayer();
    p.rawProperties.addAll({
      'property-list':
          'volume,audio-params,audio-samplerate,audio-spdif,'
          'audio-stream-silence,audio-swresample-o,audio-device,'
          'audio-buffer,time-pos,demuxer-cache-duration,'
          'cache-buffering-state',
      'options':
          'volume,audio-samplerate,audio-spdif,audio-stream-silence,'
          'audio-swresample-o,audio-device,audio-buffer',
      'audio-params':
          '{"format":"floatp","samplerate":44100,"channels":"stereo",'
          '"channel-count":2}',
      'audio-samplerate': '0',
      'audio-spdif': '',
      'audio-stream-silence': 'no',
      'audio-swresample-o': '',
      'audio-out-params/samplerate': '48000',
      'option-info/audio-samplerate/type': 'Integer',
      'option-info/audio-samplerate/min': '0',
      'option-info/audio-samplerate/max': '768000',
      'option-info/audio-spdif/type': 'String list',
      'option-info/audio-stream-silence/type': 'Flag',
      'option-info/audio-swresample-o/type': 'Key/value list',
    });
    return p;
  }

  DateTime boardTime(String hms) {
    final [h, m, s] = hms.split(':');
    final [sec, ms] = s.split('.');
    return DateTime(
      2026,
      11,
      30,
      int.parse(h),
      int.parse(m),
      int.parse(sec),
      int.parse(ms),
    );
  }

  testWidgets('console dark: Info, a regex, set audio-s completing', (
    tester,
  ) async {
    final player = consolePlayer();
    final log = ConsoleLog();
    addTearDown(log.dispose);
    void addLog(Iterable<(String, LogLevel, String, String)> lines) {
      for (final (t, level, module, text) in lines) {
        log.add(
          MpvLogEntry(prefix: module, level: level, text: text),
          at: boardTime(t),
        );
      }
    }

    // The commands at the board's times, their answers a millisecond on.
    var now = boardTime('16:42:12.005');
    DateTime clock() {
      final t = now;
      now = now.add(const Duration(milliseconds: 1));
      return t;
    }

    addLog(consoleBoardLog.take(17));
    await pumpBoard(
      tester,
      section: Section.console,
      palette: Palette.dark,
      dock: false,
      given: player,
      pageFor: (s, p, rack) => s != Section.console
          ? null
          : ConsoleView(player: p, log: log, clock: clock),
    );
    final field = find.byType(EditableText).last;
    for (final (_, line, at, _) in consoleBoardCommands) {
      now = boardTime(at);
      await tester.enterText(field, line);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump(const Duration(milliseconds: 100));
    }
    addLog(consoleBoardLog.skip(17));
    await tester.pump(const Duration(milliseconds: 100));
    // The search: a regex over the audio outputs.
    await tester.tap(find.bySemanticsLabel('Regular expression'));
    await tester.enterText(
      find.byType(EditableText).first,
      'ao/(pipewire|alsa)',
    );
    // Desktop fields select what they get on focus: the caret at the end.
    void caretAtEnd(Finder f) {
      final c = tester.widget<EditableText>(f).controller;
      c.selection = TextSelection.collapsed(offset: c.text.length);
    }

    caretAtEnd(find.byType(EditableText).first);
    await tester.pump(const Duration(milliseconds: 100));
    // The cache warning selected.
    await tester.tap(
      find.text('Cache is not responding - slow/stuck network connection?'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    caretAtEnd(find.byType(EditableText).first);
    StatusNotesScope.read(
      tester.element(find.byType(ConsoleView)),
    )!.show('Log copied, 25 lines');
    // set audio-s, the completion open on it.
    await tester.showKeyboard(field);
    await tester.enterText(field, 'set audio-s');
    caretAtEnd(field);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('console-desktop-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('console dark: History and Watches', (tester) async {
    final player = consolePlayer();
    player.rawProperties.addAll({
      'time-pos': '123.480000',
      'demuxer-cache-duration': '12.400000',
      'demuxer-readahead-secs': '20.000000',
      'cache-buffering-state': '100',
      'volume': '70.000000',
    });
    final log = ConsoleLog();
    addTearDown(log.dispose);
    var now = boardTime('16:38:02.000');
    DateTime clock() {
      final t = now;
      now = now.add(const Duration(milliseconds: 1));
      return t;
    }

    await pumpBoard(
      tester,
      section: Section.console,
      palette: Palette.dark,
      dock: false,
      given: player,
      pageFor: (s, p, rack) => s != Section.console
          ? null
          : ConsoleView(player: p, log: log, clock: clock),
    );
    final field = find.byType(EditableText).last;
    for (final (at, line) in const [
      (
        '16:38:02.000',
        'loadfile "smb://nas.local/music/Halvorsen Trio/04 Wintering.flac" '
            'append+play',
      ),
      ('16:40:51.000', 'af add lavfi=[aecho]'),
      ('16:42:12.005', 'set volume 70'),
      ('16:42:13.140', 'get audio-params'),
    ]) {
      now = boardTime(at);
      await tester.enterText(field, line);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.bySemanticsLabel(RegExp('^History')));
    await tester.pump(const Duration(milliseconds: 100));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('get audio-params').last));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Pin'));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.moveTo(tester.getCenter(find.text('get audio-params').last));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('console-desktop-dark-history');

    await mouse.moveTo(Offset.zero);
    await tester.tap(find.bySemanticsLabel(RegExp('^Watches')));
    player.rawProperties['audio-params'] =
        '{"format":"floatp","samplerate":44100,"channel-count":2}';
    await tester.pump(const Duration(milliseconds: 300));
    player.rawProperties['audio-params'] =
        '{"format":"float","samplerate":48000,"channel-count":2}';
    await tester.pump(const Duration(milliseconds: 300));
    await shot('console-desktop-dark-watches');
    await tester.tap(find.bySemanticsLabel(RegExp('^Reference')));
    await tester.pump(const Duration(seconds: 9));
  });

  /// The first run: nothing queued, the engine ready on PipeWire.
  PlaybackFake emptyPlayer() => PlaybackFake(
    const PlayerState(
      settings: PlayerSettings(volume: 79.4, volumeMax: 130),
      output: OutputState(
        audioOutParams: AudioParams(
          format: Format.float32,
          sampleRate: 48000,
          channelCount: 2,
          hrChannels: 'stereo',
        ),
        audioOutputState: AudioOutputState.closed,
        currentAo: 'pipewire',
      ),
      versions: LibraryVersions(mpvVersion: 'mpv 0.42.0'),
    ),
  );

  testWidgets('first run dark: the welcome in Now Playing', (tester) async {
    await pumpBoard(
      tester,
      section: Section.nowPlaying,
      palette: Palette.dark,
      dock: false,
      given: emptyPlayer(),
      stages: const [],
      errors: 0,
      firstRun: true,
    );
    await shot('onboarding-desktop-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  /// The board's phone: Shuffle on, no repeat and no A-B, at 1.25×.
  PlaybackFake phonePlayer() => boardPlayer()
    ..emit(
      (s) => PlayerState(
        playback: PlaybackState(
          playlist: s.playback.playlist,
          duration: s.playback.duration,
          position: s.playback.position,
          seekable: true,
          playWhenReady: true,
          playing: true,
          currentChapter: 1,
          shuffle: true,
        ),
        settings: s.settings.copyWith(rate: 1.25),
        file: s.file,
        output: s.output,
      ),
    );

  testWidgets('phone now playing dark: speed open', (tester) async {
    await pumpBoard(
      tester,
      section: Section.nowPlaying,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      given: phonePlayer(),
    );
    await tester.tap(find.bySemanticsLabel('Speed and pitch'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('phone-now-playing-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('phone frame dark: the mini player and the tabs', (tester) async {
    await pumpBoard(
      tester,
      section: Section.stream,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
    );
    await shot('phone-frame-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  for (final (name, size) in const [
    ('phone', Size(412, 915)),
    ('tablet', Size(800, 1280)),
    ('tablet-wide', Size(1180, 820)),
  ]) {
    testWidgets('$name library dark: albums', (tester) async {
      final (jellyfin, plex) = boardLibrary();
      final player = phonePlayer();
      await pumpBoard(
        tester,
        section: Section.stream,
        palette: Palette.dark,
        dock: false,
        size: size,
        padding: const EdgeInsets.only(top: 32, bottom: 12),
        input: InputMode.touch,
        given: player,
        pageFor: (s, _, _) => s != Section.stream
            ? null
            : StreamView(
                actions: StreamActions(player: player, guard: unguarded),
                jellyfin: jellyfin,
                plex: plex,
                favorites: FavoritesController(const {}),
                resolver: SignedUrlResolver.shared,
                samba: const SizedBox(),
                initialTab: StreamTab.jellyfin,
              ),
        memory: const {
          'librarySource': 'jellyfin',
          'libraryView.jellyfin': 'albums',
        },
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await shot('$name-library-dark');
      await tester.pump(const Duration(seconds: 9));
    });
  }

  testWidgets('phone first run dark: the welcome in the Library', (
    tester,
  ) async {
    await pumpBoard(
      tester,
      section: Section.stream,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      given: emptyPlayer(),
      stages: const [],
      errors: 0,
      firstRun: true,
      pageFor: (s, player, _) => s != Section.stream
          ? null
          : PhoneWelcomeGate(
              firstRun: true,
              actions: OnboardingActions(player: player, guard: unguarded),
              child: const SizedBox(),
            ),
    );
    await shot('phone-first-run-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('phone track info dark', (tester) async {
    await pumpBoard(
      tester,
      section: Section.nowPlaying,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      given: phonePlayer(),
    );
    await tester.tap(find.byTooltip('More actions').first);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Track info').last);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('phone-track-info-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('phone more dark', (tester) async {
    await pumpBoard(
      tester,
      section: Section.stream,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      given: phonePlayer(),
      themeHost: true,
    );
    await tester.tap(find.text('More'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('phone-more-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  /// The phone's Effects as the board's: Bass, Compressor, Crossfeed
  /// off, the meter tap and Treble, playing.
  Future<void> phoneEffects(WidgetTester tester) async {
    final shelf = stageResponse(const BassEffect(gain: 4.5, frequency: 120))!;
    Stream<PcmFrame> taps(AudioFilter f, int i, TapSide side) =>
        switch ((f, side)) {
          (AudioFilter.bass, TapSide.pre) => boardTap(
            level: (-9, -10),
            hold: (-4.1, -4.6),
          ),
          (AudioFilter.bass, TapSide.post) => boardTap(
            level: (-7.5, -8.2),
            hold: (-3.2, -3.6),
            eq: shelf,
          ),
          (AudioFilter.acompressor, TapSide.pre) => boardTap(
            level: (-7.5, -8.2),
            hold: (-3.2, -3.6),
          ),
          (AudioFilter.acompressor, TapSide.post) => boardTap(
            level: (-10.7, -11.4),
            hold: (-6.4, -6.8),
          ),
          (AudioFilter.treble, _) => boardTap(
            level: (-11, -12.2),
            hold: (-6.6, -7),
          ),
          _ => const Stream.empty(),
        };
    await pumpBoard(
      tester,
      section: Section.effects,
      palette: Palette.dark,
      dock: false,
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      input: InputMode.touch,
      given: phonePlayer(),
      stages: const [
        BassEffect(gain: 4.5, frequency: 120, width: 0.71),
        AcompressorEffect(ratio: 4),
        CrossfeedEffect(enabled: false, strength: 0.2),
        Ebur128Effect(metadata: true),
        TrebleEffect(gain: -1.5, frequency: 8000),
      ],
      pageFor: (s, player, rack) => s != Section.effects
          ? null
          : RackEnvironment(
              taps: taps,
              pcm: boardTap(level: (-7.5, -8.2), hold: (-3.2, -3.6), eq: shelf),
              spectrum: const SpectrumSettings(),
              loudness: Stream.value(
                const Loudness(
                  momentary: -15.8,
                  shortTerm: -16.4,
                  integrated: -16.9,
                  range: 6.2,
                ),
              ),
              child: SignalChainView(
                rack: rack,
                chains: MemoryChainLibrary(
                  initial: {
                    'Night listening': const [
                      BassEffect(gain: 3, frequency: 120, width: 0.71),
                    ],
                  },
                ),
                signal: const BoardSignal(
                  ports: RackPorts(
                    input: 'FLAC 96k/24',
                    inputDetail: '2 ch',
                    output: '→ volume → AAudio 48k',
                    rate: 96000,
                  ),
                  target: -16,
                ),
              ),
            ),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('phone effects dark: the rack, adding "sub"', (tester) async {
    await phoneEffects(tester);
    await tester.tap(find.bySemanticsLabel('Add stage'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).last, 'sub');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await shot('phone-effects-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('phone effects dark: Compressor, Makeup typed', (tester) async {
    await phoneEffects(tester);
    await tester.tap(find.text('Compressor'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Makeup being typed, not yet applied.
    final makeup = find.byWidgetPredicate(
      (w) => w is EditableValue && w.label.startsWith('Makeup'),
    );
    await tester.tap(makeup);
    await tester.pump(const Duration(milliseconds: 300));
    if (find.byType(TextField).evaluate().isEmpty) {
      await tester.tap(makeup);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.enterText(find.byType(TextField).last, '4.5');
    await tester.pump(const Duration(milliseconds: 300));
    await shot('phone-effects-inspector-dark');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('now playing light, panel on Info', (tester) async {
    await pumpBoard(
      tester,
      section: Section.nowPlaying,
      palette: Palette.light,
      dockTab: 'info',
    );
    await shot('now-playing-desktop-light');
  });
}

/// The board's envelope as a waveform of [duration], one bin a bar.
WaveformData boardWaveform(Duration duration) {
  final n = boardEnvelope.length;
  return WaveformData(
    duration: duration,
    min: Float32List.fromList([for (final e in boardEnvelope) -e]),
    max: Float32List.fromList(boardEnvelope),
    filled: Uint8List.fromList(List.filled(n, 1)),
  );
}

/// The board's spectrum as bands of the default count, on the scene's
/// 0 to −72 dB range.
FftFrame boardSpectrum() {
  const spec = SpectrumSettings(minDb: -72, maxDb: 0, bandCount: 160);
  final n = spec.bandCount;
  final bands = Float32List(n);
  final last = boardSpectrumDb.length - 1;
  for (var i = 0; i < n; i++) {
    // The band's centre, as a share of the log axis from 20 Hz to 20 kHz.
    final t = (i + 0.5) / n * last;
    final k = t.floor().clamp(0, last - 1);
    final db =
        boardSpectrumDb[k] +
        (boardSpectrumDb[k + 1] - boardSpectrumDb[k]) * (t - k);
    bands[i] = ((db - spec.minDb) / (spec.maxDb - spec.minDb))
        .clamp(0.0, 1.0)
        .toDouble();
  }
  return FftFrame(
    bins: Float32List(0),
    bands: bands,
    timestamp: Duration.zero,
    sampleRate: 96000,
    bandLowHz: 20,
    bandHighHz: 20000,
  );
}

/// A stereo frame peaking at [leftDb] and [rightDb] dBFS.
PcmFrame stereoFrame(double leftDb, double rightDb) {
  final l = math.pow(10, leftDb / 20).toDouble();
  final r = math.pow(10, rightDb / 20).toDouble();
  final samples = Float32List(512);
  for (var i = 0; i < 256; i++) {
    final s = math.sin(i / 256 * 2 * math.pi * 4);
    samples[2 * i] = l * s;
    samples[2 * i + 1] = r * s;
  }
  return PcmFrame(
    samples: samples,
    timestamp: Duration.zero,
    sampleRate: 96000,
    channels: 2,
  );
}

/// The Dart packages of the app's lock file, for the licenses scene.
const boardDartPackages = [
  'archive',
  'args',
  'async',
  'boolean_selector',
  'characters',
  'checked_yaml',
  'cli_util',
  'clock',
  'collection',
  'cross_file',
  'crypto',
  'cryptography',
  'dart_jellyfin',
  'dart_plex',
  'dart_smb2',
  'dbus',
  'desktop_drop',
  'device_info_plus',
  'fake_async',
  'ffi',
  'fftea',
  'file',
  'file_selector',
  'fixnum',
  'flutter',
  'flutter_secure_storage',
  'flutter_staggered_grid_view',
  'go_router',
  'http',
  'http_parser',
  'image',
  'infinite_scroll_pagination',
  'intl',
  'json_annotation',
  'logging',
  'material_color_utilities',
  'meta',
  'mpv_audio_kit',
  'path',
  'path_provider',
  'petitparser',
  'platform',
  'plugin_platform_interface',
  'shared_preferences',
  'sliver_tools',
  'source_span',
  'string_scanner',
  'typed_data',
  'universal_platform',
  'uuid',
  'vector_math',
  'web',
  'win32',
  'xdg_directories',
  'xml',
  'yaml',
];

/// The board's two servers: Jellyfin signed in with its albums, Plex
/// waiting for a sign in.
(FakeServer, FakeServer) boardLibrary() {
  const rows = [
    ('Field Lines', 'Tessellate', 2024, 'flac', 48000, 24, 0),
    ('Portrait in Jazz', 'Halvorsen Trio', 2019, 'flac', 96000, 24, 0),
    ('Night Ferry', 'Juniper Avenue', 2022, 'flac', 44100, 16, 0),
    ('Nordlys', 'Aurora Lind', 2021, 'flac', 44100, 16, 0),
    ('Quiet Rooms', 'Ines Calder', 2018, 'alac', 44100, 24, 0),
    ('Glass Harbour', 'Mara Okafor', 2023, 'flac', 96000, 24, 0),
    ('Salt & Cedar', 'The Lowland Choir', 2020, 'flac', 192000, 24, 0),
    ('Weather Systems', 'Orla Brennan', 2025, 'flac', 44100, 16, 0),
    ('Tidal Clocks', 'Juniper Avenue', 2016, 'mp3', 0, 0, 320),
    ('Mountains, Slowly', 'Kasper Moe', 2024, 'flac', 48000, 24, 0),
    ('Blue Hour Sessions', 'Halvorsen Trio', 2015, 'flac', 44100, 16, 0),
    ('Lumen', 'Tessellate', 2021, 'flac', 48000, 24, 0),
    ('Kitchen Radio', 'Ines Calder', 2014, 'aac', 0, 0, 256),
    ('Long Exposure', 'Mara Okafor', 2020, 'flac', 44100, 16, 0),
    ('Fjordlight', 'Aurora Lind', 2019, 'flac', 96000, 24, 0),
  ];
  final jellyfin = FakeServer(
    connected: true,
    host: 'http://jellyfin.home.lan:8096',
    albums: [
      for (final (i, r) in rows.indexed)
        ServerAlbum(id: 'al$i', title: r.$1, artist: r.$2, year: r.$3),
    ],
    formats: {
      for (final (i, r) in rows.indexed)
        'al$i': ServerFormat(
          codec: r.$4,
          sampleRate: r.$5 == 0 ? null : r.$5,
          bitDepth: r.$6 == 0 ? null : r.$6,
          bitrateKbps: r.$7 == 0 ? null : r.$7,
        ),
    },
    counts: const LibraryCounts(
      songs: 2418,
      albums: 412,
      artists: 186,
      playlists: 23,
      favourites: 57,
    ),
    info: const ServerInfo(
      serverName: 'home-server',
      version: '10.11.2',
      user: 'marta',
      library: 'Music',
      tracks: 2418,
    ),
  );
  final plex = FakeServer(
    kind: ServerKind.plex,
    host: 'http://studio-mini:32400',
  );
  return (jellyfin, plex);
}
