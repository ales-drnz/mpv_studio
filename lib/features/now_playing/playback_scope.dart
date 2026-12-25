import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../audio/output_view.dart';
import '../../audio/spectrum.dart';
import '../../studio/playback_issues.dart';
import '../../studio/player_scope.dart';
import '../effects/rack_controller.dart';

/// What the Playback page and its widgets work with: the [player], the
/// [guard] every player call goes through, and the app services they read
/// when the app is around them. The page installs it, from the app's
/// [PlayerScope] or from what a test hands it.
class PlaybackScope extends InheritedWidget {
  const PlaybackScope({
    super.key,
    required this.player,
    this.guard = unguarded,
    this.failed,
    this.loudnessSeed,
    this.onAddMeter,
    this.spectrumView,
    this.outputView,
    this.rack,
    this.targetLufs = _usualTarget,
    required super.child,
  });

  /// The scope built from the app's [PlayerScope] above [context], or null
  /// when there is none (a widget test).
  static PlaybackScope? fromApp(BuildContext context, {required Widget child}) {
    final app = context.dependOnInheritedWidgetOfExactType<PlayerScope>();
    if (app == null) return null;
    final studio = app.studio;
    return PlaybackScope(
      player: studio.player,
      guard: studio.issues.guard,
      failed: studio.issues.failed,
      loudnessSeed: () => studio.normalizer.lastScan,
      onAddMeter: () => studio.rack.setMeter(true),
      spectrumView: studio.settings.spectrumView,
      outputView: studio.settings.outputView,
      rack: studio.rack,
      targetLufs: () => studio.normalizer.targetLufs,
      child: child,
    );
  }

  final PlayerApi player;

  /// Runs a player call and turns what it throws into a toast.
  final CallGuard guard;

  /// The queue entries whose last attempt to play failed.
  final ValueListenable<Set<Media>>? failed;

  /// The latest loudness scan, to show before the stream replays it.
  final LoudnessScan? Function()? loudnessSeed;

  /// Puts the loudness meter in the effect chain: without it there is no
  /// live reading. Null when there is no chain to put it in.
  final VoidCallback? onAddMeter;

  /// The channels and the detail of the spectrum; written to change them.
  final ValueNotifier<SpectrumView>? spectrumView;

  /// Which picture of the sound shows, and how; written to change it.
  final ValueNotifier<OutputView>? outputView;

  /// The user's effect chain, to tell a change of it from what the app
  /// adds after it for a comparison.
  final RackController? rack;

  /// The loudness aimed at, in LUFS.
  final double Function() targetLufs;

  static double _usualTarget() => -16;

  static PlaybackScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PlaybackScope>();
    assert(scope != null, 'No PlaybackScope above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(PlaybackScope old) =>
      old.player != player ||
      old.guard != guard ||
      old.failed != failed ||
      old.spectrumView != spectrumView ||
      old.outputView != outputView ||
      old.rack != rack;
}
