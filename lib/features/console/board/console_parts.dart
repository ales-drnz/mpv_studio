import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/layout/layout.dart';
import '../../../util/save_text.dart' show savesToFile;
import '../console_controller.dart';
import '../property_watches.dart';
import 'command_line.dart';
import 'console_side.dart';
import 'console_toolbar.dart';
import 'history_pane.dart';
import 'log_table.dart';
import 'reference_pane.dart';
import 'watches_pane.dart';

/// The log's lines in a [LogTable], or why none shows.
class ConsoleLogTable extends StatelessWidget {
  const ConsoleLogTable(
    this.console, {
    super.key,
    required this.onTapRow,
    this.stacked = false,
  });

  final ConsoleController console;
  final ValueChanged<int> onTapRow;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final log = console.log;
    final shown = log.shown;
    final sel = log.selection;
    return LogTable(
      stacked: stacked,
      lines: shown.lines,
      controller: console.follow.scroll,
      matches: shown.byLine,
      current: shown.current,
      selected: (i) => sel != null && i >= sel.$1 && i <= sel.$2,
      onTapRow: onTapRow,
      onTapModule: (m) => log.modules = {m},
      wrap: console.wrap,
      emptyTitle: log.isEmpty ? 'No log output yet' : 'No line shows',
      emptyMessage: log.isEmpty
          ? 'Type help to start.'
          : 'The level, the modules or the search leave every line out.',
    );
  }
}

/// The search of the log, with its hits.
class ConsoleSearch extends StatelessWidget {
  const ConsoleSearch(this.console, {super.key});

  final ConsoleController console;

  @override
  Widget build(BuildContext context) => LogSearchBox(
    controller: console.search,
    focus: console.searchFocus,
    search: console.log.search,
    current: console.log.shown.hit,
    total: console.log.shown.matches.length,
    onPrevious: () => console.step(-1),
    onNext: () => console.step(1),
    onCase: console.toggleCase,
    onRegex: console.toggleRegex,
  );
}

/// The levels with their counts.
class ConsoleLevelRow extends StatelessWidget {
  const ConsoleLevelRow(this.console, {super.key, required this.compact});

  final ConsoleController console;
  final bool compact;

  @override
  Widget build(BuildContext context) => ConsoleLevels(
    compact: compact,
    level: console.log.level,
    only: console.log.only,
    counts: console.log.counts,
    onPick: console.pickLevel,
    onOnly: console.toggleOnly,
  );
}

/// The modules to show.
class ConsoleModules extends StatelessWidget {
  const ConsoleModules(this.console, {super.key});

  final ConsoleController console;

  @override
  Widget build(BuildContext context) => ModuleChip(
    modules: console.log.moduleNames,
    shown: console.log.modules,
    onChanged: (m) => console.log.modules = m,
  );
}

/// The suggestions for the word at the caret; a tap outside them and the
/// field closes them.
class ConsoleCompletion extends StatelessWidget {
  const ConsoleCompletion(this.console, {super.key});

  final ConsoleController console;

  @override
  Widget build(BuildContext context) {
    final line = console.line;
    return TapRegion(
      groupId: console.inputGroup,
      onTapOutside: (_) => line.dismiss(),
      child: CompletionCard(
        suggestions: line.result.suggestions,
        selected: line.selected,
        typed: line.result.tokenSoFar,
        gist: console.reference.gistOf,
        onTap: line.accept,
      ),
    );
  }
}

/// The command field.
class ConsoleCommandField extends StatelessWidget {
  const ConsoleCommandField(this.console, {super.key});

  final ConsoleController console;

  @override
  Widget build(BuildContext context) {
    final line = console.line;
    return BoardCommandField(
      key: const ValueKey('console-input'),
      textKey: console.fieldKey,
      controller: line.input,
      focus: line.focus,
      ghost: line.ghost,
      onTap: () => line.touched(typed: false),
      onChanged: (_) => line.touched(typed: true),
      onRun: console.run,
    );
  }
}

/// The side panel beside the log: the tabs and the page of the one picked.
class ConsoleSidePanel extends StatelessWidget {
  const ConsoleSidePanel(this.console, {super.key, this.onSetting});

