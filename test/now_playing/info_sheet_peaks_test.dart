import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// The scan's peaks are linear amplitudes: the info shows them in
/// decibels, the true peak as dBTP and the sample peak as dBFS.
void main() {
  setUpAll(loadStudioFonts);

  LoudnessScan scan() => const LoudnessScan(
    state: LoudnessScanState.ready,
    integrated: -9.8,
    range: 6.4,
    samplePeak: 0.933,
    truePeak: 0.966,
  );

  // One page for both, with the side panel's rows.
  for (final size in ['800x1280', '412x915']) {
    testWidgets('peaks read in dBTP and dBFS at $size', (tester) async {
      final player = playingTrack()..loudnessScan = scan();
      await pumpPlayback(tester, player, size: studioSize(size));
      await tester.tap(find.bySemanticsLabel('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Track info'));
      await tester.pumpAndSettle();
      expect(find.text('−0.3 dBTP'), findsOneWidget);
      expect(find.text('−0.6 dBFS'), findsOneWidget);
    });
  }
}
