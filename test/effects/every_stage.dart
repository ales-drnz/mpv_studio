import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_inspector.dart';
import 'package:mpv_studio/features/effects/effects_page.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/rack_environment.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/palette.dart';

import '../board/board_signal.dart';
import '../support/fake_engine.dart';
import '../support/layout_harness.dart';

/// Every filter the rack can add, open in its inspector with a sound
/// going through: nothing overflows or throws, at the board's size, in a
/// narrow window and on a phone, with "Advanced" closed and open.
///
/// With STAGE_SHOTS set to a folder it leaves a picture of each there.
void everyStage(String where, Size size, InputMode input) {
  setUpAll(loadStudioFonts);
  final shots = Platform.environment['STAGE_SHOTS'];
  final light = Platform.environment['STAGE_LIGHT'] != null;

  final pre = boardFrame(leftDb: -6, rightDb: -7);
  final post = boardFrame(leftDb: -9, rightDb: -10);

  Future<void> shoot(WidgetTester tester, String name) async {
    if (shots == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(SignalChainView),
            matching: find.byType(RepaintBoundary),
          )
          .last,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  group(where, () {
    for (final d in kRackCatalog) {
      testWidgets(d.name, (tester) async {
        final rack = RackController(
          FakeEngine([d.setEnabled(d.create(), true)]),
        );
        addTearDown(rack.dispose);
        final notes = StatusNotes();
        addTearDown(notes.dispose);
        final touch = input == InputMode.touch;
        await pumpStudio(
          tester,
          RepaintBoundary(
            child: Scaffold(
              body: StatusNotesScope(
                notes: notes,
                child: TransportPresence(
                  barShown: true,
                  child: RackEnvironment(
                    taps: (_, _, side) => Stream.fromIterable([
                      for (var i = 0; i < 30; i++)
                        side == TapSide.pre ? pre : post,
                    ]),
                    pcm: const Stream.empty(),
                    spectrum: const SpectrumSettings(minDb: -90, maxDb: 0),
                    loudness: const Stream.empty(),
                    child: SignalChainView(rack: rack),
                  ),
                ),
              ),
            ),
          ),
          size: size,
          input: input,
          palette: light ? Palette.light : Palette.dark,
          padding: touch ? phoneInsets(size) : EdgeInsets.zero,
        );
        if (touch) {
          await tester.tap(find.text(stageTitle(rack.chain.effects.first)));
          await tester.pumpAndSettle();
        }
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(StageInspector), findsWidgets);
        expectNoOverflow(tester, reason: '${d.name} at $where');
        await shoot(tester, '$where-${d.name}');
        final advanced = find.bySemanticsLabel('Advanced').hitTestable();
        if (advanced.evaluate().isEmpty) return;
        await tester.tap(advanced.first);
        await tester.pump(const Duration(milliseconds: 300));
        expectNoOverflow(tester, reason: '${d.name} at $where, advanced');
        await shoot(tester, '$where-${d.name}-advanced');
      });
    }
  });
}
