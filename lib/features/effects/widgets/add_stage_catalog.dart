import 'package:flutter/material.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/section_header.dart';
import '../impulse_stages.dart';
import '../rack_catalog.dart';
import '../stage_presets.dart';

/// The catalog: a search over every filter, grouped like the library's
/// README, plus a raw lavfi stage. It hands the new stage to [onPick],
/// switched off when it needs an option filled in first. The rack shows
/// it in place, beside the chain or over it, never in a dialog.
class AddStageCatalog extends StatefulWidget {
  const AddStageCatalog({super.key, required this.onPick, this.onError});

  final ValueChanged<AudioEffect> onPick;

  /// Says why a stage could not be added (a bundled response that could
  /// not be read).
  final ValueChanged<String>? onError;

  @override
  State<AddStageCatalog> createState() => _AddStageCatalogState();
}

class _AddStageCatalogState extends State<AddStageCatalog> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'add stage search');
  String get _query => _search.text;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    // With a keyboard at hand, typing filters at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.layout.isPointer) _searchFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  static const _advancedTitle = 'Advanced (mandatory options)';

  bool _match(FilterDescriptor d) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return d.name.contains(q) ||
        d.title.toLowerCase().contains(q) ||
        (kFeaturedSubtitles[d.filter]?.toLowerCase().contains(q) ?? false);
  }

  List<(String, List<FilterDescriptor>)> _groups() {
    final out = <(String, List<FilterDescriptor>)>[
      ('Featured', kFeaturedCatalog.where(_match).toList()),
      for (final c in kFilterCategories)
        (
          c.title,
          kFilterCatalog
              .where((d) => d.category == c.slug && !d.advanced && _match(d))
              .toList(),
        ),
      (
        _advancedTitle,
        kFilterCatalog.where((d) => d.advanced && _match(d)).toList(),
      ),
    ];
    return [
      for (final g in out)
        if (g.$2.isNotEmpty) g,
    ];
  }

  /// Adds the stage for [d], switched off while it waits for a
  /// mandatory option.
  void _pick(FilterDescriptor d) {
    final e = d.create();
    widget.onPick(stageReady(e) ? e : d.setEnabled(e, false));
  }

  Future<void> _pickImpulse(String kind) async {
    final e = await newImpulseStage(kind, widget.onError ?? (_) {});
    if (e != null && mounted) widget.onPick(e);
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups();
    final q = _query.trim().toLowerCase();
    final showRaw = q.isEmpty || 'raw lavfi'.contains(q);
    final impulse = [
      for (final k in kImpulseKinds)
        if (q.isEmpty ||
            k.title.toLowerCase().contains(q) ||
            k.subtitle.toLowerCase().contains(q))
          k,
    ];
    // The dialog and the sheet scroll their content as a whole; a height
    // that fits what the keyboard leaves (less the title, the handle and
    // the padding around) keeps the search field in place over a list
    // that is the only thing scrolling.
    final mq = MediaQuery.of(context);
    final room = (mq.size.height - mq.viewInsets.bottom) * 0.9 - 120;
    final height = room.clamp(120.0, 560.0);

    final entries = <Widget>[
      if (showRaw)
        _Entry(
          id: 'raw',
          icon: Icons.code_rounded,
          title: 'Raw lavfi',
          subtitle: 'Any lavfi filter, written by hand',
          // Blank and off: no filter name is safe to assume on every
          // build of libmpv, so the stage opens for the user to write one
          // and mpv never sees an empty entry.
          onTap: () => widget.onPick(const RawAudioEffect('', enabled: false)),
        ),
      for (final k in impulse)
        _Entry(
          id: k.kind,
          icon: k.icon,
          title: k.title,
          subtitle: k.subtitle,
          onTap: () => _pickImpulse(k.kind),
        ),
      for (final (title, list) in groups) ...[
        Padding(
          padding: const EdgeInsets.only(top: Tokens.s8),
          child: SectionHeader(title),
        ),
        _Grid([
          for (final d in list)
            _Entry(
              id: d.name,
              icon: d.icon,
              title: d.title,
              subtitle: kFeaturedSubtitles[d.filter] ?? d.wire,
              onTap: () => _pick(d),
            ),
        ]),
      ],
      if (!showRaw && impulse.isEmpty && groups.isEmpty)
        Padding(
          padding: const EdgeInsets.all(Tokens.s24),
          child: Text(
            'No filter matches "${_query.trim()}".',
            style: Tokens.caption,
            textAlign: TextAlign.center,
          ),
        ),
    ];

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            key: const ValueKey('add-stage-search'),
            controller: _search,
            focusNode: _searchFocus,
            hint: 'Search filters',
            label: 'Search filters',
            autocorrect: false,
            textInputAction: TextInputAction.search,
            // Enter adds the first match, so a known name is two keys.
            onSubmitted: (_) {
              if (q.isEmpty || groups.isEmpty) return;
              _pick(groups.first.$2.first);
            },
            leading: Icon(
              Icons.search_rounded,
              size: Tokens.iconMd,
              color: Tokens.fgDim,
            ),
          ),
          const SizedBox(height: Tokens.s4),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: Tokens.s8),
              children: entries,
            ),
          ),
        ],
      ),
    );
  }
}

/// [entries] in as many columns as fit at their readable width, in rows
/// read left to right.
class _Grid extends StatelessWidget {
  const _Grid(this.entries);

  final List<Widget> entries;

  /// The narrowest an entry reads well.
  static const double _minEntry = 300;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final columns = (c.maxWidth / _minEntry).floor().clamp(1, 3);
      if (columns == 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: entries,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < entries.length; r += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var k = r; k < r + columns; k++) ...[
                  // A gap between the cells: their hovers and focus rings
                  // stay apart.
                  if (k > r) const SizedBox(width: Tokens.s8),
                  Expanded(
                    child: k < entries.length
                        ? entries[k]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
        ],
      );
    },
  );
}

class _Entry extends StatelessWidget {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _Entry({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: FocusRing(
        child: InkWell(
          key: ValueKey('add-$id'),
          customBorder: Tokens.pill,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: context.layout.minTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tokens.s16,
                vertical: Tokens.s8,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: Tokens.fg),
                  const SizedBox(width: Tokens.s16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: Tokens.body),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.caption,
                        ),
                      ],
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
