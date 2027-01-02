import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/board/history_pane.dart';
import 'package:mpv_studio/features/console/command_history.dart';

void main() {
  testWidgets('a line shows without its password, and runs with it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const line = 'loadfile smb2://user:hunter2@nas/song.flac';
    final picked = <String>[], filter = TextEditingController();
    addTearDown(filter.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HistoryPane(
            items: [
              HistoryItem(
                line: line,
                at: DateTime(2026),
                ok: true,
                summary: 'done',
              ),
            ],
            pinned: const [line],
            filter: filter,
            onPick: picked.add,
            onRun: (_) {},
            onPin: (_) {},
          ),
        ),
      ),
    );

    expect(find.textContaining('hunter2'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('hunter2')), findsNothing);
    expect(find.text('loadfile smb2://nas/song.flac'), findsNWidgets(2));

    await tester.tap(find.text('loadfile smb2://nas/song.flac').last);
    expect(picked, [line]);
    handle.dispose();
  });
}
