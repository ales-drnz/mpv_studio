import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// The Effects board keeps the chain's name on what plays, gives the
/// stage picked its meters, reads the input where audio runs, stops its
/// taps while hidden, and its toasts' Undo take back only their change.
void main() {
  setUpAll(loadStudioFonts);

  late RackController rack;
  late StatusNotes notes;
  late MemoryChainLibrary chains;

  /// The taps listened to now: filter, instance and side, once for each
  /// listener.
  final live = <(AudioFilter, int, TapSide)>[];
  late StreamController<PcmFrame> pcm;
  late StreamController<Loudness> loudness;
  late ValueNotifier<bool> visible;

  const night = [
    BassEffect(gain: 4.5, frequency: 120),
    AcompressorEffect(ratio: 4),
    TrebleEffect(gain: -1.5, frequency: 8000),
  ];
  const flat = [BassEffect()];

  Stream<PcmFrame> tap(AudioFilter f, int instance, TapSide side) {
    final key = (f, instance, side);
    late final StreamController<PcmFrame> c;
    c = StreamController<PcmFrame>(
      onListen: () => live.add(key),
      onCancel: () => live.remove(key),
    );
    return c.stream;
  }

  Future<void> pump(
    WidgetTester tester, {
    List<AudioEffect> stages = night,
    Map<String, List<AudioEffect>> saved = const {'Night': night},
  }) async {
    live.clear();
    rack = RackController(FakeEngine(stages));
    addTearDown(rack.dispose);
    notes = StatusNotes();
    addTearDown(notes.dispose);
    chains = MemoryChainLibrary(initial: saved);
    pcm = StreamController<PcmFrame>.broadcast();
    addTearDown(pcm.close);
    loudness = StreamController<Loudness>.broadcast();
    addTearDown(loudness.close);
    visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: ValueListenableBuilder(
              valueListenable: visible,
              builder: (context, shown, child) => Visibility(
                visible: shown,
                maintainState: true,
                child: child!,
              ),
              child: RackEnvironment(
                taps: tap,
                pcm: pcm.stream,
                spectrum: const SpectrumSettings(),
                loudness: loudness.stream,
                child: SignalChainView(rack: rack, chains: chains),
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

  Finder chainName(String name, {bool dirty = false}) => find.bySemanticsLabel(
    dirty ? 'Chain: $name, unsaved changes' : 'Chain: $name',
  );

  group('the chain\'s name', () {
    testWidgets('a chain loaded from elsewhere names it; Save keeps the '
        'other', (tester) async {
      await pump(tester, saved: {'Night': night, 'Flat': flat});
      expect(chainName('Night'), findsOneWidget);
      // As the Chains popover loads one.
      rack.replaceAll(flat);
      await tester.pump();
      expect(chainName('Flat'), findsOneWidget);
      rack.edit(rack.chain.stages.first.id, const BassEffect(gain: 2));
      await tester.pump();
      expect(chainName('Flat', dirty: true), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Save the chain'));
      await tester.pump();
      expect(chains.chains['Night'], night);
      expect(chains.chains['Flat'], const [BassEffect(gain: 2)]);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('a chain pasted is untitled: Save asks for a name', (
      tester,
    ) async {
      await pump(tester);
      rack.replaceAll(const [CrossfeedEffect(), BassEffect(gain: 1)]);
      await tester.pump();
      expect(chainName('Untitled chain', dirty: true), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Save the chain'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(chains.chains['Night'], night);
      expect(find.byType(TextField), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('undoing a load brings the name back', (tester) async {
      await pump(tester, saved: {'Night': night, 'Flat': flat});
      rack.edit(rack.chain.stages.first.id, const BassEffect(gain: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(chainName('Night', dirty: true), findsOneWidget);
      rack.replaceAll(flat);
      await tester.pump(const Duration(seconds: 1));
      expect(chainName('Flat'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rack-undo')));
      await tester.pump();
      expect(rack.chain.effects.first, const BassEffect(gain: 1));
      expect(chainName('Night', dirty: true), findsOneWidget);
      // Undo of a value edit keeps the name.
      await tester.tap(find.byKey(const ValueKey('rack-undo')));
      await tester.pump();
      expect(rack.chain.effects, night);
      expect(chainName('Night'), findsOneWidget);
    });

    testWidgets('a chain none of the saved ones is untitled', (tester) async {
      await pump(tester, stages: flat);
      expect(chainName('Untitled chain', dirty: true), findsOneWidget);
    });
  });

  group('the meters', () {
    testWidgets('the stage picked gets its taps, past the sixth', (
      tester,
    ) async {
      await pump(
        tester,
        stages: [for (var i = 0; i < 8; i++) BassEffect(gain: i.toDouble())],
        saved: const {},
      );
      expect(live, contains((AudioFilter.bass, 0, TapSide.post)));
      // Of the last one only its end is read, for the bridge.
      expect(live, contains((AudioFilter.bass, 7, TapSide.post)));
      expect(live, isNot(contains((AudioFilter.bass, 6, TapSide.post))));
      rack.open(rack.chain.stages.last.id, only: true);
      await tester.pump();
      expect(live, contains((AudioFilter.bass, 7, TapSide.pre)));
      expect(live, contains((AudioFilter.bass, 7, TapSide.post)));
      final stages = live
          .where((t) => t.$3 == TapSide.post)
          .map((t) => t.$2)
          .toSet();
      expect(stages, hasLength(6));
    });

    testWidgets('the input is read before the first stage that plays', (
      tester,
    ) async {
      await pump(tester);
      expect(live, contains((AudioFilter.bass, 0, TapSide.pre)));
      rack.setEnabled(rack.chain.stages.first.id, false);
      await tester.pump();
      expect(live, isNot(contains((AudioFilter.bass, 0, TapSide.pre))));
      expect(live, contains((AudioFilter.acompressor, 0, TapSide.pre)));
      // Bypassed nothing plays: the bridge reads the output, no tap.
      rack.setBypass(true);
      await tester.pump();
      expect(live.where((t) => t.$3 == TapSide.pre), isEmpty);
      expect(pcm.hasListener, isTrue);
    });

    testWidgets('a hidden page runs no tap, meter or loudness', (tester) async {
      await pump(tester);
      expect(live, isNotEmpty);
      expect(loudness.hasListener, isTrue);
      visible.value = false;
      await tester.pump();
      expect(live, isEmpty);
      expect(loudness.hasListener, isFalse);
      visible.value = true;
      await tester.pump();
      expect(live, isNotEmpty);
    });
  });

  group('undo', () {
    testWidgets('a move\'s Undo leaves a later change alone', (tester) async {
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
      await tester.pump(const Duration(seconds: 1));
      expect(notes.note?.message, 'Moved Treble to 01');
      final undo = notes.note!.onUndo!;
      final bass = rack.chain.stages.firstWhere((s) => s.effect is BassEffect);
      rack.edit(bass.id, const BassEffect(gain: -3, frequency: 120));
      await tester.pump(const Duration(seconds: 1));
      undo();
      await tester.pump();
      expect(rack.chain.effects.first, isA<TrebleEffect>());
      expect(rack.chain.effects[1], const BassEffect(gain: -3, frequency: 120));
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('a move right after an edit is a step of its own', (
      tester,
    ) async {
      await pump(
        tester,
        stages: const [BassEffect(gain: 1), BassEffect(gain: 2)],
        saved: const {},
      );
      final first = rack.chain.stages.first.id;
      rack.edit(first, const BassEffect(gain: 5));
      await tester.pump(const Duration(milliseconds: 100));
      rack.move(0, 1);
      await tester.pump(const Duration(milliseconds: 100));
      expect(rack.chain.effects, const [
        BassEffect(gain: 2),
        BassEffect(gain: 5),
      ]);
      await tester.tap(find.byKey(const ValueKey('rack-undo')));
      await tester.pump();
      expect(rack.chain.effects, const [
        BassEffect(gain: 5),
        BassEffect(gain: 2),
      ]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a paste\'s Undo leaves a later change alone', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {
                'text': chainToText(const [CrossfeedEffect()]),
              }
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(tester);
      await tester.tap(find.byTooltip('Chain actions'));
      await tester.pump(const Duration(seconds: 1));
      // The menu's item, picked as a tap on it would.
      final item = find.text('Paste from clipboard').last;
      Navigator.of(tester.element(item)).pop(
        tester
            .widget<PopupMenuItem<Object?>>(
              find.ancestor(
                of: item,
                matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
              ),
            )
            .value,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(notes.note?.message, 'Pasted a chain of 1');
      final undo = notes.note!.onUndo!;
      rack.edit(
        rack.chain.stages.single.id,
        const CrossfeedEffect(strength: 0.6),
      );
      await tester.pump(const Duration(seconds: 1));
      undo();
      await tester.pump();
      expect(rack.chain.effects, const [CrossfeedEffect(strength: 0.6)]);
      await tester.pump(const Duration(seconds: 9));
    });
  });
}
