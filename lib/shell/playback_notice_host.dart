import 'package:material_ui/material_ui.dart';

import '../studio/playback_issues.dart';
import '../studio/player_scope.dart';
import '../ui/widgets/studio_snack.dart';
import '../util/reactive.dart';

/// Shows the app's [PlaybackNotice]s as toasts with a "Show log" action, and
/// tells [PlaybackIssues] whether the Console is on screen so its badge
/// clears. Wraps the shell; draws nothing itself.
class PlaybackNoticeHost extends StatefulWidget {
  const PlaybackNoticeHost({
    super.key,
    required this.consoleVisible,
    required this.onShowLog,
    required this.child,
    this.issues,
  });

  /// The issues to report the Console's visibility to; the studio's
  /// ([PlayerScope.issuesOf]) when null.
  final PlaybackIssues? issues;

  /// Whether the Console section is the one on screen.
  final bool consoleVisible;

  /// Opens the Console.
  final VoidCallback onShowLog;

  final Widget child;

  @override
  State<PlaybackNoticeHost> createState() => _PlaybackNoticeHostState();
}

class _PlaybackNoticeHostState extends State<PlaybackNoticeHost>
    with StreamListenerState<PlaybackNoticeHost> {
  late PlaybackIssues _issues;

  @override
  void onSubscribe() {
    _issues = widget.issues ?? PlayerScope.issuesOf(context);
    _syncConsoleVisible();
    listen(_issues.notices, _show);
  }

  @override
  void didUpdateWidget(PlaybackNoticeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.consoleVisible != widget.consoleVisible) {
      _syncConsoleVisible();
    }
  }

  /// Tells [PlaybackIssues] after this frame: clearing the badge rebuilds
  /// it, which cannot happen while the shell is being built.
  void _syncConsoleVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _issues.consoleVisible = widget.consoleVisible;
    });
  }

  void _show(PlaybackNotice notice) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    // A burst of failures (a queue of dead links) shows the latest only.
    // The notice's own way out first (play a stream again), else the log.
    final own = notice.actionLabel != null && notice.onAction != null;
    final showLog = !own && notice.isError && !widget.consoleVisible;
    messenger.showStudioSnack(
      notice.message,
      // Information passes quickly and has nothing to show in the log.
      duration: Duration(seconds: notice.isError ? 6 : 2),
      actionLabel: own ? notice.actionLabel : (showLog ? 'Show log' : null),
      onAction: own ? notice.onAction : (showLog ? widget.onShowLog : null),
      tone: notice.isError ? ToastTone.error : ToastTone.info,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
