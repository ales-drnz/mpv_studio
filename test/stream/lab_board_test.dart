import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/stream/favorites_controller.dart';
import 'package:mpv_studio/features/stream/http_options.dart';
import 'package:mpv_studio/features/stream/lab/lab_board.dart';
import 'package:mpv_studio/features/stream/lab/lab_parts.dart';
import 'package:mpv_studio/features/stream/lab/lab_side.dart';
import 'package:mpv_studio/features/stream/lab/lab_stream_row.dart';
import 'package:mpv_studio/features/stream/lab/lab_streams.dart';
import 'package:mpv_studio/features/stream/lab/lab_table.dart';
import 'package:mpv_studio/features/stream/media_server.dart';
import 'package:mpv_studio/features/stream/signed_url_resolver.dart';
import 'package:mpv_studio/features/stream/stream_catalog.dart';
import 'package:mpv_studio/features/stream/stream_page.dart';
import 'package:mpv_studio/shell/ui_memory.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';
import 'package:mpv_studio/ui/widgets/table_columns.dart';

import '../support/finders.dart';
import '../support/layout_harness.dart';
import 'stream_fakes.dart';
import '../support/find_tooltip.dart';

/// The Lab as the design board draws it: three tools, the reference
/// streams as a table, the probe of the stream playing.
void main() {
  setUpAll(loadStudioFonts);
  // The options last played stay for the session: one test's are not the
  // next one's.
  setUp(() => HttpOptions.lastUsed = const HttpOptions());

  late StreamPlayer player;
  late SignedUrlResolver resolver;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    InputMode input = InputMode.pointer,
    StreamTab tab = StreamTab.lab,
    Object? request,
    PlayerState? state,
    bool bar = true,
    Map<String, Object?>? memory,
  }) async {
    player = StreamPlayer(state);
    resolver = SignedUrlResolver(
      timer: (work) {
        work();
        return const Duration(microseconds: 300);
      },
    );
    final actions = actionsFor(player);
    final j = FakeServer();
    final p = FakeServer(kind: ServerKind.plex);
    await pumpStudio(
      tester,
      MapUiMemory(
        values: memory ?? {},
        child: Scaffold(
          body: TransportPresence(
            barShown: bar,
            child: StreamView(
              actions: actions,
              jellyfin: j,
              plex: p,
              favorites: FavoritesController({
                ServerKind.jellyfin: j,
                ServerKind.plex: p,
              }),
              resolver: resolver,
              initialTab: tab,
              tabRequest: request,
              labRecent: LabRecent(),
            ),
          ),
        ),
      ),
      size: size,
      input: input,
    );
    await tester.pumpAndSettle();
  }

  Finder hinted(String hint) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == hint,
    ),
    matching: find.byType(EditableText),
  );

  Finder row(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;

  testWidgets('a desktop gets the board: three tools, the streams table', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(LabBoard), findsOneWidget);
    expect(find.bySemanticsLabel('Streams, 17'), findsOneWidget);
    expect(find.text('Live PCM'), findsOneWidget);
    // Chapters is a filter of Streams, not a tool of its own.
    expect(find.bySemanticsLabel('Chapters, 3'), findsOneWidget);
    expect(find.text('HE-AAC v2 64k Stereo (SBR+PS)'), findsOneWidget);
    expect(find.text('HE-AAC v2'), findsOneWidget);
    expect(find.text('radioparadise.com'), findsOneWidget);
    // The side panel, at its board width.
    expect(find.text('Probe'), findsOneWidget);
  });

  testWidgets('without the transport bar or on a phone, one column', (
    tester,
  ) async {
    await pump(tester, bar: false);
    expect(find.byType(LabTableHeader), findsNothing);
    expect(find.bySemanticsLabel('Streams, 17'), findsOneWidget);
    await pump(tester, size: const Size(412, 915), input: InputMode.touch);
    expect(find.byType(LabTableHeader), findsNothing);
    for (final t in ['Resolver', 'Live PCM', 'Probe', 'Recent']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  group('on a phone', () {
    const phone = Size(412, 915);

    testWidgets('a tap plays, the menu queues; Recent keeps both', (
      tester,
    ) async {
      await pump(tester, size: phone, input: InputMode.touch);
      await tester.tap(find.text('MP3 128k Stereo (standard)'));
      await tester.pumpAndSettle();
      expect(player.loaded, hasLength(1));
      await tester.tap(find.byTooltip('More').first);
      await tester.pumpAndSettle();
      for (final t in ['Play next', 'Add to queue', 'Copy URL']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recent'));
      await tester.pumpAndSettle();
      expect(find.text('MP3 128k Stereo (standard)'), findsOneWidget);
    });

    testWidgets('the filters and the search narrow the streams', (
      tester,
    ) async {
      await pump(tester, size: phone, input: InputMode.touch);
      await tester.tap(find.bySemanticsLabel(RegExp('^Live, ')));
      await tester.pumpAndSettle();
      expect(find.text('Auphonic demo — 8 chapters (MP4, m4a)'), findsNothing);
      await tester.tap(find.bySemanticsLabel(RegExp('^All, ')));
      await tester.tap(find.byTooltip('Filter streams'));
      await tester.pumpAndSettle();
      await tester.enterText(hinted('Filter streams'), 'opus');
      await tester.pumpAndSettle();
      expect(find.text('MP3 128k Stereo (standard)'), findsNothing);
      expect(find.byType(LabStreamRow), findsWidgets);
      await tester.tap(find.byTooltip('Close the filter'));
      await tester.pumpAndSettle();
      expect(find.byType(LabStreamRow), findsNWidgets(17));
    });

    testWidgets('the probe reads the stream playing; a tool stays alive', (
      tester,
    ) async {
      await pump(tester, size: phone, input: InputMode.touch);
      await tester.enterText(find.byType(EditableText).first, 'http://a.test');
      await tester.ensureVisible(find.text('Probe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Probe'));
      await tester.pumpAndSettle();
      expect(
        find.text('Play a stream to see what the engine reads of it.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Streams'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Streams'));
      await tester.pumpAndSettle();
      expect(find.text('http://a.test'), findsOneWidget);
    });

    testWidgets('Live PCM shows its scope', (tester) async {
      await pump(tester, size: phone, input: InputMode.touch);
      await tester.tap(find.text('Live PCM'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pcm-scope')), findsOneWidget);
      expect(find.text('Low latency, set when it opens'), findsOneWidget);
    });
  });

  testWidgets('a route to Chapters opens Streams on its filter', (
    tester,
  ) async {
    await pump(tester, tab: StreamTab.chapters, request: Object());
    expect(
      tester.getSemantics(find.bySemanticsLabel('Chapters, 3')),
      matchesSemantics(
        label: 'Chapters, 3',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    expect(find.text('Auphonic demo — 8 chapters (MP4, m4a)'), findsOneWidget);
    expect(find.text('MP3 128k Stereo (standard)'), findsNothing);
  });

  testWidgets('two lit rows of the table never touch', (tester) async {
    await pump(tester);
    final fills = [
      for (final row in find.byType(LabStreamRow).evaluate().take(2))
        tester.getRect(
          find
              .descendant(
                of: find.byWidget(row.widget),
                matching: find.byType(Material),
              )
              .first,
        ),
    ];
    expect(fills, hasLength(2));
    expect(fills[1].top - fills[0].bottom, Tokens.rowGap);
  });

  testWidgets('the filters and the find field narrow the table', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(LabChip, 'Lossless'));
    await tester.pump();
    expect(find.text('Ogg FLAC (16-bit lossless)'), findsOneWidget);
    expect(find.text('Radio Paradise (main mix FLAC)'), findsOneWidget);
    expect(find.text('Ogg Opus 64k Stereo'), findsNothing);
    await tester.tap(find.widgetWithText(LabChip, 'All'));
    await tester.enterText(
      find.descendant(
        of: find.byType(LabFindField),
        matching: find.byType(EditableText),
      ),
      'opus',
    );
    await tester.pump();
    expect(find.text('Ogg Opus 64k Stereo'), findsOneWidget);
    expect(find.text('Ogg Vorbis 64k Stereo'), findsNothing);
    await tester.enterText(
      find.descendant(
        of: find.byType(LabFindField),
        matching: find.byType(EditableText),
      ),
      'zzz',
    );
    await tester.pump();
    expect(find.text('No stream matches'), findsOneWidget);
  });

  testWidgets('a double click plays a row; hover offers Play next', (
    tester,
  ) async {
    await pump(tester);
    const label = 'Ogg Vorbis 64k Stereo';
    await tester.tap(row(label));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row(label));
    await tester.pumpAndSettle();
    expect(player.loaded.single.uri, contains('ogg-vorbis'));
    expect(find.text('Recent'), findsOneWidget);
    expect(find.bySemanticsLabel('Recent, 1'), findsOneWidget);
    // The row playing carries the accent and says so.
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('^$label,'))).value,
      'playing',
    );

    // No actions until the pointer is over a row.
    expect(findTooltip('Play next'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Ogg Opus 64k Stereo')));
    await tester.pump();
    expect(find.byTooltip('Play next'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to queue').last);
    await tester.pumpAndSettle();
    expect(player.loaded.last.uri, contains('ogg-opus'));
    expect(player.state.playback.playlist.items, hasLength(2));
  });

  testWidgets('a right click opens the row menu with Copy URL', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pump(tester);
    await tester.tap(row('Ogg Opus 64k Stereo'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Play next'), findsOneWidget);
    await tester.tap(find.text('Copy URL'));
    await tester.pumpAndSettle();
    expect(copied, 'https://streams.radiomast.io/ref-64k-ogg-opus-stereo');
  });

  testWidgets('the HTTP options open in place and stop a bad header', (
    tester,
  ) async {
    await pump(tester);
    final field = find
        .descendant(
          of: find.byType(LabUrlField),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.enterText(field, 'http://localhost:8000/a.flac');
    await tester.tap(find.bySemanticsLabel('HTTP options'));
    await tester.pumpAndSettle();
    expect(find.text('User agent'), findsOneWidget);
    await tester.tap(find.text('Add a header'));
    await tester.pumpAndSettle();
    await tester.enterText(hinted('Name'), 'Bad name');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Play').first);
    await tester.pump();
    expect(player.loaded, isEmpty);
    expect(find.textContaining('letters, digits and dashes'), findsWidgets);

    await tester.enterText(hinted('Name'), 'X-Debug');
    await tester.enterText(hinted('Value'), '1');
    await tester.pump();
    expect(find.bySemanticsLabel('HTTP options, 1 set'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Play').first);
    await tester.pumpAndSettle();
    expect(player.loaded.single.httpHeaders, {'X-Debug': '1'});
    // The probe says what went with it.
    expect(find.text('X-Debug'), findsWidgets);
  });

  testWidgets('without the board, the options keep their text too', (
    tester,
  ) async {
    await pump(tester, bar: false);
    final url = find.byType(EditableText).first;
    await tester.enterText(url, 'http://localhost:8000/a.flac');
    await tester.tap(find.text('HTTP options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add header'));
    await tester.pumpAndSettle();
    await tester.enterText(hinted('Name'), 'Bad name');
    await tester.showKeyboard(url);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(player.loaded, isEmpty);
    // Fixing the name takes the problem line away: the fields stay.
    await tester.enterText(hinted('Name'), 'X-Debug');
    await tester.pump();
    await tester.enterText(hinted('Value'), '1');
    await tester.pump();
    await tester.showKeyboard(url);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(player.loaded.single.httpHeaders, {'X-Debug': '1'});
  });

  testWidgets('the columns resize from the header, kept, and reset', (
    tester,
  ) async {
    final memory = <String, Object?>{};
    await pump(tester, memory: memory);
    double x(Finder f) => tester.getTopLeft(f).dx;
    final heading = x(find.text('Codec'));
    final cell = find.text('HE-AAC v2').first;
    final codec = x(cell);
    final rate = find.text('64 kbps').first;
    final rateAt = x(rate);
    // The edge left of Codec: the name takes the room, so a drag to the
    // left widens Codec, its edge under the pointer.
    final edge = find.bySemanticsLabel('Codec column width');
    final from = tester.getCenter(edge).dx;
    await tester.drag(edge, const Offset(-40, 0));
    await tester.pump();
    expect(tester.getCenter(edge).dx, from - 40);
    // The header and the rows move together; what is right of it stays.
    expect(x(find.text('Codec')), heading - 40);
    expect(x(cell), codec - 40);
    expect(x(rate), rateAt);
    expect(memory['labColumn.Codec'], 124);
    // A double click puts it back.
    await tester.tap(edge);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(edge);
    await tester.pump(const Duration(milliseconds: 300));
    expect(x(find.text('Codec')), heading);
    expect(memory['labColumn.Codec'], 84);
    // A line between each two headings, none in front of the actions.
    expect(
      find.descendant(
        of: find.byType(LabTableHeader),
        matching: find.byType(ColumnEdge),
      ),
      findsNWidgets(5),
    );
  });

  testWidgets('the widths kept come back, and give way to the name', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(1260, 700),
      memory: {'labColumn.Host': 280.0, 'labColumn.Codec': 240.0},
    );
    expectNoOverflow(tester);
    // The stream's name keeps room enough to be read.
    final name = tester.getSize(
      find
          .descendant(
            of: find.byType(TableCells).at(1),
            matching: find.byType(Expanded),
          )
          .first,
    );
    expect(name.width, greaterThanOrEqualTo(160));
  });

  testWidgets('with room enough, the widths come back as kept', (tester) async {
    await pump(tester, memory: {'labColumn.Codec': 120.0});
    expect(
      tester.getTopLeft(find.text('Bitrate')).dx -
          tester.getTopLeft(find.text('Codec')).dx,
      120 + 12,
    );
  });

  testWidgets('the Resolver log columns resize too', (tester) async {
    final memory = <String, Object?>{};
    await pump(tester, memory: memory);
    await tester.tap(find.text('Resolver').first);
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(find.text('URL mpv was opening')).dx;
    await tester.drag(
      find.bySemanticsLabel('Time column width'),
      const Offset(30, 0),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.text('URL mpv was opening')).dx, at + 30);
    expect(memory['labLogColumn.Time'], 126);
    // Right of the URL, the edge widens Outcome to the left.
    final outcome = tester.getTopLeft(find.text('Outcome')).dx;
    await tester.drag(
      find.bySemanticsLabel('Outcome column width'),
      const Offset(-20, 0),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.text('Outcome')).dx, outcome - 20);
    expect(memory['labLogColumn.Outcome'], 90);
    // The edges' double-click timer.
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('Ctrl U comes to the URL field from anywhere in the Library', (
    tester,
  ) async {
    for (final tab in [StreamTab.jellyfin, StreamTab.resolver]) {
      await pump(tester, tab: tab, request: Object());
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(
        hinted('Paste a URL: http, https, HLS, a playlist'),
      );
      expect(field.focusNode.hasFocus, isTrue, reason: tab.name);
    }
  });

  testWidgets('Ctrl U focuses the URL field', (tester) async {
    await pump(tester);
    EditableText field() => tester.widget<EditableText>(
      find
          .descendant(
            of: find.byType(LabUrlField),
            matching: find.byType(EditableText),
          )
          .first,
    );
    expect(field().focusNode.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(field().focusNode.hasFocus, isTrue);
  });

  testWidgets('the probe reads what the engine says of the stream', (
    tester,
  ) async {
    final item = labStreams[1].items[2];
    await pump(
      tester,
      state: PlayerState(
        playback: PlaybackState(
          playlist: Playlist([streamMedia(item)], index: 0),
          playing: true,
        ),
        settings: const PlayerSettings(
          demuxer: DemuxerSettings(readahead: Duration(seconds: 10)),
        ),
        file: const FileState(
          currentDemuxer: 'aac',
          metadata: {'icy-title': 'Reference tone'},
          audioBitrate: 63800,
          audioParams: AudioParams(
            format: Format.float32Planar,
            sampleRate: 48000,
          ),
          currentAudioTrack: MpvTrack(
            id: 1,
            type: 'audio',
            codec: 'aac',
            codecProfile: 'HE-AACv2',
            sampleRate: 48000,
            channelCount: 2,
          ),
        ),
        network: const NetworkState(
          bufferDuration: Duration(milliseconds: 8200),
          demuxerViaNetwork: true,
          cacheSpeed: 16000,
          cacheBufferingState: 100,
        ),
        output: const OutputState(
          audioOutParams: AudioParams(
            format: Format.float32,
            sampleRate: 48000,
          ),
        ),
      ),
    );
    expect(find.text('HE-AAC v2 64k Stereo (SBR+PS)'), findsNWidgets(2));
    expect(findMeta(['aac', 'ICY']), findsOneWidget);
    expect(find.text('aac (HE-AACv2) 48 kHz 2ch'), findsOneWidget);
    // The arrow, drawn: Roboto Mono has none.
    expect(find.textContaining('floatp'), findsOneWidget);
    expect(find.textContaining('float 48 kHz'), findsOneWidget);
    expect(find.text('63.8 kbps'), findsOneWidget);
    expect(find.text('8.2 s of 10 s'), findsOneWidget);
    expect(find.text('16 KB/s'), findsOneWidget);
    expect(find.text('Reference tone'), findsOneWidget);
    // A live reference reopens when it drops.
    expect(find.text('Reconnect'), findsOneWidget);

    player.emit(
      (s) => s.copyWith(
        file: s.file.copyWith(audioBitrate: 128000.0),
        network: s.network.copyWith(bufferDuration: const Duration(seconds: 3)),
      ),
    );
    await tester.pump();
    expect(find.text('128.0 kbps'), findsOneWidget);
    expect(find.text('3.0 s of 10 s'), findsOneWidget);
  });

  testWidgets('nothing playing: the probe says what it would show', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Play a stream to see'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Chapters, —')));
    await tester.pump();
    expect(find.text('No chapters in this stream.'), findsOneWidget);
  });

  testWidgets('the Chapters tab lists them and jumps', (tester) async {
    await pump(
      tester,
      state: PlayerState(
        playback: const PlaybackState(
          playlist: Playlist([Media('https://a.test/b.m4a')], index: 0),
          currentChapter: 1,
        ),
        file: const FileState(
          chapters: [
            Chapter(time: Duration.zero, title: 'Intro'),
            Chapter(time: Duration(minutes: 1, seconds: 24), title: 'Theme'),
          ],
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Chapters, 2'));
    await tester.pump();
    expect(find.text('1:24'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Theme, 1:24')),
      matchesSemantics(
        label: 'Theme, 1:24',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text('Intro'));
    await tester.pump();
    expect(player.calls, contains('setChapter 0'));
  });

  testWidgets('the side panel toggles', (tester) async {
    await pump(tester);
    expect(find.text('Probe'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide the side panel'));
    await tester.pump();
    expect(find.text('Probe'), findsNothing);
    await tester.tap(find.byTooltip('Show the side panel'));
    await tester.pump();
    expect(find.text('Probe'), findsOneWidget);
  });

  testWidgets('without room for the board, one column of tabs', (tester) async {
    await pump(tester, size: const Size(960, 800));
    expect(find.byType(LabBoard), findsOneWidget);
    expect(findTooltip('Hide the side panel'), findsNothing);
    await tester.tap(find.text('Probe'));
    await tester.pumpAndSettle();
    expect(tester.widget<LabSide>(find.byType(LabSide)).bare, isTrue);
    expectNoOverflow(tester);
  });

  testWidgets('a tool stays alive while another source shows', (tester) async {
    await pump(tester, tab: StreamTab.pcm, request: Object());
    final lab = tester.state(find.byType(LabBoard));
    await tester.tap(find.text('Jellyfin'));
    await tester.pumpAndSettle();
    expect(find.byType(LabBoard), findsNothing);
    await tester.tap(find.text('Lab').first);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(LabBoard)), same(lab));
    expect(find.text('Frequency'), findsOneWidget);
  });

  testWidgets('Resolver: the log as a table, the retry renewed', (
    tester,
  ) async {
    await pump(tester, tab: StreamTab.resolver, request: Object());
    expect(find.text('No call yet: play a signed link.'), findsOneWidget);
    final entry = SignedUrlResolver.wrap('http://localhost:8000/a.flac');
    final expired =
        resolver.resolve(
              SourceResolveRequest(
                media: Media(entry),
                uri: entry,
                isRetry: false,
              ),
            )
            as String;
    resolver.resolve(
      SourceResolveRequest(media: Media(entry), uri: expired, isRetry: true),
    );
    await tester.pump();
    expect(find.text('expired'), findsOneWidget);
    expect(find.text('renewed'), findsOneWidget);
    // The retry opens the expired link the first call handed out.
    expect(
      find.textContaining('retry: http://localhost:8000/'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Resolver, 2'), findsOneWidget);

    expect(resolver.simulateExpiry, isTrue);
    await tester.tap(find.text('First link expired'));
    await tester.pump();
    expect(resolver.simulateExpiry, isFalse);
    await tester.tap(find.text('Clear the log'));
    await tester.pump();
    expect(resolver.log, isEmpty);
    expect(find.bySemanticsLabel('Resolver, 0'), findsOneWidget);
  });

  testWidgets('Resolver: a signed link plays through the resolver', (
    tester,
  ) async {
    await pump(tester, tab: StreamTab.resolver, request: Object());
    await tester.tap(row('Ogg Opus 64k Stereo, signed'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row('Ogg Opus 64k Stereo, signed'));
    await tester.pumpAndSettle();
    expect(player.loaded.single.uri, startsWith(SignedUrlResolver.scheme));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(LabUrlField),
            matching: find.byType(EditableText),
          )
          .first,
      'not a url',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    expect(player.loaded, hasLength(1));
  });

  testWidgets('Live PCM: the scope follows the waveform', (tester) async {
    await pump(tester, tab: StreamTab.pcm, request: Object());
    final scope = find.byKey(const ValueKey('pcm-scope'));
    expect(scope, findsOneWidget);
    CustomPainter painter() => tester.widget<CustomPaint>(scope).painter!;
    final sine = painter();
    await tester.tap(find.text('Pulses'));
    await tester.pump();
    expect(painter().shouldRepaint(sine), isTrue);
    expect(find.text('440 Hz', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Pink noise'));
    await tester.pump();
    expect(find.text('—'), findsWidgets);
    expect(findMeta(['PCM s16', '48 kHz', '2ch']), findsOneWidget);
  });

  for (final size in const [Size(1024, 700), Size(1280, 800)]) {
    testWidgets('every tool fits ${size.width.round()} wide', (tester) async {
      for (final tab in [StreamTab.lab, StreamTab.resolver, StreamTab.pcm]) {
        await pump(tester, size: size, tab: tab, request: Object());
        expectNoOverflow(tester, reason: '${tab.name} at $size');
        final toggle = find.byTooltip('Hide the side panel');
        if (toggle.evaluate().isEmpty) continue;
        await tester.tap(toggle);
        await tester.pump();
        expectNoOverflow(tester, reason: '${tab.name} at $size, no panel');
      }
    });
  }

  testWidgets('a URL played joins Recent, which plays it again', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(
      find
          .descendant(
            of: find.byType(LabUrlField),
            matching: find.byType(EditableText),
          )
          .first,
      'http://localhost:8000/a.flac',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Recent, ')));
    await tester.pump();
    await tester.tap(
      find.bySemanticsLabel('Play http://localhost:8000/a.flac'),
    );
    await tester.pumpAndSettle();
    expect(player.loaded, hasLength(2));
  });

  for (final palette in [Palette.dark, Palette.light]) {
    final theme = palette.isDark ? 'dark' : 'light';
    testWidgets('golden: the board $theme, a stream playing', (tester) async {
      final item = labStreams[1].items[2];
      await pumpStudio(tester, const SizedBox(), palette: palette);
      usePalette(palette);
      player = StreamPlayer(
        PlayerState(
          playback: PlaybackState(
            playlist: Playlist([streamMedia(item)], index: 0),
            playing: true,
          ),
          settings: const PlayerSettings(
            demuxer: DemuxerSettings(readahead: Duration(seconds: 10)),
          ),
          file: const FileState(
            currentDemuxer: 'aac',
            metadata: {'icy-title': 'Reference tone'},
            audioBitrate: 63800,
            audioParams: AudioParams(
              format: Format.float32Planar,
              sampleRate: 48000,
            ),
            currentAudioTrack: MpvTrack(
              id: 1,
              type: 'audio',
              codec: 'aac',
              codecProfile: 'HE-AACv2',
              sampleRate: 48000,
              channelCount: 2,
            ),
          ),
          network: const NetworkState(
            bufferDuration: Duration(milliseconds: 8200),
            demuxerViaNetwork: true,
            cacheSpeed: 16000,
            cacheBufferingState: 100,
          ),
        ),
      );
      final j = FakeServer();
      final p = FakeServer(kind: ServerKind.plex);
      await pumpStudio(
        tester,
        Scaffold(
          body: TransportPresence(
            barShown: true,
            child: StreamView(
              actions: actionsFor(player),
              jellyfin: j,
              plex: p,
              favorites: FavoritesController({
                ServerKind.jellyfin: j,
                ServerKind.plex: p,
              }),
              resolver: SignedUrlResolver(),
              initialTab: StreamTab.lab,
              labRecent: LabRecent(),
            ),
          ),
        ),
        size: const Size(1440, 900),
        palette: palette,
      );
      await tester.pumpAndSettle();
      expectNoOverflow(tester);
      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/lab_board_${theme}_1440x900.png'),
      );
    }, skip: skipGoldens);
  }

  testWidgets('the URL and find fields draw only their own box', (
    tester,
  ) async {
    await pump(tester);
    for (final type in [LabUrlField, LabFindField]) {
      final input = find.descendant(
        of: find.byType(type),
        matching: find.byType(EditableText),
      );
      await tester.tap(input);
      await tester.pump();
      final field = tester.widget<InputDecorator>(
        find.descendant(
          of: find.byType(type),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(field.isFocused, isTrue, reason: '$type');
      expect(field.decoration.focusedBorder, InputBorder.none);
    }
  });

  testWidgets('Live PCM: Frequency and Level stand level, as tall', (
    tester,
  ) async {
    await pump(tester, tab: StreamTab.pcm);
    Rect card(String name) => tester.getRect(
      find
          .ancestor(of: find.text(name), matching: find.byType(Container))
          .first,
    );
    final f = card('Frequency'), l = card('Level');
    expect(l.top, f.top);
    expect(l.height, f.height);
    expect(
      tester.getTopLeft(find.text('Level')).dy,
      tester.getTopLeft(find.text('Frequency')).dy,
    );
  });
}
