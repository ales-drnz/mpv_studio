import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// One URL opened from the Lab.
@immutable
class LabRecentEntry {
  const LabRecentEntry({required this.label, required this.media});

  /// What the list calls it: the stream's name, else its URL.
  final String label;

  /// The entry as it was played, its HTTP options with it.
  final Media media;
}

/// The URLs the Lab opened this session, newest first, at most
/// [LabRecent.most]. The app keeps one ([shared]); a test makes its own.
class LabRecent extends ChangeNotifier {
  static final shared = LabRecent();

  static const most = 20;

  final _entries = <LabRecentEntry>[];

  List<LabRecentEntry> get entries => List.unmodifiable(_entries);

  /// Puts [media] first, once: the same URL played again moves up.
  void add(Media media, {String? label}) {
    _entries.removeWhere((e) => e.media.uri == media.uri);
    _entries.insert(
      0,
      LabRecentEntry(
        label: label ?? (media.extras?['title'] as String?) ?? media.uri,
        media: media,
      ),
    );
    if (_entries.length > most) _entries.removeLast();
    notifyListeners();
  }
}
