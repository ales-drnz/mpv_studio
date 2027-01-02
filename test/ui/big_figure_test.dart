import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/tokens.dart';
import 'package:mpv_studio/ui/widgets/big_figure.dart';

void main() {
  Future<void> show(WidgetTester tester, String value) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: BigFigure(
          value,
          unit: 'LUFS',
          style: Tokens.numeric.copyWith(fontSize: 28, height: 1),
          unitStyle: Tokens.label.copyWith(fontSize: 12),
        ),
      ),
    ),
  );

  testWidgets('nothing to read is as small as the unit, on the same line', (
    tester,
  ) async {
    await show(tester, '-14.2');
    final height = tester.getSize(find.byType(BigFigure)).height;
    final unit = tester.getTopLeft(find.text('LUFS')).dy;
    expect(tester.widget<Text>(find.text('-14.2')).style!.fontSize, 28);

    await show(tester, Tokens.noValue);
    expect(tester.widget<Text>(find.text(Tokens.noValue)).style!.fontSize, 12);
    expect(tester.getSize(find.byType(BigFigure)).height, height);
    expect(tester.getTopLeft(find.text('LUFS')).dy, unit);
  });
}
