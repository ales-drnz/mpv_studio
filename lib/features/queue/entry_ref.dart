import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// A queue entry known by identity, with the index it was last seen at to
/// tell duplicates apart.
@immutable
class EntryRef {
  const EntryRef(this.media, this.index);

  final Media media;
  final int index;

  /// Where the entry is in [items] now: at [index] when it is still there,
  /// else its occurrence nearest to [index]; null once it left the queue.
  int? resolve(List<Media> items) {
    if (index < items.length && items[index] == media) return index;
    int? best;
    for (var i = 0; i < items.length; i++) {
      if (items[i] != media) continue;
      if (best == null || (i - index).abs() < (best - index).abs()) best = i;
    }
    return best;
  }
}
