import 'package:material_ui/material_ui.dart';

import '../layout/page_frame.dart';
import '../studio_icon.dart';
import '../tokens.dart';

/// The tone of an [EmptyState].
enum EmptyTone {
  /// Nothing here yet: a neutral badge.
  neutral,

  /// Something failed: a red badge and the [EmptyState.details] to expand.
  error,
}

/// The one empty and error state of the app: a round badge with an icon,
/// a [title], a line or two of [message] and the [actions] that move on,
/// centred in the space it gets. An error can carry the technical
/// [details] (an exception, a server's answer) behind a "Details" toggle,
/// so the message itself stays in the user's words.
class EmptyState extends StatefulWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions = const [],
    this.tone = EmptyTone.neutral,
    this.details,
    this.compact = false,
    this.padding,
    this.scrolls = true,
  });

  final IconData icon;
  final String title;
  final String? message;

  /// Buttons, the first one the way forward.
  final List<Widget> actions;
  final EmptyTone tone;

  /// The technical cause, shown on request.
  final String? details;

  /// The small form, for a state inside a panel or a card (a log with no
  /// lines, a chart with nothing to draw): a smaller badge and a heading
  /// instead of a title.
  final bool compact;

  /// The space around it; [Tokens.s24] (16 when [compact]) by default.
  final EdgeInsetsGeometry? padding;

  /// Whether it centres and scrolls in the height it gets (a page, a
  /// panel); false inside a list that already scrolls.
  final bool scrolls;

  /// The badge's diameter and its icon's size.
  static const double badge = 72;
  static const double glyph = 32;

  /// The same in the [compact] form.
  static const double badgeCompact = 48;
  static const double glyphCompact = 24;

  /// The widest the text runs.
  static const double maxWidth = 440;

  /// The widest the row of actions runs: three buttons side by side.
  static const double actionsMaxWidth = 560;

  @override
  State<EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<EmptyState> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final error = widget.tone == EmptyTone.error;
    final details = widget.details;
    final compact = widget.compact;
    final badge = compact ? EmptyState.badgeCompact : EmptyState.badge;
    // By default round the body, and off the scroll bar's room of the
    // area it fills (see ScrollRoom), unless a list it sits in already
    // keeps it.
    final room = Scrollable.maybeOf(context) == null
        ? ScrollRoom.of(context)
        : 0.0;
    final padding =
        widget.padding ??
        EdgeInsets.all(
          compact ? Tokens.s16 : Tokens.s24,
        ).add(EdgeInsets.only(right: room));
    Widget text(Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: EmptyState.maxWidth),
      child: child,
    );
    final body = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: EmptyState.actionsMaxWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              width: badge,
              height: badge,
              decoration: ShapeDecoration(
                color: error
                    ? Tokens.red.withValues(alpha: Tokens.semanticWash)
                    : Tokens.surface3,
                shape: const CircleBorder(),
              ),
              child: StudioIcon(
                widget.icon,
                size: compact ? EmptyState.glyphCompact : EmptyState.glyph,
                color: error ? Tokens.red : Tokens.fgDim,
              ),
            ),
          ),
          SizedBox(height: compact ? Tokens.s12 : Tokens.s16),
          text(
            Semantics(
              header: true,
              child: Text(
                widget.title,
                textAlign: TextAlign.center,
                style: compact ? Tokens.heading : Tokens.titleSm,
              ),
            ),
          ),
          if (widget.message case final message?) ...[
            const SizedBox(height: Tokens.s8),
            text(
              Text(
                message,
                textAlign: TextAlign.center,
                style: Tokens.body.copyWith(color: Tokens.fgDim),
              ),
            ),
          ],
          if (widget.actions.isNotEmpty) ...[
            SizedBox(height: compact ? Tokens.s16 : Tokens.s24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Tokens.s8,
              runSpacing: Tokens.s8,
              children: widget.actions,
            ),
          ],
          if (details != null) ...[
            const SizedBox(height: Tokens.s16),
            TextButton.icon(
              onPressed: () => setState(() => _details = !_details),
              icon: StudioIcon(
                _details
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
              ),
              label: const Text('Details'),
            ),
            if (_details)
              SelectableText(
                details,
                textAlign: TextAlign.center,
                style: Tokens.numeric,
              ),
          ],
        ],
      ),
    );
    // Inside a list that already scrolls it simply takes its height.
    if (!widget.scrolls) {
      return Padding(
        padding: padding,
        child: Center(child: body),
      );
    }
    return Center(
      child: SingleChildScrollView(padding: padding, child: body),
    );
  }
}
