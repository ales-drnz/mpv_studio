import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mpv_studio/features/onboarding/onboarding.dart';
import 'package:mpv_studio/features/onboarding/welcome_stage.dart';
import 'package:mpv_studio/shell/router.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/studio/app_settings.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/ui/theme.dart';

import '../settings/studio_fakes.dart';
import '../support/layout_harness.dart';

class WelcomeApp {
  WelcomeApp(this.router, this.settings, this.player);
  final GoRouter router;
  final AppSettings settings;
  final StudioFakePlayer player;
}

const _title = 'Start with\nsome music.';

/// The router with placeholder pages, the Library behind the phone's
/// welcome gate as the app has it, at [size], launched as the app
/// launches.
Future<WelcomeApp> pumpWelcome(
  WidgetTester tester, {
  String size = '360x780',
  Palette palette = Palette.dark,
  Map<String, Object?>? stored,
  List<String> picked = const [],
  Future<List<String>> Function()? pick,
}) async {
  final [w, h] = [for (final n in size.split('x')) double.parse(n)];
  final s = StudioSize(size, w, h);
  final input = inputFor(s);
  setStudioView(tester, s.size);
  usePalette(palette);
  final settings = await loadSettings(stored);
  final player = StudioFakePlayer();
  final actions = OnboardingActions(
    player: player,
    guard: <T>(call) async => call(),
    pickFiles: pick ?? () async => picked,
  );
  final router = createAppRouter(
    shell: (navigationShell) => navigationShell,
    page: (section) => Scaffold(
      body: section == Section.stream
          ? ListenableBuilder(
              listenable: settings.changes,
              builder: (context, _) => PhoneWelcomeGate(
                firstRun: !settings.onboarded,
                actions: actions,
                onChosen: () => settings.recordOnboarded(true),
                child: const Text('page stream'),
              ),
            )
          : Text('page ${section.name}'),
    ),
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.of(palette, input: input),
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      builder: (context, child) => LayoutScope(inputMode: input, child: child!),
    ),
  );
  welcomeOnFirstLaunch(
    router.routerDelegate.navigatorKey.currentContext!,
    settings,
  );
  await tester.pumpAndSettle();
  return WelcomeApp(router, settings, player);
}

String _at(WelcomeApp app) =>
    app.router.routerDelegate.currentConfiguration.uri.toString();

void main() {
  setUpAll(loadStudioFonts);
  tearDown(() => WelcomeRequest.shown.value = false);

  testWidgets('a phone opens on the Library, the welcome in it', (
    tester,
  ) async {
    final app = await pumpWelcome(tester);
    expect(_at(app), Section.stream.path);
    expect(find.text(_title), findsOneWidget);
    expect(find.byType(PhoneWelcome), findsOneWidget);
    // In place, in the Library's page: no route over the shell.
    expect(
      find.descendant(
        of: find.byType(Scaffold),
        matching: find.byType(PhoneWelcome),
      ),
      findsOneWidget,
    );
    // No way out but a choice on the first run.
    expect(find.text('Back to the library'), findsNothing);
    expect(app.settings.onboarded, isFalse);
  });

  testWidgets('once something was queued it shows no more', (tester) async {
    final app = await pumpWelcome(tester, stored: {'onboarded': true});
    expect(_at(app), Section.nowPlaying.path);
    app.router.go(Section.stream.path);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('page stream'), findsOneWidget);
  });

  testWidgets('it ends when the first run does', (tester) async {
    final app = await pumpWelcome(tester);
    app.settings.recordOnboarded(true);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('page stream'), findsOneWidget);
    // The settings write after a pause.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('open files queues them and plays', (tester) async {
    final app = await pumpWelcome(tester, picked: ['/m/a.flac', '/m/b.mp3']);
    await tester.tap(find.text('Open audio files'));
    await tester.pumpAndSettle();
    expect(app.player.calls.single, startsWith('openAll'));
  });

  testWidgets('a picker that fails says so', (tester) async {
    await pumpWelcome(
      tester,
      pick: () async =>
          throw PlatformException(code: 'busy', message: 'Picker busy'),
    );
    await tester.tap(find.text('Open audio files'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not open the file picker: Picker busy'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('the demo plays at once', (tester) async {
    final app = await pumpWelcome(tester);
    await tester.tap(find.text('Try a demo stream'));
    await tester.pumpAndSettle();
    expect(
      app.player.calls.single,
      startsWith('open Media(uri: ${demoStream.uri}'),
    );
  });

  testWidgets('a server from the menu opens the Library on it', (tester) async {
    final app = await pumpWelcome(tester);
    await tester.tap(find.text('Connect a server'));
    await tester.pumpAndSettle();
    // An anchored menu, not a sheet.
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.text('Plex'));
    await tester.pumpAndSettle();
    expect(_at(app), '/stream?tab=plex');
    // The sign in shows.
    expect(find.text(_title), findsNothing);
    expect(find.text('page stream'), findsOneWidget);
    // A choice ends the first run: the welcome does not come back.
    expect(app.settings.onboarded, isTrue);
    app.router.go(Section.nowPlaying.path);
    await tester.pumpAndSettle();
    app.router.go(Section.stream.path);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    // The settings write after a pause.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Getting started on a phone shows it in the Library, '
      'with a way back', (tester) async {
    final app = await pumpWelcome(tester, stored: {'onboarded': true});
    app.router.go(Section.settings.path);
    await tester.pumpAndSettle();
    unawaited(showOnboarding(tester.element(find.text('page settings'))));
    await tester.pumpAndSettle();
    expect(_at(app), Section.stream.path);
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text('Back to the library'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(WelcomeRequest.shown.value, isFalse);
  });

  testWidgets('on a desktop the first launch moves nowhere', (tester) async {
    final app = await pumpWelcome(tester, size: '1440x900');
    expect(find.text(_title), findsNothing);
    expect(find.text('page nowPlaying'), findsOneWidget);
    expect(app.settings.onboarded, isFalse);
  });

  for (final size in ['1440x900', '800x1280']) {
    testWidgets('Getting started at $size asks Now Playing for it', (
      tester,
    ) async {
      final app = await pumpWelcome(tester, size: size);
      app.router.go(Section.settings.path);
      await tester.pumpAndSettle();
      unawaited(showOnboarding(tester.element(find.text('page settings'))));
      await tester.pumpAndSettle();
      expect(WelcomeRequest.shown.value, isTrue);
      expect(find.text('page nowPlaying'), findsOneWidget);
      // No route of its own: Now Playing draws it.
      expect(find.text(_title), findsNothing);
    });
  }

  for (final size in ['320x568', '360x640', '412x915']) {
    testWidgets('no overflow at $size', (tester) async {
      await pumpWelcome(tester, size: size);
      expect(find.text(_title), findsOneWidget);
      expectNoOverflow(tester, reason: size);
    });
  }

  testWidgets('no overflow at text scale 1.3 on 360x780', (tester) async {
    await pumpWelcome(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expectNoOverflow(tester);
  });

  for (final (size, palette) in [
    ('360x780', Palette.dark),
    ('412x915', Palette.light),
  ]) {
    final theme = palette.isDark ? 'dark' : 'light';
    testWidgets('golden $theme $size', (tester) async {
      await pumpWelcome(tester, size: size, palette: palette);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone_welcome_${theme}_$size.png'),
      );
    }, skip: skipGoldens);
  }
}
