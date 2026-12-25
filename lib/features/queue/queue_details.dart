import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/widgets/meta_line.dart';
import '../../util/duration_format.dart';
import '../../util/media_import.dart';
import '../../util/media_labels.dart';
import '../../util/track_length.dart';

/// What the engine reported about a queue entry once it loaded.
@immutable
class LoadedDetails {
  const LoadedDetails({
    this.title,
    this.mediaTitle,
    this.artist,
    this.album,
    this.duration,
    this.format,
  });

  /// The format as the queue's column says it ("FLAC 44.1/16", "MP3 320").
  final String? format;

  /// The title tag.
  final String? title;

  /// mpv's media title (a radio stream's current title, for one), when it
  /// says more than the file name.
  final String? mediaTitle;

  /// The artist tag.
  final String? artist;

  /// The album tag.
  final String? album;

  /// The length, null for a stream of unknown length.
  final Duration? duration;

  @override
  bool operator ==(Object other) =>
      other is LoadedDetails &&
      other.title == title &&
      other.mediaTitle == mediaTitle &&
      other.artist == artist &&
      other.album == album &&
      other.duration == duration &&
      other.format == format;

  @override
  int get hashCode =>
      Object.hash(title, mediaTitle, artist, album, duration, format);
}

/// How a queue entry's last play ended.
enum EntryEnd {
  /// It played to its end.
  ended,

  /// It was left before its end: skipped, replaced or stopped.
  stopped,

  /// It could not be played.
  failed,

  /// It ended as if at its end, but cut by the connection (a read error)
  /// or with HLS or DASH segments lost on the way.
  cut,
}

/// The last play of a queue entry: how it ended and, for a failure, why.
@immutable
class EntryOutcome {
  const EntryOutcome(
    this.end, {
    this.code = 0,
    this.message,
    this.at,
    this.lost = 0,
    this.readError = false,
  });

  final EntryEnd end;

  /// The mpv error code of a failure (an [MpvError] constant), else 0.
  final int code;

  /// mpv's own description of the failure, when it sent one.
  final String? message;

  /// Where a [EntryEnd.cut] play stopped, when the engine said.
  final Duration? at;

  /// The segments a play lost on the way.
  final int lost;

  /// Whether the connection dropped before the end.
  final bool readError;

  /// The row's short label: a cut connection says so; segments lost
  /// alone keep "Played", the reason telling the rest.
  String get badge => switch (end) {
    EntryEnd.ended => 'Played',
    EntryEnd.stopped => 'Skipped',
    EntryEnd.failed => 'Failed',
    EntryEnd.cut => readError ? 'Cut short' : 'Played',
  };

  /// A short readable reason, for the row badge and the details.
  String get reason => switch (end) {
    EntryEnd.ended => 'Played',
    EntryEnd.stopped => 'Skipped',
    EntryEnd.failed => failureReason(code, message),
    EntryEnd.cut => _cutReason,
  };

  String get _cutReason {
    final segments = lost == 1 ? '1 segment lost' : '$lost segments lost';
    if (lost > 0 && at == null) return 'Played, $segments';
    final where = at == null
        ? 'Cut short'
        : 'Cut short at ${formatDuration(at!)}';
    return lost > 0 ? '$where, $segments' : where;
  }

  @override
  bool operator ==(Object other) =>
      other is EntryOutcome &&
      other.end == end &&
      other.code == code &&
      other.message == message &&
      other.at == at &&
      other.lost == lost &&
      other.readError == readError;

  @override
  int get hashCode => Object.hash(end, code, message, at, lost, readError);

  @override
  String toString() =>
      'EntryOutcome($end, $code, $message, at: $at, lost: $lost, '
      'readError: $readError)';
}

/// Why an entry failed, in words, from the mpv error [code] and mpv's
/// [message].
String failureReason(int code, String? message) {
  final error = EndFileError(
    reason: MpvEndFileReason.error,
    code: code,
    message: message ?? '',
  );
  if (error.isAudioOutputError) return 'The audio device could not be opened';
  if (error.isFormatError) return 'No playable audio found';
  if (error.isLoadingError) return 'Could not open the file or stream';
  final m = message?.trim() ?? '';
  return m.isEmpty ? 'Could not play' : m;
}

/// The engine state [QueueDetails] reads when the current entry loads.
typedef LoadedSnapshot = ({
  Map<String, String> metadata,
  String mediaTitle,
  Duration duration,
  AudioParams? audio,
  double? bitrate,
});

