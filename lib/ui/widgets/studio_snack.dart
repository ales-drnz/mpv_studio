import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../studio_icon.dart';
import '../tokens.dart';

/// Shows a toast, with an optional action: [showStudioSnack] bound to a
/// context, for code that has none of its own.
typedef StudioToast =
    void Function(
      String message, {
      String? actionLabel,
      VoidCallback? onAction,
    });

/// What a toast reports, for its icon: news, something done (with an
/// Undo, say), or a failure.
enum ToastTone { info, done, error }

/// The label of the action that takes back what a toast reports.
const undoLabel = 'Undo';

/// The Undo toast each messenger shows, while it is up.
final _undoToast = Expando<Object>('undo toast');

/// The latest toast held back behind an Undo, shown when it goes.
final _held = Expando<VoidCallback>('held toast');

/// The app's toast: a capsule as wide as what it says, centred low in the
/// window above the transport bar (the margin [SnackClearanceHost] keeps),
/// never a strip across it. A tonal pill with the tone's icon, the
/// message, the action as a small accent pill, and a close button ringed
/// by the time left. Every toast of the app goes through here, so they
/// all look and behave alike.
extension StudioSnack on ScaffoldMessengerState {
  /// Shows [message] for [duration]. With [replace] (the default) the
  /// toast on screen goes first, so a burst shows the latest only;
  /// without, toasts queue. [actionLabel] and [onAction] add a button.
  ///
  /// An Undo is never pushed away: while one is up, a later toast that is
  /// not an Undo waits for it, the latest only, and the call returns null.
  /// Toasts time out, an Undo too, unless a screen reader is on: then an
  /// Undo stays until it is used or dismissed.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showStudioSnack(
    String message, {
    Duration duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = true,
    ToastTone? tone,
  }) {
    final hasAction = actionLabel != null && onAction != null;
    final undo = hasAction && actionLabel == undoLabel;
    if (!undo && _undoToast[this] != null) {
      _held[this] = () => showStudioSnack(
        message,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
        replace: replace,
        tone: tone,
      );
      return null;
    }
    // Those that wait their turn too: they are older still.
    if (replace) clearSnackBars();
    final reader = MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
    final shownTone =
        tone ??
        (undo
            ? ToastTone.done
            : actionLabel == 'Show log'
            ? ToastTone.error
            : ToastTone.info);
    final width = _capsuleWidth(
      message,
      actionLabel: hasAction ? actionLabel : null,
    );
    final shown = showSnackBar(
      SnackBar(
        content: ToastCapsule(
          message: message,
          tone: shownTone,
          actionLabel: hasAction ? actionLabel : null,
          onAction: hasAction
              ? () {
                  onAction();
                  hideCurrentSnackBar(reason: SnackBarClosedReason.action);
                }
              : null,
          onClose: () => hideCurrentSnackBar(),
          // A toast that stays has no time to show.
          duration: undo && reader ? null : duration,
        ),
        behavior: SnackBarBehavior.floating,
        duration: duration,
        // Only the width: the theme's margin (the chrome's clearance,
        // set below this messenger) keeps it above the transport bar.
        width: width,
        padding: EdgeInsets.zero,
        backgroundColor: Tokens.tonal,
        elevation: 0,
        shape: const StadiumBorder(),
        // Every toast times out, an action or not (Flutter keeps one with
        // an action up until it is dismissed by default); a swipe still
        // dismisses it sooner. A screen reader user needs the time to
        // reach an Undo.
        persist: undo && reader,
      ),
    );
    if (undo) {
      final token = Object();
      _undoToast[this] = token;
      shown.closed.whenComplete(() {
        if (!identical(_undoToast[this], token)) return;
        _undoToast[this] = null;
        final held = _held[this];
        _held[this] = null;
        if (mounted) held?.call();
      });
    }
    return shown;
  }

  /// How wide a capsule is that holds [message] and its action, within
  /// the window less the theme's least margin.
  double _capsuleWidth(String message, {String? actionLabel}) {
    final media = MediaQuery.of(context);
    final inset =
        Theme.of(context).snackBarTheme.insetPadding?.resolve(
          Directionality.maybeOf(context) ?? TextDirection.ltr,
        ) ??
        const EdgeInsets.all(Tokens.s8);
    final room = media.size.width - media.padding.horizontal - inset.horizontal;
    final scaler = media.textScaler;
    double measure(String text, TextStyle style) {
      final p = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    var w =
        ToastCapsule.fixedWidth + measure(message, ToastCapsule.messageStyle);
    if (actionLabel != null) {
      w +=
          ToastCapsule.actionGap +
          measure(actionLabel, ToastCapsule.actionStyle) +
          2 * ToastCapsule.actionPadding;
    }
    // Room for the pill's rounding at the ends, and a whole pixel.
    w = (w + 2).ceilToDouble();
    // No size known yet (a bare MediaQuery): the capsule's own width.
    final most = room > 0
        ? math.min(room, ToastCapsule.maxWidth)
        : ToastCapsule.maxWidth;
    return math.min(w, most);
  }
}

