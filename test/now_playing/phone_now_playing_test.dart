import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_now_playing.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';
import '../support/finders.dart';

/// The phone's Now Playing as the design board draws it.
void main() {
  setUpAll(loadStudioFonts);

  /// The page alone at [size], closing through [onClose].
  Future<void> pumpPhone(
    WidgetTester tester,
    PlaybackFake player, {
    Size size = const Size(412, 915),
    VoidCallback? onClose,
  }) => pumpStudio(
    tester,
    Scaffold(
      body: CloseNowPlaying(
        onClose: onClose,
        child: NowPlayingPage(player: player),
      ),
    ),
    size: size,
    input: InputMode.touch,
  );

  testWidgets('a compact window shows the board page', (tester) async {
    await pumpPhone(tester, playingTrack());
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
    expect(findMeta(['Playing from Queue', '1 / 2']), findsOneWidget);
    expect(find.text('Paper Lanterns'), findsOneWidget);
    expect(findMeta(['Halvorsen Trio', 'Portrait in Jazz']), findsOneWidget);
    expect(findMeta(['Theme', '2 / 3']), findsOneWidget);
    expect(find.text('−3:34'), findsOneWidget);
  });

  testWidgets('a wide window keeps the other layouts', (tester) async {
    await pumpPhone(tester, playingTrack(), size: const Size(800, 1280));
    expect(find.byType(PhoneNowPlaying), findsNothing);
  });

  testWidgets('the arrow and a swipe down close it', (tester) async {
    var closed = 0;
    await pumpPhone(tester, playingTrack(), onClose: () => closed++);
    await tester.tap(find.bySemanticsLabel('Close Now Playing'));
    expect(closed, 1);
    await tester.fling(
      find.byWidgetPredicate(
        (w) => w is ClipPath && w.clipper is CookieClipper,
      ),
      const Offset(0, 300),
      1000,
    );
    await tester.pumpAndSettle();
    expect(closed, 2);
  });

  testWidgets('the shell draws no arrow of its own over the page', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPlayback(tester, player, size: studioSize('412x915'));
    expect(find.bySemanticsLabel('Close Now Playing'), findsOneWidget);
  });

  testWidgets('play is a rounded square while playing, a circle in pause', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    final play = find.descendant(
      of: find.byType(MorphingPlay),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(play), const Size(80, 80));
    await tester.tap(find.bySemanticsLabel('Play'));
    await tester.pumpAndSettle();
    expect(player.state.playback.playWhenReady, isTrue);
    expect(tester.getSize(play), const Size(112, 80));
  });

  testWidgets('Shuffle, Repeat and A-B act on the player', (tester) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    await tester.tap(find.bySemanticsLabel('Shuffle'));
    await tester.pump();
    expect(player.state.playback.shuffle, isTrue);
    await tester.tap(find.bySemanticsLabel('Repeat'));
    await tester.pump();
    expect(player.state.playback.loop, Loop.file);
    await tester.tap(find.bySemanticsLabel('A-B loop'));
    await tester.pump();
    expect(
      player.state.playback.abLoopA,
      const Duration(minutes: 2, seconds: 3),
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Speed opens in place and sets the speed, pitch and Keep pitch', (
    tester,
  ) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    expect(find.byType(PhoneSpeedPanel), findsNothing);
    await tester.tap(find.bySemanticsLabel('Speed and pitch'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSpeedPanel), findsOneWidget);
    // In place, inside the page: no route over it.
    expect(
      find.descendant(
        of: find.byType(PhoneNowPlaying),
        matching: find.byType(PhoneSpeedPanel),
      ),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('1.25x'));
    await tester.pump();
    expect(player.state.settings.rate, 1.25);
    expect(find.text('1.25×'), findsWidgets);
    // The pitch track: its right end is 12 up.
    final pitch = find.bySemanticsLabel('Pitch');
    await tester.tapAt(tester.getRect(pitch).centerRight - const Offset(1, 0));
    await tester.pump();
    expect(player.state.settings.pitch, closeTo(2, 0.001));
    final keep = player.state.settings.pitchCorrection;
    await tester.tap(find.bySemanticsLabel('Keep pitch'));
    await tester.pump();
    expect(player.state.settings.pitchCorrection, !keep);
    await tester.tap(find.bySemanticsLabel('Speed and pitch'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSpeedPanel), findsNothing);
  });

  testWidgets('a tap on the wavy line seeks there', (tester) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    final line = find.bySemanticsLabel('Seek');
    await tester.tapAt(tester.getCenter(line));
    await tester.pump();
    final seek = player.calls.lastWhere((c) => c.startsWith('seek '));
    final at = int.parse(seek.split(' ').last);
    final half = player.state.playback.duration.inMilliseconds ~/ 2;
    expect((at - half).abs(), lessThan(1500));
  });

  testWidgets('the wave lies down in pause', (tester) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    WavySeekPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(WavySeek),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as WavySeekPainter;
    expect(painter().wave, 0);
    await player.play();
    await tester.pumpAndSettle();
    expect(painter().wave, 1);
  });

  testWidgets('the menu holds Track info and Stop', (tester) async {
    final player = playingTrack();
    await pumpPhone(tester, player);
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Track info'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(player.calls, contains(startsWith('stop')));
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    testWidgets('no overflow at $size with the speed open', (tester) async {
      await pumpPhone(tester, playingTrack(), size: size);
      expectNoOverflow(tester);
      await tester.tap(find.bySemanticsLabel('Speed and pitch'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester);
    });
  }

  testWidgets('a file name with a percent sign is its title', (tester) async {
    final player = PlaybackFake(
      const PlayerState(
        playback: PlaybackState(
          playlist: Playlist([Media('/sdcard/Music/100% Live.flac')]),
          duration: Duration(minutes: 3),
        ),
      ),
    );
    await pumpPhone(tester, player);
    expect(tester.takeException(), isNull);
    expect(find.text('100% Live.flac'), findsOneWidget);
  });

  testWidgets('a small phone scrolls it; a pull past the top closes it', (
    tester,
  ) async {
    var closed = 0;
    await pumpPhone(
      tester,
      playingTrack(),
      size: const Size(320, 480),
      onClose: () => closed++,
    );
    await tester.pumpAndSettle();
    final cover = find.byWidgetPredicate(
      (w) => w is ClipPath && w.clipper is CookieClipper,
    );
    final scroll = find.byType(Scrollable).first;
    // Down the page, then a slow drag back up on the cover: it scrolls.
    await tester.drag(scroll, const Offset(0, -80));
    await tester.pumpAndSettle();
    final down = tester.state<ScrollableState>(scroll).position.pixels;
    expect(down, greaterThan(0));
    await tester.timedDrag(
      cover,
      const Offset(0, 40),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      lessThan(down),
    );
    expect(closed, 0);
    // At the top, a pull down closes it.
    await tester.drag(scroll, const Offset(0, 400));
    await tester.drag(cover, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(closed, greaterThan(0));
  });

  testWidgets('A-B lights only once A is set', (tester) async {
    final player = PlaybackFake(
      const PlayerState(
        playback: PlaybackState(
          playlist: Playlist([Media('https://example.test/one.flac')]),
          duration: Duration(minutes: 3),
          abLoopB: Duration(minutes: 1),
        ),
      ),
    );
    await pumpPhone(tester, player);
    final ab = tester.widget<Text>(find.text('A-B'));
    expect(ab.style?.color, Tokens.onTonal);
  });
}