/// Follows the queue for the Queue page: what the engine read from each
/// entry that has played (title, artist, album, length) and how its last
/// play ended.
///
/// The current entry is read when it is ready to play
/// (`stream.seekCompleted`), and again on each tag, title or length change
/// while it stays loaded (a radio stream changing its title). Entries that
/// leave the queue are forgotten.
///
/// An end (`stream.endFile`) belongs to the entry that last loaded: by the
/// time mpv reports that a track ended or was skipped, the queue may
/// already point at the next one. A failure to open belongs to the
/// current entry, which never loaded.
///
/// Entries are known by value: the library's playlist carries no entry
/// ids, so two copies of the same media share their tags (which is right)
/// and their last outcome (a copy that never played shows the other's).
class QueueDetails {
  QueueDetails({
    required Stream<Playlist> playlist,
    required Stream<void> loaded,
    required List<Stream<Object?>> changes,
    required LoadedSnapshot Function() snapshot,
    Stream<Object?> bitrate = const Stream.empty(),
    Stream<MpvFileEndedEvent> endFile = const Stream.empty(),
    Stream<PlayerError> errors = const Stream.empty(),
    bool Function()? waitsForNetwork,
    Playlist Function()? queueNow,
  }) : _snapshot = snapshot,
       _queueNow = queueNow,
       _waitsForNetwork = waitsForNetwork {
    _subs = [
      playlist.listen(_onPlaylist),
      loaded.listen((_) => _onLoaded()),
      for (final s in changes) s.listen((_) => _onChange()),
      bitrate.listen((_) => _onBitrate()),
      endFile.listen(_onEndFile),
      errors.listen(_onError),
    ];
  }

  /// Wires the service to [player]'s streams.
  factory QueueDetails.of(PlayerApi player) => QueueDetails(
    playlist: player.stream.playlist,
    loaded: player.stream.seekCompleted,
    changes: [
      player.stream.metadata,
      player.stream.mediaTitle,
      player.lengthChanges,
      player.stream.audioParams,
    ],
    bitrate: player.stream.audioBitrate,
    snapshot: () => (
      metadata: player.state.file.metadata,
      mediaTitle: player.state.file.mediaTitle,
      duration: player.length,
      audio: player.state.file.audioParams,
      bitrate: player.state.file.audioBitrate,
    ),
    endFile: player.stream.endFile,
    errors: player.stream.error,
    queueNow: () => player.state.playback.playlist,
    waitsForNetwork: () =>
        player.state.network.wait.phase != NetworkWaitPhase.none,
  );

  final LoadedSnapshot Function() _snapshot;

  /// The queue as the player has it: the current entry moves there before
  /// the playlist stream says so.
  final Playlist Function()? _queueNow;

  /// Whether the player holds the current entry for the network.
  final bool Function()? _waitsForNetwork;
  late final List<StreamSubscription<Object?>> _subs;

  /// The details known so far, by entry.
  ValueListenable<Map<Media, LoadedDetails>> get details => _details;
  final _details = ValueNotifier<Map<Media, LoadedDetails>>(const {});

  /// How each entry's last play ended. An entry has none while it plays
  /// and before it first plays.
  ValueListenable<Map<Media, EntryOutcome>> get outcomes => _outcomes;
  final _outcomes = ValueNotifier<Map<Media, EntryOutcome>>(const {});

  Media? _current;

  /// Whether [_current] has loaded, so the engine state describes it.
  bool _loaded = false;

  /// The entry that loaded last and has not ended yet.
  Media? _playing;

  /// The entry of the latest failure, until mpv's message for it arrives.
  Media? _lastFailed;

  void _onPlaylist(Playlist pl) {
    final current = pl.index >= 0 && pl.index < pl.items.length
        ? pl.items[pl.index]
        : null;
    if (current != _current) {
      _current = current;
      _loaded = false;
    }
    if (_playing != null && !pl.items.contains(_playing)) _playing = null;
    _details.value = _retain(_details.value, pl.items);
    _outcomes.value = _retain(_outcomes.value, pl.items);
  }

  static Map<Media, V> _retain<V>(Map<Media, V> known, List<Media> items) {
    if (known.keys.every(items.contains)) return known;
    return {
      for (final e in known.entries)
        if (items.contains(e.key)) e.key: e.value,
    };
  }

  void _onLoaded() {
    if (_queueNow case final now?) _onPlaylist(now());
    final entry = _current;
    if (entry == null) return;
    _loaded = true;
    _hasBitrate = false;
    _playing = entry;
    if (_outcomes.value.containsKey(entry)) {
      _outcomes.value = {..._outcomes.value}..remove(entry);
    }
    _record();
  }

  void _onChange() {
    if (_loaded) _record();
  }

  /// Whether the current entry's format was read with a bitrate.
  bool _hasBitrate = false;

