import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/now_playing/widgets/speed_pitch_panel.dart';
import 'package:mpv_studio/ui/widgets/focus_ring.dart';

import '../support/layout_harness.dart';
import 'playback_fake.dart';

/// The speed presets scroll sideways inside room for a focused preset's
/// ring: without it the scroll view clips the ring to four white dots
/// at the corners.
void main() {
  setUpAll(loadStudioFonts);

  testWidgets('a focused preset keeps its whole ring', (tester) async {
    await pumpStudio(
      tester,
      Scaffold(
        body: SpeedPitchPanel(
          player: PlaybackFake(const PlayerState()),
          guard: <T>(call) async => call(),
        ),
      ),
      size: const Size(600, 600),
    );
    final scroll = tester.widget<SingleChildScrollView>(
      find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    );
    expect(
      scroll.padding,
      const EdgeInsets.all(FocusRing.gap + FocusRing.width),
    );
  });
}
