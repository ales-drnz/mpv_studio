import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/loudness_history.dart';
import '../../../audio/output_view.dart';
import '../../../audio/spectrogram.dart';
import '../../../audio/spectrum.dart';
import '../../../audio/stereo_field.dart';
import '../../effects/runtime_params.dart';
import '../playback_scope.dart';
import 'spectrum_levels.dart';

/// What the pictures of the sound are drawn from. Painters repaint on
/// each part, so a new reading builds no widget.
class SoundReadings {
  final levels = SpectrumLevels();
  final held = SpectrumHold();

  /// The last levels analyzed, in dBFS, to draw them again another way
  /// while no sound comes.
  Float64List? _last;
  SpectrumAnalyzer? _analyzer;
  final spectrogram = Spectrogram();
  final stereo = StereoReadings();
  final loudness = LoudnessHistory();

  /// Lets the held peaks go.
  void clearHeld() {
    held.clear();
    _draw();
  }

  /// Draws the last levels again.
  void _draw() {
    final a = _analyzer, last = _last;
    if (a == null || last == null) return;
    _set(a, a.shape(last), a.shape(last, drawn: false));
  }

  void _set(
    SpectrumAnalyzer a,
    Float32List bands,
    Float32List real, {
    double? loudest,
  }) {
    final top = held.db;
    levels.set(
      bands,
      real: real,
      loudest: loudest ?? levels.loudestHz,
      held: top == null ? null : a.shape(top),
      heldReal: top == null ? null : a.shape(top, drawn: false),
    );
  }

  void _dispose() {
    levels.dispose();
    spectrogram.dispose();
    stereo.dispose();
    loudness.dispose();
  }
}

/// A [StereoField] that says when it changed.
class StereoReadings extends ChangeNotifier {
  final field = StereoField();

  void _add(PcmFrame f) {
    field.add(f);
    notifyListeners();
  }
}

