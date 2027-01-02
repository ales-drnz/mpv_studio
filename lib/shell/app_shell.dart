import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../features/now_playing/now_playing_page.dart' show NowPlayingRequests;
import '../features/now_playing/transport_actions.dart';
import '../features/queue/queue_controller.dart';
import '../studio/control_steps.dart';
import '../studio/player_scope.dart';
import '../studio/settings_restore.dart';
import '../ui/layout/layout.dart';
import '../ui/widgets/meta_line.dart';
import '../util/memory_in_use.dart';
import '../util/reactive.dart';
import 'desktop_shell.dart';
import 'file_drop_host.dart';
import 'inspector_dock.dart';
import 'mini_player.dart';
import 'palette_wiring.dart';
import 'phone_more.dart';
import 'playback_notice_host.dart';
import 'playback_shortcuts.dart';
import 'sections.dart';
import 'shell_commands.dart';
import 'status_notes.dart';
import 'studio_shell.dart';
import 'studio_status_bar.dart';
import 'ui_memory.dart';

/// Root chrome of the running app: the [StudioShell] around the routed
/// section bodies (carried by [navigationShell]), wired to the player. It
/// adds the mini-player, the keyboard shortcuts (any device with keys),
/// readable playback errors as SnackBars ([PlaybackNoticeHost]), and takes
/// files dropped anywhere on the window into the queue ([FileDropHost]).
/// The bodies live in a single keep-alive stack built by the router, so player subscriptions (and the Now Playing visualizers)
/// survive section switches.
class AppShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const AppShell({super.key, required this.navigationShell});

  /// After "Reset all settings" or an import: the settings before it, to put back.
  static void _offerRestore(BuildContext context, StatusNotes? notes) {
    final held = SettingsRestore.take();
    if (held == null) return;
    final settings = PlayerScope.settingsOf(context);
    final restart = PlayerScope.restartOf(context);
    Future<void> restore() async {
      await settings.restore(held);
      await restart?.call();
    }

    const label = 'Restore previous settings';
    if (notes != null) {
      notes.show(
        SettingsRestore.said,
        undoLabel: label,
        sticky: true,
        onUndo: () => unawaited(restore()),
      );
    } else {
      PlayerScope.issuesOf(context).offer(
        SettingsRestore.said,
        actionLabel: label,
        onAction: () => unawaited(restore()),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    // The seek commands name their step.
    valueListenable: ControlSteps.now,
    builder: (context, _, _) => _shell(context),
  );

  Widget _shell(BuildContext context) {
    final section = Section.values[navigationShell.currentIndex];
    // The next launch opens where this one was left.
    UiMemory.keep(context, 'section', section.name);
    final player = PlayerScope.of(context);
    final rack = PlayerScope.rackOf(context);
    final issues = PlayerScope.issuesOf(context);
    final guard = issues.guard;
    return PlaybackNoticeHost(
      consoleVisible: section == Section.console,
      onShowLog: () => navigationShell.goBranch(Section.console.index),
      // The keys work wherever a keyboard sends them, a tablet's too; a
      // touch screen alone sends none.
      child: PlaybackShortcuts(
        player: player,
        guard: guard,
        rack: rack,
        child: FileDropHost(
          onDrop: (paths) async {
            final queue = QueueController(
              player: player,
              guard: guard,
              notify: issues.notify,
            );
            try {
              await queue.addDropped(paths);
            } catch (e) {
              issues.notify(
                'Could not add what was dropped: $e',
                isError: true,
              );
            } finally {
              queue.dispose();
            }
          },
          child: StudioShell(
            navigationShell: navigationShell,
            onStart: _offerRestore,
            sidebarTrailing: (context, section) => switch (section) {
              Section.queue => Live<Playlist>(
                stream: player.stream.playlist,
                initial: player.state.playback.playlist,
                builder: (context, pl) => pl.items.isEmpty
                    ? const SizedBox.shrink()
                    : SidebarCount(pl.items.length),
              ),
              Section.effects => ListenableBuilder(
                listenable: rack,
                builder: (context, _) =>
                    !rack.bypass &&
                        rack.chain.stages.any((s) => s.effect.enabled)
                    ? const SidebarDot(tooltip: 'Effects on')
                    : const SizedBox.shrink(),
              ),
              Section.console => ValueListenableBuilder<int>(
                valueListenable: issues.unseenLogErrors,
                builder: (context, n, _) =>
                    n == 0 ? const SizedBox.shrink() : SidebarBadge(n),
              ),
              _ => null,
            },
            moreNotes: (context, section) => section != Section.engine
                ? null
                : ListenableBuilder(
                    listenable: rack,
                    builder: (context, _) => Live<AudioParams>(
                      stream: player.stream.audioOutParams,
                      initial: player.state.output.audioOutParams,
                      builder: (context, _) {
                        final line = engineLine(
                          player.state,
                          rack.bypass
                              ? 0
                              : rack.chain.stages
                                    .where((s) => s.effect.enabled)
                                    .length,
                        );
                        return line.isEmpty
                            ? Text(PhoneMore.noteOf(section))
                            : MetaLine.text(
                                line,
                                maxLines: DefaultTextStyle.of(context).maxLines,
                                overflow: DefaultTextStyle.of(context).overflow,
                              );
                      },
                    ),
                  ),
            dock: (context, dock) => InspectorDock(
              controller: dock,
              player: player,
              guard: guard,
              loudnessSeed: () => PlayerScope.normalizerOf(context).lastScan,
              details: PlayerScope.queueDetailsOf(context).details,
              onOpenQueue: () => navigationShell.goBranch(Section.queue.index),
            ),
            statusBar: (context) {
              final settings = PlayerScope.settingsOf(context);
              return ListenableBuilder(
                listenable: settings.changes,
                builder: (context, _) => StudioStatusBar(
                  player: player,
                  activeFilters: () => rack.bypass
                      ? 0
                      : rack.chain.stages.where((s) => s.effect.enabled).length,
                  unseenErrors: issues.unseenLogErrors,
                  onShowLog: () =>
                      navigationShell.goBranch(Section.console.index),
                  memoryBytes: memoryInUse,
                  firstRun: !settings.onboarded,
                ),
              );
            },
            commands: (context) {
              final normalizer = PlayerScope.normalizerOf(context);
              return [
                ...playbackCommands(
                  player: player,
                  guard: guard,
                  rack: rack,
                  notify: feedbackFor(context),
                  showShortcuts: () => showShortcutHelp(context),
                ),
                ...loudnessCommands(
                  player: player,
                  guard: guard,
                  normalizing: () => normalizer.enabled,
                  setNormalizing: normalizer.setEnabled,
                  consoleShown: () =>
                      GoRouter.maybeOf(
                        context,
                      )?.routerDelegate.currentConfiguration.uri.path ==
                      Section.console.path,
                  // Only the desktop's Now Playing has the meter card.
                  metersShown: () =>
                      context.layout.navigation == ShellNavigation.sidebar,
                  toggleMeters: () {
                    navigationShell.goBranch(Section.nowPlaying.index);
                    NowPlayingRequests.toggleMeters.value++;
                  },
                ),
              ];
            },
            paletteSources: (context) =>
                appPaletteSources(context, player, guard, navigationShell),
            miniPlayer: (context, variant) => MiniPlayer(
              player: player,
              rack: rack,
              variant: variant,
              guard: guard,
              onOpen: () => navigationShell.goBranch(Section.nowPlaying.index),
            ),
          ),
        ),
      ),
    );
  }
}
