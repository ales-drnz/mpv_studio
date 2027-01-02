import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../rack_catalog.dart';
import 'browser_parts.dart';
import 'fx_parts.dart';
import 'stage_browser_model.dart';
import 'stage_text.dart';

export 'stage_browser_model.dart';

/// The stage browser, docked in the rack under the slot it adds to:
/// the search with its count, the categories as chips, the results with
/// what each does, then the recent stages and the featured ones.
class StageBrowser extends StatelessWidget {
  const StageBrowser({
    super.key,
    required this.model,
    required this.onInsert,
    required this.onReplace,
    required this.onRaw,
    required this.onClose,
    this.onImpulse,
  });

  final StageBrowserModel model;
  final ValueChanged<FilterDescriptor> onInsert;

  /// Adds an impulse stage of the kind given (see [kImpulseKinds]).
  final ValueChanged<String>? onImpulse;

  /// Puts the focused stage in place of the one before the slot; null
  /// when there is none.
  final ValueChanged<FilterDescriptor>? onReplace;
  final VoidCallback onRaw, onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, recentStages]),
    builder: (context, _) {
      final results = model.results;
      final focused = model.focused;
      // The box's right 10 is the results list's, which keeps the
      // scroll bar's gutter; the rest keeps the 10.
      Widget right(Widget child) =>
          Padding(padding: const EdgeInsets.only(right: 10), child: child);
      return LayoutBuilder(
        builder: (context, box) => Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
          decoration: ShapeDecoration(
            color: Tokens.inset,
            shape: Tokens.shape(Tokens.rMd),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              right(_field(context, results.length, focused)),
              const SizedBox(height: 7),
              right(_chips()),
              const SizedBox(height: 7),
              right(_section('Results')),
              const SizedBox(height: 3),
              Expanded(
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 18, 8),
                        child: Text('No stage matches.', style: fxCap()),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(
                          right: Tokens.scrollGutter,
                        ),
                        itemCount: results.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: Tokens.s4),
                        itemBuilder: (context, i) => _Result(
                          d: results[i],
                          query: model.q,
                          focused: results[i] == focused,
                          onTap: () => onInsert(results[i]),
                          onHover: () => model.focusOn(results[i]),
                        ),
                      ),
              ),
              // A low window keeps the room for the results.
              if (recentStages.value.isNotEmpty && box.maxHeight >= 360) ...[
                const SizedBox(height: 7),
                right(_section('Recent')),
                const SizedBox(height: 5),
                right(_recent()),
              ],
              const SizedBox(height: 7),
              right(
                _section(
                  'Featured',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      ...browserLinks(onImpulse: onImpulse, onRaw: onRaw),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 5),
              right(_featured()),
            ],
          ),
        ),
      );
    },
  );

  Widget _field(BuildContext context, int n, FilterDescriptor? focused) {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12, right: 6),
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
          GlyphIcon(Glyphs.fxSearch, size: 18, color: Tokens.fg),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    model.move(1),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    model.move(-1),
                const SingleActivator(LogicalKeyboardKey.escape): onClose,
                const SingleActivator(
                  LogicalKeyboardKey.enter,
                  shift: true,
                ): () {
                  if (focused != null) onReplace?.call(focused);
                },
              },
              child: TextField(
                controller: model.query,
                focusNode: model.searchFocus,
                style: Tokens.body.copyWith(fontSize: 14),
                cursorColor: Tokens.accent,
                cursorHeight: 15,
                cursorWidth: 1.5,
                onSubmitted: (_) {
                  if (focused != null) onInsert(focused);
                },
                decoration: fxBareField.copyWith(
                  hintText: 'Search ${StageBrowserModel.total} stages',
                  hintStyle: Tokens.body.copyWith(
                    fontSize: 14,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ),
          ),
          if (model.q.isNotEmpty)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                '$n of ${StageBrowserModel.total}',
                style: fxCap(mono: true),
              ),
            ),
          FxIconButton(
            glyph: Glyphs.close,
            tooltip: model.q.isEmpty ? 'Close the browser' : 'Clear',
            size: 28,
            iconSize: 16,
            color: Tokens.fgDim,
            onTap: model.q.isEmpty ? onClose : model.query.clear,
          ),
        ],
      ),
    );
  }

  Widget _chips() {
    final cats = model.categories;
    final shown = model.allCategories ? cats : cats.take(3).toList();
    Widget chip(String label, int? n, bool on, VoidCallback onTap) {
      final fg = on ? Tokens.onAccent : Tokens.fgDim;
      final shape = Tokens.shape(Tokens.rXs);
      return Semantics(
        button: true,
        selected: on,
        label: n == null ? label : '$label, $n',
        excludeSemantics: true,
        onTap: onTap,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: on ? Tokens.accent : Tokens.surface3,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Text(
                      label,
                      style: Tokens.label.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: fg,
                      ),
                    ),
                    if (n != null)
                      Text(
                        '$n',
                        style: Tokens.numeric.copyWith(
                          fontSize: 10.5,
                          color: fg.withValues(alpha: 0.75),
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

    final children = [
      chip('All', model.matches.length, model.category == null, () {
        model.pick(null);
      }),
      for (final (c, n) in shown)
        chip(c, n, model.category == c, () => model.pick(c)),
      if (shown.length < cats.length)
        Semantics(
          button: true,
          label: 'More categories',
          excludeSemantics: true,
          onTap: model.showAllCategories,
          child: Material(
            color: Tokens.surface3,
            shape: Tokens.shape(Tokens.rXs),
            child: InkWell(
              onTap: model.showAllCategories,
              customBorder: Tokens.shape(Tokens.rXs),
              child: SizedBox(
                height: 26,
                width: 28,
                child: Center(
                  child: GlyphIcon(Glyphs.moreH, size: 14, color: Tokens.fgDim),
                ),
              ),
            ),
          ),
        ),
    ];
    return model.allCategories
        ? Wrap(spacing: 6, runSpacing: 6, children: children)
        : SizedBox(
            height: 26,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 6, children: children),
            ),
          );
  }

  Widget _section(String label, {Widget? trailing}) => SizedBox(
    height: 18,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          Semantics(header: true, child: Text(label, style: fxLabel())),
          const Spacer(),
          ?trailing,
        ],
      ),
    ),
  );

  Widget _recent() {
    final ds = [
      for (final n in recentStages.value)
        ?kRackCatalog.where((d) => d.name == n).firstOrNull,
    ];
    return SizedBox(
      height: 26,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        children: [
          for (final (i, d) in ds.take(4).indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            _PlainChip(
              label: browserName(d),
              glyph: i == 0 ? Glyphs.clock : null,
              onTap: () => onInsert(d),
            ),
          ],
        ],
      ),
    );
  }

  Widget _featured() {
    final q = model.q;
    final hit = model.matches.toSet();
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 12) / 3;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final d in kFeaturedCatalog)
              SizedBox(
                width: w,
                child: _FeaturedCell(
                  d: d,
                  match: q.isNotEmpty && hit.contains(d),
                  dim: q.isNotEmpty && !hit.contains(d),
                  onTap: () => onInsert(d),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlainChip extends StatelessWidget {
  const _PlainChip({required this.label, required this.onTap, this.glyph});

  final String label;
  final Glyph? glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rXs);
    return Semantics(
      button: true,
      label: 'Add $label',
      excludeSemantics: true,
      onTap: onTap,
      child: FocusRing(
        shape: shape,
        child: Material(
          color: Tokens.palette.isDark ? Tokens.surface4 : Tokens.surface,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (glyph != null)
                    GlyphIcon(glyph!, size: 14, color: Tokens.fg),
                  Text(
                    label,
                    style: Tokens.label.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                      color: Tokens.fg,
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

class _FeaturedCell extends StatelessWidget {
  const _FeaturedCell({
    required this.d,
    required this.match,
    required this.dim,
    required this.onTap,
  });

  final FilterDescriptor d;
  final bool match, dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = d.create();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.rXs),
    );
    final fg = match ? Tokens.fg : Tokens.fgDim;
    return Semantics(
      button: true,
      label: 'Add ${d.title}',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: dim ? 0.55 : 1,
        child: FocusRing(
          shape: shape,
          child: Material(
            color: match
                ? Tokens.selected
                : Tokens.palette.isDark
                ? Tokens.surface4
                : Tokens.surface,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(stageGlyph(e), size: 16, color: fg),
                    Flexible(
                      child: Text(
                        stageTitle(e),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: Tokens.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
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
      ),
    );
  }
}

/// One result: its glyph, its title with the match underlined, its lavfi
/// name when the title is another, what it does, and its category; the
/// focused one shows Enter and its handle, and drags onto the chain.
class _Result extends StatelessWidget {
  const _Result({
    required this.d,
    required this.query,
    required this.focused,
    required this.onTap,
    required this.onHover,
  });

  final FilterDescriptor d;
  final String query;
  final bool focused;
  final VoidCallback onTap, onHover;

  @override
  Widget build(BuildContext context) {
    final light = !Tokens.palette.isDark;
    final title = browserName(d);
    final base = Tokens.body.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 1.35,
    );
    final showWire = !title.toLowerCase().contains(d.name);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final row = Container(
      height: 46,
      padding: const EdgeInsets.only(left: 6, right: 8),
      child: Row(
        spacing: 10,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: ShapeDecoration(
              color: light ? Tokens.surface : Tokens.surface4,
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text.rich(
                        matchedTitle(title, query),
                        style: base,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showWire)
                      Text(
                        d.name,
                        style: Tokens.numeric.copyWith(
                          fontSize: 10.5,
                          color: Tokens.fgFaint,
                        ),
                      ),
                  ],
                ),
                Text(
                  blurbOf(d),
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
          if (focused) ...[
            const FxKey('↵'),
            GlyphIcon(Glyphs.dragDots, size: 16, color: Tokens.fgFaint),
          ] else
            Text(
              categoryOf(d),
              style: Tokens.label.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: Tokens.fgDim,
              ),
            ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: focused,
      label: '${d.title}: ${blurbOf(d)}',
      excludeSemantics: true,
      onTap: onTap,
      child: MouseRegion(
        onEnter: (_) => onHover(),
        child: Draggable<FilterDescriptor>(
          data: d,
          feedback: Material(
            type: MaterialType.transparency,
            child: SizedBox(
              width: 320,
              child: Opacity(
                opacity: 0.9,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Tokens.surface4,
                    shape: Tokens.shape(10),
                  ),
                  child: row,
                ),
              ),
            ),
          ),
          child: Material(
            color: focused
                ? (light ? Tokens.surface : Tokens.surface4)
                : Colors.transparent,
            shape: shape,
            child: InkWell(onTap: onTap, customBorder: shape, child: row),
          ),
        ),
      ),
    );
  }
}
