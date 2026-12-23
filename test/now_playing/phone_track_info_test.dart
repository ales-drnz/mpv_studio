import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/now_playing/phone/phone_now_playing.dart';
import 'package:mpv_studio/features/now_playing/widgets/info_sheet.dart';
import 'package:mpv_studio/shell/dock_info.dart';
import 'package:mpv_studio/shell/sections.dart';

import '../support/demo_page.dart';
import '../support/layout_harness.dart';
import 'playback_fake.dart';
import 'playback_harness.dart';

/// Track info on a phone, as the design board draws it: a page of its own
/// with Copy and a menu in its bar, the cover and the chips, the side
/// panel's cards and the stream's actions under its address.
void main() {
  setUpAll(loadStudioFonts);

  late List<String> copied;
  setUp(() {
    copied = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  /// Now Playing at [size], Track info opened from its menu.
  Future<void> open(WidgetTester tester, {String size = '412x915'}) async {
    final [w, h] = [for (final n in size.split('x')) double.parse(n)];
    await pumpPlayback(tester, playingTrack(), size: StudioSize(size, w, h));
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track info'));
    await tester.pumpAndSettle();
  }

  /// Lets the snack bar go.
  Future<void> settleSnack(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('a phone opens the board page', (tester) async {
    await open(tester);
    expect(find.byType(PhoneTrackInfo), findsOneWidget);
    expect(find.byType(TrackInfoPage), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Paper Lanterns'), findsWidgets);
    expect(find.text('FLAC'), findsWidgets);
    expect(find.text('96 kHz'), findsOneWidget);
    for (final t in ['Source', 'Output', 'Stream']) {
      expect(find.text(t), findsOneWidget);
    }
    // The phone's cards.
    expect(
      tester.widgetList<InfoCardView>(find.byType(InfoCardView)).first.phone,
      isTrue,
    );
  });

  testWidgets('the chips sit side by side', (tester) async {
    await open(tester);
    final flac = tester.getRect(find.text('FLAC').last);
    final rate = tester.getRect(find.text('96 kHz'));
    expect(rate.top, flac.top);
    expect(rate.left, greaterThan(flac.right));
  });

  testWidgets("a card's note sits at the end of its head", (tester) async {
    await open(tester);
    final card = find.byWidgetPredicate(
      (w) => w is InfoCardView && w.card.note != null,
    );
    expect(card, findsWidgets);
    final (text, _) = tester.widget<InfoCardView>(card.first).card.note!;
    final note = find.descendant(of: card.first, matching: find.text(text));
    expect(
      tester.getRect(note).right,
      moreOrLessEquals(tester.getRect(card.first).right - 12, epsilon: 1),
    );
  });

  testWidgets('Back leaves it', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneTrackInfo), findsNothing);
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
  });

  testWidgets('Copy copies the whole report', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Copy track info'));
    await tester.pumpAndSettle();
    expect(copied, hasLength(1));
    expect(copied.single, contains('Source'));
    expect(copied.single, contains('example.test/one.flac'));
    expect(find.text('Copied the track info'), findsOneWidget);
    await settleSnack(tester);
  });

  testWidgets('Copy location copies the address alone', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('Copy location'));
    await tester.tap(find.text('Copy location'));
    await tester.pumpAndSettle();
    expect(copied, ['https://example.test/one.flac']);
    await settleSnack(tester);
  });

  testWidgets('Show in queue leaves for the Queue', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('Show in queue'));
    await tester.tap(find.text('Show in queue'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneTrackInfo), findsNothing);
    expect(
      tester.widget<DemoPage>(find.byType(DemoPage)).section,
      Section.queue,
    );
  });

  testWidgets('the menu has both actions, anchored', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('More actions').last);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    final item = find.descendant(
      of: find.byWidgetPredicate((w) => w is PopupMenuItem),
      matching: find.text('Copy location'),
    );
    expect(item, findsOneWidget);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(copied, ['https://example.test/one.flac']);
    await settleSnack(tester);
  });

  testWidgets('a tablet has the sections side by side', (tester) async {
    await pumpPlayback(tester, playingTrack(), size: studioSize('800x1280'));
    await tester.tap(find.bySemanticsLabel('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track info'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneTrackInfo), findsNothing);
  });

  for (final size in ['320x568', '360x640', '412x915']) {
    testWidgets('no overflow at $size', (tester) async {
      await open(tester, size: size);
      expect(find.byType(PhoneTrackInfo), findsOneWidget);
      expectNoOverflow(tester, reason: size);
    });
  }
}
