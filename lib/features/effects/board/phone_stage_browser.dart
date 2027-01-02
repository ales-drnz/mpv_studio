import 'package:material_ui/material_ui.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../rack_catalog.dart';
import 'browser_parts.dart';
import 'fx_parts.dart';
import 'stage_browser_model.dart';
import 'stage_text.dart';

/// The stage browser in place in the phone's chain, as the design board
/// draws it: the search with its count and close, the categories as
/// chips that scroll, then the results with what each does; a tap adds.
class PhoneStageBrowser extends StatelessWidget {
  const PhoneStageBrowser({
    super.key,
    required this.model,
    required this.onInsert,
    required this.onRaw,
    required this.onClose,
    this.onImpulse,
  });

  final StageBrowserModel model;
  final ValueChanged<FilterDescriptor> onInsert;
  final VoidCallback onRaw, onClose;

  /// Adds an impulse stage of the kind given (see [kImpulseKinds]).
  final ValueChanged<String>? onImpulse;

  /// The most results shown at once: the search narrows the rest.
  static const shownMax = 8;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, recentStages]),
    builder: (context, _) {
      final results = model.results;
      final focused = model.focused;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          _field(results.length, focused),
          _chips(),
          if (results.isEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('No stage matches.', style: fxCap()),
            ),
          for (final d in results.take(shownMax))
            _PhoneResult(
              d: d,
              query: model.q,
              focused: d == focused,
              onTap: () => onInsert(d),
            ),
          if (model.q.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 14,
                runSpacing: 6,
                children: browserLinks(onImpulse: onImpulse, onRaw: onRaw),
              ),
            ),
        ],
      );
    },
  );

  Widget _field(int n, FilterDescriptor? focused) => Container(
    height: 44,
    padding: const EdgeInsets.only(left: 12, right: 4),
    decoration: ShapeDecoration(
      color: Tokens.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.rSm),
        side: BorderSide(
          color: Tokens.accent,
          width: 2,
          strokeAlign: BorderSide.strokeAlignInside,
        ),
      ),
    ),
    child: Row(
      spacing: 8,
      children: [
        GlyphIcon(Glyphs.fxSearch, size: 20, color: Tokens.fg),
        Expanded(
          child: TextField(
            controller: model.query,
            autofocus: true,
            style: Tokens.body.copyWith(fontSize: 15),
            cursorColor: Tokens.accent,
            cursorHeight: 17,
            cursorWidth: 1.5,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (focused != null) onInsert(focused);
            },
            decoration: fxBareField.copyWith(
              hintText: 'Search ${StageBrowserModel.total} stages',
              hintStyle: Tokens.body.copyWith(
                fontSize: 15,
                color: Tokens.fgFaint,
              ),
            ),
          ),
        ),
        if (model.q.isNotEmpty)
          Semantics(
            container: true,
            liveRegion: true,
            label: '$n stages',
            excludeSemantics: true,
            child: Text('$n', style: fxCap(mono: true)),
          ),
        FxIconButton(
          glyph: Glyphs.close,
          tooltip: model.q.isEmpty ? 'Close the browser' : 'Clear',
          size: 32,
          iconSize: 18,
          color: Tokens.fgDim,
          onTap: model.q.isEmpty ? onClose : model.query.clear,
        ),
      ],
    ),
  );

  Widget _chips() {
    // The categories with matches first; the others stay, as the board
    // keeps every chip while the search narrows.
    final found = [for (final (c, _) in model.categories) c];
    final cats = <String>{
      ...found,
      for (final d in [...kFeaturedCatalog, ...kRackFilters]) categoryOf(d),
    }.toList();
    if (recentStages.value.isNotEmpty) cats.add(StageBrowserModel.recent);
    Widget chip(String label, String? value) {
      final on = model.category == value;
      final shape = Tokens.shape(Tokens.rXs + 2);
      return Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        onTap: () => model.pick(value),
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.surface3,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: () => model.pick(value),
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: Tokens.label.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    color: on ? Tokens.onAccent : Tokens.fgDim,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 6,
          children: [
            chip('All', null),
            for (final c in cats) chip(c == 'Equalization' ? 'EQ' : c, c),
          ],
        ),
      ),
    );
  }
}

/// A result of the phone's browser: 52 high, the stage's icon on a
/// square, its name with the search in bold, what it does; the first
/// one (Enter's) marked, with Add.
class _PhoneResult extends StatelessWidget {
  const _PhoneResult({
    required this.d,
    required this.query,
    required this.focused,
    required this.onTap,
  });

  final FilterDescriptor d;
  final String query;
  final bool focused;
  final VoidCallback onTap;

  /// What [d] does, and where it comes from.
  static String _line(FilterDescriptor d) {
    if (isFeatured(d)) return '${blurbOf(d)}${metaSeparator}Featured';
    final twin = kFeaturedCatalog.any((f) => f.filter == d.filter);
    return twin ? 'Same filter, all parameters' : blurbOf(d);
  }

  @override
  Widget build(BuildContext context) {
    final title = browserName(d);
    final base = Tokens.body.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: Tokens.fg,
    );
    final shape = Tokens.shape(10);
    return Semantics(
      button: true,
      selected: focused,
      label: 'Add ${d.title}: ${metaSpoken(_line(d))}',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: focused ? Tokens.surface3 : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 52,
              padding: const EdgeInsets.only(left: 6, right: 8),
              child: Row(
                spacing: 10,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: ShapeDecoration(
                      color: Tokens.surface3,
                      shape: Tokens.shape(10),
                    ),
                    alignment: Alignment.center,
                    child: GlyphIcon(
                      stageGlyph(d.create()),
                      size: 18,
                      color: Tokens.fg,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          matchedTitle(title, query),
                          style: base,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        MetaLine.text(
                          _line(d),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 11.5,
                            height: 1.35,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (focused) const FxKey('Add'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
