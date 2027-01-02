import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/desktop_shell.dart';
import 'package:mpv_studio/shell/mobile_shell.dart';
import 'package:mpv_studio/shell/sections.dart';
import 'package:mpv_studio/ui/app_theme.dart';

import 'support/find_tooltip.dart';

/// Hosts a shell the way AppShell does, keeping the selected section.
class _Host extends StatefulWidget {
  final bool desktop;
  final Section initial;
  const _Host({required this.desktop, this.initial = Section.nowPlaying});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late Section section = widget.initial;

  @override
  Widget build(BuildContext context) {
    void select(Section s) => setState(() => section = s);
    final body = Center(child: Text('page ${section.name}'));
    final mini = section == Section.nowPlaying
        ? null
        : const SizedBox(key: ValueKey('mini'), height: 56);
    return Scaffold(
      body: widget.desktop
          ? DesktopShell(
              section: section,
              onSelect: select,
              body: body,
              miniPlayer: mini,
            )
          : MobileShell(
              section: section,
              onSelect: select,
              body: body,
              miniPlayer: mini,
              onClose: () => select(Section.stream),
            ),
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget host, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: host));
  await tester.pumpAndSettle();
}

void main() {
  test('three phone tabs and More; Now Playing opens from the mini-player', () {
    expect(Section.phoneTabs, [Section.stream, Section.queue, Section.effects]);
    expect(Section.phoneMore, [
      Section.engine,
      Section.settings,
      Section.console,
    ]);
  });

  group('mobile', () {
    const phone = Size(390, 844);
    const onQueue = _Host(desktop: false, initial: Section.queue);

    testWidgets('the tab bar has Library, Queue, Effects and More', (
      tester,
    ) async {
      await _pump(tester, onQueue, phone);
      for (final label in ['Library', 'Queue', 'Effects', 'More']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Now Playing'), findsNothing);
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Engine'), findsNothing);
    });

    testWidgets('Now Playing is full screen and its arrow closes it', (
      tester,
    ) async {
      await _pump(tester, const _Host(desktop: false), phone);
      expect(find.text('page nowPlaying'), findsOneWidget);
      expect(find.text('More'), findsNothing, reason: 'no tab bar');
      expect(find.byKey(const ValueKey('mini')), findsNothing);
      // The shell hands its close to the page, which draws the arrow.
      CloseNowPlaying.of(tester.element(find.text('page nowPlaying')))!();
      await tester.pumpAndSettle();
      expect(find.text('page stream'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('More opens Engine, Settings and Console, in place', (
      tester,
    ) async {
      await _pump(tester, onQueue, phone);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing, reason: 'not a sheet');
      // A destination: the tab bar stays, no arrow.
      expect(findTooltip('Back'), findsNothing);
      expect(find.widgetWithText(PhoneTab, 'Queue'), findsOneWidget);
      expect(find.text('Engine'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Console'), findsOneWidget);

      await tester.tap(find.text('Engine'));
      await tester.pumpAndSettle();
      expect(find.text('page engine'), findsOneWidget);
      expect(find.text('Engine'), findsNothing, reason: 'page closed');
      // The More tab is the active one.
      expect(
        tester.widget<PhoneTab>(find.widgetWithText(PhoneTab, 'More')).active,
        isTrue,
      );

      // Back on More closes it and stays where it was.
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('page engine'), findsOneWidget);
    });

    testWidgets('a tab switches section', (tester) async {
      await _pump(tester, onQueue, phone);
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('page stream'), findsOneWidget);
    });

    testWidgets('the mini-player sits above the tab bar', (tester) async {
      await _pump(tester, onQueue, phone);
      await tester.tap(find.text('Effects'));
      await tester.pumpAndSettle();
      final mini = tester.getRect(find.byKey(const ValueKey('mini')));
      final tab = tester.getRect(find.text('Effects'));
      expect(mini.bottom, lessThanOrEqualTo(tab.top));
      expect(mini.bottom, greaterThan(phone.height - 120));
    });

    testWidgets('a tab\'s tooltip says only what its label does not', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, onQueue, phone);
      expect(findTooltip('More sections'), findsOneWidget);
      // Its label is under the pill: no tooltip repeats it.
      expect(findTooltip('Effects'), findsNothing);
      expect(
        tester.getSemantics(find.text('Queue')),
        matchesSemantics(
          label: 'Queue',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });
  });

  group('desktop', () {
    const desktop = Size(1280, 800);

    testWidgets('the sidebar lists every section, Engine included', (
      tester,
    ) async {
      await _pump(tester, const _Host(desktop: true), desktop);
      for (final s in Section.values) {
        expect(find.text(s.title), findsOneWidget, reason: s.title);
      }
      await tester.tap(find.text('Engine'));
      await tester.pumpAndSettle();
      expect(find.text('page engine'), findsOneWidget);
    });

    testWidgets('the mini-player runs along the whole window off Playback', (
      tester,
    ) async {
      await _pump(tester, const _Host(desktop: true), desktop);
      expect(find.byKey(const ValueKey('mini')), findsNothing);

      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();
      final mini = tester.getRect(find.byKey(const ValueKey('mini')));
      // Under the sidebar and the stage, edge to edge, as the board has
      // the transport bar.
      expect(mini.bottom, desktop.height);
      expect(mini.left, 0);
      expect(mini.right, desktop.width);
      expect(
        mini.top,
        greaterThanOrEqualTo(
          tester.getRect(find.text('Settings').first).bottom,
        ),
      );
    });
  });
}
