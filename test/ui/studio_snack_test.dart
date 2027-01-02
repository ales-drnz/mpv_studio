import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/ui/widgets/studio_snack.dart';

import '../support/layout_harness.dart';

void main() {
  testWidgets('a toast floats in the theme colours with its action', (
    tester,
  ) async {
    var undone = 0;
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
      palette: Palette.light,
    );
    showStudioSnack(
      host,
      'Removed',
      actionLabel: 'Undo',
      onAction: () => undone++,
    );
    await tester.pumpAndSettle();
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.behavior, SnackBarBehavior.floating);
    // A tonal capsule, not a strip: as wide as what it says, centred.
    expect(bar.backgroundColor, Palette.light.tonal);
    expect(bar.shape, isA<StadiumBorder>());
    final box = tester.getRect(find.byType(ToastCapsule));
    final screen = tester.getSize(find.byType(Scaffold));
    expect(box.width, lessThan(screen.width / 2));
    expect(box.center.dx, moreOrLessEquals(screen.width / 2, epsilon: 1));
    // Something done with an Undo shows the done tone's check.
    expect(
      find.descendant(
        of: find.byType(ToastCapsule),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Undo'));
    expect(undone, 1);
    await tester.pumpAndSettle();
    // The action closes the toast.
    expect(find.byType(ToastCapsule), findsNothing);
  });

  testWidgets('the close button dismisses a toast before its time', (
    tester,
  ) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(host, 'Copied', tone: ToastTone.info);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('Copied'), findsNothing);
  });

  testWidgets('a new toast replaces the one on screen', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(host, 'First');
    await tester.pumpAndSettle();
    showStudioSnack(host, 'Second');
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a toast with an action still times out', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(
      host,
      'Playback failed',
      duration: const Duration(seconds: 6),
      actionLabel: 'Show log',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Playback failed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Playback failed'), findsNothing);
  });

  testWidgets('a plain toast waits for one with an undo', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(host, 'Removed', actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    showStudioSnack(host, 'End of queue');
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('End of queue'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('End of queue'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('with a screen reader a toast with an action stays', (
    tester,
  ) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      MediaQuery(
        data: const MediaQueryData(accessibleNavigation: true),
        child: ScaffoldMessenger(
          child: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    showStudioSnack(host, 'Removed', actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('an error with Show log waits for an Undo too', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(
      host,
      'Queue replaced',
      actionLabel: 'Undo',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    showStudioSnack(
      host,
      'Could not play "Gone"',
      actionLabel: 'Show log',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Could not play "Gone"'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('behind an Undo only the latest plain toast waits', (
    tester,
  ) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showStudioSnack(host, 'Removed', actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    for (final speed in ['1.1', '1.2', '1.3']) {
      showStudioSnack(host, 'Speed $speed');
    }
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Speed 1.3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Speed'), findsNothing);
  });

  testWidgets('with a screen reader an error still times out', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      MediaQuery(
        data: const MediaQueryData(accessibleNavigation: true),
        child: ScaffoldMessenger(
          child: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    showStudioSnack(
      host,
      'Could not play',
      duration: const Duration(seconds: 6),
      actionLabel: 'Show log',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Could not play'), findsNothing);
  });

  testWidgets('of many toasts at once only the last is seen', (tester) async {
    late BuildContext host;
    await pumpStudio(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      showStudioSnack(host, 'Failed $i');
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Failed 19'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(find.byType(ToastCapsule), findsNothing);
  });
}
