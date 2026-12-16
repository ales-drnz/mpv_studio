import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/onboarding/onboarding.dart';
import 'package:mpv_studio/features/onboarding/welcome_stage.dart';
import 'package:mpv_studio/shell/nav_parts.dart';
import 'package:mpv_studio/shell/status_bar.dart';
import 'package:mpv_studio/shell/transport_bar.dart';
import 'package:mpv_studio/ui/glyphs.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../now_playing/playback_fake.dart';
import '../support/layout_harness.dart';
import '../support/finders.dart';

/// The first run on a desktop, as the design board draws it: the welcome
/// is Now Playing's empty state, goes once the queue has something, comes
/// back from Settings with a way back, and the transport and the status
/// bar stay in view, quiet.
void main() {
  setUpAll(loadStudioFonts);
  tearDown(() => WelcomeRequest.shown.value = false);

  const title = 'Start with\nsome music.';

  PlaybackFake emptyPlayer() => PlaybackFake(
    const PlayerState(
      output: OutputState(
        audioOutParams: AudioParams(
          format: Format.float32,
          sampleRate: 48000,
          hrChannels: 'stereo',
        ),
        currentAo: 'pipewire',
      ),
      versions: LibraryVersions(mpvVersion: 'mpv 0.42.0'),
    ),
  );

  Future<void> pumpPage(
    WidgetTester tester,
    PlaybackFake player, {
    VoidCallback? onOpenFiles,
    Future<List<String>> Function()? pickFolder,
  }) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: TransportPresence(
          barShown: true,
          child: NowPlayingPage(
            player: player,
            onOpenFiles: onOpenFiles,
            pickFolder: pickFolder,
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.pump();
  }

  testWidgets('an empty queue shows the welcome; a queued file ends it', (
    tester,
  ) async {
    final player = emptyPlayer();
    await pumpPage(tester, player);
    expect(find.text(title), findsOneWidget);
    // Nothing to go back to.
    expect(find.text('Back to the player'), findsNothing);
    player.emit(
      (s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])),
    );
    await tester.pump();
    expect(find.text(title), findsNothing);
  });

  testWidgets('asked for again, it shows over the queue and Back leaves', (
    tester,
  ) async {
    final player = emptyPlayer()
      ..emit((s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])));
    await pumpPage(tester, player);
    expect(find.text(title), findsNothing);
    WelcomeRequest.shown.value = true;
    await tester.pump();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('Back to the player'));
    await tester.pump();
    expect(find.text(title), findsNothing);
    expect(WelcomeRequest.shown.value, isFalse);
  });

  testWidgets('Escape leaves it when there is a queue', (tester) async {
    final player = emptyPlayer()
      ..emit((s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])));
    WelcomeRequest.shown.value = true;
    await pumpPage(tester, player);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text(title), findsNothing);
  });

  testWidgets('Open audio files, by the card and by Ctrl+O', (tester) async {
    var opened = 0;
    await pumpPage(tester, emptyPlayer(), onOpenFiles: () => opened++);
    await tester.tap(find.text('Open audio files'));
    await tester.pump();
    expect(opened, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(opened, 2);
  });

  testWidgets('a folder queues its audio and plays it', (tester) async {
    final player = emptyPlayer();
    await pumpPage(
      tester,
      player,
      pickFolder: () async => ['/m/a.flac', '/m/b.flac'],
    );
    await tester.tap(find.text('Open a folder'));
    await tester.pump();
    await tester.pump();
    expect(player.calls, contains('openAll 2 play true'));
    expect(find.text(title), findsNothing);
  });

  testWidgets('the demo stream plays at once', (tester) async {
    final player = emptyPlayer();
    await pumpPage(tester, player);
    await tester.tap(find.text('Try a demo stream'));
    await tester.pump();
    expect(player.calls, contains('open ${demoStream.uri} play true'));
  });

  for (final size in const [
    Size(1024, 700),
    Size(1180, 620),
    Size(900, 900),
    Size(720, 640),
  ]) {
    testWidgets(
      'it fits a ${size.width.round()}x${size.height.round()} window',
      (tester) async {
        await pumpStudio(
          tester,
          Scaffold(
            body: TransportPresence(
              barShown: true,
              child: NowPlayingPage(player: emptyPlayer()),
            ),
          ),
          size: size,
        );
        await tester.pump();
        expectNoOverflow(tester);
        expect(find.text('Drop music here'), findsOneWidget);
      },
    );
  }

  testWidgets('the shapes hold the app mark', (tester) async {
    await pumpStudio(
      tester,
      const Scaffold(body: WelcomeHero()),
      size: const Size(1440, 900),
    );
    expect(find.byType(StudioMark), findsOneWidget);
  });

  testWidgets('a server chip names its server', (tester) async {
    final picked = <ServerChoice?>[];
    await pumpStudio(
      tester,
      Scaffold(
        body: WelcomeStage(
          onOpenFiles: () {},
          onOpenFolder: () {},
          onServer: picked.add,
          onDemo: () {},
        ),
      ),
      size: const Size(1200, 800),
    );
    await tester.tap(find.text('Plex'));
    await tester.tap(find.text('Connect a server'));
    expect(picked, [ServerChoice.plex, null]);
  });

  testWidgets('the transport stays, quiet, with nothing queued', (
    tester,
  ) async {
    await pumpStudio(
      tester,
      Scaffold(body: TransportBar(player: emptyPlayer())),
      size: const Size(1440, 900),
    );
    expect(find.text('Open something to start'), findsOneWidget);
    expect(find.text('-:--'), findsNWidgets(2));
    expect(find.text('A-B'), findsNothing);
    final dim = tester.widgetList<Opacity>(find.byType(Opacity));
    expect(dim.map((o) => o.opacity), containsAll([0.38, 0.55]));
  });

  testWidgets('the status bar says the engine is ready, and the first run', (
    tester,
  ) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: StudioStatusBar(
          player: emptyPlayer(),
          unseenErrors: ValueNotifier(0),
          firstRun: true,
        ),
      ),
      size: const Size(1440, 900),
    );
    expect(find.text('No file'), findsOneWidget);
    expect(findMeta(['Engine ready', 'mpv 0.42.0']), findsOneWidget);
    expect(find.text('PipeWire 48k float'), findsOneWidget);
    expect(find.text('First run, nothing is saved yet'), findsOneWidget);
  });

  group('a tablet', () {
    Future<void> pumpTablet(WidgetTester tester, PlaybackFake player) =>
        pumpStudio(
          tester,
          Scaffold(body: NowPlayingPage(player: player)),
          size: const Size(800, 1280),
          input: InputMode.touch,
        );

    testWidgets('an empty queue shows the touch welcome in Now Playing', (
      tester,
    ) async {
      final player = emptyPlayer();
      await pumpTablet(tester, player);
      expect(find.byType(PhoneWelcome), findsOneWidget);
      expect(find.byType(WelcomeStage), findsNothing);
      // Centred, no wider than its column.
      expect(
        tester.getSize(find.byType(PhoneWelcome)).width,
        PhoneWelcome.maxWidth,
      );
      // Not the Library: no note on what it holds.
      expect(find.textContaining('Your library is empty'), findsNothing);
      // A tablet's files are on the device, not a phone.
      expect(find.text('From this device'), findsOneWidget);
      expect(find.text('From this phone'), findsNothing);
      // In the middle of the page, as much room above it as below.
      final page = tester.getRect(find.byType(PhoneWelcome));
      final top = tester.getTopLeft(find.text('Welcome to MPV Studio')).dy;
      final bottom = tester.getBottomLeft(find.text('Try a demo stream')).dy;
      expect(top - page.top, greaterThan(page.height / 6));
      expect(
        ((top - page.top) - (page.bottom - bottom)).abs(),
        lessThan(page.height / 4),
      );
      player.emit(
        (s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])),
      );
      await tester.pump();
      expect(find.byType(PhoneWelcome), findsNothing);
    });

    testWidgets('asked for again, Back to the player leaves it', (
      tester,
    ) async {
      final player = emptyPlayer()
        ..emit(
          (s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])),
        );
      WelcomeRequest.shown.value = true;
      await pumpTablet(tester, player);
      expect(find.byType(PhoneWelcome), findsOneWidget);
      // Now Playing's welcome goes back to the player, not the Library.
      expect(find.text('Back to the library'), findsNothing);
      await tester.tap(find.text('Back to the player'));
      await tester.pump();
      expect(find.byType(PhoneWelcome), findsNothing);
    });

    testWidgets('the demo plays from it', (tester) async {
      final player = emptyPlayer();
      await pumpTablet(tester, player);
      await tester.tap(find.text('Try a demo stream'));
      await tester.pump();
      expect(player.calls.last, startsWith('open'));
    });
  });

  group('a narrow page', () {
    // The page of a 1024 by 700 window, with the sidebar.
    for (final size in const [Size(784, 595), Size(900, 700)]) {
      testWidgets('sets the ways in two by two, none cut, at $size', (
        tester,
      ) async {
        await pumpStudio(
          tester,
          Scaffold(
            body: TransportPresence(
              barShown: true,
              child: NowPlayingPage(player: emptyPlayer()),
            ),
          ),
          size: size,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        for (final t in const [
          'Open audio files',
          'Open a folder',
          'Connect a server',
          'Try a demo stream',
        ]) {
          final p = tester.renderObject<RenderParagraph>(find.text(t));
          expect(p.didExceedMaxLines, isFalse, reason: t);
        }
        // The key of a way clears its icon.
        final key = tester.getRect(find.text('Ctrl Shift O'));
        final folder = find.ancestor(
          of: find.text('Open a folder'),
          matching: find.byType(InkWell),
        );
        // The icon's 48 tile round its 22 glyph.
        final icon = tester
            .getRect(
              find.descendant(of: folder, matching: find.byType(GlyphIcon)),
            )
            .inflate(13);
        expect(key.overlaps(icon), isFalse);
        // Two rows: the folder beside the files, the server under them.
        final files = tester.getRect(find.text('Open audio files'));
        final server = tester.getRect(find.text('Connect a server'));
        expect(tester.getRect(find.text('Open a folder')).top, files.top);
        expect(server.top, greaterThan(files.bottom));
      });
    }
  });
}