  final ConsoleController console;
  final ValueChanged<String>? onSetting;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: console.watches,
    builder: (context, _) => ConsoleSide(
      tab: console.tab,
      onTab: console.showTab,
      history: console.line.history.runs.length,
      watches: console.watches.length,
      child: ConsolePane(console, onSetting: onSetting),
    ),
  );
}

/// The page of the tab picked: the Reference, the History or the Watches.
class ConsolePane extends StatelessWidget {
  const ConsolePane(this.console, {super.key, this.onSetting});

  final ConsoleController console;

  /// Opens a setting by its id.
  final ValueChanged<String>? onSetting;

  @override
  Widget build(BuildContext context) {
    final history = console.line.history;
    final watches = console.watches;
    return switch (console.tab) {
      ConsoleSideTab.reference => ReferencePane(
        info: console.reference.info,
        onCopy: (text) => console.copy(text, 'Copied: $text'),
        onLink: () {
          final id = console.reference.info?.setting;
          if (id != null) onSetting?.call(id);
        },
        helpOpen: console.helpOpen,
        onHelp: console.toggleHelp,
      ),
      ConsoleSideTab.history => HistoryPane(
        items: history.runs,
        pinned: history.pinned,
        filter: console.historyFilter,
        onPick: console.line.put,
        onRun: console.run,
        onPin: console.togglePin,
      ),
      ConsoleSideTab.watches => ListenableBuilder(
        listenable: watches,
        builder: (context, _) => WatchesPane(
          items: watches.items,
          onAdd: watches.add,
          onMenu: (name, at) => _watchMenu(context, name, at),
        ),
      ),
    };
  }

  Future<void> _watchMenu(BuildContext context, String name, Rect at) async {
    final picked = await showStudioMenu<String>(
      context,
      position: at,
      items: const [
        StudioMenuItem(
          value: 'copy',
          label: 'Copy the value',
          icon: Icons.copy_rounded,
        ),
        StudioMenuItem(
          value: 'set',
          label: 'Set it…',
          icon: Icons.edit_rounded,
        ),
        StudioMenuItem(
          value: 'remove',
          label: 'Stop watching',
          icon: Icons.visibility_off_rounded,
          destructive: true,
        ),
      ],
    );
    if (picked == null || !context.mounted) return;
    final PropertyWatches watches = console.watches;
    switch (picked) {
      case 'copy':
        await console.copy(watches.valueOf(name), 'Copied $name');
      case 'set':
        console.line.put('set $name ');
      case 'remove':
        watches.remove(name);
    }
  }
}

/// The ⋯ menu of the log, at [anchor].
Future<void> showConsoleMenu(
  BuildContext anchor,
  ConsoleController console,
) async {
  final log = console.log;
  final picked = await showStudioMenu<VoidCallback>(
    anchor,
    items: [
      StudioMenuItem(
        value: console.copyLog,
        label: 'Copy visible lines',
        icon: Icons.copy_rounded,
      ),
      // A phone has no save dialog: there the log is copied.
      if (savesToFile)
        StudioMenuItem(
          value: console.saveLog,
          label: 'Save as file…',
          icon: Icons.save_alt_rounded,
        ),
      StudioMenuItem(
        value: console.clear,
        label: 'Clear the log',
        icon: Icons.delete_outline_rounded,
        enabled: !log.isEmpty,
        destructive: true,
      ),
      StudioMenuItem(
        value: () => log.onlyMatching = !log.onlyMatching,
        label: 'Only matching lines',
        icon: log.onlyMatching
            ? Icons.check_rounded
            : Icons.filter_list_rounded,
      ),
      StudioMenuItem(
        value: console.toggleWrap,
        label: 'Wrap long lines',
        icon: console.wrap ? Icons.check_rounded : Icons.wrap_text_rounded,
      ),
      for (final l in const [LogLevel.off, LogLevel.fatal, LogLevel.trace])
        StudioMenuItem(
          value: () => console.pickLevel(l),
          label: 'Level: ${levelName(l)}',
          icon: log.level == l && log.only == null
              ? Icons.check_rounded
              : Icons.tune_rounded,
        ),
    ],
  );
  if (anchor.mounted) picked?.call();
}
