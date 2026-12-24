import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/tone_generator.dart';

/// A live PCM input as the Live PCM tab drives it: the part of a
/// [PcmSource] it uses, so a test can stand in for the engine.
abstract class LivePcm {
  /// Completes when the input can take more audio (see [PcmSource.ready]).
  Future<void> get ready;

  /// Queues a chunk of samples.
  void add(Uint8List chunk);

  /// Ends the input once the buffered audio has played.
  Future<void> close();

  /// Stops it at once.
  void abort();

  /// The audio waiting for the player.
  Duration get buffered;

  /// Whether the player is through with it (it stopped, or it drained).
  bool get isDone;
}

/// Opens a live input of [format] as the player's only entry.
typedef OpenLivePcm =
    Future<LivePcm> Function(
      PcmFormat format, {
      required bool lowLatency,
      required Map<String, Object?> extras,
    });

/// A [PcmSource] of the engine as a [LivePcm].
class EnginePcm implements LivePcm {
  EnginePcm(this._source);
  final PcmSource _source;

  @override
  Future<void> get ready => _source.ready;
  @override
  void add(Uint8List chunk) => _source.add(chunk);
  @override
  Future<void> close() => _source.close();
  @override
  void abort() => _source.abort();
  @override
  Duration get buffered => _source.buffered;
  @override
  bool get isDone => _source.isDone;
}

/// Makes a test signal and feeds it to a live input for as long as the
/// player reads it.
class PcmFeed extends ChangeNotifier {
  /// The format of the samples.
  static const PcmFormat format = PcmFormat(sampleRate: 48000, channels: 2);

  /// The audio made per chunk.
  static const Duration chunk = Duration(milliseconds: 20);

  /// The signal: a change is heard once the audio made before it played.
  final generator = ToneGenerator(sampleRate: format.sampleRate);

  LivePcm? _source;
  bool _starting = false;
  bool _disposed = false;

  /// Whether an input is being opened.
  bool get starting => _starting;

  /// Whether the player reads the signal, or waits paused on it.
  bool get playing => !(_source?.isDone ?? true);

  /// The audio waiting for the player.
  Duration get buffered => _source?.buffered ?? Duration.zero;

  /// Opens an input with [open], null when it could not, and feeds it.
  Future<void> start(Future<LivePcm?> Function() open) async {
    if (_starting) return;
    _starting = true;
    notifyListeners();
    try {
      final source = await open();
      if (source == null) return;
      if (_disposed) {
        // Gone while the input opened (on the web it waits for the
        // engine's module): nobody would feed it.
        source.abort();
        return;
      }
      _source = source;
      unawaited(_feed(source));
    } finally {
      _starting = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Makes audio while [source] is the one fed and the player reads it: the
  /// input is [LivePcm.ready] while it wants more.
  Future<void> _feed(LivePcm source) async {
    while (identical(_source, source) && !source.isDone) {
      await source.ready;
      if (!identical(_source, source) || source.isDone) break;
      source.add(generator.next(chunk));
    }
    if (!identical(_source, source)) return;
    _source = null;
    notifyListeners();
  }

  void stop() {
    final source = _source;
    if (source == null) return;
    _source = null;
    source.abort();
    notifyListeners();
  }

  /// 20 ms of what the generator makes now, the left channel, -1 to 1.
  List<double> preview() {
    final copy = ToneGenerator(sampleRate: format.sampleRate)
      ..kind = generator.kind
      ..frequency = generator.frequency
      ..levelDb = generator.levelDb;
    final bytes = copy.next(const Duration(milliseconds: 20));
    final samples = bytes.buffer.asInt16List(
      bytes.offsetInBytes,
      bytes.lengthInBytes ~/ 2,
    );
    return [for (var i = 0; i < samples.length; i += 2) samples[i] / 32767];
  }

  @override
  void dispose() {
    _disposed = true;
    final source = _source;
    _source = null;
    source?.abort();
    super.dispose();
  }
}
