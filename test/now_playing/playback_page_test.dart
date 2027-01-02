import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/now_playing/widgets/chapter_lane.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_controls.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// The page on its own, by default as a rail window holds it: the one
/// form of phones and tablets. A desktop window has the board, under the
/// shell's transport bar ([pumpPlayback] at a desktop size).
Future<void> _pumpPage(
  WidgetTester tester,
  PlaybackFake player, {
  Size size = const Size(720, 640),
  InputMode input = InputMode.pointer,
  ValueNotifier<Set<Media>>? failed,
  VoidCallback? onOpenFiles,
  VoidCallback? onOpenStream,
}) => pumpStudio(
  tester,
  Scaffold(
    body: NowPlayingPage(
      player: player,
      failed: failed,
      onOpenFiles: onOpenFiles ?? () {},
      onOpenStream: onOpenStream ?? () {},
    ),
  ),
  size: size,
  input: input,
);

/// Lets a toast's timer run out, so no timer is left pending.
Future<void> _settleToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStudioFonts);

  group('transport', () {
    testWidgets('next at the end of the queue says so', (tester) async {
      final player = playingTrack()..nextResult = false;
      await _pumpPage(tester, player);
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.pump();
      expect(player.calls, ['next']);
      expect(find.text('End of queue'), findsOneWidget);
      await _settleToast(tester);
    });

    testWidgets('previous at the start of the queue says so', (tester) async {
      final player = playingTrack()..previousResult = false;
      await _pumpPage(tester, player);
      await tester.tap(find.bySemanticsLabel('Previous track'));
      await tester.pump();
      expect(player.calls, ['previous']);
      expect(find.text('Start of queue'), findsOneWidget);
      await _settleToast(tester);
    });

    testWidgets('a move to another entry shows no toast', (tester) async {
      final player = playingTrack();
      await _pumpPage(tester, player);
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.pump();
      expect(find.text('End of queue'), findsNothing);
    });

    testWidgets('play turns into a spinner while the player waits', (
      tester,
    ) async {
      final player = playingTrack();
      await _pumpPage(tester, player);
      final busy = find.byKey(const ValueKey('play-busy'));
      expect(busy, findsNothing);

      player.emitExtra((p) => p.playbackState = MpvPlaybackState.buffering);
      await tester.pump();
      expect(busy, findsOneWidget);
      expect(find.byTooltip(RegExp(r'\(Buffering\)')), findsOneWidget);

      player.emitExtra((p) => p.playbackState = MpvPlaybackState.paused);
      await tester.pump();
      expect(busy, findsNothing);

      // A seek is said, but too short for a spinner.
      player.emit((s) => s.copyWith(seeking: true));
      await tester.pump();
      expect(busy, findsNothing);
      expect(find.byTooltip(RegExp(r'\(Seeking\)')), findsOneWidget);
    });

    testWidgets('the transport bar waits the same way', (tester) async {
      final player = playingTrack();
      await pumpPlayback(tester, player, size: studioSize('1440x900'));
      player.emitExtra((p) => p.playbackState = MpvPlaybackState.buffering);
      await tester.pump();
      expect(find.byKey(const ValueKey('play-busy')), findsOneWidget);
    });
  });

  group('A-B loop', () {
    testWidgets('the bar shows how often it repeats and the loops left', (
      tester,
    ) async {
      final player = playingTrack()
        ..emit(
          (s) => s.copyWith(
            abLoopA: const Duration(minutes: 1),
            abLoopB: const Duration(minutes: 1, seconds: 30),
            abLoopCount: 3,
            remainingAbLoops: 2,
          ),
        );
      await _pumpPage(tester, player);
      expect(find.text('3×'), findsOneWidget);
      expect(find.text('2 left'), findsOneWidget);

      // Once the run is over, only the count.
      player.emit((s) => s.copyWith(remainingAbLoops: null));
      await tester.pump();
      expect(find.text('3×'), findsOneWidget);
      expect(find.text('2 left'), findsNothing);
    });

    testWidgets('the waveform menu sets loop B where it was clicked', (
      tester,
    ) async {
      final player = playingTrack();
      await _pumpPage(tester, player);
      final meter = tester.getRect(
        find.bySemanticsLabel('Waveform and position'),
      );
      await tester.tapAt(
        Offset(meter.left + meter.width / 2, meter.center.dy),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      final setB = find.textContaining('Set loop B at');
      expect(setB, findsOneWidget);
      await tester.tap(setB);
      await tester.pumpAndSettle();
      expect(player.calls.single, startsWith('setAbLoopB '));
      expect(player.state.playback.abLoopB, isNotNull);
      await _settleToast(tester);
    });
  });

  testWidgets('a track without chapters has no list of them', (tester) async {
    final player = playingTrack();
    await _pumpPage(tester, player);
    final list = find.text('Coda', skipOffstage: false);
    expect(list, findsOneWidget);
    player.emit((s) => s.copyWith(chapters: const [], currentChapter: null));
    await tester.pump();
    expect(list, findsNothing);
  });

  group('states', () {
    testWidgets('nothing playing offers files and Stream', (tester) async {
      var files = 0;
      var stream = 0;
      // A phone: a tablet and a desktop show the welcome instead.
      await _pumpPage(
        tester,
        PlaybackFake(const PlayerState()),
        size: const Size(412, 915),
        input: InputMode.touch,
        onOpenFiles: () => files++,
        onOpenStream: () => stream++,
      );
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      await tester.tap(find.text('Open files'));
      await tester.tap(find.text('Go to Library'));
      expect((files, stream), (1, 1));
      expect(find.bySemanticsLabel('Waveform and position'), findsNothing);
    });

    testWidgets('a queue with nothing on offers to play it', (tester) async {
      final player = PlaybackFake(
        const PlayerState(
          playback: PlaybackState(
            playlist: Playlist([
              Media('https://example.test/a.flac'),
            ], index: -1),
          ),
        ),
      );
      await _pumpPage(tester, player);
      await tester.tap(find.text('Play the queue'));
      expect(player.calls, ['jump 0']);
    });

    testWidgets('playing the queue is the one primary, files second', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        PlaybackFake(
          const PlayerState(
            playback: PlaybackState(
              playlist: Playlist([
                Media('https://example.test/a.flac'),
              ], index: -1),
            ),
          ),
        ),
      );
      Finder button(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(tester.widget(button('Play the queue')), isA<FilledButton>());
      expect(tester.widget(button('Open files')), isA<OutlinedButton>());
      expect(find.bySubtype<FilledButton>(), findsOneWidget);
    });

    testWidgets('an empty queue makes opening files the primary', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        PlaybackFake(const PlayerState()),
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      expect(find.text('Play the queue'), findsNothing);
      expect(
        find.ancestor(
          of: find.text('Open files'),
          matching: find.bySubtype<FilledButton>(),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failed current track shows Retry and Next', (tester) async {
      final player = playingTrack();
      final failed = ValueNotifier<Set<Media>>({
        player.state.playback.playlist.items.first,
      });
      addTearDown(failed.dispose);
      await _pumpPage(tester, player, failed: failed);
      expect(find.text('Could not play "Paper Lanterns".'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(player.calls, ['jump 0']);

      failed.value = const {};
      await tester.pump();
      expect(find.text('Retry'), findsNothing);
    });
  });

  testWidgets('a double click on the cover does not seek', (tester) async {
    final player = playingTrack();
    await _pumpPage(tester, player);
    final cover = tester.getRect(find.bySemanticsLabel('No cover art'));
    final right = Offset(cover.right - 10, cover.center.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(right);
    await tester.pump(const Duration(seconds: 1));
    expect(player.calls, isNot(contains('seek +10000')));
  });

  group('touch', () {
    testWidgets('a double tap on the cover skips 10 s', (tester) async {
      final player = playingTrack();
      await _pumpPage(
        tester,
        player,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      final cover = tester.getRect(find.bySemanticsLabel('No cover art'));
      final right = Offset(cover.right - 10, cover.center.dy);
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(right);
      await tester.pump();
      expect(player.calls, ['seek +10000']);
      expect(find.text('10 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the cover splits in its own halves, not the page\'s', (
      tester,
    ) async {
      final player = playingTrack();
      await _pumpPage(
        tester,
        player,
        size: const Size(412, 915),
        input: InputMode.touch,
      );
      final cover = tester.getRect(find.bySemanticsLabel('No cover art'));
      for (final at in [0.6, 0.4]) {
        final point = Offset(cover.left + cover.width * at, cover.center.dy);
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(point);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(player.calls, ['seek +10000', 'seek -10000']);
    });

    testWidgets('a tap on the waveform seeks once it is not a double tap', (
      tester,
    ) async {
      final player = playingTrack();
      await _pumpPage(
        tester,
        player,
        size: const Size(800, 1280),
        input: InputMode.touch,
      );
      final meter = tester.getRect(
        find.bySemanticsLabel('Waveform and position'),
      );
      await tester.tapAt(Offset(meter.left + 4, meter.center.dy));
      expect(player.calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.calls.single, startsWith('seek '));
    });
  });

  testWidgets('custom painted parts carry semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpPage(tester, playingTrack());
    expect(
      tester.getSemantics(find.bySemanticsLabel('Waveform and position')),
      matchesSemantics(
        label: 'Waveform and position',
        value: '2:03 of 5:37',
        increasedValue: '2:08 of 5:37',
        decreasedValue: '1:58 of 5:37',
        isSlider: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Output level'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Output spectrum, 20 Hz to 20 kHz'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('No cover art'), findsOneWidget);
    expect(find.bySemanticsLabel('Volume'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('every button says what it does', (tester) async {
    await _pumpPage(tester, playingTrack());
    for (final button in tester.widgetList<InkWell>(
      find.descendant(
        of: find.byType(NowPlayingPage),
        matching: find.byType(InkWell),
      ),
    )) {
      if (button.onTap == null) continue;
      final hasTooltip = find
          .ancestor(of: find.byWidget(button), matching: find.byType(Tooltip))
          .evaluate()
          .isNotEmpty;
      final hasText = find
          .descendant(of: find.byWidget(button), matching: find.byType(Text))
          .evaluate()
          .isNotEmpty;
      expect(hasTooltip || hasText, isTrue, reason: '$button');
    }
  });

  group('low and tiny windows', () {
    for (final size in const [
      Size(1024, 500),
      Size(1000, 520),
      Size(824, 560),
    ]) {
      testWidgets('the stage with a failure banner fits ${size.width.round()}x'
          '${size.height.round()}', (tester) async {
        final player = playingTrack();
        final failed = ValueNotifier<Set<Media>>({
          player.state.playback.playlist.items.first,
        });
        addTearDown(failed.dispose);
        await _pumpPage(tester, player, size: size, failed: failed);
        expectNoOverflow(tester);
        expect(find.text('Retry'), findsOneWidget);
      });
    }

    for (final size in const [
      Size(330, 270),
      Size(200, 200),
      Size(1300, 300),
    ]) {
      testWidgets('nothing throws at ${size.width.round()}x'
          '${size.height.round()}', (tester) async {
        await _pumpPage(tester, playingTrack(), size: size);
        // A window this small may clip, but never throws.
        final error = tester.takeException();
        expect(error, anyOf(isNull, isA<FlutterError>()));
        expect(error is ArgumentError, isFalse);
      });
    }
  });

  testWidgets('the wheel pans a zoomed waveform, not the page', (tester) async {
    // Two columns: the waveform's scrolls on its own.
    await _pumpPage(tester, playingTrack(), size: const Size(900, 500));
    final page = Scrollable.of(
      tester.element(find.bySemanticsLabel('Waveform and position')),
    );
    final meter = tester.getCenter(
      find.bySemanticsLabel('Waveform and position'),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    Future<void> wheel() async {
      await tester.sendEventToBinding(pointer.hover(meter));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
    }

    // The whole track shows: nothing to pan, the page scrolls.
    await wheel();
    expect(page.position.pixels, greaterThan(0));
    page.position.jumpTo(0);
    await tester.pump();

    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    final meterNow = tester.getCenter(
      find.bySemanticsLabel('Waveform and position'),
    );
    expect(meterNow, meter);
    await wheel();
    expect(page.position.pixels, 0);
  });

  testWidgets('transport buttons keep 48 dp on a 360 wide phone', (
    tester,
  ) async {
    await pumpPlayback(tester, playingTrack(), size: studioSize('360x780'));
    for (final name in [
      'Close Now Playing',
      'More actions',
      'Previous track',
      'Play',
      'Next track',
      'Shuffle',
      'Repeat',
      'Speed and pitch',
      'A-B loop',
    ]) {
      final size = tester.getSize(
        find.descendant(
          of: find.bySemanticsLabel(name),
          matching: find.byType(InkWell),
        ),
      );
      expect(size.width, greaterThanOrEqualTo(48), reason: name);
      expect(size.height, greaterThanOrEqualTo(48), reason: name);
    }
  });

  group('large text on a small phone', () {
    for (final empty in [false, true]) {
      testWidgets(empty ? 'empty' : 'playing', (tester) async {
        await pumpPlayback(
          tester,
          empty ? PlaybackFake(const PlayerState()) : playingTrack(),
          size: studioSize('360x780'),
          textScale: 1.3,
        );
        expectNoOverflow(tester);
      });
    }

    testWidgets('in landscape', (tester) async {
      await pumpPlayback(
        tester,
        playingTrack(),
        size: studioSize('780x360'),
        textScale: 1.3,
      );
      expectNoOverflow(tester);
    });
  });

  testWidgets('the waveform keeps its state across a change of shape', (
    tester,
  ) async {
    final player = playingTrack();
    await _pumpPage(tester, player);
    bool canZoomOut() =>
        tester
            .widget<InkWell>(
              find
                  .descendant(
                    of: find.byTooltip('Zoom out'),
                    matching: find.byType(InkWell),
                  )
                  .first,
            )
            .onTap !=
        null;

    expect(canZoomOut(), isFalse, reason: 'the whole track shows at first');
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    await tester.pump();
    expect(canZoomOut(), isTrue);

    setStudioView(tester, const Size(780, 360));
    await tester.pumpAndSettle();
    expect(canZoomOut(), isTrue, reason: 'the zoom survived the new shape');
  });

  testWidgets('under a finger the waveform scrolls by a full target', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      playingTrack(),
      size: const Size(800, 1280),
      input: InputMode.touch,
    );
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    final bar = find.byType(WaveformScrollBar);
    expect(tester.getSize(bar).height, greaterThanOrEqualTo(48));
    expectNoOverflow(tester);
  });

  testWidgets('the desktop board names the chapters in a lane, one click '
      'each', (tester) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: studioSize('1920x1080'));
    expect(find.byType(ChapterLane), findsOneWidget);
    await tester.tap(find.text('Coda').first);
    await tester.pump();
    expect(player.calls, contains('setChapter 2'));
  });
}
