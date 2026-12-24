import 'package:flutter/widgets.dart';

import 'studio_mark_paths.dart';

/// The app's colour set: one instance per theme ([dark], [light]).
///
/// Widgets never read a [Palette] directly: they use the colour members of
/// `Tokens` (`Tokens.fg`, `Tokens.accent`...), which forward to [active].
/// The theme host (`StudioThemeHost`) switches [active] and rebuilds and
/// repaints the whole tree, so every page, painter and text style follows
/// a theme change without a restart and without losing state.
///
/// Because the colours are read at build or paint time, they cannot appear
/// inside `const` expressions, and must not be cached in `static final`
/// fields or in long-lived state: read `Tokens.x` where the colour is used.
@immutable
class Palette {
  const Palette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.popover,
    required this.selected,
    required this.surface3,
    required this.surface4,
    required this.cardOnChrome,
    required this.inset,
    required this.line,
    required this.line2,
    required this.lineRef,
    required this.trackOff,
    required this.fg,
    required this.fgDim,
    required this.fgFaint,
    required this.accent,
    required this.accentDim,
    required this.onAccent,
    required this.accentWash,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.tonal,
    required this.onTonal,
    required this.green,
    required this.amber,
    required this.red,
  });

  /// Whether this is a dark or a light colour set.
  final Brightness brightness;

  // ---- Tonal surfaces (Material 3 surface containers) ---------------

  /// The page background: the stage the sections are drawn on.
  final Color bg;

  /// Cards and list rows on the page.
  final Color surface;

  /// The shell chrome (sidebar, rail, bars), sheets and dialogs.
  final Color surface2;

  /// What opens over the page (menus, panels, the command palette): a
  /// tone of its own against every surface under it, with no outline.
  final Color popover;

  /// A box picked among its like that keeps its own inks (a stage's
  /// tile, an open field): a tone past [surface4] in dark.
  final Color selected;

  /// Fields, segmented tracks, placeholders.
  final Color surface3;

  /// The highest tone: inactive slider and switch tracks, the phone
  /// mini-player card's cover.
  final Color surface4;

  /// A card inside a sheet or a dialog, which sit on [surface2]: in
  /// light [surface] and [surface2] are both white, so a card there
  /// takes the stage's tone.
  final Color cardOnChrome;

  /// A panel set into a card that only frames a readout (meters, a
  /// gauge's track, a key and value box). [surface3] stays for fields,
  /// which it marks as editable; in light it would outweigh the readout.
  final Color inset;

  // ---- Hairlines (only inside data views: rulers, grids) ------------

  /// The faint divider.
  final Color line;

  /// The stronger divider.
  final Color line2;

  /// A reference line inside a chart (0 dB, unity gain): 3:1 on the
  /// cards, where [line2] is decoration.
  final Color lineRef;

  /// The inactive part of a control that carries state (a slider track,
  /// a switch off, a dot that reads "no"): 3:1 on the cards and the
  /// stage, where [surface4] is only a fill.
  final Color trackOff;

  // ---- Text ---------------------------------------------------------

  /// Primary text and icons.
  final Color fg;

  /// Secondary text and icons.
  final Color fgDim;

  /// Captions, hints and disabled content.
  final Color fgFaint;

  // ---- Accent (white in dark, graphite in light) --------------------

  /// The single accent: the selected destination, the play circle,
  /// progress, active tracks, switches on, focus.
  final Color accent;

  /// The secondary tone (the ring grey): unplayed and buffered ranges,
  /// secondary marks.
  final Color accentDim;

  /// Content drawn on a solid [accent] fill.
  final Color onAccent;

  /// A translucent accent for active fills.
  final Color accentWash;

  /// The secondary selection fill (the ring grey): a selected chip, the
  /// current queue row, the selected stage.
  final Color accentContainer;

  /// Content drawn on [accentContainer].
  final Color onAccentContainer;

  /// The low chroma fill of secondary buttons (tonal pills, tile
  /// buttons, rack toolbar), Material's secondary container.
  final Color tonal;

  /// Content drawn on [tonal].
  final Color onTonal;

  // ---- Semantic -----------------------------------------------------

  /// Success, good levels.
  final Color green;

  /// Warnings, bypass.
  final Color amber;

  /// Errors, clipping.
  final Color red;

  /// Whether this is the [dark] colour set.
  bool get isDark => brightness == Brightness.dark;

  /// The default theme, in the logo's own colours: graphite #24282D (the
  /// disc) as the stage, darker and lighter steps of its hue (HCT 250,
  /// chroma 7) for the chrome and the cards, the ring grey #BFBFBF for
  /// secondary emphasis and white as the one accent.
  static const Palette dark = Palette(
    brightness: Brightness.dark,
    bg: Color(0xFF24282D), // T16, the logo disc: the stage
    surface: Color(0xFF31353A), // T22, cards and rows
    surface2: Color(0xFF181C21), // T10, chrome, sheets, dialogs
    popover: Color(0xFF101317), // T6, under every surface
    selected: Color(0xFF5B5F65), // T40, 1.6:1 on the field tone
    surface3: Color(0xFF3A3E43), // T26, fields, segmented tracks
    surface4: Color(0xFF484C51), // T32, inactive tracks
    cardOnChrome: Color(0xFF31353A), // the card tone, 1.39:1 on chrome
    inset: Color(0xFF3A3E43), // the field tone, 1.15:1 on cards
    line: Color(0x14FFFFFF), // ~8% white, inside data views only
    line2: Color(0x26FFFFFF), // ~15% white
    lineRef: Color(0xFF7C8085), // 3.1:1 on cards, 3.7:1 on bg
    trackOff: Color(0xFF7C8085), // 3.1:1 on cards, 3.7:1 on bg
    fg: Color(0xFFF1F4FA), // T96, 13.5:1 on bg, 11.2:1 on cards
    fgDim: Color(0xFFBFBFBF), // the ring grey, 8.1:1 on bg, 6.7:1 on cards
    fgFaint: Color(0xFFA8ABB2), // T70, 6.5:1 on bg, 4.7:1 on fields
    accent: Color(0xFFFFFFFF), // white: selection, play, progress
    accentDim: Color(0xFFBFBFBF), // the ring grey: secondary marks
    onAccent: Color(0xFF24282D), // graphite on white, 14.8:1
    accentWash: Color(0x1FFFFFFF), // ~12% white: hover
    accentContainer: Color(0xFFBFBFBF), // the ring grey: secondary selection
    onAccentContainer: Color(0xFF24282D), // 8.1:1
    tonal: Color(0xFF43474C), // T30, secondary buttons
    onTonal: Color(0xFFF1F4FA), // 8.5:1
    green: Color(0xFF68DCA2), // 8.7:1 on bg
    amber: Color(0xFFE7C268), // 8.7:1 on bg
    red: Color(0xFFFF8985), // 6.5:1 on bg, 5.4:1 on cards
  );

  /// The mirror of [dark]: white and near-white steps of the same hue,
  /// graphite #24282D as the accent wherever dark has white, the ring
  /// grey as the secondary selection. The stage sits a step below the
  /// white cards so they read clearly. As dark's chrome is its darkest
  /// step, light's is its lightest: white, so the stage panel stands out
  /// from it as clearly (1.16:1, dark 1.15:1). Fields sit well below
  /// white and the stage and still clear the ring grey selection, so an
  /// unselected chip, a selected one and the surface under both read.
  static const Palette light = Palette(
    brightness: Brightness.light,
    bg: Color(0xFFEBEEF5), // T94, the stage, 1.16:1 on the chrome
    surface: Color(0xFFFFFFFF), // white cards and rows
    surface2: Color(0xFFFFFFFF), // white chrome, sheets, dialogs
    popover: Color(0xFFDDE0E7), // T89, 1.3:1 on white
    selected: Color(0xFFBDC0C7), // T77, 1.6:1 on the stage
    // T84, fields: 1.5:1 on white, 1.29:1 on bg, 1.23:1 to the ring grey.
    surface3: Color(0xFFD0D3DA),
    surface4: Color(0xFFB6B9BF), // T75, a ring grey step: tracks, 2:1 on white
    cardOnChrome: Color(0xFFEBEEF5), // the stage tone, 1.16:1 on white
    inset: Color(0xFFEBEEF5), // the stage tone, 1.16:1 on white cards
    line: Color(0x14000000), // ~8% black, inside data views only
    line2: Color(0x29000000), // ~16% black
    lineRef: Color(0xFF80848A), // 3.8:1 on white, 3.2:1 on bg
    trackOff: Color(0xFF80848A), // 3.8:1 on white, 3.2:1 on bg
    fg: Color(0xFF24282D), // graphite, 12.8:1 on bg, 14.8:1 on cards
    fgDim: Color(0xFF43474C), // T30, 8.1:1 on bg
    fgFaint: Color(0xFF4F5358), // T35, 6.7:1 on bg, 5.2:1 on fields
    accent: Color(0xFF24282D), // graphite: selection, play, progress
    // The ring grey is too light on white (1.8:1); its T60 step keeps
    // secondary marks (unplayed waveform) at 3.2:1 on white.
    accentDim: Color(0xFF8D9197),
    onAccent: Color(0xFFFFFFFF), // white on graphite, 14.8:1
    accentWash: Color(0x1A24282D), // ~10% graphite: hover
    // A step below the ring grey: on white the ring grey sat 1.14:1 from
    // the tonal buttons, so a mode on looked like any button.
    // 1.34:1 to tonal, 2.15:1 on white, 1.43:1 on fields.
    accentContainer: Color(0xFFAEB1B7),
    onAccentContainer: Color(0xFF24282D), // 6.9:1
    tonal: Color(0xFFC9CCD3), // T81, secondary buttons, 1.6:1 on white
    onTonal: Color(0xFF24282D), // 9.2:1
    green: Color(0xFF006C46), // 5.6:1 on bg
    amber: Color(0xFF765A04), // 5.6:1 on bg
    red: Color(0xFFAE2F34), // 5.6:1 on bg
  );

  // ---- The logo (its disc and triangle swap in the light theme) -----

  /// The logo disc in the dark theme, the triangle in the light one; also
  /// [dark]'s stage.
  static const Color logoGraphite = markGraphite;

  /// The logo ring.
  static const Color logoRing = markRing;

  /// The logo's play triangle in the dark theme, the disc in the light one.
  static const Color logoWhite = markWhite;

  static Palette _active = dark;

  /// The colour set the app is drawn with right now.
  static Palette get active => _active;

  /// Makes [palette] the [active] one. The theme host calls this and then
  /// rebuilds the tree; tests call it through the golden harness. On its
  /// own it does not repaint anything.
  static void activate(Palette palette) => _active = palette;
}
