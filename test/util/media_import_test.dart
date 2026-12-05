import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/util/duration_format.dart';
import 'package:mpv_studio/util/media_import.dart';

void main() {
  test('a duration reads m:ss, or h:mm:ss past the hour', () {
    expect(formatDuration(const Duration(seconds: 5)), '0:05');
    expect(formatDuration(const Duration(minutes: 3, seconds: 7)), '3:07');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(formatDuration(const Duration(seconds: -4)), '0:00');
  });

  test('audio and playlists are told by their extension', () {
    expect(isAudioPath('/m/a.FLAC'), isTrue);
    expect(isAudioPath('/m/notes.txt'), isFalse);
    expect(isAudioPath('/m/flac'), isFalse);
    expect(isAudioPath('/m/a.'), isFalse);
    expect(isPlaylistPath('/m/list.M3U8'), isTrue);
    expect(isPlaylistPath('/m/a.mp3'), isFalse);
    expect(baseNameNoExt('/m/Artist - Song.flac'), 'Artist - Song');
    expect(baseNameNoExt(r'C:\m\b.mp3'), 'b');
    expect(baseNameNoExt('/m/.hidden'), '.hidden');
  });

  test('a folder gives its audio, sorted, through every level', () async {
    final dir = await Directory.systemTemp.createTemp('mpv_studio_scan');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/b.mp3').create();
    await File('${dir.path}/notes.txt').create();
    await Directory('${dir.path}/sub').create();
    await File('${dir.path}/sub/a.flac').create();
    expect(await scanAudioFolder(dir.path), [
      '${dir.path}/b.mp3',
      '${dir.path}/sub/a.flac',
    ]);
    expect(await scanAudioFolder('${dir.path}/none'), isEmpty);
    // A drop: folders opened, other files kept to audio, once each.
    expect(
      await resolveDroppedPaths([
        '${dir.path}/sub',
        '${dir.path}/b.mp3',
        '${dir.path}/notes.txt',
        '${dir.path}/b.mp3',
      ]),
      ['${dir.path}/sub/a.flac', '${dir.path}/b.mp3'],
    );
  });
}
