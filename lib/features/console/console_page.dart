import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/sections.dart';
import '../../shell/status_notes.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/widgets/studio_snack.dart';
import '../settings/setting_anchor.dart';
import 'board/console_board.dart';
import 'board/console_column.dart';
import 'console_controller.dart';
import 'console_log.dart';

/// The engine console of the app's player.
class ConsolePage extends StatelessWidget {
  const ConsolePage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = PlayerScope.settingsOf(context);
    // One log level for the app: the setting's, recorded from here too,
    // and followed when Settings changes it.
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, _) => ConsoleView(
        player: PlayerScope.of(context),
        log: PlayerScope.consoleLogOf(context),
        level: settings.logLevel,
        onLevel: settings.recordLogLevel,
        onSetting: (id) {
          SettingsFocus.requested.value = id;
          StatefulNavigationShell.maybeOf(
            context,
          )?.goBranch(Section.settings.index);
        },
      ),
    );
  }
}

/// The engine console: the live mpv and library log with a command line.
/// Type a raw mpv command (`seek 30`), `get`, `getnode` or `set` a
/// property, `hooks on`, or `help`; answers land inline. Commands that
/// change what plays go through the Player API (see [ConsoleRunner]).
///
/// The command line completes from mpv's own model ([CompletionEngine]):
/// commands, then properties and options, then values. The level filter
/// also raises mpv's runtime log level, so the log can show everything
/// from errors down to trace.
class ConsoleView extends StatefulWidget {
  const ConsoleView({
    super.key,
    required this.player,
    required this.log,
    this.level = LogLevel.info,
    this.onLevel,
    this.onSetting,
    this.clock,
  });

  final PlayerApi player;

  /// The log captured since launch, so the Console starts with it.
  final ConsoleLog log;

  /// The log level to start at: the one the engine runs at.
  final LogLevel level;

  /// Records a level picked here, the app's single log level setting.
  final ValueChanged<LogLevel>? onLevel;

  /// Opens a setting by its id: the Reference's link to the setting that
  /// changes a property.
  final ValueChanged<String>? onSetting;

  /// The time of the commands and their answers; now when not given.
  final DateTime Function()? clock;

  /// The most commands the history keeps.
  static const historyMax = 200;

  @override
  State<ConsoleView> createState() => _ConsoleViewState();
}

class _ConsoleViewState extends State<ConsoleView> {
  late final ConsoleController _console;

  @override
  void initState() {
    super.initState();
    _console = ConsoleController(
      player: widget.player,
      source: widget.log,
      level: widget.level,
      say: _say,
      onLevel: (l) => widget.onLevel?.call(l),
      historyMax: ConsoleView.historyMax,
      clock: widget.clock,
    )..addListener(_refresh);
    ConsoleRequest.pending.addListener(_takeRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeRequest();
    });
  }

  void _refresh() => setState(() {});

  /// Runs the line asked for from another section, once this one is on
  /// screen: a hidden section cannot take the focus.
  void _takeRequest() {
    if (ConsoleRequest.pending.value == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final line = ConsoleRequest.pending.value;
        if (!mounted || line == null) return;
        ConsoleRequest.pending.value = null;
        _console.run(line);
      })
      ..ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(ConsoleView old) {
    super.didUpdateWidget(old);
    // The level changed in Settings while the Console stayed alive.
    if (old.level != widget.level && widget.level != _console.log.level) {
      _console.log.level = widget.level;
    }
  }

  @override
  void dispose() {
    ConsoleRequest.pending.removeListener(_takeRequest);
    _console.dispose();
    super.dispose();
  }

  /// Says [message] in the status bar on the board, a snack elsewhere.
  void _say(String message, {VoidCallback? onUndo}) {
    final notes = StatusNotesScope.read(context);
    if (_console.board && notes != null) {
      notes.show(message, onUndo: onUndo);
    } else {
      showStudioSnack(
        context,
        message,
        duration: Duration(seconds: onUndo == null ? 2 : 4),
        actionLabel: onUndo == null ? null : 'Undo',
        onAction: onUndo,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layout;
    // The design board's page: wide, with a pointer.
    _console.board =
        layout.isPointer && !layout.width.below(WidthClass.expanded);
    return _console.board
        ? ConsoleBoard(_console, onSetting: widget.onSetting)
        : ConsoleColumn(_console, onSetting: widget.onSetting);
  }
}

/// A line for the Console to run, from elsewhere (the command palette's
/// ">" commands): the Console runs it, in its history and its log, as
/// soon as it shows.
abstract final class ConsoleRequest {
  static final pending = ValueNotifier<String?>(null);
}
