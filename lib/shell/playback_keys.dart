import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/effects/rack_controller.dart';
import '../features/now_playing/transport_actions.dart';
import '../studio/control_steps.dart';
import '../studio/playback_issues.dart';
import '../util/track_length.dart';
import 'playback_shortcuts.dart';

/// Whether [event] asks for the shortcut help: a press of F1, or of the
/// key that types ?, outside a text field.
bool isShortcutHelpKey(KeyEvent event) {
  if (event is! KeyDownEvent || _focusElsewhere()) return false;
  return event.logicalKey == LogicalKeyboardKey.f1 || event.character == '?';
}

/// Applies the [PlaybackShortcuts] binding for [event] to [player]. What
/// the user should know about the result goes to [notify].
KeyEventResult handlePlaybackKey(
  PlayerApi player,
  KeyEvent event, {
  CallGuard guard = unguarded,
  Notify? notify,
  RackController? rack,
}) {
  if (event is KeyUpEvent) return KeyEventResult.ignored;
  if (_focusElsewhere()) return KeyEventResult.ignored;
  final keys = HardwareKeyboard.instance;

  // The speed keys go by the character typed, before the modifier check:
  // AltGr (Ctrl and Alt on Windows), Option or Shift may be what types it.
  final rate = _rateDelta(event);
  if (rate != null) {
    final typedWith =
        !keys.isMetaPressed && (!keys.isControlPressed || keys.isAltPressed);
    if (!typedWith) return KeyEventResult.ignored;
    if (event is! KeyRepeatEvent) {
      stepRate(player, guard, delta: rate, notify: notify);
    }
    return KeyEventResult.handled;
  }
  final key = event.logicalKey;
  final page = switch (key) {
    LogicalKeyboardKey.pageUp => -1,
    LogicalKeyboardKey.pageDown => 1,
    _ => 0,
  };
  // The chapters: Shift+Page Up and Down anywhere; Page Up and Down only
  // where they would not scroll anything.
  if (page != 0 &&
      !keys.isControlPressed &&
      !keys.isMetaPressed &&
      !keys.isAltPressed &&
      (keys.isShiftPressed || !_focusScrolls())) {
    if (event is! KeyRepeatEvent) {
      stepChapter(player, guard, page, notify: notify);
    }
    return KeyEventResult.handled;
  }
  if (keys.isControlPressed ||
      keys.isMetaPressed ||
      keys.isAltPressed ||
      keys.isShiftPressed) {
    return KeyEventResult.ignored;
  }

  // Seeking and the volume repeat while the key is held.
  final held = switch (key) {
    LogicalKeyboardKey.arrowLeft => () => guard(
      () => player.seek(-ControlSteps.now.value.seek, relative: true),
    ),
    LogicalKeyboardKey.arrowRight => () => guard(
      () => player.seek(ControlSteps.now.value.seek, relative: true),
    ),
    LogicalKeyboardKey.arrowUp => () => stepVolume(
      player,
      guard,
      ControlSteps.now.value.volume,
    ),
    LogicalKeyboardKey.arrowDown => () => stepVolume(
      player,
      guard,
      -ControlSteps.now.value.volume,
    ),
    _ => null,
  };
  if (held != null) {
    held();
    return KeyEventResult.handled;
  }

  if (key == LogicalKeyboardKey.keyB && rack != null) {
    if (event is! KeyRepeatEvent && rack.canBypass) {
      final on = !rack.bypass;
      rack.setBypass(on);
      notify?.call(on ? 'Effects bypassed' : 'Effects on');
    }
    return KeyEventResult.handled;
  }
  final tenth = _digit(event);
  if (tenth != null) {
    if (event is! KeyRepeatEvent && player.length > Duration.zero) {
      guard(() => player.seekToPercent(tenth * 10));
    }
    return KeyEventResult.handled;
  }
  final action = _pressActions[key];
  if (action == null) return KeyEventResult.ignored;
  // The app's Shortcuts map Space to ActivateIntent above this handler,
  // so a focused control would never see it: leave it to the control.
  if (key == LogicalKeyboardKey.space && _focusActivates()) {
    return KeyEventResult.ignored;
  }
  // The other keys act once per press, not on auto-repeat.
  if (event is! KeyRepeatEvent) action(player, guard, notify);
  return KeyEventResult.handled;
}

