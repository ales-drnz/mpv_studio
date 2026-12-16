import 'package:flutter/material.dart';

import '../tokens.dart';
import 'controls.dart';
import 'controls/board_rows.dart';
import 'controls/phone_rows.dart';
import 'section_header.dart';

/// A labelled group of settings rows inside a single tonal card (radius
/// [Tokens.rLg]). The label sits above the card, inset like the rows;
/// rows sit flush, separated only by their own vertical rhythm. It has no
/// margin: the list it sits in spaces the groups.
class SettingsGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const SettingsGroup({super.key, required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.maybeOf(context);
    if (board != null) return _board(context, board);
    // Each row carries its own horizontal padding and vertical rhythm; the
    // rows sit flush in the surface card with no separating lines.
    final rows = <Widget>[
      for (final child in children)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.s16),
          child: child,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(label),
        Container(
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.symmetric(vertical: Tokens.s4),
          decoration: ShapeDecoration(
            color: Tokens.surface,
            shape: Tokens.shape(Tokens.rLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ],
    );
  }
}

extension on SettingsGroup {
  /// The section on a phone: its label, then its rows as a segmented
  /// list (each row its own surface, 2 apart).
  Widget _phone(BuildContext context, SettingsBoardRows board) {
    final first = board.isFirstSection(label);
    return KeyedSubtree(
      key: board.sectionKey(label),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // 6 under the label, and the 2 above the first row: 8.
            padding: EdgeInsets.fromLTRB(12, first ? 4 : 16, 12, 6),
            child: Semantics(
              header: true,
              child:
                  board.sectionLabel?.call(label) ??
                  Text(
                    label,
                    style: Tokens.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Tokens.fgDim,
                    ),
                  ),
            ),
          ),
          // One list of rows across the section's cards: every row a
          // middle one, the section's clip rounding the outer corners on
          // the rows that show first and last, in the order they show.
          ClipPath(
            clipper: const PhoneSectionClip(),
            child: PhoneSegment(
              first: false,
              last: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The card as the design board draws it: the section's name above
  /// (but for the first of a group, which the sticky heading names), the
  /// rows flush with hairlines between them, 880 at most.
  Widget _board(BuildContext context, SettingsBoardRows board) {
    // A section the search or a filter empties hides but stays built, so
    // its rows keep their state and their subscriptions.
    final hidden = board.firstVisible(label) == null && board.hidesEmpty;
    return Visibility(
      visible: !hidden,
      maintainState: true,
      child: board.phone ? _phone(context, board) : _desktop(context, board),
    );
  }

  Widget _desktop(BuildContext context, SettingsBoardRows board) {
    final heading = !board.isFirstSection(label);
    return KeyedSubtree(
      key: board.sectionKey(label),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (heading)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
                  child: Semantics(
                    header: true,
                    child: Text(
                      label,
                      style: Tokens.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Tokens.fgDim,
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: ShapeDecoration(
                  color: Tokens.surface,
                  shape: Tokens.shape(Tokens.rMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, c) in children.indexed)
                      i == 0 ? SettingFirstRow(child: c) : c,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A static title/value row for read-only info (About panel, stats).
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const InfoRow({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return SettingTile(title: label, trailing: ValueBadge(value));
  }
}
