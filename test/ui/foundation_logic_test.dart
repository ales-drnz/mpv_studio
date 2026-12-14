import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';
import 'package:mpv_studio/ui/motion.dart';
import 'package:mpv_studio/ui/undo.dart';
import 'package:mpv_studio/ui/widgets/studio_popover.dart';

/// The pure parts of the 0.5 foundation: the undo history, the command
/// registry and its search, shortcut labels, springs, density and the
/// popover's placement.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UndoStack', () {
    test('undo and redo walk the history', () {
      var value = 0;
      final stack = UndoStack();
      void set(int v) {
        final old = value;
        value = v;
        stack.push(
          UndoEntry(
            label: 'Set $v',
            undo: () => value = old,
            redo: () => value = v,
          ),
        );
      }

      set(1);
      set(2);
      expect(stack.latest!.label, 'Set 2');
      expect(stack.undo()!.label, 'Set 2');
      expect(value, 1);
      expect(stack.undo()!.label, 'Set 1');
      expect(value, 0);
      expect(stack.undo(), isNull);
      expect(stack.redo()!.label, 'Set 1');
      expect(value, 1);
      expect(stack.canRedo, isTrue);
      set(5);
      expect(stack.canRedo, isFalse, reason: 'a new change drops redo');
    });

    test('entries with one key coalesce until sealed', () {
      var gain = 0.0;
      final stack = UndoStack();
      void drag(double v) {
        final old = gain;
        gain = v;
        stack.push(
          UndoEntry(
            label: 'Gain $v',
            undo: () => gain = old,
            redo: () => gain = v,
            coalesceKey: 'gain',
          ),
        );
      }

      drag(1);
      drag(2);
      drag(3);
      stack.seal();
      drag(4);
      expect(stack.latest!.label, 'Gain 4.0');
      stack.undo();
      expect(gain, 3);
      stack.undo();
      expect(gain, 0, reason: 'the run of three undoes as one');
      expect(stack.canUndo, isFalse);
      stack.redo();
      expect(gain, 3);
    });

    test('changes made while undoing are not recorded', () {
      final stack = UndoStack();
      late UndoEntry entry;
      entry = UndoEntry(
        label: 'x',
        undo: () => stack.push(entry),
        redo: () => stack.push(entry),
      );
      stack.push(entry);
      stack.undo();
      expect(stack.canUndo, isFalse);
      expect(stack.canRedo, isTrue);
    });

    test('the history keeps at most its limit', () {
      final stack = UndoStack(limit: 3);
      for (var i = 0; i < 5; i++) {
        stack.push(UndoEntry(label: '$i', undo: () {}, redo: () {}));
      }
      expect(
        [for (var e = stack.undo(); e != null; e = stack.undo()) e.label],
        ['4', '3', '2'],
      );
    });
  });

  group('CommandRegistry', () {
    StudioCommand cmd(
      String id,
      String label, {
      List<String> keywords = const [],
      String? group,
    }) => StudioCommand(
      id: id,
      label: label,
      run: () {},
      keywords: keywords,
      group: group,
    );

    test('search ranks a label prefix over a word over a keyword', () {
      final r = CommandRegistry()
        ..register(cmd('a', 'Clear the queue', keywords: ['empty']))
        ..register(cmd('b', 'Play or pause', keywords: ['resume']))
        ..register(cmd('c', 'Pause after this track'))
        ..register(cmd('d', 'Open files', group: 'File'));
      expect(r.search('pa').map((c) => c.id), ['c', 'b']);
      expect(r.search('resume').map((c) => c.id), ['b']);
      expect(r.search('file').map((c) => c.id), ['d']);
      expect(r.search('opf').map((c) => c.id), [
        'd',
      ], reason: 'letters in order');
      expect(r.search('').length, 4);
      expect(r.search('zzz'), isEmpty);
    });

    test('register returns a remover that leaves a replacement alone', () {
      final r = CommandRegistry();
      final remove = r.register(cmd('x', 'One'));
      r.register(cmd('x', 'Two'));
      remove();
      expect(r['x']!.label, 'Two');
    });

    test('invoke runs only an enabled command', () {
      var runs = 0;
      var enabled = false;
      final r = CommandRegistry()
        ..register(
          StudioCommand(
            id: 'x',
            label: 'X',
            run: () => runs++,
            isEnabled: () => enabled,
          ),
        );
      expect(r.invoke('x'), isFalse);
      enabled = true;
      expect(r.invoke('x'), isTrue);
      expect(r.invoke('missing'), isFalse);
      expect(runs, 1);
    });

    test('shortcut labels read per platform', () {
      const redo = SingleActivator(
        LogicalKeyboardKey.keyZ,
        control: true,
        shift: true,
      );
      expect(shortcutLabel(redo, apple: false), 'Ctrl+Shift+Z');
      const palette = SingleActivator(LogicalKeyboardKey.keyK, meta: true);
      expect(shortcutLabel(palette, apple: true), '⌘K');
      expect(
        shortcutLabel(
          const SingleActivator(LogicalKeyboardKey.space),
          apple: false,
        ),
        'Space',
      );
    });
  });

  test('stage springs overshoot and workbench springs do not', () {
    for (final speed in SpringSpeed.values) {
      final stage = StudioSprings.spatial(StudioRegister.stage, speed);
      final bench = StudioSprings.spatial(StudioRegister.workbench, speed);
      double ratio(SpringDescription s) =>
          s.damping / (2 * math.sqrt(s.mass * s.stiffness));
      expect(ratio(stage), lessThan(ratio(bench)));
      expect(ratio(StudioSprings.effects(speed)), closeTo(1, 1e-6));
    }
  });

  test('compact density is standard on touch', () {
    expect(StudioDensity.compact.rowHeight(touch: false), 36);
    expect(StudioDensity.compact.rowHeight(touch: true), 48);
    expect(StudioDensity.comfortable.rowHeight(touch: true), 56);
  });

  group('PopoverLayout', () {
    const screen = Size(800, 600);
    const child = Size(300, 200);

    test('below the anchor, centred, kept inside', () {
      final at = PopoverLayout(
        anchor: const Rect.fromLTWH(20, 40, 40, 40),
        maxWidth: 360,
      ).getPositionForChild(screen, child);
      expect(at, const Offset(8, 88));
    });

    test('above when only the top has room', () {
      final at = PopoverLayout(
        anchor: const Rect.fromLTWH(400, 520, 80, 40),
        maxWidth: 360,
      ).getPositionForChild(screen, child);
      expect(at, const Offset(290, 312));
    });

    test('preferAbove takes the top when it fits', () {
      final at = PopoverLayout(
        anchor: const Rect.fromLTWH(400, 300, 80, 40),
        maxWidth: 360,
        preferAbove: true,
      ).getPositionForChild(screen, child);
      expect(at.dy, 92);
    });
  });
}
