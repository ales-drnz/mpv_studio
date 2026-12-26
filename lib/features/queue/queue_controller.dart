import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../studio/playback_issues.dart';
import '../../util/media_import.dart';
import '../../util/media_labels.dart';
import '../../util/save_text.dart';
import 'queue_snapshot.dart';

/// Picks files or a folder and hands back the paths, empty when cancelled.
typedef PathPicker = Future<List<String>> Function();

/// Picks a folder and hands back its path, null when cancelled.
typedef FolderPicker = Future<String?> Function();

/// Lists the audio files under a folder.
typedef FolderScanner = Future<List<String>> Function(String folder);

/// Picks one playlist file, null when cancelled.
typedef PlaylistPicker = Future<String?> Function();

/// Asks where to save [contents] (suggesting [name]) and writes it there;
/// true when it was written, false when the user gave no place.
typedef PlaylistSaver = Future<bool> Function(String name, String contents);

/// Saves a playlist through the system's save dialog; on a phone, which
/// has none, it goes to the clipboard.
Future<bool> savePlaylistFile(String name, String contents) async =>
    await saveText(
      name: name,
      contents: contents,
      type: const XTypeGroup(label: 'Playlists', extensions: ['m3u8', 'm3u']),
      mimeType: 'audio/x-mpegurl',
    ) !=
    SaveOutcome.cancelled;

/// Where [QueueController.moveMany] puts the entries.
enum QueueMoveTarget { top, bottom, afterCurrent }

