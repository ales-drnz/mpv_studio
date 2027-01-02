import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import 'board_text_button.dart';

/// A number opened in place: a big connected stepper (48, for a finger)
/// around the value, the reset with the default written, and a track with
/// its ends.
class PhoneNumber extends StatelessWidget {
  const PhoneNumber({
    super.key,
    required this.label,
    required this.text,
    required this.at,
    required this.onAt,
    required this.onStep,
    this.onEnd,
    this.minText,
    this.maxText,
    this.defaultText,
    this.onReset,
    this.enabled = true,
  });

  final String label;

  /// The value as it reads ("0.20 s").
  final String text;

  /// Where it sits along the track, 0 to 1.
  final double at;
  final ValueChanged<double> onAt;
  final VoidCallback? onEnd;
  final void Function(int direction) onStep;
  final String? minText, maxText, defaultText;
  final VoidCallback? onReset;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final mono = TextStyle(
      fontFamily: Tokens.mono,
      fontSize: 12,
      color: Tokens.fgFaint,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _BigStep(
                glyph: Glyphs.minus,
                tooltip: 'Less $label',
                first: true,
                onTap: enabled ? () => onStep(-1) : null,
              ),
              const SizedBox(width: 2),
              Semantics(
                label: label,
                value: text,
                child: Container(
                  height: 48,
                  constraints: const BoxConstraints(minWidth: 112),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: Tokens.surface2,
                    shape: Tokens.shape(8),
                  ),
                  child: Text(
                    text,
                    style: TextStyle(
                      fontFamily: Tokens.mono,
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: Tokens.fg,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              _BigStep(
                glyph: Glyphs.plus,
                tooltip: 'More $label',
                first: false,
                onTap: enabled ? () => onStep(1) : null,
              ),
              if (defaultText != null) ...[
                const SizedBox(width: 6),
                BoardTextButton(
                  label: defaultText!,
                  glyph: Glyphs.resetAll,
                  onTap: onReset,
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            spacing: 10,
            children: [
              if (minText != null) Text(minText!, style: mono),
              Expanded(
                child: _PhoneTrack(
                  at: at,
                  enabled: enabled,
                  onAt: onAt,
                  onEnd: onEnd,
                ),
              ),
              if (maxText != null) Text(maxText!, style: mono),
            ],
          ),
        ),
      ],
    );
  }
}

class _BigStep extends StatelessWidget {
  const _BigStep({
    required this.glyph,
    required this.tooltip,
    required this.first,
    required this.onTap,
  });

  final Glyph glyph;
  final String tooltip;
  final bool first;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: first
          ? const BorderRadius.horizontal(
              left: Radius.circular(24),
              right: Radius.circular(8),
            )
          : const BorderRadius.horizontal(
              left: Radius.circular(8),
              right: Radius.circular(24),
            ),
    );
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Tokens.tonal,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: GlyphIcon(glyph, size: 20, color: Tokens.onTonal),
            ),
          ),
        ),
      ),
    );
  }
}

/// The open number's track: 6 high, the handle an upright bar 24 high.
class _PhoneTrack extends StatelessWidget {
  const _PhoneTrack({
    required this.at,
    required this.enabled,
    required this.onAt,
    required this.onEnd,
  });

  final double at;
  final bool enabled;
  final ValueChanged<double> onAt;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth;
      final t = at.clamp(0.0, 1.0);
      void set(double dx) => onAt((dx / math.max(w, 1)).clamp(0.0, 1.0));
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (d) => set(d.localPosition.dx) : null,
        onTapUp: enabled ? (_) => onEnd?.call() : null,
        onHorizontalDragUpdate: enabled ? (d) => set(d.localPosition.dx) : null,
        onHorizontalDragEnd: enabled ? (_) => onEnd?.call() : null,
        child: SizedBox(
          height: 32,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 6,
                decoration: ShapeDecoration(
                  color: Tokens.trackOff,
                  shape: Tokens.pill,
                ),
              ),
              Container(
                height: 6,
                width: w * t,
                decoration: ShapeDecoration(
                  color: Tokens.accent,
                  shape: Tokens.pill,
                ),
              ),
              Positioned(
                left: (w * t - 2).clamp(0.0, math.max(0.0, w - 4)),
                child: Container(
                  width: 4,
                  height: 24,
                  decoration: ShapeDecoration(
                    color: Tokens.accent,
                    shape: Tokens.shape(2),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
