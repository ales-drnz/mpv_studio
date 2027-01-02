import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/effects_board.dart';
import 'package:mpv_studio/features/effects/chain_library.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/level_match.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';

import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// Records which stage taps the rack opens; every tap is silent.
class RecordingTaps {
  final opened = <(AudioFilter, int, TapSide)>[];
  Stream<PcmFrame> call(AudioFilter f, int instance, TapSide side) {
    opened.add((f, instance, side));
    return const Stream.empty();
  }
}

/// Pumps the rack page over [engine] at [size], laid out for [input], and
/// returns its controller. A pointer window from 840
/// wide has the shell's transport bar, as in the app.
Future<RackController> pumpRack(
  WidgetTester tester,
  FakeEngine engine, {
  Size size = const Size(800, 2400),
  InputMode input = InputMode.pointer,
  Palette palette = Palette.dark,
  double textScale = 1,
  EdgeInsets padding = EdgeInsets.zero,
  RecordingTaps? taps,
  void Function(RackController rack)? before,
  ChainLibrary? chains,
  LevelMatch Function(RackController rack)? match,
  BoardSignal signal = const BoardSignal(),
}) async {
  final rack = RackController(engine);
  addTearDown(rack.dispose);
  final matcher = match?.call(rack);
  if (matcher != null) addTearDown(matcher.dispose);
  before?.call(rack);
  final page = SignalChainView(
    rack: rack,
    chains: chains,
    match: matcher,
    signal: signal,
  );
  await pumpStudio(
    tester,
    Scaffold(
      body: RackEnvironment(
        taps: (taps ?? RecordingTaps()).call,
        pcm: const Stream.empty(),
        spectrum: const SpectrumSettings(),
        loudness: const Stream.empty(),
        child: input == InputMode.pointer && size.width >= Breakpoints.expanded
            ? TransportPresence(barShown: true, child: page)
            : page,
      ),
    ),
    size: size,
    input: input,
    palette: palette,
    textScale: textScale,
    padding: padding,
  );
  return rack;
}
