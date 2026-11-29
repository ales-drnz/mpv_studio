import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/layout/window_class.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/button_group.dart';
import 'package:mpv_studio/ui/widgets/inline_edit.dart';
import 'package:mpv_studio/ui/widgets/studio_popover.dart';

import '../support/layout_harness.dart';

/// The non-modal primitives of the 0.5 foundation, driven as a user
/// would: pointer, wheel and keys.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    InputMode input = InputMode.pointer,
    Palette palette = Palette.dark,
  }) => pumpStudio(
    tester,
    Scaffold(body: Center(child: child)),
    input: input,
    palette: palette,
  );

  group('StudioPopover', () {
    Widget popover(StudioPopoverController c) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StudioPopover(
          controller: c,
          semanticLabel: 'Speed and pitch',
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Panel'),
              TextButton(onPressed: () {}, child: const Text('Inside')),
            ],
          ),
          child: TextButton(onPressed: c.toggle, child: const Text('1.00x')),
        ),
        const SizedBox(height: 300),
        TextButton(onPressed: () {}, child: const Text('Elsewhere')),
      ],
    );

    testWidgets('opens below its trigger, takes focus, closes on Escape', (
      tester,
    ) async {
      final c = StudioPopoverController();
      await pump(tester, popover(c));
      await tester.tap(find.text('1.00x'));
      await tester.pumpAndSettle();
      expect(find.text('Panel'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Panel')).dy,
        greaterThan(tester.getBottomLeft(find.text('1.00x')).dy),
      );
      expect(
        Focus.of(tester.element(find.text('Inside'))).hasFocus,
        isTrue,
        reason: 'focus moves to the first control inside',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Panel'), findsNothing);
      expect(c.isOpen, isFalse);
    });

    testWidgets('a tap outside closes it, a tap on the trigger toggles it', (
      tester,
    ) async {
      final c = StudioPopoverController();
      await pump(tester, popover(c));
      await tester.tap(find.text('1.00x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inside'));
      await tester.pumpAndSettle();
      expect(c.isOpen, isTrue, reason: 'a tap inside keeps it open');
      await tester.tap(find.text('Elsewhere'));
      await tester.pumpAndSettle();
      expect(c.isOpen, isFalse);
      expect(find.text('Panel'), findsNothing);

      await tester.tap(find.text('1.00x'));
      await tester.pumpAndSettle();
      expect(c.isOpen, isTrue);
      await tester.tap(find.text('1.00x'));
      await tester.pumpAndSettle();
      expect(c.isOpen, isFalse, reason: 'the trigger is not "outside"');
    });
  });

  group('ConnectedButtonGroup and SplitButton', () {
    testWidgets('segments say which one is selected and run their action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var picked = '';
      await pump(
        tester,
        ConnectedButtonGroup(
          items: [
            ButtonGroupItem(
              label: 'Grid',
              selected: true,
              onPressed: () => picked = 'grid',
            ),
            ButtonGroupItem(
              icon: Icons.table_rows_rounded,
              tooltip: 'Table',
              onPressed: () => picked = 'table',
            ),
          ],
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Grid')),
        isSemantics(
          isButton: true,
          isSelected: true,
          hasTapAction: true,
          isEnabled: true,
          hasEnabledState: true,
          hasSelectedState: true,
        ),
      );
      await tester.tap(find.byIcon(Icons.table_rows_rounded));
      expect(picked, 'table');
      expect(tester.getSize(find.byType(ConnectedButtonGroup)).height, 40);
      handle.dispose();
    });

    testWidgets('a split button runs its action and opens its variants', (
      tester,
    ) async {
      var saved = 0;
      var menus = 0;
      await pump(
        tester,
        SplitButton(
          label: 'Save',
          icon: Icons.save_rounded,
          onPressed: () => saved++,
          onMenu: () => menus++,
          menuTooltip: 'More ways to save',
        ),
      );
      await tester.tap(find.text('Save'));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      expect((saved, menus), (1, 1));
    });

    testWidgets('on touch every segment is a full tap target', (tester) async {
      await pump(
        tester,
        ConnectedButtonGroup(
          items: [
            ButtonGroupItem(
              icon: Icons.shuffle_rounded,
              tooltip: 'Shuffle',
              onPressed: () {},
            ),
          ],
        ),
        input: InputMode.touch,
      );
      expect(tester.getSize(find.byType(ConnectedButtonGroup)).height, 48);
    });
  });

  group('InlineEditableText', () {
    testWidgets('a double click edits, Enter commits, Escape cancels', (
      tester,
    ) async {
      final names = <String>[];
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => InlineEditableText(
            value: names.isEmpty ? 'Night listening' : names.last,
            semanticLabel: 'Chain name',
            validator: (t) => t.isEmpty ? 'A chain needs a name' : null,
            onSubmitted: (t) => setState(() => names.add(t)),
          ),
        ),
      );
      await tester.tap(find.text('Night listening'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('Night listening'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('A chain needs a name'), findsOneWidget);
      expect(names, isEmpty);

      await tester.enterText(find.byType(TextField), 'Late night ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(names, ['Late night']);
      expect(find.byType(TextField), findsNothing);

      // Enter on the focused text starts again; Escape restores.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Scrap');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(names, ['Late night']);
      expect(find.text('Late night'), findsOneWidget);
    });
  });

  group('EditableValue', () {
    Future<List<double>> host(
      WidgetTester tester,
      List<double> ends, {
      double start = 0,
    }) async {
      final values = <double>[start];
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => EditableValue(
            value: values.last,
            min: -24,
            max: 24,
            step: 0.5,
            fineStep: 0.1,
            defaultValue: 0,
            unit: 'dB',
            semanticLabel: 'Gain',
            onChanged: (v) => setState(() => values.add(v)),
            onChangeEnd: ends.add,
          ),
        ),
      );
      return values;
    }

    testWidgets('the wheel steps it and settles into one change end', (
      tester,
    ) async {
      final ends = <double>[];
      final values = await host(tester, ends);
      final at = tester.getCenter(find.byType(EditableValue));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(at));
      for (var i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
        await tester.pump();
      }
      expect(values.last, 1.5);
      expect(ends, isEmpty);
      await tester.pump(EditableValue.settle);
      expect(ends, [1.5]);
      expect(find.text('1.5 dB'), findsOneWidget);
    });

    testWidgets('arrows step, Shift steps finely, Delete resets', (
      tester,
    ) async {
      final ends = <double>[];
      final values = await host(tester, ends, start: 3);
      await tester.tap(find.byType(EditableValue));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(values.last, 3.5);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(values.last, closeTo(3.4, 1e-9));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(values.last, 0);
      expect(ends.last, 0, reason: 'a reset ends the change at once');
      await tester.pump(EditableValue.settle);
    });

    testWidgets('a double click types a value, clamped to the range', (
      tester,
    ) async {
      final ends = <double>[];
      final values = await host(tester, ends);
      await tester.tap(find.byType(EditableValue));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.byType(EditableValue));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '40 dB');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(values.last, 24);
      expect(ends, [24]);
    });

    testWidgets('Ctrl click sets the default', (tester) async {
      final ends = <double>[];
      final values = await host(tester, ends, start: 6);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.byType(EditableValue));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(values.last, 0);
    });
  });

  group('InlineConfirm', () {
    testWidgets('the first press arms, the second confirms', (tester) async {
      var resets = 0;
      await pump(
        tester,
        InlineConfirm(
          label: 'Reset all settings',
          armedLabel: 'Click again to reset',
          window: const Duration(seconds: 3),
          onConfirmed: () => resets++,
        ),
      );
      await tester.tap(find.text('Reset all settings'));
      await tester.pump();
      expect(find.text('Click again to reset · 3s'), findsOneWidget);
      await tester.tap(find.textContaining('Click again'));
      await tester.pumpAndSettle();
      expect(resets, 1);
      expect(find.text('Reset all settings'), findsOneWidget);
    });

    testWidgets('it disarms when the countdown runs out', (tester) async {
      var resets = 0;
      await pump(
        tester,
        InlineConfirm(
          label: 'Reset',
          armedLabel: 'Again',
          window: const Duration(seconds: 2),
          onConfirmed: () => resets++,
        ),
      );
      await tester.tap(find.text('Reset'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Again · 1s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Reset'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pump();
      expect(resets, 0, reason: 'the press after the timeout only arms');
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('an insertion slot opens on hover and inserts on tap', (
    tester,
  ) async {
    var inserted = 0;
    await pump(
      tester,
      SizedBox(
        width: 300,
        child: InsertionSlot(
          label: 'Insert a stage here',
          onInsert: () => inserted++,
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(InsertionSlot)).height,
      InsertionSlot.closedHeight,
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getCenter(find.byType(InsertionSlot)),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(InsertionSlot)).height,
      InsertionSlot.openHeight,
    );
    await tester.tap(find.byType(InsertionSlot));
    expect(inserted, 1);
    await mouse.removePointer();
  });

  group('UndoShortcuts and CommandShortcuts', () {
    testWidgets('Ctrl+Z undoes, but not while a text field has focus', (
      tester,
    ) async {
      var value = 1;
      final stack = UndoStack()
        ..push(
          UndoEntry(label: 'x', undo: () => value = 0, redo: () => value = 1),
        );
      final text = TextEditingController();
      await pump(
        tester,
        UndoShortcuts(
          stack: stack,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Focus(autofocus: true, child: Text('Rack')),
              SizedBox(width: 200, child: TextField(controller: text)),
            ],
          ),
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(value, 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(value, 1);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(value, 1, reason: 'the field keeps Ctrl+Z');
      expect(stack.canUndo, isTrue);
    });

    testWidgets('a registered command runs from its shortcut', (tester) async {
      var opened = 0;
      final registry = CommandRegistry();
      await pump(
        tester,
        CommandShortcuts(
          registry: registry,
          child: const Focus(autofocus: true, child: Text('App')),
        ),
      );
      final remove = registry.register(
        StudioCommand(
          id: 'palette.open',
          label: 'Search or run a command',
          shortcut: const SingleActivator(
            LogicalKeyboardKey.keyK,
            control: true,
          ),
          run: () => opened++,
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(opened, 1);
      remove();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(opened, 1);
    });
  });
}
