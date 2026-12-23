import 'package:flutter/widgets.dart';
import 'package:mpv_studio/features/engine/engine_board.dart';
import 'package:mpv_studio/features/engine/engine_session.dart';

import 'fake_player.dart';

/// The Engine page on [player], its session sampled once on a clock that
/// stands at zero.
Widget engineBoardOn(FakePlayer player) => _EngineOn(player);

class _Still extends Stopwatch {
  @override
  int get elapsedMicroseconds => 0;

  @override
  Duration get elapsed => Duration.zero;
}

class _EngineOn extends StatefulWidget {
  const _EngineOn(this.player);

  final FakePlayer player;

  @override
  State<_EngineOn> createState() => _EngineOnState();
}

class _EngineOnState extends State<_EngineOn> {
  late final _session = EngineSession(
    widget.player,
    interval: const Duration(hours: 1),
    clock: _Still.new,
    cpu: () => null,
  );

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EngineBoard(
    player: widget.player,
    session: _session,
    onSetting: (_) {},
    onLink: (_) {},
  );
}
