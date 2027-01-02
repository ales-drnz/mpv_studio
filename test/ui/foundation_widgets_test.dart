import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/layout/window_class.dart';
import 'package:mpv_studio/ui/palette.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/button_group.dart';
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

  group('ConnectedButtonGroup', () {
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
