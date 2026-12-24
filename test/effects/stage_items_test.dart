import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/param_names.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/stage_items.dart';
import 'package:mpv_studio/features/effects/stage_presets.dart';
import 'package:mpv_studio/generated/filter_catalog.dart';

/// What a stage's settings are to the user: every option of every filter
/// with a unit, a track and a name, and the filters that are lists of
/// bands, points or repeats taken apart and put back whole.
void main() {
  group('every option of every filter', () {
    test('a number goes to its track and back', () {
      for (final d in kRackCatalog) {
        final e = d.create();
        for (final p in d.params.whereType<DoubleParam>()) {
          final why = '${d.name}.${p.name}';
          final (lo, hi, log) = paramRange(p, e);
          expect(lo.isFinite && hi.isFinite && lo < hi, isTrue, reason: why);
          expect(!log || lo > 0, isTrue, reason: why);
          for (final t in [0.0, 0.25, 0.5, 1.0]) {
            final v = paramFrom(p, e, t);
            expect(v, inInclusiveRange(p.min, p.max), reason: why);
            expect(p.set(e, v), isA<AudioEffect>(), reason: why);
          }
          final mid = paramFrom(p, e, 0.5);
          final view = paramView(p, e);
          final step = view.show(mid).abs() * 0.02 + 0.6;
          expect(
            view.show(paramFrom(p, e, paramAt(p, e, mid))),
            closeTo(view.show(mid), step),
            reason: why,
          );
        }
      }
    });

    test('what a value shows is what typing it sets', () {
      for (final d in kRackCatalog) {
        final e = d.create();
        for (final p in d.params.whereType<DoubleParam>()) {
          final text = paramText(p, e);
          if (text == '−∞') continue;
          final v = paramParse(p, e, text.replaceAll('−', '-'));
          expect(v, isNotNull, reason: '${d.name}.${p.name} "$text"');
          expect(
            paramText(p, p.set(e, v!)),
            text,
            reason: '${d.name}.${p.name}',
          );
        }
      }
    });

    test('has a name of its own, without FFmpeg underscores', () {
      for (final d in kRackCatalog) {
        final (main, rest) = boardParams(d, e: d.create());
        final names = [
          for (final p in [...main, ...rest]) paramLabel(p.name, d.filter),
        ];
        expect(names.toSet().length, names.length, reason: '${d.name}: $names');
        for (final n in names) {
          expect(n, isNot(contains('_')), reason: d.name);
        }
        expect(d.title, isNot(d.name), reason: 'the title of ${d.name}');
      }
    });

    test('offers a choice once, under different names', () {
      for (final d in kRackCatalog) {
        final e = d.create();
        for (final p in d.params.whereType<EnumParam>()) {
          final names = [
            for (final o in choicesOf(p, p.get(e)))
              optionLabel(p, o.label, d.filter),
          ];
          expect(
            names.toSet().length,
            names.length,
            reason: '${d.name}.${p.name}: $names',
          );
        }
      }
    });

    test('nothing the board has is out of reach', () {
      for (final d in kRackCatalog) {
        final e = d.create();
        final (main, rest) = boardParams(d, e: e);
        final (pm, pr) = boardParams(d, e: e, phone: true);
        expect(
          {
            for (final p in [...pm, ...pr]) p.name,
          },
          {
            for (final p in [...main, ...rest]) p.name,
          },
          reason: '${d.name}: the phone has what the desktop has',
        );
      }
    });
  });

  group('the items of a stage', () {
    T item<T extends AudioEffect>(AudioEffect e, int i, String name, double v) {
      final p = stageItems(e)!.params(i).firstWhere((p) => p.name == name);
      return (p as DoubleParam).set(e, v) as T;
    }

    test('a band of the parametric EQ keeps its Q as it moves', () {
      AudioEffect e = stageItems(const AnequalizerEffect())!.add();
      e = item<AnequalizerEffect>(e, 0, 'q', 2);
      e = item<AnequalizerEffect>(e, 0, 'gain', -6);
      final eq = item<AnequalizerEffect>(e, 0, 'frequency', 4000);
      expect(eq.bands.single.q, closeTo(2, 1e-6));
      expect(eq.bands.single.gain, -6);
      // One for each channel, or only the left would have it.
      expect(eq.params.split('|').length, 2);
      expect(stageResponse(eq)!(4000), closeTo(-6, 0.05));
    });

    test('new ones go where there is room', () {
      AudioEffect e = const AnequalizerEffect();
      for (var i = 0; i < 4; i++) {
        e = stageItems(e)!.add();
      }
      final hz = [for (final b in (e as AnequalizerEffect).bands) b.frequency];
      expect(hz.toSet().length, 4);
      expect(hz.every((f) => f > 20 && f < 20000), isTrue);
    });

    test("the compander's own curve is read, bars and all", () {
      const c = CompandEffect();
      expect(
        [for (final p in compandPoints(c)) (p.inDb, p.outDb)],
        [(-70, -70), (-60, -20), (1, 0)],
      );
      expect(stageTransfer(c)!.out(-60), closeTo(-20, 0.05));
      expect(stageTransfer(c)!.out(-30), greaterThan(-20));
      final moved = item<CompandEffect>(c, 1, 'out', -40);
      expect(stageTransfer(moved)!.out(-60), closeTo(-40, 0.05));
      // A point stays between the ones beside it.
      final held = item<CompandEffect>(c, 1, 'in', -5);
      expect(compandPoints(held)[1].inDb, closeTo(-5, 0.01));
      final past = item<CompandEffect>(c, 1, 'in', -90);
      expect(compandPoints(past)[1].inDb, greaterThan(-70));
    });

    test('repeats and voices come and go together, one always left', () {
      final echo = stageItems(const AechoEffect())!.add() as AechoEffect;
      expect(echo.delays.split('|').length, 2);
      expect(echo.decays.split('|').length, 2);
      expect(stageItems(const AechoEffect())!.least, 1);
      final voice = stageItems(
        ChorusEffect(delays: '50', decays: '0.4', depths: '2', speeds: '0.25'),
      )!;
      final two = voice.add() as ChorusEffect;
      for (final s in [two.delays, two.decays, two.depths, two.speeds]) {
        expect(s.split('|').length, 2);
      }
    });

    test('bands with more to them than controls stay as written', () {
      final own = stageItems(const McompandEffect())!;
      expect(own.locked, isTrue);
      expect(own.count, 5);
      final plain = const McompandEffect().withBands(const [
        McompandBand(
          thresholdDb: -24,
          ratio: 3,
          attackSeconds: 0.005,
          releaseSeconds: 0.1,
          kneeDb: 6,
          makeupDb: 2,
          crossoverHz: 200,
        ),
        McompandBand(
          thresholdDb: -30,
          ratio: 2,
          attackSeconds: 0.005,
          releaseSeconds: 0.1,
          kneeDb: 6,
          makeupDb: 0,
          crossoverHz: 22000,
        ),
      ]);
      expect(stageItems(plain)!.locked, isFalse);
      final next = item<McompandEffect>(plain, 1, 'ratio', 6);
      expect(next.bands[1].ratio, closeTo(6, 0.05));
      expect(next.bands[0].makeupDb, closeTo(2, 0.05));
    });
  });

  test('a padding always ends', () {
    final d = descriptorNamed('apad')!;
    DoubleParam p(String n) =>
        d.params.firstWhere((p) => p.name == n) as DoubleParam;
    var e = d.create() as ApadEffect;
    expect(e.padDur, const Duration(seconds: 1));
    e = p('whole_dur').set(e, 30) as ApadEffect;
    expect(e.wholeDur, const Duration(seconds: 30));
    expect(e.padDur, lessThan(Duration.zero), reason: 'FFmpeg takes one');
    e = p('whole_dur').set(e, 0) as ApadEffect;
    expect(e.padDur, Duration.zero, reason: 'not endless');
  });

  test('the item added is known by where it sits, not by the last place', () {
    const e = CompandEffect(points: '-70/-60 -20/-14 0/-6');
    final next = stageItems(e)!.add();
    final at = addedItem(e, next)!;
    final points = (next as CompandEffect).transferPoints;
    expect(points, hasLength(4));
    expect([-70, -20, 0], isNot(contains(points[at].inDb)));
    expect(at, lessThan(3));
    expect(addedItem(e, e), isNull);
  });

  test('a stage says which of its mandatory settings are blank', () {
    const e = ArnndnEffect(model: ' ');
    expect(missingOptions(e), ['model']);
    expect(stageReady(e), isFalse);
    expect(stageReady(e.copyWith(model: '/m.rnnn')), isTrue);
    expect(missingOptions(const RawAudioEffect('')), isEmpty);
    expect(stageReady(const RawAudioEffect('')), isFalse);
    expect(stageReady(const RawAudioEffect('anull')), isTrue);
  });
}
