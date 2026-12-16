import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/glyphs.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/meta_line.dart';
import '../filter_blurbs.dart';
import '../impulse_stages.dart';
import '../rack_catalog.dart';
import '../stage_presets.dart';
import 'board_graph.dart';
import 'fx_parts.dart';
import 'stage_text.dart';

/// The filters added lately, newest first, for the browser's "Recent".
final ValueNotifier<List<String>> recentStages = ValueNotifier(const []);

/// Records [d] as added.
void noteRecent(FilterDescriptor d) {
  recentStages.value = [
    d.name,
    for (final n in recentStages.value)
      if (n != d.name) n,
  ].take(6).toList();
}

/// A new stage of [d]: off while a mandatory option waits to be filled.
AudioEffect stageOf(FilterDescriptor d) {
  final e = d.create();
  return stageReady(e) ? e : d.setEnabled(e, false);
}

bool _isFeatured(FilterDescriptor d) => kFeaturedCatalog.contains(d);

/// The short name of [d]'s category on a chip.
String categoryOf(FilterDescriptor d) {
  if (_isFeatured(d)) return 'Featured';
  if (d.advanced) return 'Advanced';
  return switch (d.category) {
    'dynamics' => 'Dynamics',
    'eq' => 'Equalization',
    'cut_pass' => 'Filters',
    'pitch_time' => 'Pitch',
    'stereo' => 'Stereo',
    'modulation' => 'Modulation',
    'denoise' => 'Restoration',
    'utility' => 'Utility',
    final other => other,
  };
}

/// The long name of [d]'s category, under the preview's title.
String categoryTitle(FilterDescriptor d) =>
    kFilterCategories
        .where((c) => c.slug == d.category)
        .map((c) => c.title)
        .firstOrNull ??
    categoryOf(d);

/// One sentence on what [d] does.
String blurbOf(FilterDescriptor d) =>
    kFilterBlurbs[d.name] ??
    kFeaturedSubtitles[d.filter] ??
    'The lavfi ${d.name} filter.';

/// What the browser is showing: the search, the category picked, the
/// result with the focus.
class StageBrowserModel extends ChangeNotifier {
  StageBrowserModel() {
    query.addListener(() {
      focus = 0;
      category = null;
      notifyListeners();
    });
  }

  final query = TextEditingController();

  /// The category the results keep to; null for all.
  String? category;

  /// Every category shows on a chip, not only the first.
  bool allCategories = false;
  int focus = 0;

  /// The stages the browser can add, the raw one aside.
  static int get total => kRackCatalog.length + 1;

  String get q => query.text.trim().toLowerCase();

  bool _matches(FilterDescriptor d) {
    final s = q;
    if (s.isEmpty) return true;
    return d.name.contains(s) ||
        d.title.toLowerCase().contains(s) ||
        (kFeaturedSubtitles[d.filter]?.toLowerCase().contains(s) ?? false);
  }

  /// Every stage the search finds, featured first.
  List<FilterDescriptor> get matches => [
    for (final d in kFeaturedCatalog)
      if (_matches(d)) d,
    for (final d in kFilterCatalog)
      if (_matches(d)) d,
  ];

  /// The category of the stages added lately (the phone's chip).
  static const recent = 'Recent';

  List<FilterDescriptor> get results {
    final c = category;
    final m = matches;
    if (c == recent) {
      final names = recentStages.value;
      return [
        for (final d in m)
          if (names.contains(d.name)) d,
      ];
    }
    return c == null
        ? m
        : [
            for (final d in m)
              if (categoryOf(d) == c) d,
          ];
  }

  FilterDescriptor? get focused {
    final r = results;
    return r.isEmpty ? null : r[focus.clamp(0, r.length - 1)];
  }

