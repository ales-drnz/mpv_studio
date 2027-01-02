import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/now_playing/widgets/cover_art_view.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/shell/studio_status_bar.dart';
import 'package:mpv_studio/ui/glyphs.dart';

import '../support/fake_engine.dart';
import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// The 0.5 transport bar (speed chip, volume) and the status bar.
void main() {
  setUpAll(loadStudioFonts);

  Future<FakePlayer> pumpBar(
    WidgetTester tester, {
    double width = 1300,
    FakePlayer? given,
    RackController? rack,
  }) async {
    final player = given ?? demoPlayer();
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: width,
            child: MiniPlayer(
              player: player,
              rack: rack,
              variant: MiniPlayerVariant.bar,
              onOpen: () {},
            ),
          ),
        ),
      ),
      size: const Size(1440, 900),
    );
    return player;
  }

  testWidgets('a wide bar has the speed chip and the volume', (tester) async {
    await pumpBar(tester);
    expect(find.bySemanticsLabel('Speed and pitch'), findsOneWidget);
    expect(find.bySemanticsLabel('Volume'), findsOneWidget);
    expectNoOverflow(tester);
  });

  testWidgets('a band listened to alone shows in the bar', (tester) async {
    final rack = RackController(FakeEngine(const [BassEffect(gain: 4)]));
    addTearDown(rack.dispose);
    await pumpBar(tester, rack: rack);
    expect(find.text('FX 1'), findsOneWidget);
    rack.listenTo(const LowpassEffect(frequency: 120));
    await tester.pump();
    expect(find.text('Band'), findsOneWidget);
    expect(find.text('FX 1'), findsNothing);
    rack.listenTo(null);
    await tester.pump();
    expect(find.text('FX 1'), findsOneWidget);
  });

  testWidgets('a narrow bar keeps to the transport', (tester) async {
    await pumpBar(tester, width: 700);
    expect(find.bySemanticsLabel('Speed and pitch'), findsNothing);
    expect(find.bySemanticsLabel('Volume'), findsNothing);
    expectNoOverflow(tester);
  });

  testWidgets('the speed chip opens speed and pitch above it', (tester) async {
    final player = await pumpBar(tester);
    await tester.tap(find.text('1.00\u00d7'));
    await tester.pumpAndSettle();
    final panel = find.text('Keep pitch');
    expect(panel, findsOneWidget);
    expect(
      tester.getBottomLeft(panel).dy,
      lessThan(tester.getTopLeft(find.text('1.00\u00d7').first).dy),
      reason: 'the bar sits at the foot, so the panel opens above',
    );
    await tester.tap(find.text('1.5'));
    await tester.pumpAndSettle();
    expect(player.calls, contains('setRate 1.5'));
    expect(find.text('1.50\u00d7'), findsWidgets, reason: 'the chip follows');
    // Not a dialog: the rest of the bar still works with it open.
    await tester.tap(find.byTooltip('Next'));
    await tester.pump();
    expect(player.calls, contains(startsWith('next')));
  });

  testWidgets('the six speed presets fit the popover, none cut', (
    tester,
  ) async {
    await pumpBar(tester);
    await tester.tap(find.text('1.00\u00d7'));
    await tester.pumpAndSettle();
    final presets = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: presets, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, 0, reason: 'no preset scrolled out');
    final row = tester.getRect(presets);
    for (final label in const ['0.5', '0.75', '1.0', '1.25', '1.5', '2.0']) {
      final r = tester.getRect(find.text(label));
      expect(r.left, greaterThanOrEqualTo(row.left), reason: label);
      expect(r.right, lessThanOrEqualTo(row.right), reason: label);
    }
  });

  // A queue with nothing on: the tracks are there, none is current.
  FakePlayer idlePlayer() => FakePlayer(
    PlayerState(
      playback: PlaybackState(
        playlist: Playlist(
          demoPlayer().state.playback.playlist.items,
          index: -1,
        ),
      ),
    ),
  );

  for (final width in const [1300.0, 700.0]) {
    testWidgets('nothing on: the empty disc, no times, at $width', (
      tester,
    ) async {
      await pumpBar(tester, width: width, given: idlePlayer());
      expectNoOverflow(tester);
      final cover = find.byType(CoverArtView);
      // The disc of the empty bar, not a cover made up for no track.
      expect(
        find.descendant(of: cover, matching: find.byType(GlyphIcon)),
        findsOneWidget,
      );
      expect(find.text('0:00'), findsNothing);
      // The one line of the title sits level with the disc.
      final title = tester.getCenter(find.text('Nothing playing'));
      expect(
        title.dy,
        moreOrLessEquals(tester.getCenter(cover).dy, epsilon: 0.5),
      );
    });
  }

  group('StudioStatusBar', () {
    Future<void> pumpStatus(
      WidgetTester tester,
      PlayerState state, {
      VoidCallback? onShowLog,
      int errors = 0,
    }) => pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: StudioStatusBar(
            player: FakePlayer(state),
            unseenErrors: ValueNotifier(errors),
            onShowLog: onShowLog,
          ),
        ),
      ),
    );

    testWidgets('it reads the signal path, source to driver', (tester) async {
      await pumpStatus(tester, demoPlayer().state);
      expect(find.text('FLAC 96k'), findsOneWidget);
      // The driver with the rate the device runs at.
      expect(find.text('PipeWire 48k'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Signal path: FLAC 96k')),
        findsOneWidget,
      );
    });

    testWidgets('a note draws the arrow Roboto Mono lacks', (tester) async {
      final notes = StatusNotes();
      addTearDown(notes.dispose);
      await pumpStudio(
        tester,
        Scaffold(
          body: StatusNotesScope(
            notes: notes,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: StudioStatusBar(
                player: FakePlayer(const PlayerState()),
                unseenErrors: ValueNotifier(0),
              ),
            ),
          ),
        ),
      );
      notes.show('Network timeout 60 → 30 s');
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(StudioStatusBar),
          matching: find.byWidgetPredicate(
            (w) => w is GlyphIcon && w.glyph == Glyphs.arrowRight,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Network timeout 60 → 30 s'),
        findsOneWidget,
      );
      // The note goes away by itself.
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('idle, it says no file and hides no-error', (tester) async {
      await pumpStatus(tester, const PlayerState());
      expect(find.text('No file'), findsOneWidget);
      expect(find.text('Engine ready'), findsOneWidget);
      expect(find.textContaining('new error'), findsNothing);
    });

    testWidgets('new errors link to the Console', (tester) async {
      var opened = 0;
      await pumpStatus(
        tester,
        const PlayerState(),
        errors: 2,
        onShowLog: () => opened++,
      );
      await tester.tap(find.text('Console'));
      expect(opened, 1);
    });
  });
}
