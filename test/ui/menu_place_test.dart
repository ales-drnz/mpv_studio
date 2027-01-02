import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/layout/layout.dart';

/// A right click opens its menu with a corner at the pointer, wherever in
/// the window it lands; a button's menu lines up with the button.
void main() {
  const window = Size(1440, 900);
  final items = [
    for (var i = 0; i < 9; i++) StudioMenuItem(value: i, label: 'Action $i'),
  ];

  Future<void> pump(WidgetTester tester, Widget body, {Size? size}) async {
    tester.view
      ..physicalSize = size ?? window
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: LayoutScope(
          inputMode: InputMode.pointer,
          child: Scaffold(body: body),
        ),
      ),
    );
  }

  Rect menu(WidgetTester tester) => tester.getRect(
    find
        .ancestor(
          of: find.text('Action 0'),
          matching: find.byType(SingleChildScrollView),
        )
        .first,
  );

  Widget region() => StudioMenuRegion<int>(
    items: () => items,
    onSelected: (_) {},
    child: const SizedBox.expand(),
  );

  for (final x in [20.0, 700.0, 760.0, 1100.0, 1430.0]) {
    for (final y in [20.0, 450.0, 600.0, 750.0, 890.0]) {
      testWidgets('a right click at $x, $y', (tester) async {
        await pump(tester, region());
        await tester.tapAt(
          Offset(x, y),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        final m = menu(tester);
        final corner = [m.topLeft, m.topRight, m.bottomLeft, m.bottomRight]
            .map((c) => (c - Offset(x, y)).distance)
            .reduce((a, b) => a < b ? a : b);
        expect(corner, lessThan(12), reason: '$m');
        // To the right and down for as long as there is room.
        if (x + m.width <= window.width - 8) expect(m.left, x);
        if (y + m.height <= window.height - 8) expect(m.top, y);
        expect((Offset.zero & window).deflate(8).contains(m.topLeft), isTrue);
        expect(m.right, lessThanOrEqualTo(window.width - 8));
        expect(m.bottom, lessThanOrEqualTo(window.height - 8));
      });
    }
  }

  testWidgets('a button at the right edge: the two right edges meet', (
    tester,
  ) async {
    late BuildContext button;
    await pump(
      tester,
      Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Builder(
            builder: (context) {
              button = context;
              return const SizedBox(width: 40, height: 40);
            },
          ),
        ),
      ),
    );
    showStudioMenu<int>(button, items: items);
    await tester.pumpAndSettle();
    expect(menu(tester).topRight, const Offset(1440 - 16, 56));
  });

  testWidgets('a button at the foot: its menu ends above it', (tester) async {
    const button = Rect.fromLTWH(1300, 840, 80, 40);
    late BuildContext context;
    await pump(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox.expand();
        },
      ),
    );
    showStudioMenu<int>(context, position: button, items: items);
    await tester.pumpAndSettle();
    expect(menu(tester).bottomRight, button.topRight);
  });

  testWidgets('taller than the window, it fills it and scrolls', (
    tester,
  ) async {
    await pump(tester, region(), size: const Size(500, 200));
    await tester.tapAt(const Offset(100, 100), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    final m = menu(tester);
    expect(m.top, 8);
    expect(m.bottom, 192);
  });
}
