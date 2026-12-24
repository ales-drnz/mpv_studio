import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/widgets/playback_states.dart';
import 'package:mpv_studio/features/now_playing/widgets/speed_pitch_panel.dart';

/// Cases the review of the listen branch found.
void main() {
  test('a driver list with null is a choice of silence', () {
    expect(chosenNullOutput('null'), isTrue);
    expect(chosenNullOutput('pipewire,null'), isTrue);
    expect(chosenNullOutput('null=untimed'), isTrue);
    expect(chosenNullOutput('pipewire'), isFalse);
    expect(chosenNullOutput(''), isFalse);
  });

  test('a pitch between semitones reads as it is', () {
    expect(formatSemitones(semitonesOf(1.03)), '+0.5 st');
    expect(
      formatSemitones(semitonesOf(math.pow(2, 3 / 12).toDouble())),
      '+3 st',
    );
    expect(formatSemitones(semitonesOf(1)), '0 st');
  });
}
