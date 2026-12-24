import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shell/sections.dart';
import '../../studio/player_scope.dart';
import '../../ui/layout/layout.dart';
import '../../ui/widgets/studio_snack.dart';
import '../onboarding/onboarding.dart';
import 'favorites_controller.dart';
import 'lab/lab_board.dart';
import 'lab/lab_parts.dart' show LabRecent;
import 'library/library_board.dart';
import 'media_server.dart';
import 'samba/samba_tab.dart'
    if (dart.library.js_interop) 'samba/samba_tab_web.dart';
import 'signed_url_resolver.dart';
import 'stream_actions.dart';

/// What a route can open in the Library (`/stream?tab=plex`): a source to
/// browse, or one of the Lab's tools.
enum StreamTab {
  lab,
  chapters,
  resolver,
  pcm,
  jellyfin,
  plex,
  samba;

  /// The source of the Library that has it.
  LibrarySource get source => switch (this) {
    jellyfin => LibrarySource.jellyfin,
    plex => LibrarySource.plex,
    samba => LibrarySource.samba,
    lab || chapters || resolver || pcm => LibrarySource.lab,
  };

  /// The tab called [name] (`lab`, `plex`...), or null for anything else.
  static StreamTab? byName(String? name) => values.asNameMap()[name];
}

/// The Library: the servers, the share, and the Lab, which plays any
/// address, the reference streams and the engine's stream tools.
///
/// Reads the player, the servers and the favourites from the app's
/// [PlayerScope]; [StreamView] is the page itself.
class StreamPage extends StatelessWidget {
  const StreamPage({super.key, this.initialTab, this.tabRequest});

  /// What the route asks for (`/stream?tab=jellyfin`); what was open last
  /// when null.
  final StreamTab? initialTab;

  /// The navigation that asked for [initialTab] (see [StreamView.tabRequest]).
  final Object? tabRequest;

  @override
  Widget build(BuildContext context) {
    final issues = PlayerScope.issuesOf(context);
    final settings = PlayerScope.settingsOf(context);
    // A phone's first run is in its Library.
    return ListenableBuilder(
      listenable: settings.changes,
      builder: (context, child) => PhoneWelcomeGate(
        firstRun: !settings.onboarded,
        actions: OnboardingActions.of(context),
        onChosen: () => settings.recordOnboarded(true),
        child: child!,
      ),
      child: StreamView(
        actions: StreamActions(
          player: PlayerScope.of(context),
          guard: issues.guard,
          notify: (message) => issues.notify(message, isError: true),
          toast: studioToastFor(context),
        ),
        // The servers live at app scope, so their sessions and the playback
        // reporting outlive this page.
        jellyfin: PlayerScope.serverOf(context, ServerKind.jellyfin),
        plex: PlayerScope.serverOf(context, ServerKind.plex),
        favorites: PlayerScope.favoritesOf(context),
        resolver: SignedUrlResolver.shared,
        hasGlobalUserAgent: () => settings.userAgent.isNotEmpty,
        initialTab: initialTab,
        tabRequest: initialTab == null ? null : tabRequest,
      ),
    );
  }
}

/// The Library on explicit services.
class StreamView extends StatelessWidget {
  const StreamView({
    super.key,
    required this.actions,
    required this.jellyfin,
    required this.plex,
    required this.favorites,
    required this.resolver,
    this.hasGlobalUserAgent = _noGlobalUserAgent,
    this.initialTab,
    this.tabRequest,
    this.samba,
    this.labRecent,
  });

  final StreamActions actions;
  final MediaServer jellyfin;
  final MediaServer plex;
  final FavoritesController favorites;
  final SignedUrlResolver resolver;

  /// Whether Settings, Network sets a user agent for every stream (the HTTP
  /// options say so in their hint).
  final bool Function() hasGlobalUserAgent;

  static bool _noGlobalUserAgent() => false;

  /// What to open; what was open last when null.
  final StreamTab? initialTab;

  /// The navigation that asked for [initialTab]. The page stays alive, so
  /// a new request (a different object, even for the same tab) moves it
  /// to [initialTab]; a rebuild with the same request, or none, leaves
  /// what the user picked alone.
  final Object? tabRequest;

  /// The share's page; the real one when null (tests pass one on a fake
  /// share).
  final Widget? samba;

  /// The URLs the Lab opened; the app's when null (a test passes its own).
  final LabRecent? labRecent;

  @override
  Widget build(BuildContext context) {
    final asked = initialTab;
    final tool = asked?.source == LibrarySource.lab ? asked : null;
    return LibraryBoard(
      stacked: !(TransportPresence.of(context) && context.layout.isPointer),
      jellyfin: jellyfin,
      plex: plex,
      actions: actions,
      favorites: favorites,
      samba: samba ?? SambaTab(actions: actions),
      sambaPlace: samba == null ? savedSambaPlace : null,
      lab: ({required stacked, urlRequest}) => LabBoard(
        stacked: stacked,
        urlRequest: urlRequest,
        actions: actions,
        resolver: resolver,
        hasGlobalUserAgent: hasGlobalUserAgent,
        initialTab: tool ?? StreamTab.lab,
        tabRequest: tool == null ? null : tabRequest,
        recent: labRecent,
      ),
      hasGlobalUserAgent: hasGlobalUserAgent,
      onManage: (_) => GoRouter.maybeOf(context)?.go(Section.settings.path),
      requested: asked?.source,
      request: tabRequest,
    );
  }
}
