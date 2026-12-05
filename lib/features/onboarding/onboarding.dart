import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../shell/sections.dart';
import '../../studio/app_settings.dart';
import '../../studio/playback_issues.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/widgets/studio_snack.dart';
import '../../util/media_import.dart';
import 'welcome_stage.dart';

/// The public stream the welcome screen offers as a demo: the Lab's MP3
/// reference stream, a stable HTTPS radio that plays on every platform.
const demoStream = Media(
  'https://streams.radiomast.io/ref-128k-mp3-stereo',
  extras: {'title': 'Demo stream', 'artist': 'Radiomast reference, MP3 128k'},
);

/// The Stream tab each server choice opens, passed as the `tab` query of
/// the Stream route (`/stream?tab=jellyfin`).
enum ServerChoice {
  jellyfin('Jellyfin'),
  plex('Plex'),
  samba('Samba');

  const ServerChoice(this.label);
  final String label;

  /// The Stream route that opens this choice's tab.
  String get location => '${Section.stream.path}?tab=$name';
}

/// What the welcome screen's choices act on: the player, the guard its
/// calls run through, and the file picker.
class OnboardingActions {
  const OnboardingActions({
    required this.player,
    required this.guard,
    this.pickFiles = pickAudioFiles,
    this.pickFolder = pickFolderFiles,
  });

  /// Asks for a folder and gives the audio in it.
  static Future<List<String>> pickFolderFiles() async {
    final folder = await pickFolderPath();
    return folder == null ? const [] : scanAudioFolder(folder);
  }

  /// The actions on the app's player ([PlayerScope]).
  factory OnboardingActions.of(BuildContext context) => OnboardingActions(
    player: PlayerScope.of(context),
    guard: PlayerScope.issuesOf(context).guard,
  );

  final PlayerApi player;
  final CallGuard guard;

  /// Asks for audio files, as the Queue's Add files does.
  final Future<List<String>> Function() pickFiles;

  /// Asks for a folder and gives its audio files, as the Queue's Add
  /// folder does.
  final Future<List<String>> Function() pickFolder;

  /// Queues [paths] as the Queue does: they become the queue and play when
  /// it is empty, and are appended otherwise.
  Future<void> enqueue(List<String> paths) => guard(() async {
    final medias = [
      for (final p in paths) Media(p, extras: {'title': baseNameNoExt(p)}),
    ];
    if (player.state.playback.playlist.items.isEmpty) {
      await player.openAll(medias, play: true);
    } else {
      for (final m in medias) {
        await player.add(m);
      }
    }
  });

  Future<void> playDemo() => guard(() => player.open(demoStream, play: true));
}

/// The welcome asked for again (Settings › Getting started): Now Playing
/// shows it over the player until a choice, Escape or "Back to the
/// player".
abstract final class WelcomeRequest {
  static final shown = ValueNotifier<bool>(false);
}

/// Asks for the welcome again (Settings › Getting started): on a phone the
/// Library tab shows it, elsewhere Now Playing.
Future<void> showOnboarding(BuildContext context) async {
  WelcomeRequest.shown.value = true;
  final target = context.layout.isCompact ? Section.stream : Section.nowPlaying;
  final shell = StatefulNavigationShell.maybeOf(context);
  if (shell != null) {
    shell.goBranch(target.index);
  } else {
    GoRouter.maybeOf(context)?.go(target.path);
  }
}

/// On the first launch of a phone, opens the Library, where the first
/// run is; elsewhere Now Playing holds it, and nothing moves.
void welcomeOnFirstLaunch(BuildContext context, AppSettings settings) {
  if (settings.onboarded || !context.layout.isCompact) return;
  GoRouter.maybeOf(context)?.go(Section.stream.path);
}

/// The phone's Library while the first run lasts ([firstRun]), or when
/// Settings asks for the welcome again: [PhoneWelcome] in place of
/// [child]. A server choice leaves it for the Library on that server; a
/// file, a folder or the demo ends the first run by queueing something.
class PhoneWelcomeGate extends StatefulWidget {
  const PhoneWelcomeGate({
    super.key,
    required this.firstRun,
    required this.actions,
    required this.child,
    this.onChosen,
  });

  /// A server was chosen: the first run is over, the welcome does not
  /// come back at the next launch (the old route's Skip did the same).
  final VoidCallback? onChosen;

  final bool firstRun;
  final OnboardingActions actions;
  final Widget child;

  @override
  State<PhoneWelcomeGate> createState() => _PhoneWelcomeGateState();
}

class _PhoneWelcomeGateState extends State<PhoneWelcomeGate> {
  /// Left for a server's sign in: the Library shows until the next launch.
  bool _left = false;

  OnboardingActions get _actions => widget.actions;

  void _done() => WelcomeRequest.shown.value = false;

  Future<void> _pick(Future<List<String>> Function() pick, String what) async {
    final List<String> paths;
    try {
      paths = await pick();
    } on PlatformException catch (e) {
      if (mounted) {
        showStudioSnack(
          context,
          'Could not open the $what picker: ${e.message ?? e.code}',
        );
      }
      return;
    }
    if (paths.isEmpty || !mounted) return;
    _done();
    await _actions.enqueue(paths);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WelcomeRequest.shown,
    builder: (context, asked, _) {
      final show =
          context.layout.isCompact && (asked || (widget.firstRun && !_left));
      if (!show) return widget.child;
      return PhoneWelcome(
        onOpenFiles: () => unawaited(_pick(_actions.pickFiles, 'file')),
        onOpenFolder: () => unawaited(_pick(_actions.pickFolder, 'folder')),
        onServer: (s) {
          setState(() => _left = true);
          _done();
          widget.onChosen?.call();
          GoRouter.maybeOf(context)?.go(s.location);
        },
        onDemo: () {
          _done();
          unawaited(_actions.playDemo());
        },
        onClose: asked && !widget.firstRun ? _done : null,
      );
    },
  );
}
