import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'controls.dart';
import 'controls/board_rows.dart';
import 'controls/phone_rows.dart';

/// A labelled section of Settings, as the design board draws it: one card
/// of rows on a desktop, a segmented list in one column.
class SettingsGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const SettingsGroup({super.key, required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.of(context);
    // A section the search or a filter empties hides but stays built, so
    // its rows keep their state and their subscriptions.
    final hidden = board.firstVisible(label) == null && board.hidesEmpty;
    return Visibility(
      visible: !hidden,
      maintainState: true,
      child: board.phone ? _phone(context, board) : _desktop(context, board),
    );
  }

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
            padding: EdgeInsets.fromLTRB(16, first ? 4 : 16, 16, 6),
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

  /// The card on a desktop: the section's name above (but for the first
  /// of a group, which the sticky heading names), the rows flush with
  /// hairlines between them, [kSettingsCard] at most.
  Widget _desktop(BuildContext context, SettingsBoardRows board) {
    final heading = !board.isFirstSection(label);
    return KeyedSubtree(
      key: board.sectionKey(label),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kSettingsCard),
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

/// The widest card of the desktop Settings. From twice [kSettingsColumn] up
/// the panel sets two columns of cards instead of a wider one.
const double kSettingsCard = 2 * kSettingsColumn + kSettingsGap;

/// The least a card needs to keep its controls beside their names, and
/// the gap between two columns of cards.
const double kSettingsColumn = 600, kSettingsGap = 24;

/// A line of explanation at the foot of a card, its text at the edge of
/// the rows' names. The results of a search leave it out.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.of(context);
    if (board.hidesEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(board.phone ? 16 : 36, 8, 16, 12),
      child: Text(
        text,
        style: Tokens.body.copyWith(
          fontSize: 12.5,
          height: 1.4,
          color: Tokens.fgFaint,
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
