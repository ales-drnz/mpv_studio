import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/library/stream_options.dart';
import 'package:mpv_studio/features/stream/media_server.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';

/// The 0.5 library: a server's playback options in a popover under the
/// button that sums them up, not a dialog.
void main() {
  testWidgets('the options open in place and apply at once', (tester) async {
    var options = const StreamOptions();
    await pumpStudio(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: StatefulBuilder(
            builder: (context, setState) => StreamOptionsButton(
              name: FakeServer().name,
              protocols: FakeServer().protocols,
              options: options,
              onChanged: (o) => setState(() => options = o),
            ),
          ),
        ),
      ),
    );
    expect(find.text(describeStreamOptions(options)), findsOneWidget);
    await tester.tap(find.text(describeStreamOptions(options)));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.text('Direct'));
    await tester.pumpAndSettle();
    expect(options.mode, PlaybackMode.direct);
    expect(find.text('Direct play'), findsOneWidget, reason: 'the button');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Mode'), findsNothing);
  });
}
