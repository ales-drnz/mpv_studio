import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_controls.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_cover.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_now_playing.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_seek.dart'
    show WavySeekPainter;
import 'package:mpv_studio/features/now_playing/phone/phone_speed_panel.dart';
import 'package:mpv_studio/features/now_playing/widgets/volume_control.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/player_sheet.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';

import '../support/finders.dart';
import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

class _Drag implements PlayerDrag {
  double moved = 0;
  double? released;

  @override
  void dragBy(double dy) => moved += dy;

  @override
  void release(double velocity) => released = velocity;
}

/// The phone's Now Playing as the design board draws it.
void main() {
  setUpAll(loadStudioFonts);

  /// The page alone at [size], closing through [onClose].
  Future<void> pumpPhone(
    WidgetTester tester,
    PlaybackFake player, {
    Size size = const Size(412, 915),
    VoidCallback? onClose,
    PlayerDrag? drag,
  }) => pumpStudio(
    tester,
    Scaffold(
      body: PlayerSheet(
        progress: kAlwaysCompleteAnimation,
        drag: drag ?? _Drag(),
        child: CloseNowPlaying(
          onClose: onClose,
          child: NowPlayingPage(player: player),
        ),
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

  testWidgets('a tablet has the same page, one column or two', (tester) async {
    Rect wave() =>
        tester.getRect(find.byType(WaveformMeter, skipOffstage: false).first);
    Rect play() => tester.getRect(find.byType(MorphingPlay));

    await pumpPhone(tester, playingTrack(), size: const Size(800, 1280));
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
    expect(wave().top, greaterThan(play().bottom));
    expectNoOverflow(tester);

    // On its side: the player left, the graphs right.
    await pumpPhone(tester, playingTrack(), size: const Size(1180, 820));
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
    expect(wave().left, greaterThan(play().right));
    expect(wave().top, lessThan(play().top));
    expectNoOverflow(tester);

    // A phone on its side: the cover beside the title.
    await pumpPhone(tester, playingTrack(), size: const Size(780, 360));
    final cover = tester.getRect(find.bySemanticsLabel('No cover art'));
    final title = tester.getRect(find.text('Paper Lanterns').first);
    expect(title.left, greaterThan(cover.right));
    expect(wave().left, greaterThan(play().right));
    expectNoOverflow(tester);
  });

  testWidgets('the arrow closes it, a drag down moves it', (tester) async {
    var closed = 0;
    final drag = _Drag();
    await pumpPhone(
      tester,
      playingTrack(),
      onClose: () => closed++,
      drag: drag,
    );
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
    expect(drag.moved, greaterThan(200));
    expect(drag.released, greaterThan(300));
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
                    matching: find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is WavySeekPainter,
                    ),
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

  testWidgets('a small phone scrolls it; a pull at the top moves it', (
    tester,
  ) async {
    final drag = _Drag();
    await pumpPhone(
      tester,
      playingTrack(),
      size: const Size(320, 480),
      drag: drag,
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
    expect(drag.moved, 0);
    // At the top, a pull down moves it.
    await tester.drag(scroll, const Offset(0, 400));
    await tester.drag(cover, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(drag.moved, greaterThan(200));
    expect(tester.state<ScrollableState>(scroll).position.pixels, 0);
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

  group('the waveform card', () {
    Future<Finder> wave(WidgetTester tester, PlaybackFake player) async {
      await pumpPhone(tester, player);
      final w = find.byType(WaveformMeter);
      await tester.ensureVisible(w);
      await tester.pumpAndSettle();
      return w;
    }

    testWidgets('two fingers zoom it and do not seek', (tester) async {
      final player = playingTrack();
      final w = await wave(tester, player);
      expect(find.text('×1.0'), findsOneWidget);
      final c = tester.getCenter(w);
      final a = await tester.startGesture(c - const Offset(30, 0));
      final b = await tester.startGesture(c + const Offset(30, 0));
      for (var i = 0; i < 6; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final factor = double.parse(
        (tester.widget<Text>(find.textContaining(RegExp('^×'))).data!)
            .substring(1),
      );
      expect(factor, closeTo(3, 0.2), reason: 'from 60 apart to 180');
      expect(player.calls.where((c) => c.startsWith('seek')), isEmpty);
    });

    testWidgets('one finger seeks', (tester) async {
      final player = playingTrack();
      final w = await wave(tester, player);
      await tester.tapAt(tester.getCenter(w));
      // A second tap would make it a jump of ten seconds.
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.calls.where((c) => c.startsWith('seek')), isNotEmpty);
    });

    testWidgets('the loop is under it, with controls for a finger', (
      tester,
    ) async {
      final player = playingTrack();
      await player.setAbLoopA(const Duration(seconds: 20));
      await player.setAbLoopB(const Duration(seconds: 50));
      await wave(tester, player);
      final clear = find.bySemanticsLabel('Clear the loop');
      expect(clear, findsOneWidget);
      expect(tester.getSize(clear).height, greaterThanOrEqualTo(40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the volume is on the page', (tester) async {
      await pumpPhone(tester, playingTrack());
      expect(find.byType(VolumeControl), findsOneWidget);
    });
  });
}
