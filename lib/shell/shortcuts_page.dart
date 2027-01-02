import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../studio/control_steps.dart';
import '../ui/studio_icon.dart';
import '../ui/tokens.dart';

/// The keyboard shortcuts, as (keys, action) pairs, in the order the help
/// lists them.
List<(String, String)> get playbackShortcutList => [
  ('Space', 'Play or pause'),
  (
    'Left, Right',
    'Seek ${ControlSteps.now.value.seek.inSeconds} s back or forward (hold to repeat)',
  ),
  ('0 to 9', 'Go to the start, then to each tenth of the track'),
  ('U', 'Undo the last seek'),
  ('Up, Down', 'Volume up or down'),
  ('M', 'Mute or unmute'),
  ('N', 'Next track'),
  ('P', 'Previous track'),
  ('Shift+Page Up', 'Previous chapter (Page Up where nothing scrolls)'),
  ('Shift+Page Down', 'Next chapter (Page Down where nothing scrolls)'),
  ('L', 'A-B loop: set A, then B, then clear'),
  ('[ and ]', 'Slower or faster'),
  ('- and +', 'Also slower or faster (= too)'),
  ('Backspace', 'Normal speed'),
  ('B', 'Bypass the effects, or play them again'),
  ('? or F1', 'Show these shortcuts'),
];

/// How the help names the section keys: a browser keeps Ctrl+1 to 7 for
/// its own tabs, so there they work in the installed app only.
String sectionKeysLabel({bool web = kIsWeb}) =>
    web ? 'Ctrl+1 to 7 (in the app, not a browser)' : 'Ctrl+1 to 7';

/// The keys of the shell and the pages, by where they work, as the help
/// lists them after [playbackShortcutList].
final List<(String, List<(String, String)>)> pageShortcutList = [
  (
    'Anywhere',
    [
      (
        sectionKeysLabel(),
        'Go to Now Playing, Library, Queue, Effects, Engine, Console or Settings',
      ),
      ('Ctrl+K', 'Search the commands, the library and the settings'),
      ('Ctrl+I', 'Show or hide the side panel (wide windows)'),
      ('Ctrl+M', 'Show or hide the loudness meters (wide windows)'),
      ('Ctrl+L', 'Loudness normalization on or off'),
      ('Escape', 'Close a detail, a menu or a popover'),
      ('Menu, Shift+F10', 'The menu of the focused row'),
    ],
  ),
  (
    'Queue',
    [
      ('Enter', 'Play the selected track'),
      ('Delete', 'Remove it (with Undo)'),
      ('Alt+Up, Alt+Down', 'Move it one place'),
      ('Home, End', 'Select the first or the last'),
    ],
  ),
  (
    'Effects',
    [
      ('Alt+Up, Alt+Down', 'Move the focused stage'),
      ('Delete', 'Remove it (with Undo)'),
    ],
  ),
  ('Settings', [('Ctrl+F', 'Search the settings')]),
  (
    'Console',
    [
      ('Up, Down', 'Earlier commands'),
      ('Tab, Ctrl+Space', 'Complete, or list the commands'),
      ('Ctrl+L', 'Clear the log'),
    ],
  ),
  ('Sliders', [('Shift with an arrow', 'A finer step')]),
];

/// Shows the list of keyboard shortcuts on a reference page of its own
/// (Back or Escape closes it), never a dialog. On a second F1 while it
/// shows, nothing more opens.
Future<void> showShortcutHelp(BuildContext context) {
  if (ShortcutsPage._showing) return Future.value();
  ShortcutsPage._showing = true;
  return Navigator.of(context, rootNavigator: true)
      .push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: ShortcutsPage.routeName),
          builder: (context) => const ShortcutsPage(),
        ),
      )
      .whenComplete(() => ShortcutsPage._showing = false);
}

/// The keyboard shortcuts, by where they work, as a reference page.
class ShortcutsPage extends StatelessWidget {
  const ShortcutsPage({super.key});

  static const routeName = 'keyboard-shortcuts';

  /// Whether the page is on show, wherever it sits in the stack: a
  /// second F1 opens nothing more.
  static bool _showing = false;

  Widget _row((String, String) entry) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Tokens.s8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 160,
          child: Text(
            entry.$1,
            style: Tokens.numeric.copyWith(color: Tokens.fg),
          ),
        ),
        Expanded(child: Text(entry.$2, style: Tokens.body)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: Tokens.bg,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              // Built whole: a short reference, read and searched at once.
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Tokens.s24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: const StudioIcon(Icons.arrow_back_rounded),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: Tokens.s8),
                        Semantics(
                          header: true,
                          namesRoute: true,
                          child: Text(
                            'Keyboard shortcuts',
                            style: Tokens.title,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Tokens.s16),
                    for (final entry in playbackShortcutList) _row(entry),
                    for (final (where, entries) in pageShortcutList) ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          top: Tokens.s24,
                          bottom: Tokens.s4,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(where, style: Tokens.labelLg),
                        ),
                      ),
                      for (final entry in entries) _row(entry),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
