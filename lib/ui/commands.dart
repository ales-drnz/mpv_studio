import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'glyphs.dart';
import 'palette_model.dart';
import 'undo.dart';

export 'palette_model.dart';

/// One thing the app can do, named once: the same entry feeds the menus,
/// the keyboard shortcuts, the toolbars' tooltips and the command palette
/// (Ctrl+K), so a command is found, bound and labelled the same way
/// everywhere.
class StudioCommand {
  const StudioCommand({
    required this.id,
    required this.label,
    required this.run,
    this.group,
    this.icon,
    this.shortcut,
    this.bindShortcut = true,
    this.keyTaken,
    this.keywords = const [],
    this.isEnabled,
    this.detail,
    this.value,
    this.choices,
    this.glyph,
  });

  /// Where it acts and how things stand, beside its label in the palette
  /// ("Effects › loudnorm" and "off", joined with `metaSeparator`).
  final String Function()? detail;

  /// Its current value, on the right in the palette ("track").
  final String Function()? value;

  /// Its choices, shown in place in the palette; null for none.
  final List<PaletteChoice> Function()? choices;

  /// The board's line icon, in place of [icon].
  final Glyph? glyph;

  /// A stable id ("playback.toggle", "queue.clear").
  final String id;

  /// What it does, as a menu would say it ("Play or pause").
  final String label;

  /// The heading it sits under in the palette ("Playback").
  final String? group;
  final IconData? icon;

  /// Its keyboard shortcut, if any.
  final SingleActivator? shortcut;

  /// Whether [CommandShortcuts] binds [shortcut]. False for a command
  /// whose key is handled elsewhere (the playback keys, which follow the
  /// character typed): the palette and the tooltips still show it.
  final bool bindShortcut;

  /// Whether its key is the page's own now, the command standing aside
  /// though it still runs from the palette (Ctrl+L clears the Console's
  /// log there); null means never.
  final bool Function()? keyTaken;

  /// More words that find it ("pause", "resume" for "Play or pause").
  final List<String> keywords;

  final VoidCallback run;

  /// Whether it can run now; null means always.
  final bool Function()? isEnabled;

  bool get enabled => isEnabled?.call() ?? true;
}

/// The commands registered by the parts of the app on screen.
///
/// A page registers its commands while it is shown ([register] returns
/// the function that takes them away again) and [CommandShortcuts] binds
/// their shortcuts; the palette reads [search].
class CommandRegistry extends ChangeNotifier {
  final Map<String, StudioCommand> _commands = {};
  bool _notifyPending = false;
  bool _disposed = false;

  /// Tells the listeners, after the frame when a widget registers or
  /// removes commands while the tree builds (its initState, its dispose).
  /// A build outside a frame (runApp attaching the tree, with the
  /// scheduler idle) is told once that build ends, not in the middle of
  /// it. In release builds the framework builds a scope marked dirty
  /// mid-build anyway; the check is the debug one.
  void _changed() {
    final binding = SchedulerBinding.instance;
    final phase = binding.schedulerPhase;
    final building = WidgetsBinding.instance.buildOwner?.debugBuilding ?? false;
    if (phase == SchedulerPhase.idle && building) {
      if (_notifyPending) return;
      _notifyPending = true;
      scheduleMicrotask(() {
        _notifyPending = false;
        if (!_disposed) notifyListeners();
      });
      return;
    }
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      notifyListeners();
      return;
    }
    if (_notifyPending) return;
    _notifyPending = true;
    binding.addPostFrameCallback((_) {
      _notifyPending = false;
      if (!_disposed) notifyListeners();
    });
    binding.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Every command, in the order registered.
  Iterable<StudioCommand> get all => _commands.values;

  final List<PaletteSource> _sources = [];

  /// What the palette searches beside the commands.
  Iterable<PaletteSource> get sources => _sources;

  /// Adds [source]; returns the function that takes it away.
  VoidCallback registerSource(PaletteSource source) {
    _sources.add(source);
    _changed();
    return () {
      if (_sources.remove(source) && !_disposed) _changed();
    };
  }

  StudioCommand? operator [](String id) => _commands[id];

  /// Adds [command], replacing one with the same id; returns the function
  /// that removes it (only if it has not been replaced since).
  VoidCallback register(StudioCommand command) {
    _commands[command.id] = command;
    _changed();
    return () {
      if (identical(_commands[command.id], command)) {
        _commands.remove(command.id);
        if (!_disposed) _changed();
      }
    };
  }

  /// Runs the command [id] if it is registered and enabled; returns
  /// whether it ran.
  bool invoke(String id) {
    final command = _commands[id];
    if (command == null || !command.enabled) return false;
    command.run();
    return true;
  }

