import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'track_length.dart';

/// Drop-in for a [State] that needs to listen to one or more streams for
/// the lifetime of the widget. Removes the `didChangeDependencies` guard +
/// per-field `StreamSubscription` + `dispose` bookkeeping that was
/// copy-pasted across every visualizer and page.
///
/// Override [onSubscribe] (called exactly once, after dependencies are
/// first available so `InheritedWidget`s like `PlayerScope` can be read)
/// and register streams with [listen]. Cancellation is automatic.
///
/// ```dart
/// class _State extends State<Foo> with StreamListenerState<Foo> {
///   @override
///   void onSubscribe() {
///     final player = PlayerScope.of(context);
///     listen(player.stream.pcm, _onFrame);
///   }
/// }
/// ```
mixin StreamListenerState<T extends StatefulWidget> on State<T> {
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _subscribed = false;

  /// Register the widget's stream listeners here. Called once, lazily, on
  /// the first [didChangeDependencies].
  void onSubscribe();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) return;
    _subscribed = true;
    onSubscribe();
  }

  /// Subscribe to [stream] for the widget's lifetime; cancelled in
  /// [dispose] automatically.
  void listen<E>(Stream<E> stream, void Function(E event) onData) {
    _subscriptions.add(stream.listen(onData));
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }
}

/// A part that changes all the time in a page that does not: a time, a
/// level, a playhead. It builds, lays out and paints on its own, where
/// without it a change would do so for the whole page: a widget that
/// builds again under a [LayoutBuilder] lays that one out again, and paints
/// all it is painted with. The room it is given has to be of a set size.
class LiveArea extends StatelessWidget {
  const LiveArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: LayoutBuilder(builder: (context, _) => child));
}

/// Pairs a `player.stream.X` with its `player.state.X` seed in one
/// widget so call sites never write `?? default` fallbacks. The single
/// reactive primitive used across MPV Studio.
///
/// State streams replay their current value to each new listener, but that
/// first event arrives after the first frame. [initial] fills that frame, so
/// a widget never flashes a default before showing the real value.
///
/// It builds for a new value only, and not at all on a page kept alive
/// behind another: that one catches up when it shows again. The engine
/// repeats some values ten times a second, even while paused.
class Live<T> extends StatefulWidget {
  final Stream<T> stream;
  final T initial;
  final Widget Function(BuildContext context, T value) builder;

  const Live({
    super.key,
    required this.stream,
    required this.initial,
    required this.builder,
  });

  @override
  State<Live<T>> createState() => _LiveState<T>();
}

class _LiveState<T> extends State<Live<T>> {
  late T _value = widget.initial;
  StreamSubscription<T>? _sub;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Showing again builds on its own, with the last value.
    _shown = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(Live<T> old) {
    super.didUpdateWidget(old);
    if (old.stream == widget.stream) return;
    _sub?.cancel();
    _listen();
  }

  void _listen() {
    _sub = widget.stream.listen((v) {
      if (v == _value) return;
      _value = v;
      if (_shown) setState(() {});
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// The position of [player] for a clock and a progress line: [builder]
/// runs when the second turns or the line moves by one part in [steps]
/// (under a pixel), not on each of the engine's many events.
class LivePosition extends StatefulWidget {
  const LivePosition({super.key, required this.player, required this.builder});

  static const int steps = 2000;

  final PlayerApi player;
  final Widget Function(BuildContext context, Duration position) builder;

  @override
  State<LivePosition> createState() => _LivePositionState();
}

class _LivePositionState extends State<LivePosition> {
  late Stream<Duration> _steps = _of(widget.player);

  static Stream<Duration> _of(PlayerApi player) =>
      player.stream.position.distinct((a, b) {
        if (a.inSeconds != b.inSeconds) return false;
        final length = player.length.inMicroseconds;
        return length <= 0 ||
            (a - b).inMicroseconds.abs() * LivePosition.steps < length;
      });

  @override
  void didUpdateWidget(LivePosition old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) _steps = _of(widget.player);
  }

  @override
  Widget build(BuildContext context) => Live<Duration>(
    stream: _steps,
    initial: widget.player.state.playback.position,
    builder: widget.builder,
  );
}
