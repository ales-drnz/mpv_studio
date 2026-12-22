/// [text], a length or a time left, marked as approximate (`~3:45`) while
/// the length is only [estimated]: a stream without one in its header.
String markEstimated(String text, bool estimated) =>
    estimated ? '~$text' : text;

/// Formats a [Duration] as `m:ss` or `h:mm:ss`, the compact transport form.
String formatDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) {
    final mm = m.toString().padLeft(2, '0');
    return '$h:$mm:$ss';
  }
  return '$m:$ss';
}
