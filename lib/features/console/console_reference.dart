import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../ui/widgets/meta_line.dart';
import '../settings/settings_catalog.dart';
import 'command_catalog.dart';
import 'completion_engine.dart';
import 'console_runner.dart';
import 'console_tokenizer.dart';
import 'console_values.dart';
import 'property_reference.dart';

/// A property's type and its value now, beside its suggestion.
typedef PropertyGist = ({String type, String value});

/// What the Reference says about the word under the cursor.
@immutable
class ReferenceInfo {
  const ReferenceInfo({
    required this.name,
    required this.kind,
    this.doc,
    this.facts = const [],
    this.example,
    this.link,
    this.setting,
  });

  final String name;

  /// Under the name: what it is and how it is used.
  final String kind;
  final String? doc;

  /// Type, Range, Now…
  final List<(String, String)> facts;
  final String? example;

  /// The setting that changes it: "Output › Sample rate".
  final String? link;

  /// That setting's id.
  final String? setting;
}

/// What a command line is about: a property (named by [kind] when a
/// suggestion says), or a command.
typedef ReferenceSubject = ({
  String? property,
  String? kind,
  MpvCommand? command,
});

/// The commands whose first argument is a property.
const _propertyCommands = {
  'set',
  'add',
  'cycle',
  'multiply',
  'del',
  'get',
  'getnode',
};

/// The words of [text] after mpv's prefixes: the command and its
/// arguments.
List<ConsoleToken> commandWords(String text) => scanConsoleLine(
  text,
  lenient: true,
).skipWhile((t) => kCommandPrefixes.contains(t.value)).toList();

/// The command or the Console verb called [name].
MpvCommand? commandNamed(String name) {
  if (kConsoleVerbs[name] case final verb?) {
    return MpvCommand(name, verb.$1, verb.$2);
  }
  return kMpvCommands.where((c) => c.name == name).firstOrNull;
}

/// What [text] is about with the caret at [cursor]: the suggestion
/// [picked] while the completion shows, else the property the command
/// takes, or the command under the caret.
ReferenceSubject referenceSubject(
  String text,
  int cursor, [
  Suggestion? picked,
]) {
  if (picked != null) {
    switch (picked.kind) {
      case SuggestionKind.property:
        return (property: picked.label, kind: picked.detail, command: null);
      case SuggestionKind.command:
        if (commandNamed(picked.label) case final c?) {
          return (property: null, kind: null, command: c);
        }
      case SuggestionKind.value:
        break;
    }
  }
  final at = cursor < 0 ? text.length : cursor.clamp(0, text.length);
  final words = commandWords(text);
  final under = words.indexWhere((t) => t.start <= at && at <= t.end);
  if (words.length > 1 &&
      _propertyCommands.contains(words.first.value) &&
      under != 0) {
    return (property: words[1].value, kind: null, command: null);
  }
  return (
    property: null,
    kind: null,
    command: words.isEmpty ? null : commandNamed(words.first.value),
  );
}

/// The Reference: what the engine and the app know of the command or the
/// property the command line is about, and of the properties suggested.
class ConsoleReference extends ChangeNotifier {
  ConsoleReference(this.player);

  final PlayerApi player;

  ReferenceInfo? _info;
  ReferenceInfo? get info => _info;

  final _gists = <String, PropertyGist>{};
  PropertyGist? gistOf(String property) => _gists[property];

  /// What [info] is for, or on its way for.
  String? _for;
  int _seq = 0;
  bool _disposed = false;

  /// Lets the same word be read again: a command run may have changed it.
  void expire() => _for = null;

  /// Follows the command line to [subject]. [active] is the command its
  /// arguments are typed for, asked once the engine has answered.
  void follow(ReferenceSubject subject, MpvCommand? Function() active) {
    final (:property, :kind, :command) = subject;
    final key = property != null
        ? 'p:$property'
        : command != null
        ? 'c:${command.name}'
        : null;
    if (key == _for) return;
    _for = key;
    final seq = ++_seq;
    if (property != null) {
      unawaited(_describe(property, kind ?? 'property', seq, active));
      return;
    }
    _info = command == null
        ? null
        : ReferenceInfo(
            name: command.name,
            kind: ['command', _usage(command)].join(metaSeparator),
            doc: command.doc.isEmpty ? null : command.doc,
          );
    notifyListeners();
  }

  static String _usage(MpvCommand c) => '${c.name} ${c.signature}'.trim();

  Future<void> _describe(
    String name,
    String kind,
    int seq,
    MpvCommand? Function() active,
  ) async {
    final doc = kPropertyDocs[name];
    final type = await readProperty(player, 'option-info/$name/type');
    final min = await readProperty(player, 'option-info/$name/min');
    final max = await readProperty(player, 'option-info/$name/max');
    final value = await readProperty(player, name);
    final effective = doc?.effective == null
        ? null
        : await readProperty(player, doc!.effective!);
    if (_disposed || seq != _seq) return;
    final command = active();
    final unit = doc?.unit ?? '';
    final entry = doc?.setting == null
        ? null
        : SettingsCatalog.byId(doc!.setting!);
    _info = ReferenceInfo(
      name: name,
      kind: [
        kind,
        command == null ? 'set <name> <value>' : _usage(command),
      ].join(metaSeparator),
      doc: doc?.doc,
      facts: [
        if (type != null && type.isNotEmpty) ('Type', type),
        if (min != null && max != null && min.isNotEmpty && max.isNotEmpty)
          (
            'Range',
            '${numberText(min)} – ${numberText(max)}'
                '${unit.isEmpty ? '' : ' $unit'}',
          ),
        if (value != null)
          (
            'Now',
            [
              if (doc?.zero != null && num.tryParse(value) == 0)
                '0 (${doc!.zero})'
              else
                value.isEmpty ? '""' : numberText(value),
              if (effective != null &&
                  effective.isNotEmpty &&
                  effective != value)
                numberText(effective),
            ].join(' → '),
          ),
      ],
      example:
          doc?.example ??
          (value == null || value.isEmpty ? null : 'set $name $value'),
      link: entry == null ? null : '${entry.group.title} › ${entry.title}',
      setting: entry?.id,
    );
    notifyListeners();
  }

  /// Reads the type and the value of the properties among [suggestions]
  /// that show first.
  void readGists(List<Suggestion> suggestions) {
    for (final s in suggestions.take(12)) {
      if (s.kind == SuggestionKind.property) unawaited(_readGist(s.label));
    }
  }

  Future<void> _readGist(String name) async {
    final type = await readProperty(player, 'option-info/$name/type') ?? '';
    final raw = await readProperty(player, name);
    if (_disposed) return;
    _gists[name] = (type: type, value: suggestionValue(name, type, raw));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
