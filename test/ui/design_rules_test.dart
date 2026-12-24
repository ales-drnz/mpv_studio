import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The design language's hard rules, checked on the source: no squircle
/// anywhere, no raw colour outside the palette, no sharp or one-sided
/// corners, no animation that ignores reduced motion. Colours come from
/// `Tokens` (which reads the active `Palette`), shapes from
/// `Tokens.shape`, `Tokens.pill` and `CircleBorder`. `lib/ui` owns the
/// palette and the generated code is exempt.
void main() {
  final rules = <String, RegExp>{
    'a squircle (ContinuousRectangleBorder)': RegExp(
      r'ContinuousRectangleBorder',
    ),
    'the word squircle': RegExp('squircle', caseSensitive: false),
    'a raw colour literal (use Tokens)': RegExp(r'Color\(0x'),
    'a raw colour constructor (use Tokens)': RegExp(
      r'Color\.from(ARGB|RGBO)\(',
    ),
    'a Material colour (use Tokens; Colors.transparent is fine)': RegExp(
      r'Colors\.(?!transparent\b)\w+',
    ),
    'a one-sided or sharp corner (use Tokens.shape)': RegExp(
      r'BorderRadius\.(only|zero|vertical|horizontal)\b|Radius\.zero\b',
    ),
    // Reduced motion: an animation's duration goes through Tokens.motion.
    'an animation duration outside Tokens.motion': RegExp(
      r'duration: (const Duration\(milliseconds:|kNavTransition\b)',
    ),
  };

  // Lines that may break a rule on purpose, as `path: rule`. Fade masks
  // live in lib/ui (ScrollFade), so none is needed today.
  const allowed = <String>{};

  test('lib follows the design rules', () {
    final offences = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) {
          final path = f.path.replaceAll(r'\', '/');
          return !path.startsWith('lib/ui/') &&
              !path.startsWith('lib/generated/');
        });
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final MapEntry(key: name, value: rule) in rules.entries) {
          if (rule.hasMatch(lines[i]) && !allowed.contains('$path: $name')) {
            offences.add('$path:${i + 1}: $name');
          }
        }
        // A BoxDecoration is a sharp rectangle unless it rounds or is a
        // circle (within its next few lines).
        if (lines[i].contains('BoxDecoration(')) {
          final decoration = lines.skip(i).take(6).join(' ');
          if (!decoration.contains('BoxShape.circle') &&
              !decoration.contains('borderRadius:')) {
            offences.add('$path:${i + 1}: a sharp BoxDecoration');
          }
        }
      }
    }
    expect(offences, isEmpty, reason: offences.join('\n'));
  });

  test('lib/ui draws no squircle either', () {
    final offences = [
      for (final f
          in Directory('lib/ui')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')))
        if (f.readAsStringSync().contains('ContinuousRectangleBorder')) f.path,
    ];
    expect(offences, isEmpty, reason: offences.join('\n'));
  });

  // Boxes are flat: a fill makes the shape. A line around one is only the
  // ring of a field being typed in, in the accent or the red of an error.
  test('no box has an outline', () {
    final side = RegExp(r'BorderSide\(\s*color: ([^,]+),');
    const rings = {
      'Tokens.accent',
      'search.invalid ? Tokens.red : Tokens.accent',
    };
    // Marks, not boxes: a radio, a node on the wire.
    const marks = {
      'lib/ui/widgets/controls/phone_choices.dart',
      'lib/features/effects/board/chain_wire.dart',
      'lib/ui/app_theme.dart',
      'lib/ui/widgets/controls/app_text_field.dart',
    };
    final offences = [
      for (final f
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')))
        if (!marks.contains(f.path.replaceAll(r'\', '/')))
          for (final m in side.allMatches(f.readAsStringSync()))
            if (!rings.contains(m[1]!.trim())) '${f.path}: ${m[1]}',
    ];
    expect(offences, isEmpty, reason: offences.join('\n'));
  });
}