/// Shows [message] as the app's toast on the messenger above [context]
/// (see [StudioSnack.showStudioSnack]). Does nothing without a messenger
/// or once [context] is gone.
void showStudioSnack(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
  String? actionLabel,
  VoidCallback? onAction,
  bool replace = true,
  ToastTone? tone,
}) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showStudioSnack(
    message,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    replace: replace,
    tone: tone,
  );
}

/// A [StudioToast] on the messenger above [context].
StudioToast studioToastFor(BuildContext context) =>
    (message, {actionLabel, onAction}) => showStudioSnack(
      context,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
    );

/// What a toast shows: the tone's icon in a tinted circle, [message], the
/// action as a small accent pill, and a close button that a ring around
/// it empties as [duration] runs out (no ring when the toast stays).
class ToastCapsule extends StatefulWidget {
  const ToastCapsule({
    super.key,
    required this.message,
    required this.tone,
    required this.onClose,
    this.actionLabel,
    this.onAction,
    this.duration,
  });

  final String message;
  final ToastTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onClose;
  final Duration? duration;

  /// The widest a capsule grows; past it the message wraps.
  static const double maxWidth = 560;

  /// The capsule's height on one line.
  static const double height = 44;

  static const double _icon = 28, _close = 28, _pad = 8;
  static const double actionGap = 10, actionPadding = 12;

  /// Everything but the message and the action: the padding, the icon,
  /// the close button and the gaps between them.
  static const double fixedWidth = _pad + _icon + 10 + 10 + _close + _pad;

  static TextStyle get messageStyle => Tokens.body.copyWith(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: Tokens.onTonal,
  );

  static TextStyle get actionStyle => Tokens.body.copyWith(
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    color: Tokens.onAccent,
  );

  @override
  State<ToastCapsule> createState() => _ToastCapsuleState();
}

class _ToastCapsuleState extends State<ToastCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _left = AnimationController(
    vsync: this,
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    final d = widget.duration;
    if (d != null && d > Duration.zero) {
      _left.animateTo(0, duration: d);
    }
  }

  @override
  void dispose() {
    _left.dispose();
    super.dispose();
  }

  (IconData, Color) get _mark => switch (widget.tone) {
    ToastTone.done => (Icons.check_rounded, Tokens.green),
    ToastTone.error => (Icons.priority_high_rounded, Tokens.red),
    ToastTone.info => (Icons.info_outline_rounded, Tokens.fgDim),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, tint) = _mark;
    final label = widget.actionLabel, onAction = widget.onAction;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ToastCapsule.height),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ToastCapsule._pad,
          vertical: 6,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: ToastCapsule._icon,
                height: ToastCapsule._icon,
                decoration: ShapeDecoration(
                  color: tint.withValues(alpha: Tokens.semanticWash),
                  shape: const CircleBorder(),
                ),
                child: StudioIcon(icon, size: 16, color: tint),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ToastCapsule.messageStyle,
              ),
            ),
            if (label != null && onAction != null) ...[
              const SizedBox(width: ToastCapsule.actionGap),
              Material(
                color: Tokens.accent,
                shape: Tokens.pill,
                child: InkWell(
                  onTap: onAction,
                  customBorder: Tokens.pill,
                  child: Container(
                    height: 28,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: ToastCapsule.actionPadding,
                    ),
                    child: Text(label, style: ToastCapsule.actionStyle),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 10),
            Tooltip(
              message: 'Dismiss',
              child: Semantics(
                button: true,
                label: 'Dismiss',
                excludeSemantics: true,
                onTap: widget.onClose,
                child: InkWell(
                  onTap: widget.onClose,
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: ToastCapsule._close,
                    child: AnimatedBuilder(
                      animation: _left,
                      builder: (context, child) => CustomPaint(
                        painter: _RingPainter(
                          left: widget.duration == null ? null : _left.value,
                          track: Tokens.line2,
                          ink: Tokens.onTonal,
                        ),
                        child: child,
                      ),
                      child: StudioIcon(
                        Icons.close_rounded,
                        size: 14,
                        color: Tokens.fgFaint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ring around a toast's close button: a faint track, and over it
/// the share of time [left] from the top, clockwise; no ring for null.
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.left,
    required this.track,
    required this.ink,
  });

  final double? left;
  final Color track, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final left = this.left;
    if (left == null) return;
    const stroke = 2.0;
    final rect = (Offset.zero & size).deflate(stroke / 2 + 1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    if (left > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * left,
        false,
        paint..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.left != left || old.track != track || old.ink != ink;
}