/// The digit [event] types, from the number row or the keypad, or null.
int? _digit(KeyEvent event) {
  final c = event.character ?? event.logicalKey.keyLabel;
  final digit = c.isEmpty ? '' : c[c.length - 1];
  final keypad = c.length > 1 && c.startsWith('Numpad ');
  return c.length == 1 || keypad ? int.tryParse(digit) : null;
}

typedef _Action =
    void Function(PlayerApi player, CallGuard guard, Notify? notify);

final Map<LogicalKeyboardKey, _Action> _pressActions = {
  LogicalKeyboardKey.space: (p, g, n) {
    // The play button says it on screen; a screen reader hears it, once
    // the player took it.
    final playing = !p.state.playback.playWhenReady;
    togglePlay(p, g).then((_) {
      if (p.state.playback.playWhenReady == playing) {
        _announce(playing ? 'Playing' : 'Paused');
      }
    });
  },
  LogicalKeyboardKey.keyM: (p, g, n) {
    final mute = !p.state.settings.mute;
    _announce(mute ? 'Muted' : 'Sound on');
    g(() => p.setMute(mute));
  },
  LogicalKeyboardKey.keyN: (p, g, n) =>
      skipTrack(p, g, forward: true, notify: n),
  LogicalKeyboardKey.keyP: (p, g, n) =>
      skipTrack(p, g, forward: false, notify: n),
  LogicalKeyboardKey.keyU: (p, g, n) => g(p.revertSeek),
  LogicalKeyboardKey.keyL: (p, g, n) => cycleAbLoop(p, g, notify: n),
  LogicalKeyboardKey.backspace: (p, g, n) =>
      stepRate(p, g, reset: true, notify: n),
};

/// The speed step [event] asks for, or `null`. The character typed
/// decides when there is one: the key that types [ on one layout types
/// something else on another, and Shift with [ types {. Without a
/// character, the logical key does.
double? _rateDelta(KeyEvent event) {
  final step = ControlSteps.now.value.rate;
  final c = event.character;
  if (c != null && c.isNotEmpty) {
    return switch (c) {
      '[' || '-' => -step,
      ']' || '+' || '=' => step,
      _ => null,
    };
  }
  return switch (event.logicalKey) {
    LogicalKeyboardKey.bracketLeft ||
    LogicalKeyboardKey.minus ||
    LogicalKeyboardKey.numpadSubtract => -step,
    LogicalKeyboardKey.bracketRight ||
    LogicalKeyboardKey.equal ||
    LogicalKeyboardKey.add ||
    LogicalKeyboardKey.numpadAdd => step,
    _ => null,
  };
}

/// Whether the keys belong to something else: a text field has the
/// focus, or the focus is in a menu, dialog or sheet (which use the
/// arrows and Space themselves).
bool _focusElsewhere() {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  if (focused.widget is EditableText ||
      focused.findAncestorWidgetOfExactType<EditableText>() != null) {
    return true;
  }
  return ModalRoute.of(focused) is PopupRoute;
}

/// Says [message] to a screen reader.
void _announce(String message) {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null) return;
  SemanticsService.sendAnnouncement(view, message, TextDirection.ltr);
}

/// Whether the focus is inside something Page Up and Down scroll.
bool _focusScrolls() {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  // Page Up and Down scroll up and down: a sideways list is not theirs.
  final scrollable = Scrollable.maybeOf(focused, axis: Axis.vertical);
  return scrollable != null &&
      scrollable.position.maxScrollExtent > scrollable.position.minScrollExtent;
}

/// Whether the focused widget is a control that Space activates.
bool _focusActivates() {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  const intent = ActivateIntent();
  final action = Actions.maybeFind<ActivateIntent>(focused, intent: intent);
  return action != null && action.isEnabled(intent);
}
