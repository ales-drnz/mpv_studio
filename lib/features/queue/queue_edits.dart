import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../util/save_text.dart';
import 'entry_ref.dart';
import 'queue_controller.dart';
import 'queue_details.dart';
import 'queue_groups.dart';
import 'queue_snapshot.dart';
import 'queue_totals.dart';

/// What the selection's toolbar does to the picked entries.
enum QueueBulk { playNext, toTop, toBottom, savePlaylist, remove }

/// Says [message], with an undo when there is one to offer; [onGone] runs
/// once the message left without it.
typedef SayQueueEdit =
    void Function(String message, {VoidCallback? onUndo, VoidCallback? onGone});

/// The edits of the Queue page that say what they did and can be undone,
/// and the entry selected there, which they hand on when it goes.
class QueueEdits extends ChangeNotifier {
  QueueEdits({
    required this.queue,
    required this.details,
    required this.say,
    required this.namesQueue,
  });

  /// The controller of the player shown; the page swaps it with the player.
  QueueController queue;

  /// What is known of the entries.
  QueueDetails details;

  final SayQueueEdit say;

  /// Whether a removal says it was from the queue: the desktop's status
  /// bar is not on the page.
  final bool Function() namesQueue;

  bool _disposed = false;

  List<Media> get _items => queue.player.state.playback.playlist.items;

  /// The selected entry (pointer layouts), shown in the detail pane. Kept
  /// by identity, so it follows the entry through moves, removals above
  /// it and changes made elsewhere (the Console, a shuffle).
  EntryRef? _selected;

  /// Where the selected entry is in [items] now, remembered for the next
  /// change; null for none.
  int? selectedIn(List<Media> items) {
    final at = _selected?.resolve(items);
    if (at != null) _selected = EntryRef(items[at], at);
    return at;
  }

  void select(List<Media> items, int? index) =>
      _setSelected(index == null ? null : EntryRef(items[index], index));

  void _setSelected(EntryRef? entry) {
    _selected = entry;
    notifyListeners();
  }

  Future<void> bulk(QueueBulk action, List<int> picked) async {
    switch (action) {
      case QueueBulk.playNext || QueueBulk.toTop || QueueBulk.toBottom:
        final (target, where) = switch (action) {
          QueueBulk.toTop => (QueueMoveTarget.top, 'to the top'),
          QueueBulk.toBottom => (QueueMoveTarget.bottom, 'to the bottom'),
          _ => (QueueMoveTarget.afterCurrent, 'after the playing one'),
        };
        final moved = await queue.moveMany(picked, target);
        if (moved == null || _disposed) return;
        final (n, undo) = moved;
        say('Moved ${tracksInWords(n)} $where', onUndo: undo);
      case QueueBulk.savePlaylist:
        final items = _items;
        final saved = await queue.saveAsPlaylist([
          for (final i in picked)
            if (i < items.length) items[i],
        ]);
        if (saved != null && !_disposed) {
          final out = picked.length - saved;
          say(
            '${savesToFile ? 'Saved' : 'Copied'} '
            '${tracksInWords(saved)} as a playlist'
            '${out > 0 ? ', $out that only play here left out' : ''}',
          );
        }
      case QueueBulk.remove:
        // The list takes them out one by one, through [removeAt].
        break;
    }
  }

  Future<void> saveGroup(QueueGroup g) =>
      bulk(QueueBulk.savePlaylist, [for (var i = g.start; i < g.end; i++) i]);

  Future<void> removeGroup(QueueGroup g) async {
    final (n, undo) = await queue.removeWhere(
      (i, _) => i >= g.start && i < g.end,
    );
    if (n > 0 && !_disposed) say('Removed ${tracksInWords(n)}', onUndo: undo);
  }

  Future<void> removeFailed() async {
    final outcomes = details.outcomes.value;
    final (n, undo) = await queue.removeWhere(
      (_, m) => outcomes[m]?.end == EntryEnd.failed,
    );
    if (n > 0 && !_disposed) {
      say('Removed ${tracksInWords(n)} that failed', onUndo: undo);
    }
  }

  Future<void> removeDuplicates() async {
    final (n, undo) = await queue.removeDuplicates();
    if (_disposed) return;
    if (n == 0) return say('No duplicates');
    say('Removed ${tracksInWords(n)} twice in the queue', onUndo: undo);
  }

  Future<void> shuffleOnce() async {
    final undo = await queue.shuffleOnce();
    if (undo != null && !_disposed) say('Shuffled the queue', onUndo: undo);
  }

  /// Empties the queue at once, with an undo instead of a question.
  Future<void> clear() async {
    final before = await queue.clear();
    if (_disposed) return;
    _setSelected(null);
    if (before != null) _offerUndo('Queue cleared', before);
  }

  Future<void> loadPlaylist() async {
    final before = await queue.loadPlaylist();
    if (!_disposed && before != null) _offerUndo('Queue replaced', before);
  }

  void _offerUndo(String message, QueueSnapshot before) => say(
    message,
    onUndo: () async {
      if (!await queue.putBack(before) && !_disposed) {
        say(QueueSnapshot.changedMessage);
      }
    },
  );

  /// Goes to the playlist before or after, or says there is none.
  Future<void> previousPlaylist() =>
      _otherPlaylist(queue.previousPlaylist, 'This is the first playlist');
  Future<void> nextPlaylist() =>
      _otherPlaylist(queue.nextPlaylist, 'This is the last playlist');

  Future<void> _otherPlaylist(Future<bool?> Function() go, String none) async {
    if (await go() == false && !_disposed) say(none);
  }

  Future<void> _removing = Future.value();

  /// Counts the removal messages, so only the latest one forgets the
  /// removals when it goes.
  int _removalsSaid = 0;

  /// Removes the entry at [index] with an undo that also brings back the
  /// ones removed just before. Returns whether it went.
  Future<bool> removeAt(int index) {
    // One at a time: each removal reads the queue the last one left. A
    // second press on a row meant the entry it showed, not the next one.
    final items = _items;
    final meant = index >= 0 && index < items.length ? items[index] : null;
    final done = _removing.then<bool>(
      (_) => index < _items.length && _items[index] == meant
          ? _removeNow(index)
          : false,
    );
    _removing = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<bool> _removeNow(int index) async {
    final items = _items;
    if (index < 0 || index >= items.length) return false;
    final title = QueueRowInfo.of(
      items[index],
      details.details.value[items[index]],
    ).title;
    // Removing the selected entry hands the selection to the entry after
    // it, else the one before.
    final selectedAt = _selected?.resolve(items);
    final neighbour = index + 1 < items.length ? index + 1 : index - 1;
    // Counted before it goes: the message of the one before may leave
    // meanwhile, and must not forget what this one brings back too.
    final said = ++_removalsSaid;
    final count = await queue.removeForUndo(index);
    if (count == null) return false;
    if (_disposed) return true;
    if (selectedAt == index) select(items, neighbour < 0 ? null : neighbour);
    final from = namesQueue() ? ' from the queue' : '';
    say(
      count == 1 ? 'Removed "$title"$from' : 'Removed $count tracks$from',
      onUndo: queue.undoRemovals,
      onGone: () {
        if (said == _removalsSaid) queue.forgetRemovals();
      },
    );
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
