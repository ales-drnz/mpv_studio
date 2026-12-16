import 'package:flutter/widgets.dart';

import 'glyphs.dart';

/// Which part of the index the palette searches.
enum PaletteScope {
  everything('Everything'),
  commands('Commands'),
  library('Library'),
  settings('Settings'),
  mpv('mpv');

  final String label;
  const PaletteScope(this.label);
}

/// One choice of a palette entry that has several (ReplayGain: track,
/// album, off): shown in place under it, never in a dialog.
@immutable
class PaletteChoice {
  const PaletteChoice(this.label, {required this.selected, required this.run});

  final String label;
  final bool selected;
  final VoidCallback run;
}

/// One result of the palette: its icon (or a cover), its title with the
/// words found, a line beside it, and on the right its keys, its value
/// or a note; what Enter does, and what Ctrl+Enter does when it differs.
@immutable
class PaletteItem {
  const PaletteItem({
    required this.title,
    required this.run,
    this.detail,
    this.glyph,
    this.lead,
    this.keys = const [],
    this.value,
    this.note,
    this.mono = false,
    this.runAlt,
    this.choices,
    this.enabled = true,
  });

  final String title;
  final String? detail;
  final Glyph? glyph;

  /// A cover in place of the glyph.
  final Widget? lead;

  /// The keys that do the same, one cap each ("Ctrl", "L").
  final List<String> keys;

  /// Its current value ("track", "−14 LUFS").
  final String? value;

  /// Where it goes ("in Console").
  final String? note;

  /// Its title in mono (an mpv command).
  final bool mono;
  final VoidCallback run;

  /// Ctrl+Enter: a track queued instead of played.
  final VoidCallback? runAlt;

  /// Its choices, shown in place when it is picked; null for none.
  final List<PaletteChoice> Function()? choices;
  final bool enabled;
}

/// A group of results under its heading, with a note on the right
/// ("Jellyfin" and "home-server", joined with `metaSeparator`).
@immutable
class PaletteGroup {
  const PaletteGroup(this.title, this.items, {this.note, this.hint});

  final String title;
  final List<PaletteItem> items;
  final String? note;

  /// A key cap in the heading ("type > to run a command").
  final String? hint;
}

/// Something the palette searches beside the commands: the library, the
/// settings, mpv's own commands.
abstract class PaletteSource {
  PaletteScope get scope;

  /// How many things it holds, for "9 of 214 actions"; null when it
  /// searches without a list (a library).
  int? get size => null;

  /// Its results for [query], or null for none. A query that starts with
  /// ">" is a raw mpv command.
  Future<PaletteGroup?> search(String query);
}
