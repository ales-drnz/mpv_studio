import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/util/duration_format.dart';
import 'package:mpv_studio/util/media_import.dart';

/// A browser names a file apart from its address, which has no name.
class _WebFile extends DropItemFile {
  _WebFile(this.name) : super('blob:x/$name-id');

  @override
  final String name;
}

class _WebFolder extends DropItemDirectory {
  _WebFolder(this.name, List<DropItem> children)
    : super('blob:x/$name-id', children);

  @override
  final String name;
}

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

  group('a drop in the browser', () {
    DropItem file(String name) => _WebFile(name);
    DropItem folder(String name, List<DropItem> children) =>
        _WebFolder(name, children);

    Future<List<String>> resolved(List<DropItem> items) =>
        resolveDroppedPaths(droppedFilePaths(items, web: true), web: true);

    test('gives its audio, and that of its folders sorted', () async {
      expect(
        await resolved([
          file('z.flac'),
          folder('Album', [
            file('b.mp3'),
            folder('CD1', [file('2.flac'), file('1.flac')]),
            file('cover.jpg'),
            file('a.mp3'),
          ]),
          file('notes.txt'),
        ]),
        [
          'blob:x/z.flac-id',
          'blob:x/1.flac-id',
          'blob:x/2.flac-id',
          'blob:x/a.mp3-id',
          'blob:x/b.mp3-id',
        ],
      );
      expect(baseNameNoExt('blob:x/1.flac-id'), '1');
    });

    test('of nothing playable still says what was dropped', () async {
      final text = droppedFilePaths([file('notes.txt')], web: true);
      expect(text, hasLength(1));
      expect(await resolveDroppedPaths(text, web: true), isEmpty);
      final empty = droppedFilePaths([folder('Empty', [])], web: true);
      expect(empty, hasLength(1));
      expect(await resolveDroppedPaths(empty, web: true), isEmpty);
      final list = droppedFilePaths([file('mix.m3u')], web: true);
      expect(list.any(isPlaylistPath), isTrue);
    });
  });
}