/// [items] as an extended M3U playlist: each entry with its length,
/// artist and title when known. What only this run can open is left out,
/// and so is every sign-in: see [playlistLocation].
String m3uOf(List<Media> items) {
  final out = StringBuffer('#EXTM3U\n');
  for (final m in items) {
    final location = playlistLocation(m);
    if (location == null) continue;
    final title = m.extras?['title'];
    final artist = m.extras?['artist'];
    final ms = m.extras?['durationMs'];
    if (title is String && title.isNotEmpty) {
      final secs = ms is int ? (ms / 1000).round() : -1;
      // One line each: a break would start an entry of its own.
      final name = artist is String && artist.isNotEmpty
          ? '$artist - $title'
          : title;
      out.writeln('#EXTINF:$secs,${name.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
    }
    out.writeln(location);
  }
  return out.toString();
}

/// Opens the system picker for one playlist file.
Future<String?> pickPlaylistFile() async {
  const group = XTypeGroup(
    label: 'playlist',
    extensions: ['m3u', 'm3u8', 'pls', 'cue'],
    // iOS filters by UTI, not extension, and rejects an extension-only group
    // outright. Playlists are plain text; m3u carries its own system type.
    uniformTypeIdentifiers: ['public.m3u-playlist', 'public.text'],
  );
  final file = await openFile(acceptedTypeGroups: const [group]);
  return file?.path;
}

/// The queue operations behind the Queue page. Every player call goes
/// through [guard], so a failure becomes a toast and never escapes.
///
/// Indices are the queue's own. Moves take the final position of the
/// entry, which this class turns into mpv's `playlist-move` target (the
/// entry it lands before).
class QueueController {
  QueueController({
    required this.player,
    required this.guard,
    this.pickFiles = pickAudioFiles,
    this.pickFolder = pickFolderPath,
    this.scanFolder = scanAudioFolder,
    this.pickPlaylist = pickPlaylistFile,
    this.savePlaylist = savePlaylistFile,
    this.besideOf = audioBeside,
    this.notify,
  });

  /// Writes a playlist file the user names; true when it was written.
  final PlaylistSaver savePlaylist;

  /// Lists the audio in the folder of a file, itself among it.
  final Future<List<String>> Function(String path) besideOf;

  /// Whether one opened file brings its folder, as set in Settings.
  static bool wholeFolder = false;

  final PlayerApi player;
  final CallGuard guard;
  final PathPicker pickFiles;
  final FolderPicker pickFolder;
  final FolderScanner scanFolder;
  final PlaylistPicker pickPlaylist;

  /// Says why an add did nothing (no audio, a picker that failed).
  final void Function(String message)? notify;

  /// Whether a folder is being searched for audio files.
  ValueListenable<bool> get looking => _lookingFor;
  final _lookingFor = ValueNotifier<bool>(false);

  /// How many picked files are still being added to the queue.
  ValueListenable<int> get adding => _adding;
  final _adding = ValueNotifier<int>(0);
  bool _disposed = false;

  /// Sets [adding], unless the controller was disposed mid-add (the
  /// player changed under the page).
  void _setAdding(int value) {
    if (!_disposed) _adding.value = value;
  }

  List<Media> get _items => player.state.playback.playlist.items;

  static Media mediaFor(String path) =>
      Media(path, extras: {'title': baseNameNoExt(path)});

  /// Queues the files at [paths]: they become the queue and start playing
  /// when it is empty, else they are appended.
  ///
  /// One file [picked] by the user, on an empty queue, brings the audio of
  /// its folder along when Settings asks for it, and plays first.
  Future<void> enqueue(List<String> paths, {bool picked = false}) {
    // One add at a time: the next one finds what the last one queued.
    final done = _enqueuing.then((_) => _enqueue(paths, picked: picked));
    _enqueuing = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<void> _enqueuing = Future.value();

  /// Waits for the queue to show what a call just did to it: the engine
  /// reports it a moment after the call.
  Future<void> _until(bool Function() shown) async {
    if (shown()) return;
    try {
      await player.stream.playlist
          .firstWhere((_) => shown())
          .timeout(const Duration(milliseconds: 500));
    } on Object {
      // Never reported, or the player is gone: what is there counts.
    }
  }

  Future<void> _enqueue(List<String> paths, {required bool picked}) async {
    if (paths.isEmpty) return;
    var index = 0;
    if (picked &&
        wholeFolder &&
        canListFolders &&
        paths.length == 1 &&
        _items.isEmpty) {
      final file = paths.single;
      paths = await _looking(() => besideOf(file));
      index = paths.indexOf(file);
    }
    QueueSnapshot.noteEdit();
    _setAdding(_adding.value + paths.length);
    try {
      final medias = [for (final p in paths) mediaFor(p)];
      if (_items.isEmpty) {
        final ok = await guard(() async {
          await player.openAll(medias, play: true, index: index);
          return true;
        });
        if (ok == true) await _until(() => _items.isNotEmpty);
        return;
      }
      for (final m in medias) {
        final ok = await guard(() async {
          await player.add(m);
          return true;
        });
        _setAdding(_adding.value - 1);
        if (ok == null) break;
      }
    } finally {
      _setAdding(0);
    }
  }

  Future<void> addFiles() async {
    final paths = await _pick(pickFiles);
    if (paths != null) await enqueue(paths, picked: true);
  }

  /// Queues the audio files of a picked folder, searched without holding
  /// the UI up and shown as [looking] meanwhile.
  Future<void> addFolder() async {
    final dir = await _pick(pickFolder);
    if (dir == null) return;
    final paths = await _looking(() => scanFolder(dir));
    if (paths.isEmpty) {
      _notify('No audio files in this folder');
      return;
    }
    await enqueue(paths);
  }

  /// Queues what was dropped: audio files, and the audio files of folders.
  /// A drop with none says why.
  Future<void> addDropped(List<String> paths) async {
    if (paths.isEmpty) return;
    final audio = await _looking(() => resolveDroppedPaths(paths));
    if (audio.isNotEmpty) {
      // A drop can land on any section: say what it did, unless it
      // started playing.
      final appended = _items.isNotEmpty;
      final before = _items.length;
      await enqueue(
        audio,
        picked: paths.length == 1 && audio.first == paths.first,
      );
      final added = _items.length - before;
      if (appended && added > 0) {
        _notify(
          added == 1
              ? 'Added to the queue'
              : '$added tracks added to the queue',
        );
      }
      return;
    }
    _notify(
      paths.any(isPlaylistPath)
          ? 'Playlists open with Load playlist'
          : 'No audio files in what was dropped',
    );
  }

  /// Runs a system picker, saying so when it cannot open; null then.
  Future<T?> _pick<T>(Future<T> Function() picker) async {
    try {
      return await picker();
    } on PlatformException catch (e) {
      _notify('Could not open the file picker: ${e.message ?? e.code}');
      return null;
    }
  }

  Future<T> _looking<T>(Future<T> Function() search) async {
    if (!_disposed) _lookingFor.value = true;
    try {
      return await search();
    } finally {
      if (!_disposed) _lookingFor.value = false;
    }
  }

  void _notify(String message) {
    if (!_disposed) notify?.call(message);
  }

  /// Loads a playlist file (.m3u, .m3u8, .pls, .cue) as the new queue: its
  /// entries are expanded by the engine (`openPlaylistFile`), unlike
  /// `open`, which would queue the playlist as one entry. Returns the
  /// queue it replaced, for an undo, or null when there was none.
  Future<QueueSnapshot?> loadPlaylist() async {
    final path = await _pick(pickPlaylist);
    if (path == null) return null;
    return _replacing(() => player.openPlaylistFile(Media(path), play: true));
  }

  /// Empties the queue and returns what it held, for an undo, or null
  /// when there was nothing or the call failed.
  Future<QueueSnapshot?> clear() => _replacing(player.clearPlaylist);

  /// Puts back a queue that [loadPlaylist] or [clear] replaced.
  /// False when the queue changed since, and stays.
  Future<bool> putBack(QueueSnapshot before) => before.restore(player, guard);

  Future<QueueSnapshot?> _replacing(Future<void> Function() action) async {
    final before = QueueSnapshot.of(player);
    final ok = await guard(() async {
      await action();
      return true;
    });
    if (ok != true) return null;
    before?.seal();
    return before;
  }

  Future<void> play(int index) => guard(() => player.jump(index));

  /// Removes the entry at [index] and returns it, or null when the call
  /// failed (the entry stays).
  Future<Media?> remove(int index) async {
    if (index < 0 || index >= _items.length) return null;
    final media = _items[index], length = _items.length;
    final ok = await guard(() async {
      await player.remove(index);
      return true;
    });
    if (ok == null) return null;
    await _until(() => _items.length < length);
    return media;
  }

  /// The entries [removeForUndo] took since the last undo toast went,
  /// oldest first, so one Undo puts them all back.
  final _removals = <_Removal>[];

  /// Removes the entry at [index] and adds it to the removals one undo
  /// puts back. Returns how many there are now, or null when the call
  /// failed (the entry stays).
  Future<int?> removeForUndo(int index) async {
    QueueSnapshot.noteEdit();
    final pl = player.state.playback.playlist;
    final current = index == pl.index;
    final playing = player.state.playback.playWhenReady;
    final media = await remove(index);
    if (media == null) return null;
    _removals.add(_Removal(media, index, current: current, playing: playing));
    return _removals.length;
  }

  /// Puts back every entry of [removeForUndo], newest first so each lands
  /// at its index again. The one that was current becomes current again.
  Future<void> undoRemovals() async {
    final removals = List.of(_removals.reversed);
    _removals.clear();
    for (final r in removals) {
      await restore(r.media, r.index);
      if (!r.current) continue;
      await guard(() async {
        await player.jump(r.index);
        if (!r.playing) await player.pause();
      });
    }
  }

  /// Drops the removals, once their undo is no longer offered.
  void forgetRemovals() => _removals.clear();

  /// Puts [media] back at [index] after a [remove].
  Future<void> restore(Media media, int index) async {
    final length = _items.length;
    await guard(
      () => index < length ? player.insert(index, media) : player.add(media),
    );
    await _until(() => _items.length > length);
  }

  /// Moves the entry at [from] so that it ends up at index [to].
  Future<void> move(int from, int to) {
    if (from == to) return Future.value();
    QueueSnapshot.noteEdit();
    // playlist-move puts the entry before the one now at the target.
    return guard(() => player.move(from, to > from ? to + 1 : to));
  }

  /// Moves the entry at [index] right after the current one.
  Future<void> playNext(int index) {
    QueueSnapshot.noteEdit();
    final current = player.state.playback.playlist.index;
    if (current < 0 || index == current || index == current + 1) {
      return Future.value();
    }
    return guard(() => player.move(index, current + 1));
  }

  Future<void> moveToTop(int index) => move(index, 0);

  Future<void> moveToBottom(int index) => move(index, _items.length - 1);

  /// Swaps the entry at [index] for a picked file. Gapless when [index] is
  /// the current entry.
  Future<void> replace(int index) async {
    final paths = await pickFiles();
    if (paths.isEmpty) return;
    await guard(() => player.replace(index, mediaFor(paths.first)));
  }

  /// Reorders the queue to [order] (the entries' indices now, in their
  /// new places) one move at a time, the playing track going on.
  Future<void> _reorder(List<int> order) async {
    final sim = [for (var i = 0; i < order.length; i++) i];
    for (var t = 0; t < order.length; t++) {
      if (sim[t] == order[t]) continue;
      final j = sim.indexOf(order[t]);
      await move(j, t);
      sim.insert(t, sim.removeAt(j));
    }
  }

  /// The order that takes [order] back.
  static List<int> _inverse(List<int> order) {
    final back = List.filled(order.length, 0);
    for (var t = 0; t < order.length; t++) {
      back[order[t]] = t;
    }
    return back;
  }

  /// Moves the entries at [picked] together to [target], in their order;
  /// returns how many moved (the playing one never moves after itself)
  /// and the undo, or null when nothing moved.
  Future<(int, Future<void> Function())?> moveMany(
    Iterable<int> picked,
    QueueMoveTarget target,
  ) async {
    final n = _items.length;
    final cur = player.state.playback.playlist.index;
    final wanted = picked.where((i) => i >= 0 && i < n).toSet();
    if (target == QueueMoveTarget.afterCurrent) wanted.remove(cur);
    final sel = wanted.toList()..sort();
    if (sel.isEmpty) return null;
    final rest = [
      for (var i = 0; i < n; i++)
        if (!wanted.contains(i)) i,
    ];
    final List<int> order;
    switch (target) {
      case QueueMoveTarget.top:
        order = [...sel, ...rest];
      case QueueMoveTarget.bottom:
        order = [...rest, ...sel];
      case QueueMoveTarget.afterCurrent:
        if (cur < 0) return null;
        final at = rest.indexOf(cur) + 1;
        order = [...rest.sublist(0, at), ...sel, ...rest.sublist(at)];
    }
    final undo = await _reorderForUndo(order);
    return undo == null ? null : (sel.length, undo);
  }

  Future<Future<void> Function()?> _reorderForUndo(List<int> order) async {
    if ([
      for (var i = 0; i < order.length; i++) order[i] == i,
    ].every((e) => e)) {
      return null;
    }
    final before = _items;
    final after = [for (final i in order) before[i]];
    await _reorder(order);
    final back = _inverse(order);
    return () async {
      if (!listEquals(_items, after)) {
        return _notify(QueueSnapshot.changedMessage);
      }
      await _reorder(back);
    };
  }

  /// Puts the entries after the playing one in a random order, once;
  /// returns the undo.
  Future<Future<void> Function()?> shuffleOnce([math.Random? random]) {
    final n = _items.length;
    final cur = player.state.playback.playlist.index;
    final head = [for (var i = 0; i <= cur; i++) i];
    final tail = [for (var i = cur + 1; i < n; i++) i]..shuffle(random);
    return _reorderForUndo([...head, ...tail]);
  }

  /// Removes the entries [which] picks, last first; returns how many went
  /// and the undo that puts them back where they were.
  Future<(int, Future<void> Function())> removeWhere(
    bool Function(int index, Media media) which,
  ) async {
    QueueSnapshot.noteEdit();
    final items = _items;
    final gone = <(int, Media)>[
      for (var i = 0; i < items.length; i++)
        if (which(i, items[i])) (i, items[i]),
    ];
    final kept = <(int, Media)>{};
    for (final entry in gone.reversed) {
      final ok = await guard(() async {
        await player.remove(entry.$1);
        return true;
      });
      if (ok == null) kept.add(entry);
    }
    gone.removeWhere(kept.contains);
    return (
      gone.length,
      () async {
        for (final (i, m) in gone) {
          await guard(() => player.insert(i, m));
        }
      },
    );
  }

  /// Removes the entries that are in the queue already, each but the first
  /// or the one that plays.
  Future<(int, Future<void> Function())> removeDuplicates() {
    final at = player.state.playback.playlist.index;
    final seen = <String>{if (at >= 0 && at < _items.length) _items[at].uri};
    return removeWhere((i, m) => i != at && !seen.add(m.uri));
  }

  /// Adds a stream or a file by its address.
  Future<void> addUrl(String url) async {
    final u = url.trim();
    if (u.isEmpty) return;
    QueueSnapshot.noteEdit();
    await guard(() => player.add(Media(u)));
  }

  /// Saves [items] as a playlist file. Returns how many it holds, null
  /// when none was written.
  Future<int?> saveAsPlaylist(List<Media> items) async {
    if (items.isEmpty) return null;
    final kept = items.where((m) => playlistLocation(m) != null).length;
    if (kept == 0) {
      notify?.call('These tracks only play here: no playlist can hold them');
      return null;
    }
    try {
      final saved = await savePlaylist('queue.m3u8', m3uOf(items));
      return saved ? kept : null;
    } catch (e) {
      notify?.call('The playlist could not be saved');
      return null;
    }
  }

  /// Goes to the next source playlist: true when there was one, false when
  /// there was none, null when the call failed.
  Future<bool?> nextPlaylist() => guard(player.nextPlaylist);

  /// The reverse of [nextPlaylist].
  Future<bool?> previousPlaylist() => guard(player.previousPlaylist);

  void dispose() {
    _disposed = true;
    _adding.dispose();
    _lookingFor.dispose();
  }
}

/// An entry [QueueController.removeForUndo] took out.
class _Removal {
  _Removal(
    this.media,
    this.index, {
    required this.current,
    required this.playing,
  });

  final Media media;
  final int index;

  /// Whether it was the current entry, and playback was on.
  final bool current;
  final bool playing;
}
