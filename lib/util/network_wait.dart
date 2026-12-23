import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import 'reactive.dart';

/// Whether the entry is held by the network: it waits for the next
/// attempt, or the player gave up on it. Not while the cache still plays.
extension NetworkHold on NetworkWait {
  bool get holds =>
      phase == NetworkWaitPhase.waiting || phase == NetworkWaitPhase.givenUp;
}

/// Why an entry waits, as a sentence with no full stop.
String networkCauseText(NetworkCause? cause) => switch (cause) {
  NetworkCause.blocked => 'The server refused the request',
  NetworkCause.server => 'The server has a problem',
  NetworkCause.network || null => 'The connection was lost',
};

/// Where the recovery stands at [now]: the cause, then what comes next
/// ("Trying again in 4 s"). [paused] is a player the user paused, for
/// which no attempt is due.
String networkWaitText(NetworkWait wait, DateTime now, {bool paused = false}) {
  final cause = networkCauseText(wait.cause);
  final next = switch (wait.phase) {
    NetworkWaitPhase.none => '',
    NetworkWaitPhase.givenUp =>
      wait.attempt == 1
          ? 'Gave up after 1 attempt.'
          : 'Gave up after ${wait.attempt} attempts.',
    _ => switch (wait.nextRetryAt) {
      final at? => switch (at.difference(now).inMilliseconds) {
        <= 0 => 'Trying again.',
        final ms => 'Trying again in ${(ms / 1000).ceil()} s.',
      },
      null when paused => 'Play to try again.',
      null => 'Trying again.',
    },
  };
  return next.isEmpty ? '$cause.' : '$cause. $next';
}

/// [wait] in a few words, for a reading: the phase, the attempts made.
String networkWaitBrief(NetworkWait wait, DateTime now) {
  final secs = switch (wait.nextRetryAt?.difference(now).inMilliseconds) {
    final ms? when ms > 0 => ' in ${(ms / 1000).ceil()} s',
    _ => '',
  };
  return switch (wait.phase) {
    NetworkWaitPhase.none => 'connected',
    NetworkWaitPhase.givenUp => 'gave up after ${wait.attempt}',
    _ => 'attempt ${wait.attempt + 1}$secs',
  };
}

/// Rebuilds [builder] with where [player]'s network recovery stands, and
/// each second while an attempt is due, for its countdown.
class NetworkWaitBuilder extends StatelessWidget {
  const NetworkWaitBuilder({
    super.key,
    required this.player,
    required this.builder,
  });

  final PlayerApi player;
  final Widget Function(BuildContext context, NetworkWait wait) builder;

  @override
  Widget build(BuildContext context) => Live<NetworkWait>(
    stream: player.stream.networkWait,
    initial: player.state.network.wait,
    builder: (context, wait) => wait.nextRetryAt == null
        ? builder(context, wait)
        : _EachSecond(
            key: ValueKey(wait.nextRetryAt),
            builder: (context) => builder(context, wait),
          ),
  );
}

class _EachSecond extends StatefulWidget {
  const _EachSecond({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<_EachSecond> createState() => _EachSecondState();
}

class _EachSecondState extends State<_EachSecond> {
  late final _timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
