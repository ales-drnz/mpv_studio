import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/file_drop_host.dart';

import '../support/layout_harness.dart';

void main() {
  testWidgets('drops run one after the other, with a bar meanwhile', (
    tester,
  ) async {
    final started = <List<String>>[];
    final gates = <Completer<void>>[];
    await pumpStudio(
      tester,
      FileDropHost(
        onDrop: (paths) {
          started.add(paths);
          final gate = Completer<void>();
          gates.add(gate);
          return gate.future;
        },
        child: const SizedBox.expand(),
      ),
    );
    final host = tester.state<FileDropHostState>(find.byType(FileDropHost));
    host.drop(['/a']);
    host.drop(['/b']);
    await tester.pump();
    expect(started, [
      ['/a'],
    ]);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    gates.first.complete();
    await tester.pump();
    expect(started, [
      ['/a'],
      ['/b'],
    ]);
    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  group('files can be dragged in', () {
    const channel = MethodChannel('desktop_drop');

    Future<bool Function()> pumpHost(WidgetTester tester) async {
      late bool ready;
      await pumpStudio(
        tester,
        FileDropHost(
          onDrop: (_) async {},
          child: Builder(
            builder: (context) {
              ready = DropReady.of(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      await tester.pump();
      return () => ready;
    }

    testWidgets('always on a computer', (tester) async {
      expect((await pumpHost(tester))(), isTrue);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets(
      'on a phone or a tablet only beside another app',
      (tester) async {
        var beside = false;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'isBesideAnotherApp');
          return beside;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final ready = await pumpHost(tester);
        expect(ready(), isFalse);
        // Another app comes beside: the window shrinks.
        beside = true;
        tester.view.physicalSize = tester.view.physicalSize / 2;
        await tester.pumpAndSettle();
        expect(ready(), isTrue);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  });
}