  /// The bitrate comes in after the codec: the first one fills a lossy
  /// format's number. The ones after it (a variable bitrate) are left
  /// out, so the queue does not redraw with each.
  void _onBitrate() {
    if (_loaded && !_hasBitrate) _record();
  }

  void _onEndFile(MpvFileEndedEvent event) {
    // One attempt of many: the entry waits for the network, not failed.
    if (event.reason == MpvEndFileReason.error &&
        (_waitsForNetwork?.call() ?? false)) {
      return;
    }
    final EntryEnd end;
    final Media? entry;
    // A dropped connection ends a stream with a plain eof: the read error
    // and the lost segments tell it from the real end.
    final lost = event.skippedSegments ?? 0;
    final cut = event.readError == true || lost > 0;
    switch (event.reason) {
      case MpvEndFileReason.eof:
        end = cut ? EntryEnd.cut : EntryEnd.ended;
        entry = _playing == null ? null : event.media ?? _playing;
      // The last entry stays open at its end: a cut stream there ends
      // later, as a stop.
      case MpvEndFileReason.stop:
        end = cut ? EntryEnd.cut : EntryEnd.stopped;
        entry = _playing == null ? null : event.media ?? _playing;
      case MpvEndFileReason.error:
        end = EntryEnd.failed;
        entry = event.media ?? (_loaded ? _playing : _current);
      case MpvEndFileReason.quit || MpvEndFileReason.redirect:
        return;
    }
    if (entry == _playing) _playing = null;
    if (entry == _current) _loaded = false;
    _lastFailed = end == EntryEnd.failed ? entry : null;
    if (entry == null) return;
    _outcomes.value = {
      ..._outcomes.value,
      entry: EntryOutcome(
        end,
        code: event.error,
        at: end == EntryEnd.cut && event.readError == true
            ? event.position
            : null,
        lost: lost,
        readError: event.readError == true,
      ),
    };
  }

  void _onError(PlayerError error) {
    if (error is! EndFileError) return;
    final entry = _lastFailed;
    _lastFailed = null;
    final known = entry == null ? null : _outcomes.value[entry];
    if (known == null || known.end != EntryEnd.failed) return;
    _outcomes.value = {
      ..._outcomes.value,
      entry!: EntryOutcome(
        EntryEnd.failed,
        code: known.code == 0 ? error.code : known.code,
        message: error.message,
      ),
    };
  }

  void _record() {
    final entry = _current;
    if (entry == null) return;
    final s = _snapshot();
    _hasBitrate = (s.bitrate ?? 0) > 0;
    final next = LoadedDetails(
      title: tagOf(s.metadata, 'title'),
      mediaTitle: _informative(s.mediaTitle, entry),
      artist: tagOf(s.metadata, 'artist'),
      album: tagOf(s.metadata, 'album'),
      duration: s.duration > Duration.zero ? s.duration : null,
      format: s.audio == null ? null : formatOfParams(s.audio!, s.bitrate),
    );
    if (_details.value[entry] == next) return;
    _details.value = {..._details.value, entry: next};
  }

  /// [mediaTitle] when it is more than the entry's file name, else null.
  static String? _informative(String mediaTitle, Media entry) {
    final t = mediaTitle.trim();
    if (t.isEmpty) return null;
    // Without a title, mpv reports the file name, raw or decoded, with or
    // without its extension.
    final uri = entry.uri;
    final name = nameFromUri(uri);
    final fallbacks = {
      uri,
      uri.substring(uri.lastIndexOf(RegExp(r'[/\\]')) + 1),
      name,
      baseNameNoExt(name),
    };
    return fallbacks.contains(t) || fallbacks.contains(baseNameNoExt(t))
        ? null
        : t;
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _details.dispose();
    _outcomes.dispose();
  }
}

/// A codec as the queue names it.
String codecLabel(String codec) => switch (codec.toLowerCase()) {
  'flac' => 'FLAC',
  'mp3' || 'mp3float' => 'MP3',
  'opus' || 'libopus' => 'Opus',
  'vorbis' || 'libvorbis' => 'Vorbis',
  'aac' || 'aac_latm' => 'AAC',
  'alac' => 'ALAC',
  'wavpack' => 'WavPack',
  'ape' => 'APE',
  'ac3' => 'AC-3',
  'eac3' => 'E-AC-3',
  'dts' => 'DTS',
  'truehd' => 'TrueHD',
  final c when c.startsWith('pcm') => 'PCM',
  final c => c.toUpperCase(),
};