/// Listens to the sound for the pictures of the meter card: [builder]
/// gets how they are set and what to paint. It analyzes only what shows,
/// and only while its page does.
class SoundFeed extends StatefulWidget {
  const SoundFeed({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    SpectrumSettings settings,
    SpectrumView view,
    OutputView output,
    SoundReadings readings,
  )
  builder;

  @override
  State<SoundFeed> createState() => _SoundFeedState();
}

class _SoundFeedState extends State<SoundFeed> {
  final _readings = SoundReadings();
  PlayerApi? _player;
  PlaybackScope? _scope;
  ValueNotifier<SpectrumView>? _view;
  ValueNotifier<OutputView>? _output;
  late SpectrumSettings _settings;
  StreamSubscription<SpectrumSettings>? _settingsSub;
  StreamSubscription<Object?>? _sound;
  final _history = <StreamSubscription<Object?>>[];
  Object? _key, _heldKey;
  PlayerApi? _recorded;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: _listen, onShow: _listen);
  }

  /// Whether nothing of the app is on screen: a minimised window, an app
  /// behind another on a phone, where the music goes on.
  static bool get _hidden => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = PlaybackScope.of(context);
    if (scope.rack != _scope?.rack) {
      _scope?.rack?.removeListener(_onRack);
      scope.rack?.addListener(_onRack);
    }
    _scope = scope;
    if (scope.player != _player) {
      final player = _player = scope.player;
      _settings = player.state.settings.spectrum;
      _settingsSub?.cancel();
      _settingsSub = player.stream.spectrum.listen((s) {
        if (!mounted || s == _settings) return;
        setState(() => _settings = s);
        _listen();
      });
    }
    if (scope.spectrumView != _view) {
      _view?.removeListener(_onView);
      _view = scope.spectrumView?..addListener(_onView);
    }
    if (scope.outputView != _output) {
      _output?.removeListener(_onView);
      _output = scope.outputView?..addListener(_onView);
    }
    _listen();
  }

  SpectrumView get _shown => _view?.value ?? const SpectrumView();
  OutputView get _out => _output?.value ?? const OutputView();

  void _onView() {
    if (!_out.hold && _readings.held.db != null) _readings.clearHeld();
    setState(() {});
    _listen();
  }

  void _listen() {
    final showing = TickerMode.valuesOf(context).enabled && !_hidden;
    _record(showing ? _player : null);
    // How often the samples come does not change what is drawn.
    final settings = _settings.copyWith(
      emitInterval: SpectrumSettings.defaults.emitInterval,
    );
    final out = _out;
    final key = !showing
        ? null
        : switch (out.shown) {
            // One analysis for the two.
            SoundView.spectrum ||
            SoundView.spectrogram => (_player, settings, _shown, out.tilt),
            SoundView.stereo => (_player, SoundView.stereo),
            SoundView.loudness => null,
          };
    if (key == _key) return;
    _key = key;
    _sound?.cancel();
    _sound = null;
    if (key == null) return;
    final player = _player!;
    if (out.shown == SoundView.stereo) {
      _readings.stereo.field.clear();
      _sound = player.stream.pcm.listen(_readings.stereo._add);
      return;
    }
    // What is held stays through a change of tilt, a rise or a fall: it
    // is of other levels once what they are of changes.
    final heldKey = (
      _player,
      _shown.channels,
      settings.window,
      settings.fftSize,
      settings.bandLowHz,
      settings.bandHighHz,
    );
    if (heldKey != _heldKey) {
      _readings.held.clear();
      _readings.spectrogram.clear();
      _readings._last = null;
      _heldKey = heldKey;
    }
    _readings.spectrogram.breakOff();
    if (SpectrumLevels.debugSource case final source?) {
      _sound = source(player).listen(_readings.levels.set);
      return;
    }
    final a = SpectrumAnalyzer(
      settings,
      view: _shown,
      tilt: out.tilt,
      linearRows: _readings.spectrogram.rows,
    );
    _readings
      .._analyzer = a
      .._draw();
    _sound = player.stream.pcm.listen((f) {
      final bands = a.push(f);
      if (bands == null) return;
      if (_out.hold) _readings.held.take(a.rawDb);
      _readings
        .._last = a.rawDb
        .._set(a, bands, a.trueLevels!, loudest: a.loudestHz);
      _readings.spectrogram.add(
        a.rawDb,
        a.linearDb,
        a.covered,
        missed: a.missed,
      );
    });
  }

  /// Keeps the loudness of [player], whichever picture shows: the
  /// readings come anyway, for the figures beside them.
  void _record(PlayerApi? player) {
    if (player == _recorded) return;
    _recorded = player;
    for (final s in _history) {
      s.cancel();
    }
    _history.clear();
    if (player == null) return;
    final h = _readings.loudness;
    if (h.runs.isNotEmpty) h.breakOff(LoudnessBreak.away);
    _chain = _scope?.rack?.playedChain ?? player.state.settings.audioEffects;
    var path = player.state.file.path;
    _history
      ..add(
        player.stream.loudnessMeter.listen(
          (l) => h.add(l, player.state.playback.position),
        ),
      )
      ..add(
        player.stream.path.listen((next) {
          if (next == path) return;
          path = next;
          h.breakOff(LoudnessBreak.track);
          _readings.spectrogram.breakOff();
        }),
      )
      ..add(
        player.stream.seekCompleted.listen((_) {
          h.breakOff(LoudnessBreak.jump);
          _readings.spectrogram.breakOff();
        }),
      );
    if (_scope?.rack == null) {
      _history.add(player.stream.audioEffects.listen(_onChain));
    }
  }

  List<AudioEffect> _chain = const [];

  void _onRack() {
    if (_recorded != null) _onChain(_scope!.rack!.playedChain);
  }

  /// A change the running filters do not take starts the meter over.
  void _onChain(List<AudioEffect> next) {
    final before = _chain;
    if (listEquals(before, next)) return;
    _chain = next;
    final live =
        before.length == next.length &&
        [
          for (var i = 0; i < next.length; i++) changesLive(before[i], next[i]),
        ].every((same) => same);
    if (!live) _readings.loudness.breakOff(LoudnessBreak.chain);
  }

  @override
  void dispose() {
    _life.dispose();
    _view?.removeListener(_onView);
    _output?.removeListener(_onView);
    _scope?.rack?.removeListener(_onRack);
    _settingsSub?.cancel();
    _sound?.cancel();
    for (final s in _history) {
      s.cancel();
    }
    _readings._dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _settings, _shown, _out, _readings);
}
