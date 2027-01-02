import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/card_columns.dart';
import '../../../ui/widgets/meta_line.dart';
import '../../../ui/widgets/section_body.dart';
import '../settings_catalog.dart';
import '../settings_filter.dart';
import '../settings_groups.dart';
import 'no_settings.dart';
import 'restart_bar.dart';

/// The space the first card keeps above it of its own
/// (`SettingsGroup`'s board card): the page's top margin counts it.
const double _cardInset = 12;

/// The panel beside the outline: the page of a section, the whole group in
/// two columns where they fit, or the results, under a heading that says
/// which; and the restart bar while something waits for one.
class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    super.key,
    required this.filter,
    required this.group,
    required this.page,
    required this.columns,
    required this.scroll,
    required this.onRestart,
  });

  final SettingsFilter filter;
  final SettingsGroupId group;

  /// The section shown.
  final String page;

  /// The group shows whole, in two columns.
  final bool columns;
  final ScrollController scroll;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final pending = filter.pending();
    final count = filter.count;
    final inGroup = SettingsCatalog.all.where((e) => e.group == group).length;
    final heading = filter.on
        ? Row(
            spacing: 10,
            children: [
              Text('Results', style: Tokens.heading.copyWith(fontSize: 18)),
              const Spacer(),
              Text(
                count == 1 ? '1 setting' : '$count settings',
                style: Tokens.body.copyWith(
                  fontSize: 12.5,
                  color: Tokens.fgFaint,
                ),
              ),
            ],
          )
        // The crumb on the left, the counts at the right edge, what the two
        // leave free between them; narrow, the counts give way first.
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              Flexible(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    Text(
                      group.title,
                      style: Tokens.heading.copyWith(fontSize: 18),
                    ),
                    if (!columns)
                      GlyphIcon(
                        Glyphs.chevronRight,
                        size: 16,
                        color: Tokens.fgFaint,
                      ),
                    if (!columns)
                      Flexible(
                        child: Text(
                          page,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Tokens.fgDim,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Flexible(
                child: MetaLine.text(
                  '${group.sections.length} sections'
                  '$metaSeparator$inGroup settings',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: Tokens.body.copyWith(
                    fontSize: 12.5,
                    color: Tokens.fgFaint,
                  ),
                ),
              ),
            ],
          );
    final body = filter.on
        ? [for (final g in SettingsGroupId.values) ...settingsSections(g)]
        : settingsPages(group).firstWhere((p) => p.section == page).cards;
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 47,
              // At the cards' left edge: one 24 margin round the page.
              padding: const EdgeInsets.symmetric(horizontal: 24),
              alignment: Alignment.centerLeft,
              child: Semantics(header: true, child: heading),
            ),
            Container(height: 1, color: Tokens.line),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    // A page of its own, from its top, at once: a fade
                    // would show the empty panel for a moment between
                    // two pages.
                    child: KeyedSubtree(
                      key: ValueKey(
                        filter.on
                            ? null
                            : columns
                            ? group
                            : page,
                      ),
                      child: FocusTraversalGroup(
                        child: SingleChildScrollView(
                          controller: scroll,
                          // 24 round the cards, as from the panel's
                          // edge, from the line above them too.
                          padding: EdgeInsets.fromLTRB(
                            24,
                            // The first headings have 20 of their own.
                            columns ? 4 : Tokens.s24 - _cardInset,
                            24,
                            pending.isEmpty ? PageEnd.of(context) : 104,
                          ),
                          child: columns
                              ? _TwoColumns(group)
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: body,
                                ),
                        ),
                      ),
                    ),
                  ),
                  // Nothing left: said in the middle of the panel, over
                  // the hidden sections that stay built.
                  if (filter.on && count == 0)
                    Positioned.fill(child: NoSettings(filter)),
                ],
              ),
            ),
          ],
        ),
        if (pending.isNotEmpty) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 96,
            child: IgnorePointer(
              child: CustomPaint(painter: PanelFade(Tokens.bg)),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 16,
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kSettingsCard),
                child: SettingsRestartBar(
                  pending: pending,
                  onReview: filter.showPending,
                  onRestart: onRestart,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The sections of a group in two columns that end about level. Tab goes
/// through them in the outline's order.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns(this.group);

  final SettingsGroupId group;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: OrderedTraversalPolicy(),
    child: CardColumns(
      gap: kSettingsGap,
      children: [
        for (final (i, p) in settingsPages(group).indexed)
          FocusTraversalOrder(
            order: NumericFocusOrder(i.toDouble()),
            child: FocusTraversalGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: p.cards,
              ),
            ),
          ),
      ],
    ),
  );
}