  /// The commands matching [query], best first: a label that starts with
  /// it, then a word of the label that does, then one that contains it,
  /// then a keyword or the group, then the letters of the query in order
  /// ("pp" finds "Play or pause"). An empty query lists every command.
  List<StudioCommand> search(String query) {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return all.toList();
    final scored = <(int, int, StudioCommand)>[];
    var order = 0;
    for (final command in all) {
      // The query as typed first ("play or" ranks a label that starts
      // with it); else every word must match, in any order.
      var score = _score(command, words.join(' '));
      if (score == 0 && words.length > 1) {
        for (final w in words) {
          final s = _score(command, w);
          if (s == 0) {
            score = 0;
            break;
          }
          score += s;
        }
        score = score ~/ words.length;
      }
      if (score > 0) scored.add((score, order, command));
      order++;
    }
    scored.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
    });
    return [for (final s in scored) s.$3];
  }

  static int _score(StudioCommand command, String q) {
    final label = command.label.toLowerCase();
    if (label.startsWith(q)) return 50;
    final words = label.split(RegExp(r'[\s\-_/.]+'));
    if (words.any((w) => w.startsWith(q))) return 40;
    if (label.contains(q)) return 30;
    final extra = [
      ...command.keywords,
      ?command.group,
    ].map((k) => k.toLowerCase());
    if (extra.any((k) => k.startsWith(q))) return 20;
    if (extra.any((k) => k.contains(q))) return 15;
    if (_inOrder(label, q)) return 10;
    return 0;
  }

  static bool _inOrder(String text, String q) {
    var i = 0;
    for (final c in text.codeUnits) {
      if (i < q.length && c == q.codeUnitAt(i)) i++;
    }
    return i == q.length;
  }
}

/// Hands a [CommandRegistry] down the tree.
class CommandScope extends InheritedNotifier<CommandRegistry> {
  const CommandScope({
    super.key,
    required CommandRegistry registry,
    required super.child,
  }) : super(notifier: registry);

  static CommandRegistry of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<CommandScope>();
    assert(scope != null, 'No CommandScope above this context');
    return scope!.notifier!;
  }

  static CommandRegistry? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CommandScope>()?.notifier;
}

class _CommandKeyIntent extends Intent {
  const _CommandKeyIntent(this.activator);
  final SingleActivator activator;
}

/// The keys a text field uses: plain keys (letters, Space, the arrows,
/// Delete) and the editing chords (select all, copy, paste, undo, word
/// moves). A command bound to one of them stands aside while a text field
/// has focus.
bool _textEditingKey(SingleActivator a) {
  if (!a.control && !a.meta && !a.alt) return true;
  final chords = {
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyY,
    LogicalKeyboardKey.keyZ,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.delete,
    LogicalKeyboardKey.home,
    LogicalKeyboardKey.end,
  };
  return chords.contains(a.trigger);
}

/// Binds the shortcut of every command in [registry] below it, and keeps
/// the bindings current as commands come and go. When several commands
/// share a key the first enabled one runs; with none enabled the key
/// falls through. A key that edits text falls through while a text field
/// has focus.
class CommandShortcuts extends StatelessWidget {
  const CommandShortcuts({
    super.key,
    required this.registry,
    required this.child,
  });

  final CommandRegistry registry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: registry,
      builder: (context, child) => Shortcuts(
        shortcuts: {
          for (final c in registry.all)
            if (c.shortcut != null && c.bindShortcut)
              c.shortcut!: _CommandKeyIntent(c.shortcut!),
        },
        child: Actions(
          actions: {_CommandKeyIntent: _CommandAction(registry)},
          child: child!,
        ),
      ),
      child: child,
    );
  }
}

class _CommandAction extends Action<_CommandKeyIntent> {
  _CommandAction(this.registry);

  final CommandRegistry registry;

  bool _standAside(SingleActivator a) => _textEditingKey(a) && isEditingText();

  StudioCommand? _target(SingleActivator a) {
    for (final c in registry.all) {
      if (c.shortcut == a &&
          c.bindShortcut &&
          c.enabled &&
          !(c.keyTaken?.call() ?? false)) {
        return c;
      }
    }
    return null;
  }

  @override
  bool isEnabled(_CommandKeyIntent intent) =>
      !_standAside(intent.activator) && _target(intent.activator) != null;

  @override
  bool consumesKey(_CommandKeyIntent intent) => !_standAside(intent.activator);

  @override
  Object? invoke(_CommandKeyIntent intent) {
    _target(intent.activator)?.run();
    return null;
  }
}

/// How [activator] reads in a tooltip, a menu or the palette: "Ctrl+K",
/// "Ctrl+Shift+Z", or on Apple platforms "⌘K", "⇧⌘Z".
String shortcutLabel(SingleActivator activator, {bool? apple}) {
  final mac =
      apple ??
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final key = _keyName(activator.trigger);
  if (mac) {
    return [
      if (activator.control) '⌃',
      if (activator.alt) '⌥',
      if (activator.shift) '⇧',
      if (activator.meta) '⌘',
      key,
    ].join();
  }
  return [
    if (activator.control) 'Ctrl',
    if (activator.meta) 'Meta',
    if (activator.alt) 'Alt',
    if (activator.shift) 'Shift',
    key,
  ].join('+');
}

String _keyName(LogicalKeyboardKey key) {
  return switch (key) {
    LogicalKeyboardKey.space => 'Space',
    LogicalKeyboardKey.arrowLeft => '←',
    LogicalKeyboardKey.arrowRight => '→',
    LogicalKeyboardKey.arrowUp => '↑',
    LogicalKeyboardKey.arrowDown => '↓',
    LogicalKeyboardKey.escape => 'Esc',
    LogicalKeyboardKey.enter => 'Enter',
    LogicalKeyboardKey.delete => 'Del',
    LogicalKeyboardKey.backspace => 'Backspace',
    LogicalKeyboardKey.pageUp => 'PgUp',
    LogicalKeyboardKey.pageDown => 'PgDn',
    _ => () {
      final label = key.keyLabel;
      return label.length == 1 ? label.toUpperCase() : label;
    }(),
  };
}
