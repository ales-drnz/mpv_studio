import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import '../rack_edits.dart' show placeText;
import 'fx_parts.dart';
import 'stage_browser_model.dart';
import 'stage_graph.dart';
import 'stage_text.dart';

/// The browser's preview, in the inspector's place: the stage focused,
/// what it does, its graphic and its defaults, with Insert and Replace.
class StagePreview extends StatelessWidget {
  const StagePreview({
    super.key,
    required this.d,
    required this.place,
    required this.onInsert,
    this.replacing,
    this.onReplace,
  });

  final FilterDescriptor d;

  /// The place it goes in, from 1.
  final int place;

  /// The title of the stage it would replace.
  final String? replacing;
  final VoidCallback onInsert;
  final VoidCallback? onReplace;

  @override
  Widget build(BuildContext context) {
    final e = d.create();
    final at = placeText(place);
    // The numbers first, the choices after the first six, as the board
    // lists the defaults.
    final numbers = [
      for (final p in d.params)
        if (p is DoubleParam || p is IntParam) p,
    ];
    final params = [
      ...numbers.take(6),
      ...d.params.whereType<EnumParam>(),
      ...d.params.whereType<BoolParam>(),
      ...numbers.skip(6),
    ].take(10).toList();
    final graphic = _graphic(e);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: ShapeDecoration(
        color: Tokens.surface,
        shape: Tokens.shape(Tokens.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 44,
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(
                    color: Tokens.accentWash,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Tokens.rSm),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: GlyphIcon(stageGlyph(e), size: 22, color: Tokens.fg),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              stageTitle(e),
                              style: Tokens.heading.copyWith(height: 1.35),
                            ),
                          ),
                          const PreviewTag(),
                        ],
                      ),
                      const SizedBox(height: 2),
                      MetaLine(
                        [d.wire, categoryTitle(d)],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.numeric.copyWith(
                          fontSize: 11,
                          color: Tokens.fgFaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${blurbOf(d)} Defaults shown; presets apply after inserting.',
            style: Tokens.body.copyWith(
              fontSize: 12.5,
              height: 1.5,
              color: Tokens.fgDim,
            ),
          ),
          const SizedBox(height: 10),
          if (graphic != null)
            Expanded(
              flex: 3,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: ShapeDecoration(
                  color: Tokens.palette.isDark ? Tokens.surface2 : Tokens.bg,
                  shape: Tokens.shape(Tokens.rSm),
                ),
                child: IgnorePointer(child: graphic),
              ),
            ),
          const SizedBox(height: 10),
          _Defaults(e: e, params: params),
          const Spacer(),
          Row(
            spacing: 8,
            children: [
              _PillButton(
                glyph: Glyphs.fxPlus,
                label: 'Insert at $at',
                keyCap: 'Enter',
                filled: true,
                onTap: onInsert,
              ),
              if (replacing != null && onReplace != null)
                _PillButton(
                  glyph: Glyphs.swipe,
                  label: 'Replace $replacing',
                  onTap: onReplace!,
                ),
              const Spacer(),
              Flexible(
                child: Text(
                  'or drag the result onto a stage',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: fxCap(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// What the filter does as it is inserted; none for one that only a
  /// sound going through would show.
  Widget? _graphic(AudioEffect e) => switch (stageView(e)) {
    StageView.response ||
    StageView.transfer ||
    StageView.plot ||
    StageView.bands => StageGraph(
      effect: withEnabled(e, true),
      levels: null,
      spectrum: const SpectrumSettings(),
      onChange: (_, {live = false}) {},
      onEnd: () {},
    ),
    _ => null,
  };
}

/// "preview", on the ghost tile and the preview's title.
class PreviewTag extends StatelessWidget {
  const PreviewTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: ShapeDecoration(color: Tokens.surface3, shape: Tokens.shape(6)),
    child: Text(
      'preview',
      style: Tokens.label.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: Tokens.fgDim,
      ),
    ),
  );
}

class _Defaults extends StatelessWidget {
  const _Defaults({required this.e, required this.params});

  final AudioEffect e;
  final List<ParamSpec> params;

  @override
  Widget build(BuildContext context) {
    String value(ParamSpec p) => switch (p) {
      EnumParam en => paramText(en, e),
      _ => paramText(p, e),
    };
    Widget row(ParamSpec p) => Column(
      children: [
        SizedBox(height: 29, child: _row(p, value)),
        Container(height: 1, color: Tokens.line),
      ],
    );

    final left = [for (var i = 0; i < params.length; i += 2) params[i]];
    final right = [for (var i = 1; i < params.length; i += 2) params[i]];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        Expanded(child: Column(children: [for (final p in left) row(p)])),
        Expanded(child: Column(children: [for (final p in right) row(p)])),
      ],
    );
  }

  Widget _row(ParamSpec p, String Function(ParamSpec) value) => Row(
    children: [
      Expanded(
        child: Text(
          paramLabel(p.name, e.filter),
          style: Tokens.body.copyWith(fontSize: 12, color: Tokens.fgDim),
        ),
      ),
      Text(
        value(p),
        style: Tokens.numeric.copyWith(fontSize: 12.5, color: Tokens.fg),
      ),
      SizedBox(
        width: 34,
        child: Text(
          paramUnit(p, e) ?? '',
          textAlign: TextAlign.right,
          style: Tokens.numeric.copyWith(fontSize: 10.5, color: Tokens.fgFaint),
        ),
      ),
    ],
  );
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.keyCap,
    this.filled = false,
  });

  final Glyph glyph;
  final String label;
  final String? keyCap;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Tokens.onAccent : Tokens.onTonal;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        child: Material(
          color: filled ? Tokens.accent : Tokens.tonal,
          shape: Tokens.pill,
          child: InkWell(
            onTap: onTap,
            customBorder: Tokens.pill,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  GlyphIcon(glyph, size: 18, color: fg),
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (keyCap != null)
                    Container(
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: Tokens.onAccentWash,
                        shape: Tokens.shape(5),
                      ),
                      child: Text(
                        keyCap!,
                        style: Tokens.numeric.copyWith(
                          fontSize: 10.5,
                          height: 1,
                          color: fg,
                        ),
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
