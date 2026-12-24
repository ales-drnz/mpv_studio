import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'queue_details.dart';

/// The failed entries of [items].
int failedIn(List<Media> items, Map<Media, EntryOutcome> outcomes) =>
    items.where((m) => outcomes[m]?.end == EntryEnd.failed).length;

/// How long [items] play, and how many have no known length.
(Duration, int) lengthOf(
  Iterable<Media> items,
  Map<Media, LoadedDetails> details,
) {
  var known = Duration.zero;
  var unknown = 0;
  for (final m in items) {
    final d = QueueRowInfo.of(m, details[m]).duration;
    d == null ? unknown++ : known += d;
  }
  return (known, unknown);
}

/// [n] tracks in words.
String tracksInWords(int n) => n == 1 ? '1 track' : '$n tracks';
