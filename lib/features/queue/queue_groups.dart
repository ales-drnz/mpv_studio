import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/media_labels.dart';
import '../../ui/widgets/meta_line.dart';

/// What a run of queue entries came from: a playlist file, a media
/// server (and the list on it), loose files, web streams.
enum QueueSource { playlist, files, server, web }

/// A run of neighbouring queue entries from the same source, shown under
/// one header in the queue's table.
@immutable
class QueueGroup {
  const QueueGroup({
    required this.start,
    required this.end,
    required this.source,
    required this.title,
    this.place,
  });

  /// The first entry, and one past the last.
  final int start;
  final int end;

  final QueueSource source;

  /// "road-trip.m3u", "Files", or "Jellyfin" and "Recently added"
  /// joined with [metaSeparator].
  final String title;

  /// Where it lives, when that says something (the playlist's folder).
  final String? place;

  int get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is QueueGroup &&
      other.start == start &&
      other.end == end &&
      other.source == source &&
      other.title == title &&
      other.place == place;

  @override
  int get hashCode => Object.hash(start, end, source, title, place);

  @override
  String toString() => 'QueueGroup($start-$end, $title)';
}

/// The queue cut into runs of one source each. Local files are the
/// playlist file's when one is loaded ([playlistPath]), else "Files"; a
/// server's tracks group by server and by the list they were queued from
/// (the `context` extra); web streams go together. [home] shortens a
/// place under the user's folder to `~`.
List<QueueGroup> groupsOf(
  List<Media> items, {
  String playlistPath = '',
  String? home,
}) {
  (QueueSource, String, String?) keyOf(Media m) {
    switch (originOf(m)) {
      case MediaOrigin.jellyfin || MediaOrigin.plex:
        final origin = originOf(m).label;
        final context = m.extras?['context'];
        return (
          QueueSource.server,
          context is String && context.isNotEmpty
              ? '$origin$metaSeparator$context'
              : origin,
          null,
        );
      case MediaOrigin.file || MediaOrigin.smb:
        if (playlistPath.isEmpty) return (QueueSource.files, 'Files', null);
        final cut = playlistPath.lastIndexOf(RegExp(r'[\\/]'));
        var dir = cut <= 0 ? null : playlistPath.substring(0, cut);
        if (dir != null && home != null && home.isNotEmpty) {
          if (dir == home) {
            dir = '~';
          } else if (dir.startsWith('$home/')) {
            dir = '~${dir.substring(home.length)}';
          }
        }
        return (QueueSource.playlist, playlistPath.substring(cut + 1), dir);
      case MediaOrigin.http:
        return (QueueSource.web, 'Web streams', null);
    }
  }

  final groups = <QueueGroup>[];
  var start = 0;
  (QueueSource, String, String?)? key;
  for (var i = 0; i <= items.length; i++) {
    final k = i < items.length ? keyOf(items[i]) : null;
    if (i > 0 && k != key) {
      groups.add(
        QueueGroup(
          start: start,
          end: i,
          source: key!.$1,
          title: key.$2,
          place: key.$3,
        ),
      );
      start = i;
    }
    key = k;
  }
  return groups;
}

/// The file name of [path], a local path or a URL.
String mediaFileName(String path) {
  final cut = path.lastIndexOf(RegExp(r'[/\\]'));
  final name = cut < 0 ? path : path.substring(cut + 1);
  if (name.isEmpty) return path;
  try {
    return Uri.decodeComponent(name);
  } on ArgumentError {
    return name;
  } on FormatException {
    return name;
  }
}
