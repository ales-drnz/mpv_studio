import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/transport_actions.dart';
import '../studio/control_steps.dart';
import '../studio/playback_issues.dart';
import 'playback_keys.dart';
import 'shortcuts_page.dart';

export 'playback_keys.dart';
export 'shortcuts_page.dart';

/// Desktop keyboard shortcuts for playback, active anywhere in the app;
/// [playbackShortcutList] lists them and [showShortcutHelp] shows that
/// list (on ? or F1).
///
/// Keys are left alone while a text field has focus, while a menu, dialog
/// or sheet is open, when a modifier is held (so system and app shortcuts
/// keep working; Shift is allowed for the ?) and when [enabled] is false.
/// The speed keys match the character the key types, so [ and ] work on
/// layouts that reach them with AltGr or Option (Italian, German), and
/// - and + (or =) do the same for layouts with no brackets at hand; the
/// modifiers that type those characters are allowed there.
/// Space goes to a focused button, switch or other control that
/// activates (it has an enabled `ActivateIntent`), and plays or pauses
/// only otherwise. The player calls run through [guard]; what the
/// user should know (the end of the queue, a new speed) shows as a toast.
class PlaybackShortcuts extends StatelessWidget {
  final PlayerApi player;
  final bool enabled;
  final CallGuard guard;
  final Widget child;

  const PlaybackShortcuts({
    super.key,
    required this.player,
    required this.child,
    this.enabled = true,
    this.guard = unguarded,
    this.rack,
  });

  /// The effects rack B bypasses; no B without.
  final RackController? rack;

  /// How far Left and Right go.
  static Duration get seekStep => ControlSteps.now.value.seek;

  /// The volume step of Up and Down, in percent.
  static double get volumeStep => ControlSteps.now.value.volume;

  /// The speed step of [ and ] (also - and +).
  static double get rateStep => ControlSteps.now.value.rate;

  @override
  Widget build(BuildContext context) {
    return Focus(
      // Holds the focus when nothing else does, so the keys arrive.
      autofocus: true,
      debugLabel: 'PlaybackShortcuts',
      onKeyEvent: (node, event) {
        if (!enabled) return KeyEventResult.ignored;
        if (isShortcutHelpKey(event)) {
          showShortcutHelp(context);
          return KeyEventResult.handled;
        }
        return handlePlaybackKey(
          player,
          event,
          guard: guard,
          notify: feedbackFor(context),
          rack: rack,
        );
      },
      child: child,
    );
  }
}
