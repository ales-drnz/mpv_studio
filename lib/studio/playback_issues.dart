import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../util/media_labels.dart';
import '../util/network_wait.dart';
import '../util/redact.dart';
import '../util/track_length.dart';
import 'playback_notice.dart';

export 'playback_notice.dart';

/// Runs a player call for a control: [PlaybackIssues.guard] in the app,
/// so what the call throws becomes a toast. Completes with the call's
/// result, or null when it threw (e.g. the bool of `Player.next`).
typedef CallGuard = Future<T?> Function<T>(FutureOr<T> Function() call);

/// A [CallGuard] that only runs the call, for a control hosted without
/// the app around it (the widget tests).
Future<T?> unguarded<T>(FutureOr<T> Function() call) async => call();

/// Turns the engine's errors into what the app shows:
///
/// * a [PlaybackNotice] for a track that stopped on an error
///   ([EndFileError]), for one the network kept from playing until the
///   player gave up ([NetworkError]) and for a player call that threw ([guard]);
/// * a [PlaybackNotice] for a player left without sound, or without the
///   exclusive mode it was asked for;
/// * a count of mpv error lines ([LogError]) not yet seen in the Console,
///   for the badge on its navigation entry;
/// * the queue entries that failed to play ([failed]), for the Playback
///   page's failed-track banner;
/// * app-level notices ([notify]), such as settings the player refused on
///   launch or an uncaught error.
///
/// Notices raised before the shell listens (during launch) are held and
/// delivered to the first listener. The raw lines stay in the Console log;
/// nothing here shows them as toasts.
class PlaybackIssues {
  PlaybackIssues({
    required Stream<PlayerError> errors,
    required Stream<MpvFileEndedEvent> endFile,
    required Stream<Playlist> playlist,
    required Stream<void> loaded,
    Stream<Duration>? duration,
    Stream<bool>? completed,
    this.retry,
    this.retryNetwork,
    NetworkWait Function()? networkWait,
    Playlist Function()? queueNow,
  }) : _networkWait = networkWait,
       _queueNow = queueNow {
    _subs = [
      playlist.listen(_onPlaylist),
      endFile.listen(_onEndFile),
      errors.listen(_onError),
      loaded.listen((_) => _onLoaded()),
      ?duration?.listen((d) => _length = d),
      // The last entry does not end: it completes and stays open.
      ?completed?.listen((done) {
        final entry = _current;
        if (done && entry != null && _isLive(entry, _length)) {
          _liveStopped(entry);
        }
      }),
    ];
    final carried = takeCarriedOver();
    if (carried != null) notify(carried);
  }

  /// A notice for the studio a restart brings up, which the page that
  /// asked for the restart does not live to show.
  static String? _carried;

  /// Hands [message] to the next [PlaybackIssues] made, once.
  static void carryOver(String message) => _carried = message;

  /// The message [carryOver] holds, cleared.
  static String? takeCarriedOver() {
    final message = _carried;
    _carried = null;
    return message;
  }

  /// Wires the service to [player]'s streams.
  factory PlaybackIssues.of(Player player) => PlaybackIssues(
    errors: player.stream.error,
    endFile: player.stream.endFile,
    playlist: player.stream.playlist,
    loaded: player.stream.seekCompleted,
    duration: player.lengthChanges,
    queueNow: () => player.state.playback.playlist,
    completed: player.stream.completed,
    networkWait: () => player.state.network.wait,
    retryNetwork: player.retry,
    retry: (media) async {
      final at = player.state.playback.playlist.items.indexOf(media);
      if (at >= 0) {
        await player.jump(at);
      } else {
        await player.open(media, play: true);
      }
    },
  );

  late final List<StreamSubscription<Object?>> _subs;
  late final _notices = StreamController<PlaybackNotice>.broadcast(
    onListen: _deliverHeld,
  );

  /// Notices raised while nobody listened, the latest [_maxHeld].
  final List<PlaybackNotice> _held = [];
  static const _maxHeld = 8;

