import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/shell/command_palette_host.dart';
import 'package:mpv_studio/shell/palette_sources.dart';
import 'package:mpv_studio/shell/palette_wiring.dart';
import 'package:mpv_studio/ui/commands.dart';

import '../stream/stream_fakes.dart';
import '../support/finders.dart';
import '../support/layout_harness.dart';

/// The command palette of the design board: the commands with their
/// keys, values and choices in place; the library, the settings and mpv
/// in the same index; the scope, "?" for the shortcuts, Tab between the
/// groups, Ctrl+Enter to queue.
void main() {
  setUpAll(loadStudioFonts);

  late CommandRegistry registry;
  late List<String> log;

  Future<void> pump(WidgetTester tester) async {
    registry = CommandRegistry();
    addTearDown(registry.dispose);
    log = [];
    var mode = 'track';
    registry
      ..register(
        StudioCommand(
          id: 'loud.toggle',
          label: 'Toggle loudness normalization',
          detail: () => 'Listening › Normalize volume · off',
          shortcut: const SingleActivator(
            LogicalKeyboardKey.keyL,
            control: true,
          ),
          run: () => log.add('toggle'),
        ),
      )
      ..register(
        StudioCommand(
          id: 'loud.rg',
          label: 'ReplayGain mode',
          keywords: const ['loudness'],
          value: () => mode,
          choices: () => [
            for (final m in ['track', 'album', 'off'])
              PaletteChoice(
                m,
                selected: m == mode,
                run: () {
                  mode = m;
                  log.add('rg $m');
                },
              ),
          ],
          run: () {},
        ),
      )
      ..registerSource(
        LibraryPaletteSource(
          servers: [
            FakeServer(
              connected: true,
              albums: const [
                ServerAlbum(id: 'a', title: 'Loud Silence', artist: 'X'),
              ],
              tracks: const [
                ServerTrack(
                  id: 't',
                  title: 'Loudly, Softly',
                  artist: 'Y',
                  album: 'Z',
                  duration: Duration(minutes: 3),
                ),
              ],
            ),
          ],
          playAlbum: (_, a) => log.add('play ${a.title}'),
          queueAlbum: (_, a) => log.add('queue ${a.title}'),
          playTrack: (_, t) => log.add('play ${t.title}'),
          queueTrack: (_, t) => log.add('queue ${t.title}'),
        ),
      )
      ..registerSource(
        SettingsPaletteSource(
          open: (e) => log.add('setting ${e.id}'),
          valueOf: (id) => id == 'normalizeTarget' ? '−14 LUFS' : null,
        ),
      )
      ..registerSource(MpvPaletteSource(run: (l) => log.add('mpv $l')));
    await pumpStudio(
      tester,
      CommandPaletteHost(registry: registry, child: const Scaffold()),
      size: const Size(1440, 900),
    );
  }

  /// [text] among the results, not in the field or the footer.
  Finder result(String text) =>
      find.descendant(of: find.byType(ListView), matching: find.text(text));

  Future<void> type(WidgetTester tester, String text) async {
    registry.invoke(paletteCommandId);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  testWidgets('one index: commands, library, settings, mpv', (tester) async {
    await pump(tester);
    await type(tester, 'loud');
    expect(result('Commands'), findsOneWidget);
    expect(result('Library'), findsOneWidget);
    expect(result('Settings'), findsOneWidget);
    expect(result('mpv'), findsOneWidget);
    expect(find.text('−14 LUFS'), findsOneWidget);
    expect(findMeta(['Listening › Normalize volume', 'off']), findsOneWidget);
    // Enter runs the first.
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(log, ['toggle']);
    expect(CommandPaletteHost.showing.value, isFalse);
  });

  testWidgets('a choice opens in place, and picks', (tester) async {
    await pump(tester);
    await type(tester, 'replay');
    expect(find.text('album'), findsNothing);
    await tester.tap(find.text('ReplayGain mode'));
    await tester.pumpAndSettle();
    expect(find.text('album'), findsOneWidget);
    await tester.tap(find.text('album'));
    await tester.pumpAndSettle();
    expect(log, ['rg album']);
  });

  testWidgets('Tab goes to the next group; Ctrl+Enter queues', (tester) async {
    await pump(tester);
    await type(tester, 'loudly');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(log.single, startsWith('queue '));
    // A library row closes the palette, like a command.
    expect(CommandPaletteHost.showing.value, isFalse);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('">" runs a line in mpv; "?" lists the keys', (tester) async {
    await pump(tester);
    await type(tester, '> af toggle @dynaudnorm');
    expect(result('> af toggle @dynaudnorm'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(log, ['mpv af toggle @dynaudnorm']);
    // The palette closes over the Console, as for a command.
    expect(CommandPaletteHost.showing.value, isFalse);

    await type(tester, '?');
    expect(result('Shortcuts'), findsOneWidget);
    expect(result('Toggle loudness normalization'), findsOneWidget);
    expect(result('ReplayGain mode'), findsNothing);
  });

  testWidgets('the scope keeps one part of the index', (tester) async {
    await pump(tester);
    await type(tester, 'loud');
    await tester.tap(find.bySemanticsLabel('Search in: Everything'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is PopupMenuItem),
        matching: find.text('Settings'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(result('Commands'), findsNothing);
    expect(result('Library'), findsNothing);
    expect(result('Settings'), findsOneWidget);
  });

  test(
    "an album the server fails to list says why, and plays nothing",
    () async {
      final said = <String>[];
      final tracks = await paletteAlbumTracks(
        _FailingAlbums(),
        const ServerAlbum(id: 'a', title: 'Loud Silence', artist: 'X'),
        said.add,
      );
      expect(tracks, isNull);
      expect(said, hasLength(1));
      expect(said.single, isNotEmpty);
    },
  );

  testWidgets('while the library is asked, nothing says it has no match', (
    tester,
  ) async {
    await pump(tester);
    registry.invoke(paletteCommandId);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'silence');
    await tester.pump();
    expect(find.textContaining('Nothing matches'), findsNothing);
    expect(find.text('Searching…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Searching…'), findsNothing);
    expect(find.textContaining('Silence', findRichText: true), findsWidgets);
    await tester.enterText(find.byType(TextField), 'zzqx');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
  });
}

/// A server whose album tracks never arrive.
class _FailingAlbums extends FakeServer {
  _FailingAlbums() : super(connected: true);

  @override
  Future<List<ServerTrack>> fetchAlbumTracks(ServerAlbum album) =>
      Future.error(const SocketException('Connection refused'));
}
