import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import 'fx_parts.dart';

/// What the desktop's toolbar and the phone's bars both show and do: the
/// chain by its name, the history, the bypass.
@immutable
class ChainControls {
  const ChainControls({
    required this.name,
    required this.dirty,
    required this.onPrevious,
    required this.onNext,
    required this.onChains,
    required this.onUndo,
    required this.onRedo,
    required this.undoLabel,
    required this.redoLabel,
    required this.bypass,
    required this.onBypass,
    this.naming,
    this.wrapChains,
    this.match,
  });

  /// The "Match level" control, in the shape and the size it is given.
  final Widget Function({ShapeBorder? shape, bool wide, bool brief})? match;

  /// The chain's name ("Untitled chain" for none).
  final String name;

  /// Whether the chain differs from the one saved under [name].
  final bool dirty;
  final VoidCallback? onPrevious, onNext;

  /// Opens the chains popover, hung under the name.
  final VoidCallback onChains;
  final VoidCallback? onUndo, onRedo;
  final String undoLabel, redoLabel;
  final bool bypass;
  final VoidCallback? onBypass;

  /// The field that names a new chain, in place of the name while it is
  /// open.
  final Widget? naming;

  /// Hangs the chains popover on the chain bar.
  final Widget Function(Widget bar)? wrapChains;

  Widget _bar({bool phone = false, double name = 232}) =>
      (wrapChains ?? (w) => w)(_ChainBar(this, phone: phone, width: name));
}

/// The Effects toolbar as the design board draws it: the title and the
/// count, the chain bar (◂ name ▾ ▸), Save with "Save as new" on its
/// chevron, then Undo and Redo and the Bypass toggle at the end.
class EffectsToolbar extends StatelessWidget {
  const EffectsToolbar({
    super.key,
    required this.count,
    required this.chain,
    required this.onSave,
    required this.onSaveAs,
  });

  /// "4 stages" and "3 on", joined with [metaSeparator].
  final String count;
  final ChainControls chain;
  final VoidCallback onSave;
  final VoidCallback onSaveAs;

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgFaint);
    return LayoutBuilder(
      builder: (context, box) {
        // A narrow page: the two at the end keep their icons and switches.
        final room = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final brief = room < 1140;
        return SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.only(left: 24, right: 16),
            child: Row(
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Effects',
                      style: Tokens.heading.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: MetaLine.text(
                    count,
                    style: mono,
                    overflow: TextOverflow.clip,
                  ),
                ),
                chain._bar(name: brief && chain.match != null ? 150 : 232),
                _SaveSplit(onSave: onSave, onSaveAs: onSaveAs),
                const Spacer(),
                FxIconButton(
                  key: const ValueKey('rack-undo'),
                  glyph: Glyphs.undoFx,
                  tooltip: chain.undoLabel,
                  onTap: chain.onUndo,
                ),
                FxIconButton(
                  key: const ValueKey('rack-redo'),
                  glyph: Glyphs.redo,
                  tooltip: chain.redoLabel,
                  onTap: chain.onRedo,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    ?chain.match?.call(
                      shape: connectedSegmentShape(
                        first: true,
                        last: false,
                        outer: 20,
                      ),
                      brief: room < 1000,
                    ),
                    _BypassToggle(
                      on: chain.bypass,
                      onTap: chain.onBypass,
                      iconOnly: brief && chain.match != null,
                      shape: chain.match == null
                          ? null
                          : connectedSegmentShape(
                              first: false,
                              last: true,
                              outer: 20,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChainBar extends StatelessWidget {
  const _ChainBar(this.chain, {required this.phone, required this.width});

  /// The name's width, where it does not take what there is.
  final double width;

  final ChainControls chain;

  /// The phone's bar: 40 high, the name taking the width.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final ChainControls(:name, :dirty, :naming) = chain;
    final fg = Tokens.onTonal;
    Widget part({
      required ShapeBorder shape,
      required String label,
      required VoidCallback? onTap,
      required Widget child,
      Color? color,
    }) => Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: color ?? Tokens.tonal,
          shape: shape,
          child: InkWell(onTap: onTap, customBorder: shape, child: child),
        ),
      ),
    );
    Widget arrow(Glyph g, String label, VoidCallback? onTap, bool first) =>
        part(
          shape: connectedSegmentShape(
            first: first,
            last: !first,
            outer: 18,
            inner: 6,
          ),
          label: label,
          onTap: onTap,
          child: SizedBox.square(
            dimension: phone ? 40 : 36,
            child: Center(
              child: GlyphIcon(
                g,
                size: 18,
                color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
              ),
            ),
          ),
        );
    final inner = Tokens.shape(6);
    final Widget middle = naming != null
        ? Container(
            width: phone ? null : width,
            height: phone ? 40 : 36,
            padding: const EdgeInsets.only(left: 14, right: 8),
            decoration: ShapeDecoration(
              color: Tokens.surface2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
                side: BorderSide(
                  color: Tokens.accent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                ),
              ),
            ),
            alignment: Alignment.centerLeft,
            child: naming,
          )
        : part(
            shape: inner,
            label: dirty ? 'Chain: $name, unsaved changes' : 'Chain: $name',
            onTap: chain.onChains,
            child: Container(
              width: phone ? null : width,
              height: phone ? 40 : 36,
              padding: const EdgeInsets.only(left: 14, right: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: Tokens.body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  if (dirty) const ModDot(tooltip: 'Unsaved changes'),
                  GlyphIcon(Glyphs.fxDown, size: 18, color: fg),
                ],
              ),
            ),
          );
    return Row(
      mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
      spacing: 2,
      children: [
        arrow(Glyphs.fxLeft, 'Previous chain', chain.onPrevious, true),
        if (phone) Expanded(child: middle) else middle,
        arrow(Glyphs.fxRight, 'Next chain', chain.onNext, false),
      ],
    );
  }
}

