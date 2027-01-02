import 'dart:async';

import 'package:dart_smb2/dart_smb2.dart' show Smb2ErrorType, Smb2Exception;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/stream/samba/samba_login_store.dart';
import 'package:mpv_studio/features/stream/samba/samba_share.dart';
import 'package:mpv_studio/features/stream/samba/samba_tab.dart';
import 'package:mpv_studio/features/stream/widgets/account_button.dart';
import 'package:mpv_studio/features/stream/widgets/stream_form.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/layout_harness.dart';
import 'stream_fakes.dart';

void main() {
  setUpAll(loadStudioFonts);

  final tree = {
    '': const [
      SambaEntry(name: 'Jazz', isDirectory: true),
      SambaEntry(name: 'Rock', isDirectory: true),
    ],
    'Jazz': const [SambaEntry(name: 'blue.flac', isDirectory: false)],
    'Rock': const [SambaEntry(name: 'loud.mp3', isDirectory: false)],
  };

  late SambaLoginStore store;
  late FakeSecretStore secrets;

  Future<FakeShare> pumpSaved(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'samba.host': 'nas.local',
      'samba.share': 'Music',
      'samba.user': 'alex',
    });
    secrets = FakeSecretStore()..values[SambaLoginStore.passwordKey] = 'secret';
    store = SambaLoginStore(secrets: secrets);
    final share = FakeShare(tree);
    await pumpAt(
      tester,
      Scaffold(
        body: SambaTab(
          actions: actionsFor(StreamPlayer()),
          connector: (_, _) async => share,
          store: store,
        ),
      ),
      '1440x900',
    );
    return share;
  }

  testWidgets('disconnecting forgets the login even on a dead connection', (
    tester,
  ) async {
    final share = await pumpSaved(tester);
    expect(find.text('Jazz'), findsOneWidget);
    share.disconnectError = Exception('connection reset');
    await tester.tap(find.byType(AccountButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect from the share'));
    await tester.pumpAndSettle();
    expect(share.disconnected, isTrue);
    expect(find.text('Connect to Samba'), findsOneWidget);
    expect(await store.load(), isNull);
    expect(secrets.values, isEmpty);
  });

  testWidgets('a folder closed to the user keeps the login', (tester) async {
    final share = await pumpSaved(tester);
    share.gates['Jazz'] = Completer()
      ..future.ignore()
      ..completeError(
        const Smb2Exception('denied', type: Smb2ErrorType.accessDenied),
      );
    await tester.tap(find.text('Jazz'));
    await tester.pumpAndSettle();
    expect(find.text('This user may not open it.'), findsOneWidget);
    expect(find.text('Sign in again'), findsNothing);
    share.gates.remove('Jazz');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('blue'), findsOneWidget);
    expect((await store.load())?.host, 'nas.local');
  });

  testWidgets('the connections rest in the background, and wake after', (
    tester,
  ) async {
    final share = await pumpSaved(tester);
    void go(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    go([
      AppLifecycleState.resumed,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    expect(share.lifecycle, ['rest']);
    go([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(share.lifecycle, ['rest', 'wake']);
  });

  testWidgets('a folder that loads late does not replace a newer one', (
    tester,
  ) async {
    final share = await pumpSaved(tester);
    final slow = share.gates['Jazz'] = Completer<void>();
    await tester.tap(find.text('Jazz'));
    await tester.pump();
    await tester.tap(find.text('Rock'));
    await tester.pumpAndSettle();
    expect(find.text('Music/Rock'), findsOneWidget);

    slow.complete();
    await tester.pumpAndSettle();
    expect(find.text('Music/Rock'), findsOneWidget);
    expect(find.text('loud'), findsOneWidget);
    expect(find.text('blue'), findsNothing);
  });

  testWidgets('says when the keychain cannot keep the password', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final failing = SambaLoginStore(secrets: FakeSecretStore(failing: true));
    await pumpAt(
      tester,
      Scaffold(
        body: SambaTab(
          actions: actionsFor(StreamPlayer()),
          connector: (_, _) async => throw Exception('host down'),
          store: failing,
        ),
      ),
      '360x780',
    );
    expect(find.textContaining('no system keychain'), findsNothing);
    await tester.enterText(find.widgetWithText(StreamTextField, 'Host'), 'nas');
    await tester.enterText(
      find.widgetWithText(StreamTextField, 'Share (optional)'),
      'Music',
    );
    await failing.save(
      const SambaLogin(host: 'nas', share: 'Music', password: 'pw'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Password not saved: no system keychain.'),
      findsOneWidget,
    );
    expectNoOverflow(tester);
  });

  testWidgets('without a share the host lists its own, a tap opens one', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final opened = <String>[];
    await pumpAt(
      tester,
      Scaffold(
        body: SambaTab(
          actions: actionsFor(StreamPlayer()),
          connector: (l, _) async {
            opened.add(l.share);
            return FakeShare(tree);
          },
          lister: (l, _) async => ['Films', 'Music'],
          store: SambaLoginStore(secrets: FakeSecretStore()),
        ),
      ),
      '1440x900',
    );
    await tester.enterText(find.byType(TextFormField).first, 'nas.local');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.widgetWithText(ActionChip, 'Music'));
    await tester.pumpAndSettle();
    expect(opened, ['Music']);
    expect(find.text('Jazz'), findsOneWidget);
  });
}
