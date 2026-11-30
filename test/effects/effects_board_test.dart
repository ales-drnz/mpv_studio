import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/audio/biquad.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_parts.dart';
import 'package:mpv_studio/features/effects/board/stage_levels.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/effects/saved_chains.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../board/board_signal.dart';
import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// The Effects page of the design board, on a desktop: the inspector of
/// the stage picked, values typed in place, A and B, the chain saved
/// under a new name, stages moved on the wire with their undo in the
/// status bar, the slot between two stages, the bypass and the bridge.
void main() {
  setUpAll(loadStudioFonts);

  late RackController rack;
  late StatusNotes notes;
  late MemoryChainLibrary chains;

  Future<void> pump(
    WidgetTester tester, {
    List<AudioEffect> stages = const [
      BassEffect(gain: 4.5, frequency: 120),
      AcompressorEffect(ratio: 4),
      TrebleEffect(gain: -1.5, frequency: 8000),
    ],
    TapSource? taps,
    BoardSignal signal = const BoardSignal(),
  }) async {
    rack = RackController(FakeEngine(stages));
    addTearDown(rack.dispose);
    notes = StatusNotes();
    addTearDown(notes.dispose);
    chains = MemoryChainLibrary(initial: {'Night': stages});
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: RackEnvironment(
              taps: taps ?? (_, _, _) => const Stream.empty(),
              pcm: const Stream.empty(),
              spectrum: const SpectrumSettings(),
              loudness: const Stream.empty(),
              child: SignalChainView(
                rack: rack,
                chains: chains,
                signal: signal,
              ),
            ),
          ),
        ),
      ),
      size: const Size(1440, 900),
      input: InputMode.pointer,
    );
    await tester.pump();
  }

  Finder value(String label) =>
      find.byWidgetPredicate((w) => w is EditableValue && w.label == label);

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.tap(value(label));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(value(label));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).last, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the first stage shows; a tile picks another', (tester) async {
    await pump(tester);
    expect(find.text('lavfi-bass · low shelf · 01 / 03'), findsOneWidget);
    await tester.tap(find.text('Treble'));
    await tester.pump();
    expect(find.text('lavfi-treble · high shelf · 03 / 03'), findsOneWidget);
  });

  testWidgets('a value typed in place sets the stage', (tester) async {
    await pump(tester);
    await type(tester, 'Frequency', '150');
    expect((rack.chain.effects.first as BassEffect).frequency, 150);
    expect(find.text('+4.5 dB · 150 Hz'), findsOneWidget);
  });

  testWidgets('B keeps a second setting; A brings the first back', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Compare: setting B'));
    await tester.pump();
    await type(tester, 'Gain', '-2');
    expect((rack.chain.effects.first as BassEffect).gain, -2);
    await tester.tap(find.bySemanticsLabel('Compare: setting A'));
    await tester.pump();
    expect((rack.chain.effects.first as BassEffect).gain, 4.5);
    await tester.tap(find.bySemanticsLabel('Compare: setting B'));
    await tester.pump();
    expect((rack.chain.effects.first as BassEffect).gain, -2);
  });

  testWidgets('Save as new names the chain in place', (tester) async {
    await pump(tester);
    await type(tester, 'Gain', '2');
    expect(find.bySemanticsLabel('Chain: Night, unsaved changes'), findsOne);
    await tester.tap(find.bySemanticsLabel('Save as a new chain'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'Late');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 100));
    expect(chains.chains['Late'], rack.chain.effects);
    expect(find.bySemanticsLabel('Chain: Late'), findsOneWidget);
    expect(notes.note?.message, 'Saved "Late"');
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('◂ ▸ load the saved chains', (tester) async {
    await pump(tester);
    chains.save('Flat', const [BassEffect()]);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Next chain'));
    await tester.pump();
    expect(rack.chain.effects, const [BassEffect()]);
    expect(find.bySemanticsLabel('Chain: Flat'), findsOneWidget);
  });

  testWidgets('a stage dragged on the wire moves, with its undo', (
    tester,
  ) async {
    await pump(tester);
    final from = tester.getCenter(find.text('Treble'));
    final to = tester.getCenter(find.text('Bass').first);
    final drag = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 10; i++) {
      await drag.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pump();
    expect(rack.chain.effects.first, isA<TrebleEffect>());
    expect(notes.note?.message, 'Moved Treble to 01');
    notes.note!.onUndo!();
    await tester.pump();
    expect(rack.chain.effects.first, isA<BassEffect>());
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('the slot between two stages adds there', (tester) async {
    await pump(tester);
    final compressor = tester.getRect(
      find.ancestor(
        of: find.text('Compressor'),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.height == 52,
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(compressor.center.dx, compressor.bottom + 3));
    await tester.pump();
    expect(find.text('Insert stage here'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Insert a stage here'));
    await tester.pump();
    await tester.tap(find.text('Crossfeed').first);
    await tester.pump();
    expect(rack.chain.effects[2], isA<CrossfeedEffect>());
  });

  testWidgets('Bypass is a toggle of the whole chain', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Bypass'));
    await tester.pump();
    expect(rack.bypass, isTrue);
    await tester.tap(find.bySemanticsLabel('Bypass'));
    await tester.pump();
    expect(rack.bypass, isFalse);
  });

  testWidgets('the bridge: the scan, ReplayGain to the target', (tester) async {
    await pump(
      tester,
      signal: const BoardSignal(
        target: -16,
        scan: LoudnessScan(
          state: LoudnessScanState.ready,
          integrated: -11.2,
          range: 7.4,
          truePeak: 1.05,
        ),
      ),
    );
    expect(find.bySemanticsLabel('ReplayGain −4.8 dB'), findsOneWidget);
    expect(find.bySemanticsLabel('True peak +0.4 dBTP'), findsOneWidget);
    expect(find.bySemanticsLabel('Target −16.0 LUFS'), findsOneWidget);
  });

  testWidgets('the compressor says what it takes off, live', (tester) async {
    await pump(
      tester,
      taps: (f, _, side) => f != AudioFilter.acompressor
          ? const Stream.empty()
          : boardTap(
              level: side == TapSide.pre ? (-6.0, -6.0) : (-9.0, -9.0),
              hold: side == TapSide.pre ? (-6.0, -6.0) : (-9.0, -9.0),
            ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining(RegExp(r'^−3\.\d GR · 4:1$')), findsOneWidget);
  });

  group('the text', () {
    test('a tone stage and the chain', () {
      expect(
        stageLine(const BassEffect(gain: 4.5, frequency: 120)),
        '+4.5 dB · 120 Hz',
      );
      expect(
        stageLine(const CrossfeedEffect(enabled: false, strength: 0.2)),
        'Off · 0.20',
      );
      final r = chainResponse(const [
        BassEffect(gain: 6, frequency: 100),
        TrebleEffect(enabled: false, gain: 6, frequency: 8000),
      ]);
      expect(r(20), closeTo(BiquadResponse.lowShelf(100, 6)(20), 1e-9));
      expect(r(15000), closeTo(0, 0.1));
      final (f, db) = chainPeak(r);
      expect(f, lessThan(60));
      expect(db, greaterThan(5));
    });

    test('the levels follow the taps, holds stay', () async {
      final c = StreamController<PcmFrame>();
      final l = StreamLevels(c.stream);
      for (var i = 0; i < 10; i++) {
        c.add(boardFrame(leftDb: -3, rightDb: -3));
      }
      for (var i = 0; i < 60; i++) {
        c.add(boardFrame(leftDb: -20, rightDb: -20));
      }
      await Future<void>.delayed(Duration.zero);
      expect(l.side.left, closeTo(-20, 0.5));
      expect(l.side.holdLeft, closeTo(-3, 0.5));
      l.resetHolds();
      expect(l.side.holdLeft, closeTo(-20, 0.5));
      await c.close();
      l.dispose();
    });
  });
}
