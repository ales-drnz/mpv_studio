import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/shell/desktop_shell.dart';
import 'package:mpv_studio/shell/mini_player.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/nav_parts.dart';
import 'package:mpv_studio/shell/phone_more.dart';
import 'package:mpv_studio/shell/rail_shell.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';

import '../support/fake_player.dart';
import '../support/layout_harness.dart';

void main() {
  group('navigation follows the window class', () {
    final expected = {
      '360x780': MobileShell,
      '412x915': MobileShell,
      '780x360': RailShell,
      '915x412': RailShell,
      '800x1280': RailShell,
      '1024x700': DesktopShell,
      '1440x900': DesktopShell,
      '1920x1080': DesktopShell,
      '2560x1080': DesktopShell,
    };
    for (final s in studioSizes) {
      testWidgets('$s uses ${expected[s.name]}', (tester) async {
        await pumpShell(tester, size: s.size, input: inputFor(s));
        expect(find.byType(expected[s.name]!), findsOneWidget);
        expect(find.byType(MiniPlayer), findsOneWidget);
        expectNoOverflow(tester, reason: s.name);
      });
    }

    for (final s in [...studioSizes, ...edgeSizes]) {
      for (final input in InputMode.values) {
        testWidgets('$s ${input.name} fits a rack and hour-long times', (
          tester,
        ) async {
          final player = FakePlayer(
            const PlayerState(
              playback: PlaybackState(
                playlist: Playlist([
                  Media(
                    'https://example.test/long.flac',
                    extras: {'title': 'Orchard Light', 'artist': 'Mira Okafor'},
                  ),
                ]),
                duration: Duration(hours: 1, minutes: 12, seconds: 40),
                position: Duration(hours: 1, minutes: 2, seconds: 3),
              ),
              settings: PlayerSettings(audioEffects: [BassEffect(gain: 5)]),
            ),
          );
          final rack = RackController(PlayerEffectsEngine(player));
          addTearDown(rack.dispose);
          await pumpShell(
            tester,
            size: s.size,
            input: input,
            player: player,
            rack: rack,
          );
          expect(find.byType(MiniPlayer), findsOneWidget);
          expectNoOverflow(tester, reason: '$s ${input.name}');
        });
      }
    }

    for (final (name, insets) in [('with', true), ('without', false)]) {
      testWidgets('a phone in landscape shows More whole, $name insets', (
        tester,
      ) async {
        const size = Size(780, 360);
        await pumpShell(
          tester,
          size: size,
          input: InputMode.touch,
          padding: insets ? phoneInsets(size) : EdgeInsets.zero,
        );
        final more = tester.getRect(find.byType(MoreDestination));
        final mini = tester.getRect(find.byType(MiniPlayer));
        expect(more.bottom, lessThanOrEqualTo(mini.top));
        expect(more.height, greaterThanOrEqualTo(48));
      });
    }

    for (final collapsed in [false, true]) {
      testWidgets('the ${collapsed ? 'collapsed' : 'open'} sidebar keeps its '
          'items whole beside a left inset', (tester) async {
        Future<double> itemWidth(EdgeInsets padding) async {
          await pumpShell(
            tester,
            size: const Size(1024, 700),
            input: InputMode.touch,
            padding: padding,
          );
          if (collapsed) {
            await tester.tap(find.byTooltip('Collapse the sidebar'));
            await tester.pumpAndSettle();
          }
          return tester.getSize(find.byType(SidebarItem).first).width;
        }

        final bare = await itemWidth(EdgeInsets.zero);
        final inset = await itemWidth(const EdgeInsets.only(left: 32));
        expect(inset, bare);
      });
    }

    testWidgets('a low window puts the mini-player in the rail', (
      tester,
    ) async {
      await pumpShell(tester, size: const Size(780, 360));
      final mini = tester.widget<MiniPlayer>(find.byType(MiniPlayer));
      expect(mini.variant, MiniPlayerVariant.rail);
    });

    testWidgets('resizing keeps the section and its state', (tester) async {
      await pumpShell(tester, size: const Size(1440, 900));
      await tester.enterText(find.byType(EditableText).first, 'kept');
      setStudioView(tester, const Size(360, 780));
      await tester.pumpAndSettle();
      expect(find.byType(MobileShell), findsOneWidget);
      expect(find.text('page queue'), findsOneWidget);
      expect(find.text('kept'), findsOneWidget);
    });
  });

  group('the shell consumes the safe area once', () {
    for (final name in ['412x915', '915x412', '1024x700']) {
      testWidgets('pages see no insets at $name', (tester) async {
        final size = studioSize(name).size;
        EdgeInsets? seen;
        await pumpShell(
          tester,
          size: size,
          input: InputMode.touch,
          padding: phoneInsets(size),
          page: (section) => Builder(
            builder: (context) {
              if (section == Section.queue) {
                seen = MediaQuery.paddingOf(context);
              }
              return const SizedBox.expand();
            },
          ),
        );
        expect(seen, EdgeInsets.zero);
      });
    }

    testWidgets('a page frame title sits right under the inset', (
      tester,
    ) async {
      await pumpShell(
        tester,
        size: const Size(412, 915),
        input: InputMode.touch,
        padding: phoneInsets(const Size(412, 915)),
      );
      final header = tester.getRect(find.byType(PageHeader));
      // The 24 status bar inset plus the header's own 8 top padding on a
      // phone.
      expect(header.top, 24 + Tokens.s8);
    });
  });

  group('text scaled to 1.3 does not overflow', () {
    for (final name in ['360x780', '780x360']) {
      for (final section in Section.values) {
        testWidgets('$name on ${section.name}', (tester) async {
          await pumpShell(
            tester,
            size: studioSize(name).size,
            section: section,
            input: InputMode.touch,
            textScale: 1.3,
            padding: phoneInsets(studioSize(name).size),
          );
          expectNoOverflow(tester);
        });
      }
    }

    testWidgets('the More page at 360x780', (tester) async {
      await pumpShell(
        tester,
        size: const Size(360, 780),
        input: InputMode.touch,
        textScale: 1.3,
      );
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(PhoneMore),
          matching: find.text('Console'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BottomSheet), findsNothing);
      expectNoOverflow(tester);
    });
  });

  group('Android back', () {
    Future<bool> back(WidgetTester tester) async {
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      return handled;
    }

    testWidgets('closes the More page, then leaves from the tab', (
      tester,
    ) async {
      await pumpShell(tester, size: const Size(360, 780));
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneMore), findsOneWidget);

      await back(tester);
      expect(find.byType(PhoneMore), findsNothing);
      expect(find.text('page queue'), findsOneWidget);

      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await back(tester);
      expect(find.text('page queue'), findsOneWidget);
      expect(calls.map((c) => c.method), contains('SystemNavigator.pop'));
    });

    testWidgets('pops a pushed detail before leaving the section', (
      tester,
    ) async {
      await pumpShell(tester, size: const Size(360, 780));
      Navigator.of(tester.element(find.text('page queue'))).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('detail')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('detail'), findsOneWidget);

      await back(tester);
      expect(find.text('detail'), findsNothing);
      expect(find.text('page queue'), findsOneWidget);
    });

    testWidgets('closes a TwoPane detail first', (tester) async {
      await pumpShell(tester, size: const Size(360, 780));
      final page = tester.element(find.text('page queue'));
      Navigator.of(
        page,
      ).push(MaterialPageRoute<void>(builder: (_) => const _TwoPaneHost()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('item'));
      await tester.pumpAndSettle();
      expect(find.text('the detail'), findsOneWidget);

      await back(tester);
      expect(find.text('the detail'), findsNothing);
      expect(find.text('item'), findsOneWidget);
    });

    testWidgets('tells predictive back the app handles it off Playback', (
      tester,
    ) async {
      final handles = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            handles.add(call.arguments as bool);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      // The app only reports to the platform while it is running.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpShell(
        tester,
        size: const Size(360, 780),
        section: Section.nowPlaying,
      );
      expect(handles.last, isTrue, reason: 'back closes Now Playing');

      await back(tester);
      expect(find.text('page stream'), findsOneWidget, reason: 'first tab');
      expect(handles.last, isFalse, reason: 'a tab lets the system exit');
    });

    testWidgets('closes Now Playing back to where it came from', (
      tester,
    ) async {
      final shell = await pumpShell(tester, size: const Size(360, 780));
      // The tab, not the page's own Effects tile.
      await tester.tap(find.widgetWithText(PhoneTab, 'Effects'));
      await tester.pumpAndSettle();
      shell.router.go(Section.nowPlaying.path);
      await tester.pumpAndSettle();
      expect(find.text('page nowPlaying'), findsOneWidget);
      await back(tester);
      expect(find.text('page effects'), findsOneWidget);
    });
  });

  group('theme', () {
    testWidgets('the shell switch changes the palette and keeps state', (
      tester,
    ) async {
      final shell = await pumpShell(tester, size: const Size(1440, 900));
      await tester.enterText(find.byType(EditableText).first, 'kept');
      expect(Palette.active, Palette.dark);
      final darkBg = Tokens.bg;

      Future<void> runTheme() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).last, 'theme');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();
      }

      // The theme switch is a command of the palette (Ctrl+K).
      await runTheme();
      expect(shell.theme.mode, ThemeMode.light);
      expect(Palette.active, Palette.light);
      expect(find.text('page queue'), findsOneWidget);
      expect(find.text('kept'), findsOneWidget);
      // The root Scaffold was rebuilt with the light background.
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, Palette.light.bg);
      expect(scaffold.backgroundColor, isNot(darkBg));

      await runTheme();
      expect(shell.theme.mode, ThemeMode.system);
    });

    testWidgets('system mode follows the platform brightness', (tester) async {
      final shell = await pumpShell(tester, size: const Size(1440, 900));
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      shell.theme.mode = ThemeMode.system;
      await tester.pumpAndSettle();
      expect(Palette.active, Palette.dark);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(Palette.active, Palette.light);
    });
  });

  testWidgets('F1 lists the keyboard shortcuts', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.text('Play or pause'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing, reason: 'a page, not a dialog');
    // A second F1 opens nothing more; Escape closes the page.
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.text('Play or pause'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Play or pause'), findsNothing);
  });

  testWidgets('the sidebar search opens the palette, which goes anywhere', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(1440, 900));
    await tester.tap(find.text('Search or run…'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Command palette'), findsOneWidget);
    expect(find.text('Go to Engine'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).last, 'engi');
    await tester.pumpAndSettle();
    expect(find.text('Go to Queue'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Command palette'), findsNothing);
    expect(find.text('page engine'), findsOneWidget);

    // Escape closes it without running anything.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Go to Engine'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Go to Engine'), findsNothing);
    expect(find.text('page engine'), findsOneWidget);
  });

  testWidgets('touch layouts leave the tools to Settings', (tester) async {
    await pumpShell(
      tester,
      size: const Size(1024, 700),
      input: InputMode.touch,
    );
    expect(find.text('Keyboard shortcuts'), findsNothing);
    expect(find.text('Theme: Dark'), findsNothing);
  });
}

class _TwoPaneHost extends StatefulWidget {
  const _TwoPaneHost();

  @override
  State<_TwoPaneHost> createState() => _TwoPaneHostState();
}

class _TwoPaneHostState extends State<_TwoPaneHost> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Material(
    child: TwoPane(
      list: Center(
        child: TextButton(
          onPressed: () => setState(() => _open = true),
          child: const Text('item'),
        ),
      ),
      detail: _open ? const Center(child: Text('the detail')) : null,
      onCloseDetail: () => setState(() => _open = false),
    ),
  );
}