  void _deliverHeld() {
    final held = List.of(_held);
    _held.clear();
    held.forEach(_notices.add);
  }

  void _add(PlaybackNotice notice) {
    if (_notices.isClosed) return;
    if (_notices.hasListener) {
      _notices.add(notice);
    } else {
      _held.add(notice);
      if (_held.length > _maxHeld) _held.removeAt(0);
    }
  }

  /// Readable problems to show as toasts.
  Stream<PlaybackNotice> get notices => _notices.stream;

  /// mpv error lines logged since the Console was last open.
  ValueListenable<int> get unseenLogErrors => _unseenLogErrors;
  final _unseenLogErrors = ValueNotifier<int>(0);

  /// Queue entries whose last attempt to play ended on an error. An entry
  /// leaves the set once it loads, or once it leaves the queue.
  ValueListenable<Set<Media>> get failed => _failed;
  final _failed = ValueNotifier<Set<Media>>(const {});

  bool _consoleVisible = false;

  /// Whether the Console is on screen. While it is, mpv errors are seen as
  /// they arrive and the badge stays at zero. Clearing the badge notifies
  /// its listeners: never set this while a frame builds.
  set consoleVisible(bool visible) {
    if (visible == _consoleVisible) return;
    _consoleVisible = visible;
    if (visible) _unseenLogErrors.value = 0;
  }

  /// Plays [Media] again (a live stream that stopped).
  final Future<void> Function(Media media)? retry;

  /// Whether what fails now is only what the engine goes past, and no news
  /// (see `RestoredPlace`).
  bool Function()? goingPast;
  int _past = 0;

  /// Tries the entry that waits for the network again.
  final Future<void> Function()? retryNetwork;

  /// Where the player's network recovery stands.
  final NetworkWait Function()? _networkWait;

  /// The queue as the player has it: the current entry moves there before
  /// the playlist stream says so.
  final Playlist Function()? _queueNow;

  /// The length of the entry mpv is on: zero for a live stream.
  Duration _length = Duration.zero;

  /// The entry mpv is on, as last reported by the playlist stream.
  Media? _current;

  /// The entry the latest error ended, until its [EndFileError] is shown.
  Media? _lastFailed;

  void _onPlaylist(Playlist pl) {
    _current = pl.index >= 0 && pl.index < pl.items.length
        ? pl.items[pl.index]
        : null;
    if (_failed.value.isNotEmpty) {
      final kept = _failed.value.where(pl.items.contains).toSet();
      if (kept.length != _failed.value.length) _failed.value = kept;
    }
  }

  void _onEndFile(MpvFileEndedEvent event) {
    final entry = _current;
    // A live stream has no end of its own: one that stops reading on an
    // error mid-queue lost its connection. The event's own entry and
    // length, as the current ones may already be the next's.
    final ended = event.media ?? entry;
    if (event.reason == MpvEndFileReason.eof &&
        event.readError == true &&
        ended != null &&
        (_isLive(ended, event.duration ?? Duration.zero) ||
            // A radio's duration is what it cached: see [TrackLength].
            (ended == entry && _isLive(ended, _length)))) {
      _liveStopped(ended);
      return;
    }
    if (event.reason != MpvEndFileReason.error) return;
    // An attempt that failed on the network: the entry waits, and the
    // player tries it again.
    final wait = _networkWait?.call() ?? NetworkWait.none;
    if (wait.phase != NetworkWaitPhase.none) return;
    if (goingPast?.call() ?? false) {
      _past++;
      return;
    }
    // The playlist may still be on the entry before the one that failed.
    _lastFailed = ended;
    if (ended != null && !_failed.value.contains(ended)) {
      _failed.value = {..._failed.value, ended};
    }
  }

  /// Whether [entry], of [length], is a live stream: an HTTP entry with
  /// no length.
  static bool _isLive(Media entry, Duration length) =>
      length == Duration.zero && entry.uri.startsWith('http');

