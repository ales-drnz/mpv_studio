import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';
import 'package:mpv_studio/ui/widgets/controls/slider_row.dart';

/// A settings row by itself, wide and narrow.
void main() {
  Future<void> pump(WidgetTester tester, Widget row, {double width = 880}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: SettingsBoardRows(
                  modified: (_) => false,
                  needsRestart: (_) => false,
                  visible: (_) => true,
                  firstVisible: (_) => null,
                  defaultText: (_) => null,
                  reset: (_) => null,
                  query: '',
                  revision: 0,
                  sectionKey: (_) => GlobalKey(),
                  isFirstSection: (_) => true,
                  child: row,
                ),
              ),
            ),
          ),
        ),
      );

  for (final (width, where) in [(880.0, 'beside'), (560.0, 'under')]) {
    testWidgets(
      '$width wide, the controls stay $where the text over a footer',
      (tester) async {
        await pump(
          tester,
          const BoardSettingRow(
            title: 'Reset all settings',
            controls: Text('Confirm'),
            footer: Text('What goes'),
          ),
          width: width,
        );
        final title = tester.getRect(find.text('Reset all settings'));
        final confirm = tester.getRect(find.text('Confirm'));
        final footer = tester.getRect(find.text('What goes'));
        expect(confirm.top >= title.bottom, width < 600);
        expect(footer.top, greaterThanOrEqualTo(confirm.bottom));
      },
    );
  }

  testWidgets('the stepper of a log scale stops at its ends', (tester) async {
    var speed = 3.9;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => SliderRow(
          label: 'Speed',
          value: speed,
          min: 0.25,
          max: 4,
          scale: SliderScale.log,
          onChanged: (v) => setState(() => speed = v),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.bySemanticsLabel('More speed'));
      await tester.pump();
    }
    expect(speed, closeTo(4, 1e-9));
  });
}
