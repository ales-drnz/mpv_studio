import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/layout/window_class.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/studio_popover.dart';

import '../support/layout_harness.dart';

/// Regressions found by the adversarial review of the 0.5 foundation.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    InputMode input = InputMode.pointer,
  }) => pumpStudio(
    tester,
    Scaffold(body: Center(child: child)),
    input: input,
  );

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('a command on Space leaves Space to a focused text field', (
    tester,
  ) async {
    var plays = 0;
    final registry = CommandRegistry()
      ..register(
        StudioCommand(
          id: 'play',
          label: 'Play or pause',
          shortcut: const SingleActivator(LogicalKeyboardKey.space),
          run: () => plays++,
        ),
      );
    final text = TextEditingController();
    await pump(
      tester,
      CommandShortcuts(
        registry: registry,
        child: SizedBox(width: 200, child: TextField(controller: text)),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(plays, 0);
  });

  testWidgets('of two commands on one key, the enabled one runs', (
    tester,
  ) async {
    var second = 0;
    const key = SingleActivator(LogicalKeyboardKey.keyN, control: true);
    final registry = CommandRegistry()
      ..register(
        StudioCommand(
          id: 'a',
          label: 'A',
          shortcut: key,
          run: () {},
          isEnabled: () => false,
        ),
      )
      ..register(
        StudioCommand(id: 'b', label: 'B', shortcut: key, run: () => second++),
      );
    await pump(
      tester,
      CommandShortcuts(
        registry: registry,
        child: const Focus(autofocus: true, child: Text('App')),
      ),
    );
    await ctrl(tester, LogicalKeyboardKey.keyN);
    expect(second, 1);
  });

  testWidgets('a command stands aside while a page takes its key', (
    tester,
  ) async {
    var toggles = 0;
    var console = true;
    const key = SingleActivator(LogicalKeyboardKey.keyL, control: true);
    final registry = CommandRegistry()
      ..register(
        StudioCommand(
          id: 'loudness',
          label: 'Toggle loudness normalization',
          shortcut: key,
          keyTaken: () => console,
          run: () => toggles++,
        ),
      );
    await pump(
      tester,
      CommandShortcuts(
        registry: registry,
        // The focus outside the page's own bindings (the sidebar).
        child: const Focus(autofocus: true, child: Text('Sidebar')),
      ),
    );
    // On the Console: Ctrl+L is not the loudness's.
    await ctrl(tester, LogicalKeyboardKey.keyL);
    expect(toggles, 0);
    // The palette still runs it.
    expect(registry.invoke('loudness'), isTrue);
    expect(toggles, 1);
    console = false;
    await ctrl(tester, LogicalKeyboardKey.keyL);
    expect(toggles, 2);
  });

  testWidgets('reopened while closing, the popover still takes the focus', (
    tester,
  ) async {
    final c = StudioPopoverController();
    await pump(
      tester,
      StudioPopover(
        controller: c,
        builder: (_) => TextButton(onPressed: () {}, child: const Text('In')),
        child: TextButton(onPressed: c.toggle, child: const Text('Open')),
      ),
    );
    // The keyboard user's trigger has focus as it opens the panel.
    Focus.of(tester.element(find.text('Open'))).requestFocus();
    await tester.pump();
    c.open();
    await tester.pumpAndSettle();
    c.close();
    await tester.pump(const Duration(milliseconds: 16));
    c.open();
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('In'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Open'))).hasFocus,
      isTrue,
      reason: 'focus goes back to the trigger',
    );
  });

  testWidgets('a popover closes when its trigger scrolls away', (tester) async {
    final c = StudioPopoverController();
    final scroll = ScrollController();
    await pump(
      tester,
      SizedBox(
        height: 400,
        child: ListView(
          controller: scroll,
          children: [
            StudioPopover(
              controller: c,
              builder: (_) => const Text('Panel'),
              child: TextButton(onPressed: c.toggle, child: const Text('Open')),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    scroll.jumpTo(200);
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
  });

  testWidgets('a read-only text keeps the app undo', (tester) async {
    var value = 1;
    final stack = UndoStack()
      ..push(UndoEntry(label: 'x', undo: () => value = 0, redo: () {}));
    await pump(
      tester,
      UndoShortcuts(
        stack: stack,
        child: const SelectableText('Log line', autofocus: true),
      ),
    );
    await tester.pump();
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(value, 0);
  });

  test('an undo that throws keeps its entry', () {
    final stack = UndoStack()
      ..push(
        UndoEntry(label: 'x', undo: () => throw StateError('no'), redo: () {}),
      );
    expect(stack.undo, throwsStateError);
    expect(stack.canUndo, isTrue);
    expect(stack.canRedo, isFalse);
  });

  test('a query of several words matches them in any order', () {
    final r = CommandRegistry()
      ..register(StudioCommand(id: 'p', label: 'Play or pause', run: () {}))
      ..register(StudioCommand(id: 'c', label: 'Clear the queue', run: () {}));
    expect(r.search('pause play').map((c) => c.id), ['p']);
    expect(r.search('queue clear').map((c) => c.id), ['c']);
  });
}
