import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/setting_values.dart';
import 'package:mpv_studio/features/settings/settings_history.dart';
import 'package:mpv_studio/features/settings/settings_scope.dart';
import 'package:mpv_studio/shell/status_notes.dart';

import 'studio_fakes.dart';

/// The undo of Settings, without the page: changes read back from the
/// player, recorded and said.
void main() {
  late SettingsHarness h;
  late SettingsScope scope;
  late SettingsHistory history;
  late StatusNotes notes;
  late DateTime now;
  late int changes;
  final log = <(String, Object?)>[];

  Future<void> start() async {
    h = await SettingsHarness.create(live: true);
    scope = h.wrap(const SizedBox()) as SettingsScope;
    notes = StatusNotes();
    now = DateTime(2026);
    changes = 0;
    log.clear();
    history = SettingsHistory(
      scope: scope,
      write: (id, v) {
        log.add((id, v));
        kSettingValues[id]!.write(scope, v);
      },
      onChanged: () => changes++,
      clock: () => now,
    );
  }

  void rate(double v) =>
      h.player.emit((s) => s.copyWith(settings: s.settings.copyWith(rate: v)));
  void check({bool shown = true}) => history.check(shown: shown, notes: notes);
  void end() {
    history.dispose();
    notes.dispose();
  }

  testWidgets('a change is recorded, said, undone and done again', (
    tester,
  ) async {
    await start();
    check();
    expect((changes, history.undo.canUndo), (0, false));
    rate(1.5);
    check();
    expect(changes, 1);
    expect(notes.note!.message, 'Speed 1.00x → 1.50x');
    expect(history.undo.latest!.label, 'Speed 1.00x → 1.50x');
    history.undo.undo();
    expect(log.last, ('speed', 1.0));
    // Its note goes with it.
    expect(notes.note, isNull);
    await tester.pump();
    check();
    expect(history.undo.canUndo, isFalse);
    history.undo.redo();
    expect(log.last, ('speed', 1.5));
    end();
  });

  testWidgets('a run of steps is one change', (tester) async {
    await start();
    rate(1.1);
    check();
    rate(1.2);
    check();
    await tester.pump(const Duration(milliseconds: 800));
    rate(1.3);
    check();
    history.undo.undo();
    expect(log.last, ('speed', 1.2));
    history.undo.undo();
    expect(log.last, ('speed', 1.0));
    expect(history.undo.canUndo, isFalse);
    end();
  });

  testWidgets('what changes elsewhere is not its to say', (tester) async {
    await start();
    rate(1.5);
    check(shown: false);
    check();
    expect(history.undo.canUndo, isFalse);
    expect(notes.note, isNull);
    end();
  });

  testWidgets('an undo that never lands is not a new change', (tester) async {
    await start();
    history.dispose();
    history = SettingsHistory(
      scope: scope,
      write: (id, v) => log.add((id, v)),
      onChanged: () => changes++,
      clock: () => now,
    );
    rate(1.5);
    check();
    history.undo.undo();
    expect(log, [('speed', 1.0)]);
    changes = 0;
    check();
    now = now.add(const Duration(seconds: 3));
    check();
    check();
    expect((changes, history.undo.canUndo), (0, false));
    // From there on it follows the player again.
    rate(1.6);
    check();
    expect(history.undo.latest!.label, 'Speed 1.50x → 1.60x');
    end();
  });

  test('the unit once when both share it', () {
    expect(describeChange('60 s', '30 s'), '60 → 30 s');
    expect(describeChange('60 s', '1 min'), '60 s → 1 min');
    expect(describeChange('on', 'off'), 'on → off');
  });
}
