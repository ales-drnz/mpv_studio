import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../level_match.dart';
import '../rack_controller.dart';
import 'fx_parts.dart';

/// How much a side is lowered, "−2.1 dB"; a dash until it is measured.
String matchDb(double? db) => db == null
    ? Tokens.noValue
    : db > -0.05
    ? '0.0 dB'
    : '−${(-db).toStringAsFixed(1)} dB';

/// "Match level": the sides of a comparison at one loudness, with how
/// much the one that plays is lowered.
class MatchToggle extends StatelessWidget {
  const MatchToggle({
    super.key,
    required this.match,
    required this.rack,
    this.shape = const StadiumBorder(),
    this.wide = false,
    this.brief = false,
  });

  final LevelMatch match;
  final RackController rack;
  final ShapeBorder shape;

  /// The phone's row: the width, with which side plays lower.
  final bool wide;

  /// No name, where the toolbar is short of room.
  final bool brief;

  /// Which side plays lower, in words.
  String get _which {
    if (!match.on) return 'the louder side plays lower';
    if (match.unmeasurable) return 'no reading for this chain';
    final chain = match.loweringOf(rack.chain.effects);
    if (chain == null) return rack.bypass ? 'waits for the chain' : 'measuring';
    final bypass = match.loweringOf(const [])!;
    if ((chain - bypass).abs() < 0.05) return 'both at one level';
    return chain < bypass ? 'chain plays lower' : 'bypass plays lower';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([match, rack]),
    builder: (context, _) {
      final on = match.on;
      final onTap = on || rack.canBypass ? () => match.set(!on) : null;
      final fg = Tokens.onTonal;
      final value = on ? matchDb(match.lowering) : null;
      final name = Text(
        'Match level',
        maxLines: 1,
        style: Tokens.label.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: fg,
        ),
      );
      final figure = Text(
        value ?? '',
        maxLines: 1,
        textAlign: TextAlign.right,
        style: Tokens.numeric.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: fg,
        ),
      );
      return Semantics(
        key: const ValueKey('rack-match'),
        button: true,
        toggled: on,
        enabled: onTap != null,
        label: 'Match level',
        value: !on
            ? null
            : match.lowering == null
            ? _which
            : '$value, $_which',
        excludeSemantics: true,
        onTap: onTap,
        child: Tooltip(
          message:
              'Compare at one loudness: the louder of the chain and its '
              'bypass, or of A and B, plays lower',
          child: FocusRing(
            shape: shape,
            child: Material(
              color: Tokens.tonal,
              shape: shape,
              child: InkWell(
                onTap: onTap,
                customBorder: shape,
                child: Opacity(
                  opacity: onTap == null ? 0.55 : 1,
                  child: Container(
                    height: wide ? 44 : 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                      spacing: 10,
                      children: [
                        GlyphIcon(Glyphs.matchLevel, size: 18, color: fg),
                        if (!brief) name,
                        if (wide)
                          Expanded(
                            child: Text(
                              _which,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.caption.copyWith(
                                fontSize: 12,
                                color: Tokens.fgDim,
                              ),
                            ),
                          ),
                        if (on)
                          // As wide as the longest figure: the switch stays
                          // where it is as it changes.
                          Stack(
                            alignment: Alignment.centerRight,
                            children: [
                              Visibility(
                                visible: false,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: Text('−0.0 dB', style: figure.style),
                              ),
                              figure,
                            ],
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
    },
  );
}
