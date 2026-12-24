import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../audio/spectrum.dart';
import '../playback_scope.dart';

/// The levels of the output spectrum, renewed with the sound. Painters
/// repaint on it, so a new reading builds no widget.
class SpectrumLevels extends ChangeNotifier {
  Float32List? _bands;

  /// The levels, 0 to 1, log-spaced; null before a sound.
  Float32List? get bands => _bands;

  /// The frequency of the loudest tone, finer than the levels.
  double? get loudestHz => _loudest;
  double? _loudest;

  void _set(Float32List v, [double? loudest]) {
    _bands = v;
    _loudest = loudest;
    notifyListeners();
  }

  /// Hands tests the levels to draw, in place of the analysis.
  @visibleForTesting
  static Stream<Float32List> Function(PlayerApi player)? debugSource;
}

/// A frequency as a label says it: 20 Hz, 20 kHz, 1.5 kHz.
String spectrumHz(double f) => f >= 1000
    ? '${(f / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kHz'
    : '${f.round()} Hz';

/// Builds the output spectrum: [builder] gets how it is set and the
/// levels to paint. It analyzes only while its page shows.
class SpectrumFeed extends StatefulWidget {
  const SpectrumFeed({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    SpectrumSettings settings,
    SpectrumView view,
    SpectrumLevels levels,
  )
  builder;

  @override
  State<SpectrumFeed> createState() => _SpectrumFeedState();
}

class _SpectrumFeedState extends State<SpectrumFeed> {
  final _levels = SpectrumLevels();
  PlayerApi? _player;
  ValueNotifier<SpectrumView>? _view;
  late SpectrumSettings _settings;
  StreamSubscription<SpectrumSettings>? _settingsSub;
  StreamSubscription<Object?>? _sound;
  Object? _key;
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
    _listen();
  }

  SpectrumView get _shown => _view?.value ?? const SpectrumView();

  void _onView() {
    setState(() {});
    _listen();
  }

  void _listen() {
    // How often the samples come does not change what is drawn.
    final settings = _settings.copyWith(
      emitInterval: SpectrumSettings.defaults.emitInterval,
    );
    final key = TickerMode.valuesOf(context).enabled && !_hidden
        ? (_player, settings, _shown)
        : null;
    if (key == _key) return;
    _key = key;
    _sound?.cancel();
    _sound = null;
    if (key == null) return;
    final player = _player!;
    if (SpectrumLevels.debugSource case final source?) {
      _sound = source(player).listen(_levels._set);
      return;
    }
    final analyzer = SpectrumAnalyzer(settings, view: _shown);
    _sound = player.stream.pcm.listen((f) {
      if (analyzer.push(f) case final bands?) {
        _levels._set(bands, analyzer.loudestHz);
      }
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _view?.removeListener(_onView);
    _settingsSub?.cancel();
    _sound?.cancel();
    _levels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _settings, _shown, _levels);
}
