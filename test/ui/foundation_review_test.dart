import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/layout/window_class.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/inline_edit.dart';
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

  testWidgets('focus comes back to an EditableValue after typing', (
    tester,
  ) async {
    var value = 0.0;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => EditableValue(
          value: value,
          min: 0,
          max: 10,
          step: 1,
          onChanged: (v) => setState(() => value = v),
        ),
      ),
    );
    await tester.tap(find.byType(EditableValue));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(value, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(value, 4, reason: 'the value has the focus again');
  });

  testWidgets('steps snap toward their direction, and never stand still', (
    tester,
  ) async {
    final values = <double>[0.47];
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => EditableValue(
          value: values.last,
          min: 0,
          max: 1,
          step: 0.1,
          onChanged: (v) => setState(() => values.add(v)),
        ),
      ),
    );
    await tester.tap(find.byType(EditableValue));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(values.last, closeTo(0.4, 1e-9), reason: 'down goes down');
    await tester.pump(EditableValue.settle);
    values.add(0.3);
    await tester.pumpWidget(Container());
  });

  testWidgets('0.3 steps up to 0.4 at the first press', (tester) async {
    final values = <double>[0.3];
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => EditableValue(
          value: values.last,
          min: 0,
          max: 1,
          step: 0.1,
          onChanged: (v) => setState(() => values.add(v)),
        ),
      ),
    );
    await tester.tap(find.byType(EditableValue));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(values, hasLength(2));
    expect(values.last, closeTo(0.4, 1e-9));
    await tester.pump(EditableValue.settle);
  });

  testWidgets('a value torn down mid-gesture ends it after the frame', (
    tester,
  ) async {
    final stack = UndoStack();
    final show = ValueNotifier(true);
    await pump(
      tester,
      ListenableBuilder(
        listenable: stack,
        builder: (context, _) => ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (context, on, _) => on
              ? EditableValue(
                  value: 1,
                  min: 0,
                  max: 10,
                  step: 1,
                  onChanged: (_) {},
                  onChangeEnd: (v) => stack.push(
                    UndoEntry(label: '$v', undo: () {}, redo: () {}),
                  ),
                )
              : const SizedBox(),
        ),
      ),
    );
    await tester.tap(find.byType(EditableValue));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    show.value = false;
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(stack.canUndo, isTrue);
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

  testWidgets('Escape on a disarmed InlineConfirm closes its popover', (
    tester,
  ) async {
    final c = StudioPopoverController();
    await pump(
      tester,
      StudioPopover(
        controller: c,
        builder: (_) => InlineConfirm(
          label: 'Reset',
          armedLabel: 'Again',
          onConfirmed: () {},
        ),
        child: TextButton(onPressed: c.toggle, child: const Text('Open')),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Reset'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
  });

  testWidgets('the armed countdown is not announced every second', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      InlineConfirm(label: 'Reset', armedLabel: 'Again', onConfirmed: () {}),
    );
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(find.bySemanticsLabel('Again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    handle.dispose();
  });

  testWidgets('inline values and text are full tap targets on touch', (
    tester,
  ) async {
    await pump(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EditableValue(value: 1, min: 0, max: 2, step: 1, onChanged: (_) {}),
          InlineEditableText(value: 'Name', onSubmitted: (_) {}),
        ],
      ),
      input: InputMode.touch,
    );
    expect(tester.getSize(find.byType(EditableValue)).height, 48);
    expect(tester.getSize(find.byType(InlineEditableText)).height, 48);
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
