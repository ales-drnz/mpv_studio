import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/board_transfer_graph.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/board/fx_parts.dart';
import 'package:mpv_studio/features/effects/board/stage_browser.dart';
import 'package:mpv_studio/features/effects/board/stage_inspector.dart';
import 'package:mpv_studio/features/effects/board/stage_levels.dart';
import 'package:mpv_studio/features/effects/board/stage_preview.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/features/effects/widgets/impulse_editors.dart';
import 'package:mpv_studio/features/effects/widgets/stereo_scope.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/widgets/meta_line.dart';

import '../board/board_signal.dart';
import '../support/fake_engine.dart';
import '../support/finders.dart';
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
    Stream<Loudness>? loudness,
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
              loudness: loudness ?? const Stream.empty(),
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

  Finder value(String label) => find.byWidgetPredicate(
    (w) => w is EditableValue && w.label.split(',').first == label,
  );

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
    expect(findMeta(['lavfi-bass', 'low shelf', '01 / 03']), findsOneWidget);
    await tester.tap(find.text('Treble'));
    await tester.pump();
    expect(findMeta(['lavfi-treble', 'high shelf', '03 / 03']), findsOneWidget);
  });

  testWidgets('a value typed in place sets the stage', (tester) async {
    await pump(tester);
    await type(tester, 'Frequency', '150');
    expect((rack.chain.effects.first as BassEffect).frequency, 150);
    expect(findMeta(['+4.5 dB', '150 Hz']), findsOneWidget);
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
    await tester.pump(const Duration(seconds: 9));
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

  testWidgets('the readings follow the meter, and go when it goes off', (
    tester,
  ) async {
    final loud = StreamController<Loudness>.broadcast();
    addTearDown(loud.close);
    await pump(tester, loudness: loud.stream);
    rack.setMeter(true);
    await tester.pump(const Duration(milliseconds: 300));
    Finder short(String v) => find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.label == 'Short-term loudness' &&
          w.properties.value == v,
    );
    loud.add(const Loudness(momentary: -17, shortTerm: -18.3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(short('-18.3 LUFS'), findsOneWidget);
    loud.add(const Loudness(momentary: -17, shortTerm: -12.5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(short('-12.5 LUFS'), findsOneWidget);
    rack.setMeter(false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(short('none'), findsOneWidget);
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
    // By the compressor's own gain computer on what goes in: its RMS, 12
    // dB down on these frames, 5.8 dB over the threshold at 4 to 1.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is MetaLine &&
            RegExp(r'^−4\.\d GR, 4:1$').hasMatch(w.parts.join(', ')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the compressor shows decibels and takes them typed', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Compressor'));
    await tester.pump();
    expect(find.text('−18.1'), findsOneWidget);
    await type(tester, 'Threshold', '-24');
    final c = rack.chain.effects[1] as AcompressorEffect;
    expect(20 * math.log(c.threshold) / math.ln10, closeTo(-24, 0.01));
    await type(tester, 'Makeup', '3');
    expect(
      20 *
          math.log((rack.chain.effects[1] as AcompressorEffect).makeup) /
          math.ln10,
      closeTo(3, 0.01),
    );
  });

  testWidgets('the threshold drags on the transfer curve', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Compressor'));
    await tester.pump();
    final graph = tester.getRect(find.byType(BoardTransferGraph));
    // From the threshold's line to the middle of the input axis (−30).
    final x18 = graph.left + 34 + (graph.width - 46) * 42 / 60;
    final x30 = graph.left + 34 + (graph.width - 46) * 30 / 60;
    await tester.dragFrom(Offset(x18, graph.top + 30), Offset(x30 - x18, 0));
    await tester.pump();
    final c = rack.chain.effects[1] as AcompressorEffect;
    expect(20 * math.log(c.threshold) / math.ln10, closeTo(-30, 1));
  });

  testWidgets('a removed stage leaves its place, with an undo', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.text('Compressor')),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    // The menu's item, picked as a tap on it would.
    Navigator.of(tester.element(find.text('Remove').last)).pop(
      tester
          .widget<PopupMenuItem<Object?>>(
            find.ancestor(
              of: find.text('Remove').last,
              matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
            ),
          )
          .value,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(rack.chain.effects.length, 2);
    expect(find.text('Compressor removed'), findsOneWidget);
    expect(notes.note?.message, 'Removed Compressor from Night');
    await tester.tap(find.bySemanticsLabel('Undo: put it back'));
    await tester.pump();
    expect(rack.chain.effects[1], isA<AcompressorEffect>());
    expect(find.text('Compressor removed'), findsNothing);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('Shift+Enter renames the saved chain instead', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Save as a new chain'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'Evening');
    await tester.pump();
    expect(find.textContaining('Name is free'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(chains.chains.keys, ['Evening']);
    expect(find.bySemanticsLabel('Chain: Evening'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
  });

  group('the stage browser', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.bySemanticsLabel('Add stage'));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('searches, previews at the slot, Enter inserts', (
      tester,
    ) async {
      addTearDown(() => recentStages.value = const []);
      await pump(tester);
      await open(tester);
      await tester.enterText(find.byType(TextField).last, 'crossf');
      await tester.pump();
      expect(
        find.bySemanticsLabel(
          RegExp('^Preview: Crossfeed at 04, after Treble'),
        ),
        findsOne,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(rack.chain.effects.last, isA<CrossfeedEffect>());
      expect(find.byType(StageBrowser), findsNothing);
      expect(recentStages.value.first, 'crossfeed');
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('the arrows move the focus; Esc closes', (tester) async {
      await pump(tester);
      await open(tester);
      await tester.enterText(find.byType(TextField).last, 'comp');
      await tester.pump();
      final first = tester.widget<StagePreview>(find.byType(StagePreview)).d;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final second = tester.widget<StagePreview>(find.byType(StagePreview)).d;
      expect(second, isNot(first));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(StageBrowser), findsNothing);
      expect(rack.chain.effects.length, 3);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('its note on the keys goes when it closes', (tester) async {
      await pump(tester);
      await open(tester);
      expect(notes.note?.message, startsWith('Browsing '));
      await tester.enterText(find.byType(TextField).last, 'comp');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byType(StageBrowser), findsNothing);
      expect(notes.note, isNull);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('Replace swaps the stage before the slot', (tester) async {
      addTearDown(() => recentStages.value = const []);
      await pump(tester);
      await open(tester);
      await tester.enterText(find.byType(TextField).last, 'crossf');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Replace Treble'));
      await tester.pump();
      expect(rack.chain.effects.length, 3);
      expect(rack.chain.effects.last, isA<CrossfeedEffect>());
      await tester.pump(const Duration(seconds: 9));
    });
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
      // FFmpeg's default width leaves a little over the gain's own 6 dB
      // off: the whole of it is at the foot.
      expect(r(20), closeTo(6, 0.2));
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

  testWidgets('a line of text has the panel to itself', (tester) async {
    await pump(tester, stages: const [CompandEffect()]);
    final attacks = tester.getRect(
      find.byWidgetPredicate((w) => w is EditableValue && w.free).first,
    );
    final panel = tester.getRect(find.byType(StageInspector));
    expect(attacks.width, greaterThan(panel.width * 0.85));
  });

  testWidgets('a stage with no settings says so, under its display', (
    tester,
  ) async {
    await pump(tester, stages: const [EarwaxEffect()]);
    final panel = tester.getRect(find.byType(StageInspector));
    final scope = tester.getRect(find.byType(StereoScope));
    final note = tester.getRect(find.textContaining('has no settings'));
    // The card's scroll bar has 16 at the right to itself.
    expect(note.center.dx, moreOrLessEquals(panel.center.dx, epsilon: 9));
    expect(note.top, greaterThan(scope.bottom));
  });

  testWidgets('a convolution and a headphone stage show their editors', (
    tester,
  ) async {
    const ir = ImpulseResponse(
      path: '/irs/plate.wav',
      format: ImpulseResponseFormat.wav,
      sampleRate: 48000,
      channels: 2,
      frames: 28800,
    );
    await pump(
      tester,
      stages: const [
        ConvolutionEffect(ir, mix: 0.4),
        HeadphoneEffect(
          map: [HeadphoneSpeaker.frontLeft, HeadphoneSpeaker.frontRight],
          hrirs: [ir, ir],
        ),
      ],
    );
    expect(find.byType(ConvolutionEditor), findsOneWidget);
    expect(find.text('Mix'), findsOneWidget);
    await tester.tap(find.text('Headphones').first);
    await tester.pump();
    expect(find.byType(HeadphoneEditor), findsOneWidget);
    expect(find.text('Speakers'), findsOneWidget);
  });
}
