import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/licenses_panel.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/studio/app_info.dart';
import 'package:mpv_studio/studio/app_licenses.dart';

import '../support/layout_harness.dart';
import 'settings_page_test.dart' show pumpSettings, tapVisible;

void main() {
  setUpAll(loadStudioFonts);
  tearDown(LicenseRegistry.reset);

  testWidgets('Open source licenses opens the license page, with the texts '
      'registered for libmpv', (tester) async {
    // What mpv_audio_kit registers at MpvAudioKit.ensureInitialized.
    LicenseRegistry.addLicense(
      () => Stream.value(
        const LicenseEntryWithLineBreaks(['libmpv'], 'libmpv for web: LGPL'),
      ),
    );
    await pumpSettings(tester, size: '412x915');
    await tester.tap(find.text('Advanced').first);
    await tester.pumpAndSettle();
    expect(find.text(SettingsCatalog.licenses.title), findsOneWidget);

    await tapVisible(tester, find.text('View'));
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text(appName), findsWidgets);
    expect(find.text(appVersion), findsOneWidget);
    // The page reads the registry outside the fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('libmpv'), findsWidgets);
  });

  testWidgets('licenses that fail to load say so and try again', (
    tester,
  ) async {
    var calls = 0;
    Future<List<LicensedPackage>> load() async {
      if (++calls == 1) throw StateError('no registry');
      return const [
        LicensedPackage('FFmpeg', ['FFmpeg: LGPL-2.1-or-later']),
      ];
    }

    await pumpStudio(tester, Scaffold(body: LicensesPanel(load: load)));
    await tester.pump();
    expect(find.text("Couldn't read the licenses"), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text("Couldn't read the licenses"), findsNothing);
    expect(find.text('LGPL-2.1-or-later'), findsOneWidget);
  });

  testWidgets('no licenses at all says so', (tester) async {
    await pumpStudio(
      tester,
      Scaffold(body: LicensesPanel(load: () async => const [])),
    );
    await tester.pump();
    expect(find.text('No licenses found'), findsOneWidget);
  });

  test(
    'the bundled libsmb2, OpenSSL and Roboto Mono carry their licenses',
    () async {
      registerAppLicenses();
      final entries = await LicenseRegistry.licenses.toList();
      String textOf(String package) => entries
          .singleWhere((e) => e.packages.contains(package))
          .paragraphs
          .map((p) => p.text)
          .join(' ');
      final smb = textOf('libsmb2');
      expect(smb, contains('GNU Lesser General Public License'));
      expect(smb, contains('https://github.com/ales-drnz/libsmb2-scripts'));
      expect(smb, contains('Version 2.1, February 1999'));
      expect(smb, contains('Libsmb2 components fall under separate licences'));
      expect(textOf('OpenSSL'), contains('libcrypto'));
      expect(textOf('OpenSSL'), contains('Apache License'));
      expect(textOf('Roboto Mono'), contains('Apache License, Version 2.0'));
    },
  );

  test('search finds the licenses', () {
    expect(searchSettings('licence').first, SettingsCatalog.licenses);
    expect(searchSettings('open source').first, SettingsCatalog.licenses);
  });
}
