import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/button_group.dart';
import '../../../ui/widgets/focus_ring.dart';
import 'fx_parts.dart';

/// The Effects toolbar as the design board draws it: the title and the
/// count, the chain bar (◂ name ▾ ▸), Save with "Save as new" on its
/// chevron, then Undo and Redo and the Bypass toggle at the end.
class EffectsToolbar extends StatelessWidget {
  const EffectsToolbar({
    super.key,
    required this.count,
    required this.name,
    required this.dirty,
    required this.onPrevious,
    required this.onNext,
    required this.onChains,
    required this.onSave,
    required this.onSaveAs,
    required this.onUndo,
    required this.onRedo,
    required this.undoLabel,
    required this.redoLabel,
    required this.bypass,
    required this.onBypass,
    this.naming,
    this.wrapChains,
  });

  /// "4 stages · 3 on".
  final String count;

  /// The chain's name ("Untitled chain" for none).
  final String name;

  /// Whether the chain differs from the one saved under [name].
  final bool dirty;
  final VoidCallback? onPrevious, onNext;

  /// Opens the chains popover, hung under the name.
  final VoidCallback onChains;
  final VoidCallback onSave;
  final VoidCallback onSaveAs;
  final VoidCallback? onUndo, onRedo;
  final String undoLabel, redoLabel;
  final bool bypass;
  final VoidCallback? onBypass;

  /// The field that names a new chain, in place of the name while it is
  /// open.
  final Widget? naming;

  /// Hangs the chains popover on the chain bar.
  final Widget Function(Widget bar)? wrapChains;

  @override
  Widget build(BuildContext context) {
    final mono = Tokens.numeric.copyWith(fontSize: 11.5, color: Tokens.fgFaint);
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
              child: Text(count, style: mono, maxLines: 1),
            ),
            (wrapChains ?? (w) => w)(
              _ChainBar(
                name: name,
                dirty: dirty,
                naming: naming,
                onPrevious: onPrevious,
                onNext: onNext,
                onChains: onChains,
              ),
            ),
            _SaveSplit(onSave: onSave, onSaveAs: onSaveAs),
            const Spacer(),
            FxIconButton(
              key: const ValueKey('rack-undo'),
              glyph: Glyphs.undoFx,
              tooltip: undoLabel,
              onTap: onUndo,
            ),
            FxIconButton(
              key: const ValueKey('rack-redo'),
              glyph: Glyphs.redo,
              tooltip: redoLabel,
              onTap: onRedo,
            ),
            Container(
              width: 1,
              height: 24,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: Tokens.line2,
            ),
            _BypassToggle(on: bypass, onTap: onBypass),
          ],
        ),
      ),
    );
  }
}

class _ChainBar extends StatelessWidget {
  const _ChainBar({
    required this.name,
    required this.dirty,
    required this.onPrevious,
    required this.onNext,
    required this.onChains,
    this.naming,
  });

  final String name;
  final bool dirty;
  final VoidCallback? onPrevious, onNext;
  final VoidCallback onChains;
  final Widget? naming;

  @override
  Widget build(BuildContext context) {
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
            dimension: 36,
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
            width: 232,
            height: 36,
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
            onTap: onChains,
            child: Container(
              width: 232,
              height: 36,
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
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        arrow(Glyphs.fxLeft, 'Previous chain', onPrevious, true),
        middle,
        arrow(Glyphs.fxRight, 'Next chain', onNext, false),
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
  const _BypassToggle({required this.on, required this.onTap});

  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Tokens.amber : Tokens.fgDim;
    final shape = StadiumBorder(
      side: BorderSide(
        color: on ? Tokens.amber : Tokens.line2,
        strokeAlign: BorderSide.strokeAlignInside,
      ),
    );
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
            color: on
                ? Tokens.amber.withValues(alpha: 0.18)
                : Colors.transparent,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Opacity(
                opacity: onTap == null ? 0.55 : 1,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      GlyphIcon(Glyphs.bypass, size: 18, color: fg),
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
