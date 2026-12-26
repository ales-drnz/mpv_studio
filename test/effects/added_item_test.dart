import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_text.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/stage_items.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';
import 'rack_harness.dart';

/// A stage with one band, point or repeat more than a new one has.
void main() {
  setUpAll(loadStudioFonts);
  const lists = [
    AudioFilter.anequalizer,
    AudioFilter.firequalizer,
    AudioFilter.aecho,
    AudioFilter.chorus,
    AudioFilter.compand,
    AudioFilter.mcompand,
  ];
  AudioEffect grown(AudioFilter f, int by) {
    final d = descriptorOf(f)!;
    var e = d.setEnabled(d.create(), true);
    for (var i = 0; i < by; i++) {
      e = stageItems(e)!.add();
    }
    return e;
  }

  for (final f in lists) {
    test('${f.name}: what an added item changed can be told', () {
      final e = grown(f, 3);
      final items = stageItems(e)!;
      for (var i = 0; i < items.count; i++) {
        for (final p in items.params(i)) {
          expect(() => paramChanged(p, e), returnsNormally, reason: p.name);
        }
      }
    });

    testWidgets('${f.name}: the page opens with items added', (tester) async {
      await pumpRack(
        tester,
        FakeEngine([grown(f, 2)]),
        size: const Size(1440, 900),
        before: (rack) => rack.open(rack.chain.stages.single.id),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  }
}
