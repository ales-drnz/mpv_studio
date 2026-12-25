import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

/// Whether the browser holds the page's sound until the user's first click
/// or key ([MpvAudioKit.needsUserGesture]). A playing track waits at its
/// position meanwhile. Never on the other platforms.
abstract final class SoundGate {
  static bool get held => debugHeld ?? MpvAudioKit.needsUserGesture;

  static Stream<bool> get changes =>
      debugChanges ?? MpvAudioKit.needsUserGestureStream;

  @visibleForTesting
  static bool? debugHeld;

  @visibleForTesting
  static Stream<bool>? debugChanges;
}
