import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/onboarding/onboarding.dart';
import 'package:mpv_studio/features/onboarding/welcome_stage.dart';
import 'package:mpv_studio/shell/file_drop_host.dart';
import 'package:mpv_studio/shell/studio_status_bar.dart';
import 'package:mpv_studio/shell/transport_bar.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/focus_ring.dart';

import '../now_playing/playback_fake.dart';
import '../support/finders.dart';
import '../support/layout_harness.dart';

/// The first run on a desktop, as the design board draws it: the welcome
/// is Now Playing's empty state, goes once the queue has something, comes
/// back from Settings with a way back, and the transport and the status
/// bar stay in view, quiet.
void main() {
  setUpAll(loadStudioFonts);
  tearDown(() => WelcomeRequest.shown.value = false);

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
    expect(find.byType(WelcomeStage), findsOneWidget);
    // Nothing to go back to.
    expect(find.text('Back to the player'), findsNothing);
    player.emit(
      (s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])),
    );
    await tester.pump();
    expect(find.byType(WelcomeStage), findsNothing);
  });

  testWidgets('asked for again, it shows over the queue and Back leaves', (
    tester,
  ) async {
    final player = emptyPlayer()
      ..emit((s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])));
    await pumpPage(tester, player);
    expect(find.byType(WelcomeStage), findsNothing);
    WelcomeRequest.shown.value = true;
    await tester.pump();
    expect(find.byType(WelcomeStage), findsOneWidget);
    await tester.tap(find.text('Back to the player'));
    await tester.pump();
    expect(find.byType(WelcomeStage), findsNothing);
    expect(WelcomeRequest.shown.value, isFalse);
  });

  testWidgets('Escape leaves it when there is a queue', (tester) async {
    final player = emptyPlayer()
      ..emit((s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])));
    WelcomeRequest.shown.value = true;
    await pumpPage(tester, player);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(WelcomeStage), findsNothing);
  });

  testWidgets('Open files, by the shape and by Ctrl+O', (tester) async {
    var opened = 0;
    await pumpPage(tester, emptyPlayer(), onOpenFiles: () => opened++);
    await tester.tap(find.text('Open files'));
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
    await tester.tap(find.text('Folder'));
    await tester.pump();
    await tester.pump();
    expect(player.calls, contains('openAll 2 play true'));
    expect(find.byType(WelcomeStage), findsNothing);
  });

  testWidgets('the demo stream plays at once', (tester) async {
    final player = emptyPlayer();
    await pumpPage(tester, player);
    await tester.tap(find.text('Demo'));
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
              child: DropReady(
                ready: true,
                child: NowPlayingPage(player: emptyPlayer()),
              ),
            ),
          ),
          size: size,
        );
        await tester.pump();
        expectNoOverflow(tester);
        // Whole in the window, with nothing to scroll.
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position
              .maxScrollExtent,
          0,
        );
        expect(find.text('or drop them here'), findsOneWidget);
      },
    );
  }

  testWidgets('half a phone screen beside another app holds it whole', (
    tester,
  ) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: DropReady(
          ready: true,
          child: WelcomeStage(
            onOpenFiles: () {},
            onOpenFolder: () {},
            onServer: () {},
            onDemo: () {},
          ),
        ),
      ),
      size: const Size(315, 308),
      input: InputMode.touch,
    );
    expectNoOverflow(tester);
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent,
      0,
    );
    expect(find.text('or drop them here'), findsOneWidget);
    await expectLater(
      find.byType(WidgetsApp),
      matchesGoldenFile('goldens/welcome_half_screen_dark_315x308.png'),
    );
  }, skip: skipGoldens);

  testWidgets('Open files fades under the pointer and more when pressed', (
    tester,
  ) async {
    await pumpPage(tester, emptyPlayer());
    final shape = find.ancestor(
      of: find.text('Open files'),
      matching: find.byType(InkWell),
    );
    // A corner of the shape clear of its icon and texts.
    final spot = tester.getCenter(shape) - const Offset(110, 0);
    Future<double> brightness() async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      return (await tester.runAsync(() async {
        final image = await layer.toImage(spot & const Size(1, 1));
        final bytes = (await image.toByteData())!;
        image.dispose();
        return bytes.getUint8(0).toDouble();
      }))!;
    }

    final rest = await brightness();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(spot);
    await tester.pumpAndSettle();
    final hovered = await brightness();
    await mouse.down(spot);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    final pressed = await brightness();
    expect(rest, 255);
    expect(hovered, inInclusiveRange(220, 240));
    expect(pressed, lessThan(hovered - 15));
    await mouse.cancel();
  });

  testWidgets('Server goes to the servers of the Library', (tester) async {
    var opened = 0;
    await pumpStudio(
      tester,
      Scaffold(
        body: NowPlayingPage(
          player: emptyPlayer(),
          onOpenStream: () => opened++,
        ),
      ),
      size: const Size(1200, 800),
    );
    await tester.pump();
    await tester.tap(find.text('Server'));
    expect(opened, 1);
    expect(welcomeServers, '/stream?tab=jellyfin');
  });

  test('the shape has twelve lobes and fills its box', () {
    const box = Rect.fromLTWH(0, 0, 200, 200);
    final path = const LobedBorder().getOuterPath(box);
    expect(path.getBounds().width, closeTo(200, 0.5));
    // A lobe reaches the edge; the dip beside it does not.
    expect(path.contains(const Offset(199, 100)), isTrue);
    expect(
      path.contains(box.center + Offset.fromDirection(0.2618, 95)),
      isFalse,
    );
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
      expect(find.byType(WelcomeStage), findsOneWidget);
      // Nothing beside it to drag from.
      expect(find.text('or drop them here'), findsNothing);
      // In the middle of the page, as much room above it as below.
      final page = tester.getRect(find.byType(WelcomeStage));
      final top = tester.getTopLeft(find.byType(FocusRing).first).dy;
      final bottom = tester.getBottomLeft(find.text('Demo')).dy;
      expect(top - page.top, greaterThan(page.height / 6));
      expect(
        ((top - page.top) - (page.bottom - bottom)).abs(),
        lessThan(page.height / 4),
      );
      player.emit(
        (s) => s.copyWith(playlist: Playlist([const Media('/m/a.flac')])),
      );
      await tester.pump();
      expect(find.byType(WelcomeStage), findsNothing);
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
      expect(find.byType(WelcomeStage), findsOneWidget);
      // Now Playing's welcome goes back to the player, not the Library.
      expect(find.text('Back to the library'), findsNothing);
      await tester.tap(find.text('Back to the player'));
      await tester.pump();
      expect(find.byType(WelcomeStage), findsNothing);
    });

    testWidgets('the demo plays from it', (tester) async {
      final player = emptyPlayer();
      await pumpTablet(tester, player);
      await tester.tap(find.text('Demo'));
      await tester.pump();
      expect(player.calls.last, startsWith('open'));
    });
  });
}