  /// A live stream (an HTTP entry with no length) reached an end: its
  /// connection dropped, as a live stream has no end of its own.
  void _liveStopped(Media entry) {
    final again = retry;
    _add(
      PlaybackNotice(
        'The live stream "${titleOf(entry)}" stopped.',
        actionLabel: again == null ? null : 'Play again',
        onAction: again == null ? null : () => again(entry),
      ),
    );
  }

  /// The player stopped trying to reach an entry: it stays the current
  /// one, paused.
  void _gaveUp(NetworkError error) {
    final entry = error.media ?? _current;
    final again = retryNetwork;
    _add(
      PlaybackNotice(
        '${entry == null ? 'The track' : '"${titleOf(entry)}"'} stopped. '
        '${networkCauseText(error.cause)}.',
        actionLabel: again == null ? null : 'Try again',
        onAction: again == null ? null : () => guard(again),
      ),
    );
  }

  void _onLoaded() {
    if (_queueNow case final now?) _onPlaylist(now());
    final entry = _current;
    if (entry == null) return;
    if (_failed.value.contains(entry)) {
      _failed.value = {..._failed.value}..remove(entry);
    }
  }

  void _onError(PlayerError error) {
    // mpv's message names the URL it failed on, server token included:
    // masked, and only in debug builds.
    if (kDebugMode) debugPrint('mpv error: ${redactSecrets(error.message)}');
    switch (error) {
      case EndFileError():
        if (_past > 0) {
          _past--;
          return;
        }
        final entry = _lastFailed;
        _lastFailed = null;
        _add(
          PlaybackNotice(
            describeEndFileError(
              error,
              title: entry == null ? null : titleOf(entry),
            ),
          ),
        );
      // The page shows the wait as it goes; only its end is news.
      case NetworkError(:final givenUp):
        if (givenUp) _gaveUp(error);
      case LogError():
        if (!_consoleVisible) _unseenLogErrors.value++;
        if (_outputProblem(error) case final problem?) {
          notify(problem, isError: true);
        }
    }
  }

  /// What to tell of a line of the player's own, which are all about its
  /// audio output; null for a line of the engine.
  static String? _outputProblem(LogError error) {
    if (error.prefix != 'mpv_audio_kit') return null;
    final text = error.text;
    if (text.startsWith('No audio device')) {
      return 'No audio device could be opened. Playback goes on without sound.';
    }
    if (text.startsWith('Audio output failed')) {
      return 'The audio output could not be opened. Playback is silent.';
    }
    return text.endsWith('.') ? text : '$text.';
  }

  /// Runs a player [call] and turns what it throws into a notice: an
  /// [MpvCommandException], a [SourceException] or another
  /// [PlayerException], and a [RangeError] (a queue index that went away).
  /// Returns null when the call failed. A disposed player fails silently.
  Future<T?> guard<T>(FutureOr<T> Function() call) async {
    try {
      return await call();
    } on PlayerDisposedException {
      return null;
    } on PlayerException catch (e) {
      report(e);
      return null;
    } on RangeError catch (e) {
      report(e);
      return null;
    }
  }

  /// Shows [error] as a notice, for failures caught outside [guard].
  void report(Object error) {
    if (kDebugMode) {
      debugPrint('player call failed: ${redactSecrets('$error')}');
    }
    _add(PlaybackNotice(describeCallError(error)));
  }

  /// Shows [message] as a notice, as it is: plain information by default
  /// ("End of queue"), shown briefly; with [isError] a problem that is not
  /// a player call failing (settings refused on launch, an uncaught
  /// error), shown like the other errors.
  void notify(String message, {bool isError = false}) =>
      _add(PlaybackNotice(message, isError: isError));

  /// Shows [message] with a way to act on it ([actionLabel]).
  void offer(
    String message, {
    required String actionLabel,
    required VoidCallback onAction,
  }) => _add(
    PlaybackNotice(
      message,
      isError: false,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
  );

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _held.clear();
    _notices.close();
    _unseenLogErrors.dispose();
    _failed.dispose();
  }
}
