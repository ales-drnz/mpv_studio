import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_waveform.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/board_wave_painter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform_card.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

void main() {
  setUpAll(loadStudioFonts);

  Finder drawing() => find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is BoardWavePainter,
    skipOffstage: false,
  );

  // It used to stop short of both sides, so that a zoomed waveform was cut
  // in the middle of its own card.
  for (final (size, card) in [
    ('1440x900', WaveformCard),
    ('412x915', PhoneWaveform),
  ]) {
    testWidgets('the waveform reaches both sides of the $card', (tester) async {
      await pumpPlayback(tester, playingTrack(), size: studioSize(size));
      final box = tester.getRect(find.byType(card, skipOffstage: false));
      final wave = tester.getRect(drawing());
      expect(wave.left, moreOrLessEquals(box.left, epsilon: 0.1));
      expect(wave.right, moreOrLessEquals(box.right, epsilon: 0.1));
    });
  }

  test('the head of the playhead is whole at both ends', () {
    for (final x in [0.0, 3.0, 200.0, 398.0, 400.0]) {
      final head = playheadHead(x, 400).getBounds();
      expect(head.left, greaterThanOrEqualTo(0), reason: '$x');
      expect(head.right, lessThanOrEqualTo(400), reason: '$x');
      expect(head.width, moreOrLessEquals(BoardWavePainter.headWidth));
    }
  });
}
