import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_meters.dart';
import 'package:mpv_studio/features/now_playing/playback_scope.dart';
import 'package:mpv_studio/features/now_playing/widgets/board_meters.dart';
import 'package:mpv_studio/features/now_playing/widgets/chapter_lane.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_meter.dart';
import 'package:mpv_studio/features/now_playing/widgets/waveform/waveform_viewport.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

void main() {
  setUpAll(loadStudioFonts);

  Future<void> pumpReadings(WidgetTester tester, double width) => pumpStudio(
    tester,
    Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: PlaybackScope(
              player: playingTrack(),
              child: const PhoneReadings(),
            ),
          ),
        ),
      ),
    ),
    size: const Size(1000, 900),
  );

  Rect box(WidgetTester tester, String label) => tester.getRect(
    find.ancestor(of: find.text(label), matching: find.byType(MeterBox)),
  );

  // A phone used to have a table for the level and boxes with the unit for
  // the loudness, a wide window boxes for both.
  for (final width in [316.0, 348.0, 640.0]) {
    testWidgets('the level and the loudness share their rows at $width', (
      tester,
    ) async {
      await pumpReadings(tester, width);
      expect(tester.takeException(), isNull);
      final peak = box(tester, 'Peak'), rms = box(tester, 'RMS');
      final whole = box(tester, 'Whole file');
      expect(find.byType(MeterBox), findsNWidgets(6));
      expect(whole.top, moreOrLessEquals(rms.top, epsilon: 0.1));
      expect(whole.size.height, moreOrLessEquals(peak.height, epsilon: 0.1));
      expect(whole.right, moreOrLessEquals(width, epsilon: 0.1));
    });
  }

  testWidgets('a narrow phone sets them one over the other', (tester) async {
    await pumpReadings(tester, 288);
    expect(tester.takeException(), isNull);
    expect(find.byType(MeterBox), findsNWidgets(6));
    expect(
      box(tester, 'Whole file').top,
      greaterThan(box(tester, 'RMS').bottom),
    );
  });

  testWidgets('a click on the ruler seeks', (tester) async {
    final player = playingTrack();
    await pumpStudio(
      tester,
      Scaffold(
        body: PlaybackScope(player: player, child: const WaveformMeter()),
      ),
      size: const Size(1000, 300),
    );
    final before = player.calls.length;
    await tester.tapAt(const Offset(500, 6));
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.calls.skip(before), contains(contains('seek')));
  });

  testWidgets('the chapters stand where their times are in the view', (
    tester,
  ) async {
    const track = Duration(seconds: 337);
    final player = playingTrack();
    final chapters = player.state.file.chapters;
    const whole = WaveformViewport(duration: track);
    final zoomed = whole.zoomBy(0.5, around: chapters[1].time);
    for (final view in [whole, zoomed]) {
      await pumpStudio(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: PlaybackScope(player: player, child: ChapterLane(view)),
          ),
        ),
        size: const Size(1000, 300),
      );
      expect(
        tester.getRect(find.byTooltip('${chapters[1].title}, 1:40')).left,
        moreOrLessEquals(view.xOf(chapters[1].time, 1000), epsilon: 0.5),
      );
    }
  });
}