  /// The categories of the matches, with how many each holds, largest
  /// first.
  List<(String, int)> get categories {
    final counts = <String, int>{};
    for (final d in matches) {
      counts.update(categoryOf(d), (n) => n + 1, ifAbsent: () => 1);
    }
    final out = counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  void pick(String? c) {
    category = c;
    focus = 0;
    notifyListeners();
  }

  void showAllCategories() {
    allCategories = true;
    notifyListeners();
  }

  void move(int by) {
    final n = results.length;
    if (n == 0) return;
    focus = (focus + by).clamp(0, n - 1);
    notifyListeners();
  }

  void focusOn(FilterDescriptor d) {
    final i = results.indexOf(d);
    if (i < 0 || i == focus) return;
    focus = i;
    notifyListeners();
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }
}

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
      return Container(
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
            if (recentStages.value.isNotEmpty) ...[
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
                    if (onImpulse case final add?)
                      for (final k in kImpulseKinds)
                        _TextButton(
                          label: '${k.title}…',
                          onTap: () => add(k.kind),
                        ),
                    _TextButton(label: 'Raw lavfi…', onTap: onRaw),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 5),
            right(_featured()),
          ],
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
                autofocus: true,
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
              label: _isFeatured(d) ? d.title : d.name,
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

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Text(label, style: fxCap()),
    ),
  );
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
      side: match
          ? BorderSide(
              color: Tokens.accentDim,
              width: 1.5,
              strokeAlign: BorderSide.strokeAlignInside,
            )
          : BorderSide.none,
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
            color: Tokens.palette.isDark ? Tokens.surface4 : Tokens.surface,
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
    final title = _isFeatured(d) ? d.title : d.name;
    final base = Tokens.body.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 1.35,
    );
    final spans = <TextSpan>[];
    final at = query.isEmpty ? -1 : title.toLowerCase().indexOf(query);
    if (at < 0) {
      spans.add(TextSpan(text: title));
    } else {
      spans
        ..add(TextSpan(text: title.substring(0, at)))
        ..add(
          TextSpan(
            text: title.substring(at, at + query.length),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
              decorationThickness: 1.5,
              decorationColor: Tokens.fg,
            ),
          ),
        )
        ..add(TextSpan(text: title.substring(at + query.length)));
    }
    final showWire = !title.toLowerCase().contains(d.name);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: focused
          ? BorderSide(
              color: Tokens.line2,
              strokeAlign: BorderSide.strokeAlignInside,
            )
          : BorderSide.none,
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
                        TextSpan(children: spans),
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
    final at = place.toString().padLeft(2, '0');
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
                      side: BorderSide(
                        color: Tokens.accentDim,
                        width: 1.5,
                        strokeAlign: BorderSide.strokeAlignInside,
                      ),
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

  Widget? _graphic(AudioEffect e) {
    switch (e) {
      case AcompressorEffect c:
        double db(double v) => 20 * math.log(v) / math.ln10;
        return BoardCompGraph(
          threshold: db(c.threshold),
          ratio: c.ratio,
          knee: db(c.knee),
          makeup: db(c.makeup),
        );
      case BassEffect() || TrebleEffect():
        return BoardEqGraph(
          response: stageResponse(e) ?? (_) => 0,
          node: switch (e) {
            BassEffect b => (b.frequency, b.gain),
            TrebleEffect t => (t.frequency, t.gain),
            _ => null,
          },
        );
      default:
        return null;
    }
  }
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
      EnumParam en =>
        en.options.where((o) => o.value == en.get(e)).firstOrNull?.label ??
            'default',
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
          paramLabel(p.name),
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

/// The stage browser in place in the phone's chain, as the design board
/// draws it: the search with its count and close, the categories as
/// chips that scroll, then the results with what each does; a tap adds.
class PhoneStageBrowser extends StatelessWidget {
  const PhoneStageBrowser({
    super.key,
    required this.model,
    required this.onInsert,
    required this.onClose,
    this.onImpulse,
  });

  final StageBrowserModel model;
  final ValueChanged<FilterDescriptor> onInsert;
  final VoidCallback onClose;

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
          if (onImpulse case final add? when model.q.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final k in kImpulseKinds)
                    _TextButton(label: '${k.title}…', onTap: () => add(k.kind)),
                ],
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
      for (final d in [...kFeaturedCatalog, ...kFilterCatalog]) categoryOf(d),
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
    if (_isFeatured(d)) return '${blurbOf(d)}${metaSeparator}Featured';
    final twin = kFeaturedCatalog.any((f) => f.filter == d.filter);
    return twin ? 'Same filter, all parameters' : blurbOf(d);
  }

  @override
  Widget build(BuildContext context) {
    final title = _isFeatured(d) ? d.title : d.name;
    final base = Tokens.body.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: Tokens.fg,
    );
    final at = query.isEmpty ? -1 : title.toLowerCase().indexOf(query);
    final spans = at < 0
        ? [TextSpan(text: title)]
        : [
            TextSpan(text: title.substring(0, at)),
            TextSpan(
              text: title.substring(at, at + query.length),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                decorationThickness: 1.5,
                decorationColor: Tokens.fg,
              ),
            ),
            TextSpan(text: title.substring(at + query.length)),
          ];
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
                          TextSpan(children: spans),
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
