import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'console_values.dart';

/// A property watched, its value now, and whether it just changed.
@immutable
class WatchItem {
  const WatchItem({
    required this.name,
    required this.value,
    this.fraction,
    this.changed = false,
  });

  final String name;
  final String value;

  /// How full, 0 to 1, for a value with a bound (the cache ahead).
  final double? fraction;

  /// Changed within the last 600 ms: it flashes.
  final bool changed;
}

/// The properties the Console watches, read four times a second while
/// they show.
class PropertyWatches extends ChangeNotifier {
  PropertyWatches(this.player, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final PlayerApi player;
  final DateTime Function() _clock;

  static const every = Duration(milliseconds: 250);
  static const _flash = Duration(milliseconds: 600);

  final _names = <String>[
    'time-pos',
    'audio-params',
    'demuxer-cache-duration',
    'cache-buffering-state',
    'volume',
  ];

  /// What each read last, and when it changed (null for the first read).
  final _read = <String, ({String value, double? fraction, DateTime? at})>{};
  Timer? _timer;

  /// A reading is on its way: the next tick waits for it.
  bool _reading = false;
  bool _disposed = false;

  int get length => _names.length;

  List<WatchItem> get items {
    final now = _clock();
    return [
      for (final name in _names)
        WatchItem(
          name: name,
          value: _read[name]?.value ?? '…',
          fraction: _read[name]?.fraction,
          changed: switch (_read[name]?.at) {
            final at? => now.difference(at) < _flash,
            null => false,
          },
        ),
    ];
  }

  String valueOf(String name) => _read[name]?.value ?? '';

  /// Reads while [on]: only what somebody sees is worth asking for.
  void keep(bool on) {
    if (on && _timer == null) {
      _timer = Timer.periodic(every, (_) => _poll());
      unawaited(_poll());
    } else if (!on) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void add(String name) {
    if (_names.contains(name)) return;
    _names.add(name);
    notifyListeners();
    unawaited(_poll());
  }

  void remove(String name) {
    _names.remove(name);
    _read.remove(name);
    notifyListeners();
  }

  Future<void> _poll() async {
    // With none to read it would answer at once, in the build that asked.
    if (_reading || _names.isEmpty) return;
    _reading = true;
    try {
      await _readAll();
    } finally {
      _reading = false;
    }
  }

  Future<void> _readAll() async {
    final now = _clock();
    final next = <String, ({String value, double? fraction, DateTime? at})>{};
    for (final name in List.of(_names)) {
      final raw = await readProperty(player, name);
      double? fraction;
      if (name == 'demuxer-cache-duration') {
        final ahead = double.tryParse(
          await readProperty(player, 'demuxer-readahead-secs') ?? '',
        );
        final v = double.tryParse(raw ?? '');
        if (ahead != null && ahead > 0 && v != null) fraction = v / ahead;
      }
      final value = watchValue(name, raw);
      final before = _read[name];
      next[name] = (
        value: value,
        fraction: fraction,
        at: before == null
            ? null
            : before.value == value
            ? before.at
            : now,
      );
    }
    if (_disposed) return;
    _read
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
