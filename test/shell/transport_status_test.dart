import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/status_bar.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/glyphs.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';

/// The 0.5 transport bar (speed chip, volume) and the status bar.
void main() {
  setUpAll(loadStudioFonts);

  Future<FakePlayer> pumpBar(WidgetTester tester, {double width = 1300}) async {
    final player = demoPlayer();
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: width,
            child: MiniPlayer(
              player: player,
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
    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(player.calls, contains('setRate 1.5'));
    expect(find.text('1.50\u00d7'), findsWidgets, reason: 'the chip follows');
    // Not a dialog: the rest of the bar still works with it open.
    await tester.tap(find.byTooltip('Next'));
    await tester.pump();
    expect(player.calls, contains(startsWith('next')));
  });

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
