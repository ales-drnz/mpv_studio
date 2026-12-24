import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'queue_details.dart';

/// What a search in the queue keeps: the entries whose title, artist or
/// album holds the text, ignoring case; all of them without a text.
@immutable
class QueueFilter {
  QueueFilter(String text) : _text = text.trim().toLowerCase();

  final String _text;

  /// Whether it may hide entries: reordering waits meanwhile.
  bool get isOn => _text.isNotEmpty;

  /// The indices of the [items] it keeps, in order.
  List<int> rowsOf(List<Media> items, Map<Media, LoadedDetails> details) => [
    for (var i = 0; i < items.length; i++)
      if (!isOn || keeps(QueueRowInfo.of(items[i], details[items[i]]))) i,
  ];

  bool keeps(QueueRowInfo info) => [
    info.title,
    ?info.artist,
    ?info.album,
  ].any((t) => t.toLowerCase().contains(_text));
}
