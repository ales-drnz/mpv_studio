import 'dart:async';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Keeps the place of the queue put back at launch while its files cannot
/// be reached: a disk not mounted, a server that is off.
///
/// The engine goes past an entry it cannot open, to the next and so to the
/// end of a queue whose files are all away, paused or not. Until one entry
/// opens, the first that fails holds the queue instead: the player stops
/// there with the queue as it is, and Play tries that entry again.
///
/// A missing file fails in a few milliseconds, less than a stop takes to
/// reach the engine, which would by then be between two entries and forget
/// its place. So [holdBack], among the player's source resolvers, keeps the
/// entry after the failed one waiting: the stop is asked for once the
/// engine is there, and the entry goes no further before it is done.
class RestoredPlace {
  RestoredPlace(
    this._player, {
    required Iterable<Media> queue,
    void Function(Object error)? onError,
  }) : _queue = queue.toSet(),
       _onError = onError {
    _subs = [
      _player.stream.endFile.listen(_onEnded),
      // Told once an entry has loaded.
      _player.stream.seekCompleted.listen((_) {
        if (!_goingBack) dispose();
      }),
    ];
  }

  final PlayerApi _player;
  final Set<Media> _queue;
  final void Function(Object error)? _onError;
  late final List<StreamSubscription<Object?>> _subs;
  bool _goingBack = false;
  bool _done = false;

  /// Completes when the entry that is opening ends without having opened.
  Completer<void>? _opening;

  /// The stop under way after a failure.
  Completer<void>? _stopping;

  /// Completes when the engine is on the entry after the failed one.
  Completer<void>? _next;

  /// Whether the engine is being called back: what fails meanwhile is only
  /// what it was going past.
  bool get goingBack => _goingBack;

  /// The most an entry waits, should the engine not say how the one before
  /// ended.
  static const _patience = Duration(seconds: 2);

  /// How long the engine may take from a failed entry to the next.
  static const _lastWait = Duration(milliseconds: 300);

  /// A [SourceResolver] that resolves nothing: an entry opens once it is
  /// known that the queue is not being held at the one before.
  Future<String?> holdBack(SourceResolveRequest request) async {
    if (_done || request.isRetry) return null;
    await _opening?.future.timeout(_patience, onTimeout: () {});
    if (_stopping case final stopping?) {
      if (_next case final next? when !next.isCompleted) next.complete();
      await stopping.future.timeout(_patience, onTimeout: () {});
    }
    if (!_done) _opening = Completer();
    return null;
  }

  void _onEnded(MpvFileEndedEvent event) {
    if (event.reason == MpvEndFileReason.error) _onFailed(event.media);
    _opening?.complete();
    _opening = null;
  }

  void _onFailed(Media? media) {
    if (_goingBack || _done || media == null) return;
    // Another queue took its place.
    if (!_queue.contains(media)) return dispose();
    // The state may still be on the failed entry, or past it already.
    final Playlist(:items, :index) = _player.state.playback.playlist;
    var place = -1;
    for (final (i, m) in items.indexed) {
      if (m != media) continue;
      if (place < 0 || (i - index).abs() < (place - index).abs()) place = i;
    }
    if (place < 0) return;
    _goingBack = true;
    _stopping = Completer();
    _next = Completer();
    unawaited(_goBack(place));
  }

  /// Whether the engine asks for an entry, which then waits in [holdBack].
  Future<bool> _reachesNext() => _next!.future
      .then((_) => true)
      .timeout(_lastWait, onTimeout: () => false);

  Future<void> _goBack(int place) async {
    try {
      if (!await _reachesNext()) {
        // None comes after the last entry: the engine has no current one,
        // and Play would do nothing. From there, back is the last again.
        await _player.previous();
        await _reachesNext();
      }
      await _player.stop(keepPlaylist: true);
      _stopping?.complete();
      _stopping = null;
      final Playlist(:items, :index) = _player.state.playback.playlist;
      // With no file loaded these only move the current entry.
      for (var at = index; at != place && at >= 0 && at < items.length;) {
        final back = at > place;
        if (!await (back ? _player.previous() : _player.next())) break;
        at += back ? -1 : 1;
      }
    } on PlayerDisposedException {
      // The app is closing.
    } on Object catch (e) {
      _onError?.call(e);
    } finally {
      _stopping?.complete();
      _stopping = _next = null;
      _goingBack = false;
    }
  }

  void dispose() {
    if (_done) return;
    _done = true;
    for (final sub in _subs) {
      sub.cancel();
    }
    _opening?.complete();
    _opening = null;
  }
}
