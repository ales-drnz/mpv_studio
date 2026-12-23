import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/meter_scale.dart';
import 'package:mpv_studio/features/now_playing/now_playing_page.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_parts.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

/// The meter card of a short window (the page of a 1024 by 700 one):
/// the three loudness boxes all show, none scrolled out of the card, and
/// the PPM's scale drops the labels it has no room for instead of
/// printing them over each other.
void main() {
  setUpAll(loadStudioFonts);

  Future<void> pumpPage(WidgetTester tester, Size size) => pumpStudio(
    tester,
    MapUiMemory(
      values: const {},
      child: Scaffold(
        body: TransportPresence(
          barShown: true,
          child: NowPlayingPage(player: playingTrack()),
        ),
      ),
    ),
    size: size,
  );

  for (final size in const [Size(784, 595), Size(852, 795), Size(1192, 795)]) {
    testWidgets('the loudness boxes fit the card at $size', (tester) async {
      await pumpPage(tester, size);
      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(MeterCard));
      final boxes = tester.getRect(find.byType(BoardLoudness));
      // The card's padding is 12 at its foot.
      expect(boxes.bottom, lessThanOrEqualTo(card.bottom - 12 + 0.5));
    });
  }

  testWidgets('a tall card keeps the board\'s stacked boxes', (tester) async {
    await pumpPage(tester, const Size(1192, 795));
    final loudness = tester.widget<BoardLoudness>(find.byType(BoardLoudness));
    expect(loudness.dense, isFalse);
    expect(
      tester.getSize(find.byType(BoardLoudness)).height,
      lessThanOrEqualTo(BoardLoudness.fullHeight),
    );
  });

  test('the PPM scale labels every mark on a tall card', () {
    expect(ppmScaleMarks(200, 12), BoardPpm.marks);
  });

  test('a short PPM scale drops the labels that would touch', () {
    for (final h in [40.0, 60.0, 70.0, 90.0]) {
      final kept = ppmScaleMarks(h, 12);
      expect(kept.first, 0);
      expect(kept.last, -60);
      for (var i = 1; i < kept.length; i++) {
        final gap =
            (ppmShareFromTop(kept[i].toDouble()) -
                ppmShareFromTop(kept[i - 1].toDouble())) *
            h;
        expect(gap, greaterThanOrEqualTo(12), reason: '$kept at $h');
      }
    }
  });
}
