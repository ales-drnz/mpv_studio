import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/transport_bar.dart';
import 'package:mpv_studio/shell/transport_volume.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/util/track_length.dart';

void main() {
  test('the volume in dB follows the cube the engine applies', () {
    expect(volumeInDb(100, muted: false), '0.0 dB');
    expect(volumeInDb(50, muted: false), '−18.1 dB');
    expect(volumeInDb(130, muted: false), '+6.8 dB');
    expect(volumeInDb(0, muted: false), '−∞ dB');
    expect(volumeInDb(80, muted: true), '−∞ dB');
  });

  test('the played share stays in the track, and is none of a live one', () {
    const length = Duration(minutes: 4);
    expect(playedShare(const Duration(minutes: 1), length), 0.25);
    expect(playedShare(const Duration(minutes: 5), length), 1);
    expect(playedShare(const Duration(minutes: 1), Duration.zero), 0);
  });

  test('the seek line is drawn again when its chapters move', () {
    SeekLinePainter line(List<double> chapters) =>
        SeekLinePainter(played: 0, chapters: chapters, palette: Palette.dark);
    expect(line([0.2, 0.6]).shouldRepaint(line([0.2, 0.6])), isFalse);
    expect(line([0.3, 0.7]).shouldRepaint(line([0.2, 0.6])), isTrue);
  });
}
