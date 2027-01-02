import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_inspector.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/effects_codec.dart';
import 'package:mpv_studio/features/effects/impulse_stages.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/runtime_params.dart';
import 'package:mpv_studio/features/effects/widgets/impulse_editors.dart';
import 'package:mpv_studio/ui/glyphs.dart';
import 'package:mpv_studio/ui/widgets/controls.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'rack_harness.dart';

// The name the kit gives its copy of assets/irs/room.wav.
const _roomCopy =
    '/run/user/1000/mpv_audio_kit_assets_770dccc9/'
    'mpv_asset_f95a0d33_assets_irs_room.wav';

ImpulseResponse ir(String path, {int channels = 2, int? mask}) =>
    ImpulseResponse(
      path: path,
      format: ImpulseResponseFormat.wav,
      sampleRate: 48000,
      channels: channels,
      frames: 28800,
      channelMask: mask,
    );

const _stereo = [HeadphoneSpeaker.frontLeft, HeadphoneSpeaker.frontRight];

List<AudioEffect> roundTrip(List<AudioEffect> fx) =>
    EffectsCodec.decode(jsonDecode(jsonEncode(EffectsCodec.encode(fx))));

void main() {
  setUpAll(loadStudioFonts);

  group('codec', () {
    test('a convolution stage comes back whole', () {
      final c = ConvolutionEffect(
        ir('/music/irs/plate.wav', channels: 4, mask: 0x33),
        gainDb: -6.5,
        mix: 0.3,
        enabled: false,
      );
      expect(roundTrip([c]), [c]);
    });

    test('a headphone stage comes back whole', () {
      final h = HeadphoneEffect(
        map: kSpeakerSets['5.1']!,
        hrirs: [ir('/hrir/kemar.wav', channels: 12)],
        format: HeadphoneHrirFormat.multichannel,
        gainDb: 3,
        lfeGainDb: -4,
        processing: HeadphoneProcessing.time,
      );
      expect(roundTrip([h]), [h]);
    });

    test('a stage it cannot read is skipped, the rest kept', () {
      final chain = EffectsCodec.decode({
        'version': 2,
        'chain': [
          {
            'stage': 'convolution',
            'ir': {'path': 1},
          },
          {
            'stage': 'headphone',
            'map': ['XX'],
            'hrirs': <Object>[],
          },
          {'raw': 'lavfi-aecho', 'enabled': true},
        ],
      });
      expect(chain, [const RawAudioEffect('lavfi-aecho')]);
    });
  });

  group('bundled responses', () {
    test('a copy the kit made is known by its name', () {
      expect(bundledAssetOf(_roomCopy), 'assets/irs/room.wav');
      expect(irName(ir(_roomCopy)), 'Room');
      expect(
        bundledAssetOf(r'C:\Temp\mpv_asset_ff_assets_irs_head_FL.wav'),
        'assets/irs/head_FL.wav',
      );
      // Another app's asset of the same file name is not one.
      expect(bundledAssetOf('/tmp/mpv_asset_ff_sounds_room.wav'), isNull);
    });

    test('a file of the user named like one is not a copy', () {
      expect(bundledAssetOf('/home/me/room.wav'), isNull);
      expect(irName(ir('/home/me/room.wav')), 'room.wav');
    });

    test('every speaker set has a bundled response per speaker', () {
      for (final set in kSpeakerSets.values) {
        for (final s in set) {
          expect(bundledHrirAsset(s), isNotNull, reason: s.name);
        }
      }
    });
  });

  test('a new convolution stage starts at the level of its response', () {
    const loud = ImpulseResponse(
      path: _roomCopy,
      format: ImpulseResponseFormat.wav,
      sampleRate: 48000,
      channels: 2,
      frames: 28800,
      analysis: ImpulseResponseAnalysis(
        latencySamples: 0,
        phase: ImpulseResponsePhase.minimum,
        peakGainDb: 11.6,
        dcGainDb: 3,
        l1GainDb: 20,
      ),
    );
    final c = convolutionStageOn(loud);
    expect(c.gainDb, closeTo(-11.6, 1e-9));
    expect(c.mix, 0.5);
    expect(convolutionStageOn(ir('/flat.wav')).gainDb, 0);
  });

  group('after a restart', () {
    test('a chain whose files are there is left as it is', () async {
      final chain = [ConvolutionEffect(ir('/a.wav'))];
      expect(impulseFilesMissing(chain, exists: (_) => true), isFalse);
      expect(await restoreImpulseFiles(chain, exists: (_) => true), chain);
    });

    test('a stage whose own file is gone comes back off', () async {
      final gone = <String>[];
      final chain = [
        ConvolutionEffect(ir('/gone.wav')),
        HeadphoneEffect(map: _stereo, hrirs: [ir('/l.wav'), ir('/gone2.wav')]),
        const RawAudioEffect('lavfi-aecho'),
      ];
      expect(impulseFilesMissing(chain, exists: (p) => p == '/l.wav'), isTrue);
      final back = await restoreImpulseFiles(
        chain,
        exists: (p) => p == '/l.wav',
        onGone: gone.add,
      );
      expect(back.map((e) => e.enabled), [false, false, true]);
      expect(gone, ['/gone.wav', '/gone2.wav']);
    });
  });

  test('gain and mix of a convolution move live, its response does not', () {
    final c = ConvolutionEffect(ir('/a.wav'));
    expect(changesLive(c, c.copyWith(gainDb: -3, mix: 0.2)), isTrue);
    expect(changesLive(c, c.copyWith(ir: ir('/b.wav'))), isFalse);
    final h = HeadphoneEffect(map: _stereo, hrirs: [ir('/l'), ir('/r')]);
    expect(changesLive(h, h.copyWith(gainDb: 2)), isFalse);
  });

  test('the rack names and switches both stages', () {
    final c = ConvolutionEffect(ir(_roomCopy), mix: 0.5);
    final h = HeadphoneEffect(map: _stereo, hrirs: [ir('/l'), ir('/r')]);
    expect(stageTitle(c), 'Convolution');
    expect(stageSubtitle(c), 'Room');
    expect(stageTitle(h), 'Headphones');
    expect(stageSubtitle(h), 'Stereo · l');
    expect(withEnabled(c, false).enabled, isFalse);
    expect(withEnabled(h, false).enabled, isFalse);
    expect(stageLine(c), 'Room · 50% wet');
    expect(stageGlyph(c), Glyphs.wave);
    expect(stageGlyph(h), Glyphs.headphones);
  });

  group('editors', () {
    Future<List<(AudioEffect, bool)>> pump(
      WidgetTester tester,
      AudioEffect e,
    ) async {
      final changes = <(AudioEffect, bool)>[];
      await pumpStudio(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: impulseEditorOf(
                e,
                onChange: (next, {live = false}) => changes.add((next, live)),
                onEnd: () {},
                onError: (_) {},
              ),
            ),
          ),
        ),
      );
      return changes;
    }

    testWidgets('the convolution editor moves its mix live', (tester) async {
      final changes = await pump(
        tester,
        ConvolutionEffect(ir(_roomCopy), mix: 0.5),
      );
      expect(find.text('Room'), findsOneWidget);
      expect(find.text('Guitar cabinet'), findsOneWidget);
      final mix = find.byType(AppSlider).at(1);
      await tester.drag(mix, const Offset(-400, 0));
      // Past the slider's double-tap window.
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(changes, isNotEmpty);
      final (last, live) = changes.last;
      expect((last as ConvolutionEffect).mix, lessThan(0.5));
      expect(live, isTrue);
    });

    testWidgets('the LFE gain shows only with an LFE speaker', (tester) async {
      await pump(
        tester,
        HeadphoneEffect(map: _stereo, hrirs: [ir('/l'), ir('/r')]),
      );
      expect(find.text('LFE gain'), findsNothing);
      await pump(
        tester,
        HeadphoneEffect(
          map: kSpeakerSets['5.1']!,
          hrirs: [ir('/h.wav', channels: 12)],
          format: HeadphoneHrirFormat.multichannel,
        ),
      );
      expect(find.text('LFE gain'), findsOneWidget);
    });

    testWidgets('a speaker set the file cannot hold is refused', (
      tester,
    ) async {
      final errors = <String>[];
      final changes = <AudioEffect>[];
      await pumpStudio(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HeadphoneEditor(
              effect: HeadphoneEffect(
                map: kSpeakerSets['5.1']!,
                hrirs: [ir('/h.wav', channels: 12)],
                format: HeadphoneHrirFormat.multichannel,
              ),
              onChange: (next, {live = false}) => changes.add(next),
              onEnd: () {},
              onError: errors.add,
            ),
          ),
        ),
      );
      await tester.tap(find.text('7.1'));
      await tester.pump();
      expect(changes, isEmpty);
      expect(errors.single, contains('16 channels'));
    });
  });

  testWidgets('an open convolution stage in the rack shows its editor', (
    tester,
  ) async {
    final engine = FakeEngine([ConvolutionEffect(ir(_roomCopy))]);
    await pumpRack(tester, engine, size: const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(find.byType(StageInspector), findsOneWidget);
    expect(find.byType(ConvolutionEditor), findsOneWidget);
    expect(find.text('Mix'), findsOneWidget);
  });
}