class _SaveSplit extends StatelessWidget {
  const _SaveSplit({required this.onSave, required this.onSaveAs});

  final VoidCallback onSave, onSaveAs;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onAccent;
    Widget part(
      ShapeBorder shape,
      String label,
      VoidCallback onTap,
      Widget child,
      EdgeInsets padding,
    ) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.accent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 36,
              padding: padding,
              alignment: Alignment.center,
              child: child,
            ),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        // Shift-click saves as new, as the chevron does.
        Builder(
          builder: (context) => part(
            connectedSegmentShape(first: true, last: false, outer: 18),
            'Save the chain',
            () => HardwareKeyboard.instance.isShiftPressed
                ? onSaveAs()
                : onSave(),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                GlyphIcon(Glyphs.save, size: 16, color: fg),
                Text(
                  'Save',
                  style: Tokens.label.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    color: fg,
                  ),
                ),
              ],
            ),
            const EdgeInsets.only(left: 12, right: 14),
          ),
        ),
        part(
          connectedSegmentShape(first: false, last: true, outer: 18),
          'Save as a new chain',
          onSaveAs,
          SizedBox(
            width: 30,
            child: Center(child: GlyphIcon(Glyphs.fxDown, size: 16, color: fg)),
          ),
          EdgeInsets.zero,
        ),
      ],
    );
  }
}

class _BypassToggle extends StatelessWidget {
  const _BypassToggle({
    required this.on,
    required this.onTap,
    this.iconOnly = false,
    ShapeBorder? shape,
  }) : _shape = shape;

  final ShapeBorder? _shape;

  /// The phone's: 40 high, the icon and the switch, no word.
  final bool iconOnly;

  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Tokens.amber : Tokens.onTonal;
    final shape = _shape ?? const StadiumBorder();
    return Semantics(
      key: const ValueKey('rack-bypass'),
      button: true,
      toggled: on,
      enabled: onTap != null,
      label: 'Bypass',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: on
            ? 'Play the chain again'
            : 'Hear the audio without the chain',
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.amber.withValues(alpha: 0.18) : Tokens.tonal,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Opacity(
                opacity: onTap == null ? 0.55 : 1,
                child: Container(
                  height: 40,
                  padding: iconOnly
                      ? const EdgeInsets.symmetric(horizontal: 10)
                      : const EdgeInsets.only(left: 14, right: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: iconOnly ? 6 : 10,
                    children: [
                      GlyphIcon(Glyphs.bypass, size: 18, color: fg),
                      if (!iconOnly)
                        Text(
                          'Bypass',
                          style: Tokens.label.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: fg,
                          ),
                        ),
                      FxSwitch(on: on),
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
}

/// The Effects page's bars on a phone, as the design board draws them:
/// the title with the loudness chip (a tap opens the meters in place under
/// the bar) and Undo; under it the chain bar the whole width (◂ name ▾ ▸)
/// and Bypass as its icon and switch.
class PhoneEffectsToolbar extends StatelessWidget {
  const PhoneEffectsToolbar({
    super.key,
    required this.chain,
    required this.lufs,
    required this.lufsOpen,
    required this.onLufs,
  });

  final ChainControls chain;

  /// The short-term loudness, in LUFS, null while the meter is off: the
  /// chip alone rebuilds as it changes.
  final ValueListenable<double?> lufs;

  /// The meters show under the bar.
  final bool lufsOpen;
  final VoidCallback onLufs;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 8),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Effects',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.heading.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              ValueListenableBuilder<double?>(
                valueListenable: lufs,
                builder: (context, v, _) =>
                    _LufsChip(value: v, open: lufsOpen, onTap: onLufs),
              ),
              FxIconButton(
                key: const ValueKey('rack-undo'),
                glyph: Glyphs.undoFx,
                tooltip: chain.undoLabel,
                size: 40,
                onTap: chain.onUndo,
              ),
              FxIconButton(
                key: const ValueKey('rack-redo'),
                glyph: Glyphs.redo,
                tooltip: chain.redoLabel,
                size: 40,
                onTap: chain.onRedo,
              ),
            ],
          ),
        ),
      ),
      SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: chain._bar(phone: true)),
              _BypassToggle(
                on: chain.bypass,
                onTap: chain.onBypass,
                iconOnly: true,
              ),
            ],
          ),
        ),
      ),
      if (chain.match case final match?)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: match(wide: true),
        ),
    ],
  );
}

/// The loudness in a chip: its icon, the figure in mono, LUFS.
class _LufsChip extends StatelessWidget {
  const _LufsChip({
    required this.value,
    required this.open,
    required this.onTap,
  });

  final double? value;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.pill;
    final v = value;
    final figure = v == null || !v.isFinite
        ? '–'
        : '${v < 0 ? '−' : ''}${v.abs().toStringAsFixed(1)}';
    return Semantics(
      button: true,
      expanded: open,
      label: 'Loudness meters',
      value: v == null ? null : '$figure LUFS',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: open ? Tokens.accentWash : Tokens.surface3,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  GlyphIcon(Glyphs.loudBars, size: 16, color: Tokens.fgDim),
                  Text(
                    figure,
                    style: Tokens.numeric.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Tokens.fg,
                    ),
                  ),
                  Text(
                    'LUFS',
                    style: Tokens.label.copyWith(
                      fontSize: 11,
                      letterSpacing: 0,
                      color: Tokens.fgFaint,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
