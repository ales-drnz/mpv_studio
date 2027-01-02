import 'package:material_ui/material_ui.dart';

import '../../glyphs.dart';
import '../../tokens.dart';
import '../focus_ring.dart';
import 'board_restart_tag.dart';
import 'board_scope.dart';

/// A row of a phone's segmented list: 20 on the list's outside ([first]
/// on top, [last] at the foot), 6 between rows.
ShapeBorder phoneSegmentShape({required bool first, required bool last}) =>
    RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(first ? 20 : 6),
        bottom: Radius.circular(last ? 20 : 6),
      ),
    );

/// The clip of a section's list of rows: its outer corners, 20, on
/// whatever rows show first and last. The rows inside are all middle
/// ones (6 corners, 2 above each): the clip starts under the first one's
/// 2.
class PhoneSectionClip extends CustomClipper<Path> {
  const PhoneSectionClip();

  @override
  Path getClip(Size size) => Path()
    ..addRRect(
      RRect.fromLTRBR(0, 2, size.width, size.height, const Radius.circular(20)),
    );

  @override
  bool shouldReclip(PhoneSectionClip old) => false;
}

/// Where a row sits in its section's list: the outer corners round.
class PhoneSegment extends InheritedWidget {
  const PhoneSegment({
    super.key,
    required this.first,
    required this.last,
    required super.child,
  });

  final bool first, last;

  static PhoneSegment? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneSegment>();

  @override
  bool updateShouldNotify(PhoneSegment old) =>
      old.first != first || old.last != last;
}

/// The one row open on the page, by its id.
class PhoneOpenRow extends InheritedNotifier<ValueNotifier<String?>> {
  const PhoneOpenRow({
    super.key,
    required super.notifier,
    required super.child,
  });

  static ValueNotifier<String?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneOpenRow>()?.notifier;
}

/// A phone row. [value] is what shows on the right; with a [body] the row
/// opens in place to it ([menu]: a list of choices, with its chevron);
/// without, [trailing] (a switch, a button) shows instead and [onTap]
/// acts.
class PhoneSettingRow extends StatelessWidget {
  const PhoneSettingRow({
    super.key,
    required this.title,
    this.description,
    this.value,
    this.body,
    this.menu = false,
    this.trailing,
    this.onTap,
    this.toggled,
    this.enabled = true,
    this.wash,
    this.titleColor,
    this.footer,
  });

  final String title;
  final String? description;
  final String? value;
  final Widget? body;
  final bool menu;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? toggled;
  final bool enabled;
  final Color? wash;
  final Color? titleColor;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final board = SettingsBoardRows.maybeOf(context)!;
    final row = SettingRowId.maybeOf(context);
    final id = row?.id;
    if (id != null && !board.visible(id)) return const SizedBox.shrink();
    // A readout is no setting: the results leave it out.
    if (id == null && board.hidesEmpty) return const SizedBox.shrink();
    final open = PhoneOpenRow.maybeOf(context);
    final key = id ?? title;
    final expanded = body != null && open?.value == key;
    final modified = id != null && board.modified(id);
    final restart = id != null && board.needsRestart(id);
    final q = board.query.trim().toLowerCase();
    final help = row?.description ?? description;
    // The help shows while the row is open, and in the results, where it
    // says why the row is there.
    String? shownHelp;
    if (expanded) {
      shownHelp = help;
    } else if (q.isNotEmpty) {
      final inText =
          title.toLowerCase().contains(q) ||
          (help ?? '').toLowerCase().contains(q);
      shownHelp = inText ? help : 'Matched keyword: ${board.query.trim()}';
    }
    final fg = !enabled ? Tokens.fgFaint : titleColor ?? Tokens.fg;
    final titleStyle = Tokens.body.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: fg,
    );
    final helpStyle = Tokens.body.copyWith(
      fontSize: 12.5,
      height: 1.35,
      color: enabled ? Tokens.fgDim : Tokens.fgFaint,
    );
    final right = body != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (value != null)
                Text(
                  value!,
                  style: TextStyle(
                    fontFamily: Tokens.mono,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: modified || expanded ? Tokens.fg : Tokens.fgDim,
                  ),
                ),
              if (menu || expanded)
                GlyphIcon(
                  expanded ? Glyphs.chevronUp : Glyphs.chevronDown,
                  size: 18,
                  color: Tokens.fgFaint,
                ),
            ],
          )
        : trailing;
    final head = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      _marked(title, board.query, titleStyle),
                      if (restart)
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: BoardRestartTag(),
                          ),
                        ),
                    ],
                  ),
                ),
                if (shownHelp != null && shownHelp.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text.rich(_marked(shownHelp, board.query, helpStyle)),
                ],
              ],
            ),
          ),
          ?right,
        ],
      ),
    );
    void tap() {
      if (!enabled) return;
      if (body != null && open != null) {
        // A row opening from the search's results lets the search, and
        // its soft keyboard, go.
        if (!expanded) FocusManager.instance.primaryFocus?.unfocus();
        open.value = expanded ? null : key;
        return;
      }
      onTap?.call();
    }

    // The outer corners: a row alone rounds its own; in a section's list
    // the section clips them ([PhoneSectionClip]), so they fall on the
    // first and last rows that show, whatever the order or the filters.
    final seg = PhoneSegment.maybeOf(context);
    final isFirst = seg?.first ?? true, isLast = seg?.last ?? true;
    final shape = phoneSegmentShape(first: isFirst, last: isLast);
    final tappable = body != null || onTap != null;
    return Padding(
      padding: EdgeInsets.only(top: isFirst ? 0 : 2),
      child: Semantics(
        container: true,
        button: tappable && toggled == null,
        toggled: toggled,
        expanded: body == null ? null : expanded,
        enabled: enabled,
        child: Material(
          color: wash ?? (expanded ? Tokens.surface3 : Tokens.surface),
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FocusRing(
                    child: InkWell(
                      onTap: tappable && enabled ? tap : null,
                      child: head,
                    ),
                  ),
                  AnimatedSize(
                    duration: Tokens.motion(context, Tokens.motionMedium),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: expanded
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: body,
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  if (footer != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 12, 12),
                      child: footer,
                    ),
                ],
              ),
              if (modified)
                Positioned(
                  left: 6,
                  top: 23,
                  child: Semantics(
                    container: true,
                    label: 'Changed',
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: ShapeDecoration(
                        color: Tokens.amber,
                        shape: const CircleBorder(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static TextSpan _marked(String text, String query, TextStyle style) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return TextSpan(text: text, style: style);
    final spans = <TextSpan>[];
    final lower = text.toLowerCase();
    var from = 0;
    while (true) {
      final at = lower.indexOf(q, from);
      if (at < 0) break;
      spans
        ..add(TextSpan(text: text.substring(from, at)))
        ..add(
          TextSpan(
            text: text.substring(at, at + q.length),
            style: TextStyle(
              color: Tokens.fg,
              background: Paint()..color = Tokens.amber.withValues(alpha: 0.32),
            ),
          ),
        );
      from = at + q.length;
    }
    spans.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: spans);
  }
}