/// What the engine read of an entry's audio, short: a lossless codec
/// with its rate and, when the sample format pins it, its depth
/// ("FLAC 44.1/16", "FLAC 96"); a lossy one with its bitrate ("MP3 320").
String? formatOfParams(AudioParams p, double? bitrate) {
  // The short name: [AudioParams.codec] is the long one of some builds
  // ("FLAC (Free Lossless Audio Codec)"), too long for the column.
  final codec = p.codecName ?? p.codec;
  if (codec == null || codec.isEmpty) return null;
  final name = codecLabel(codec);
  final lossless = const {
    'FLAC',
    'ALAC',
    'WavPack',
    'APE',
    'PCM',
    'TrueHD',
  }.contains(name);
  if (lossless) {
    final hz = p.sampleRate;
    if (hz == null || hz <= 0) return name;
    final k = hz / 1000;
    final rate = k == k.roundToDouble() ? '${k.round()}' : '$k';
    final bits = switch (p.format) {
      Format.s16 || Format.s16Planar => '16',
      Format.u8 || Format.u8Planar => '8',
      _ => null,
    };
    return bits == null ? '$name $rate' : '$name $rate/$bits';
  }
  if (bitrate != null && bitrate > 0) {
    return '$name ${(bitrate / 1000).round()}';
  }
  return name;
}

/// The format column of a queue entry: what the engine read once it
/// opened, else its file's extension, else its source.
String entryFormat(Media media, LoadedDetails? loaded) {
  if (loaded?.format case final f?) return f;
  final path = media.uri.split('?').first;
  final dot = path.lastIndexOf('.');
  final slash = path.lastIndexOf('/');
  if (dot > slash && dot < path.length - 1) {
    final ext = path.substring(dot + 1).toLowerCase();
    return switch (ext) {
      'flac' || 'mp3' || 'wav' || 'aac' || 'ape' || 'dsf' => ext.toUpperCase(),
      'opus' => 'Opus',
      'ogg' || 'oga' => 'Ogg',
      'm4a' || 'mp4' => 'AAC',
      'wv' => 'WavPack',
      'aif' || 'aiff' => 'AIFF',
      _ => ext.toUpperCase(),
    };
  }
  return switch (originOf(media)) {
    MediaOrigin.http => 'Stream',
    final o => o.label,
  };
}

/// A failure, as short as the format column: "HTTP 404" for a refused
/// request, else "Failed".
String failureShort(EntryOutcome outcome) {
  final m = RegExp(r'\b([45]\d\d)\b').firstMatch(outcome.message ?? '');
  if (m != null && (outcome.message ?? '').toLowerCase().contains('http')) {
    return 'HTTP ${m.group(1)}';
  }
  return 'Failed';
}

/// The value of tag [key] in [metadata], ignoring case, or null when it is
/// missing or blank.
String? tagOf(Map<String, String> metadata, String key) {
  for (final e in metadata.entries) {
    if (e.key.toLowerCase() == key) {
      final v = e.value.trim();
      return v.isEmpty ? null : v;
    }
  }
  return null;
}

/// What one queue row shows. Built the same way for the current, the
/// played and the waiting entries: the tags the engine read win over what
/// the app knew when it queued the entry (its extras), which win over a
/// name taken from the URI.
@immutable
class QueueRowInfo {
  const QueueRowInfo({
    required this.title,
    required this.artist,
    required this.album,
    required this.origin,
    required this.duration,
    required this.artUrl,
  });

  /// Builds the row for [media] from its extras and, when it has loaded,
  /// the [loaded] details.
  factory QueueRowInfo.of(Media media, LoadedDetails? loaded) {
    return QueueRowInfo(
      title:
          loaded?.title ??
          stringExtra(media, 'title') ??
          loaded?.mediaTitle ??
          nameFromUri(media.uri),
      artist: loaded?.artist ?? stringExtra(media, 'artist'),
      album: loaded?.album ?? stringExtra(media, 'album'),
      origin: originOf(media),
      duration: durationOf(media, loaded),
      artUrl: stringExtra(media, 'art'),
    );
  }

  /// The length alone, for a total over a whole queue: the names cost far
  /// more to work out.
  static Duration? durationOf(Media media, LoadedDetails? loaded) {
    if (loaded?.duration case final known?) return known;
    final ms = media.extras?['durationMs'];
    return ms is int && ms > 0 ? Duration(milliseconds: ms) : null;
  }

  final String title;
  final String? artist;
  final String? album;
  final MediaOrigin origin;
  final Duration? duration;
  final String? artUrl;

  /// The second line of the row: the artist when known, then the source.
  String get subtitle =>
      artist == null ? origin.label : '$artist$metaSeparator${origin.label}';
}
