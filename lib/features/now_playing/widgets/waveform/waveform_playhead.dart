/// The playhead between position events: the last position heard, plus
/// the time a stopwatch has run since, at the playback rate.
class WaveformPlayhead {
  WaveformPlayhead(this._sw);

  final Stopwatch _sw;

  /// The last position heard.
  Duration get anchor => _anchor;
  Duration _anchor = Duration.zero;

  double rate = 1;

  /// Whether it is to play, stalled or not.
  bool get playing => _playing;
  bool _playing = false;

  /// The playback waits for data (an empty cache, a lost connection): the
  /// playhead stands still with it.
  bool get stalled => _stalled;
  bool _stalled = false;

  /// Whether it runs on between events.
  bool get moves => _playing && !_stalled;

  /// Takes over a playback at [position].
  void begin({
    required Duration position,
    required double rate,
    required bool playing,
  }) {
    _anchor = position;
    this.rate = rate;
    _playing = playing;
    if (playing) _sw.start();
  }

  /// Where it is now, in a track of [length] (zero for a live stream).
  Duration at(Duration length) {
    final ran = _playing && _sw.isRunning ? _sw.elapsedMicroseconds : 0;
    final d = _anchor + Duration(microseconds: (ran * rate).round());
    if (d < Duration.zero) return Duration.zero;
    return length > Duration.zero && d > length ? length : d;
  }

  /// The engine told the position. On a [live] stream the stopwatch and
  /// the engine's clock differ by a few milliseconds an event: met halfway
  /// a little at a time, or the whole waveform would tremble.
  void heard(
    Duration position, {
    bool live = false,
    Duration length = Duration.zero,
  }) {
    if (live && _sw.isRunning) {
      final now = at(length), off = position - now;
      if (off.abs() < const Duration(milliseconds: 150)) {
        position = now + off * 0.15;
      }
    }
    jumpTo(position);
    if (!_stalled) _sw.start();
  }

  /// A seek or a new track: on from exactly there, so that it never runs
  /// on from the old position and then snaps back.
  void jumpTo(Duration position) {
    _anchor = position;
    _sw.reset();
  }

  void setStalled(bool stalled, Duration position) {
    _stalled = stalled;
    jumpTo(position);
    stalled ? _sw.stop() : _sw.start();
  }

  void setPlaying(bool playing) {
    // A pause stops where the playhead is drawn, not at the last event.
    if (!playing) _anchor = at(Duration.zero);
    _playing = playing;
    if (!playing) return _sw.stop();
    _sw.reset();
    if (!_stalled) _sw.start();
  }
}
