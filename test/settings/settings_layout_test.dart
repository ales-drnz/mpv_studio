import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/sections/connection_section.dart';
import 'package:mpv_studio/features/settings/sections/session_parts.dart';
import 'package:mpv_studio/features/settings/settings_catalog.dart';
import 'package:mpv_studio/features/settings/settings_page.dart';
import 'package:mpv_studio/shell/status_notes.dart';
import 'package:mpv_studio/ui/glyphs.dart';
import 'package:mpv_studio/ui/layout/layout.dart';
import 'package:mpv_studio/ui/tokens.dart';
import 'package:mpv_studio/ui/widgets/controls/board_rows.dart';
import 'package:mpv_studio/ui/widgets/meta_line.dart';
import 'package:mpv_studio/ui/widgets/section_body.dart';

import '../support/layout_harness.dart';
import 'studio_fakes.dart';

/// Where Settings puts what it shows: the states the search and the
/// filters leave in the middle of the panel, the counts at the heading's
/// right edge, the editor's buttons under its field, the lock-screen
/// editor as wide and as inset as the cards, the filter chips' counts on
/// their labels' baseline, the licenses waiting in the viewer's middle.
void main() {
  setUpAll(loadStudioFonts);

  Future<SettingsHarness> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    bool phone = false,
  }) async {
    final h = await SettingsHarness.create(live: true);
    final notes = StatusNotes();
    addTearDown(notes.dispose);
    await pumpStudio(
      tester,
      Scaffold(
        body: StatusNotesScope(
          notes: notes,
          child: TransportPresence(
            barShown: true,
            child: h.wrap(const SettingsPage()),
          ),
        ),
      ),
      size: size,
      input: phone ? InputMode.touch : InputMode.pointer,
      padding: phone ? phoneInsets(size) : EdgeInsets.zero,
    );
    await tester.pump(const Duration(milliseconds: 300));
    return h;
  }

  Future<void> end(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 9));

  /// Opens [section] of the open group, a page of its own.
  Future<void> page(WidgetTester tester, String section) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('settings-outline')),
        matching: find.bySemanticsLabel(section),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The content panel's heading bar: as wide as the panel.
  Rect headingBar(WidgetTester tester, String text) => tester.getRect(
    find.ancestor(of: find.text(text), matching: find.byType(Container)).first,
  );

  void centredUnder(WidgetTester tester, String title, Rect panel) {
    final c = inked(tester, find.text(title)).center;
    expect(c.dx, moreOrLessEquals(panel.center.dx, epsilon: 2));
  }

  testWidgets('a search with no match says so in the middle of the panel', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(EditableText).first, 'zzqx');
    await tester.pump(const Duration(milliseconds: 300));
    final bar = headingBar(tester, 'Results');
    centredUnder(tester, 'No setting matches', bar);
    final title = tester.getRect(find.text('No setting matches'));
    // Well down from the heading, not tucked under it.
    expect(title.top, greaterThan(bar.bottom + 150));
    await end(tester);
  });

  testWidgets('the filters with nothing to show say why, centred', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Needs restart')).first);
    await tester.pump(const Duration(milliseconds: 300));
    centredUnder(
      tester,
      'Nothing waits for a restart',
      headingBar(tester, 'Results'),
    );
    await end(tester);
  });

  testWidgets('the heading keeps its counts at its right edge', (tester) async {
    await pump(tester, size: const Size(1920, 1080));
    final text = find.byWidgetPredicate(
      (w) => w is MetaLine && w.parts.first.endsWith(' sections'),
    );
    final counts = tester.getRect(text);
    final bar = tester.getRect(
      find.ancestor(of: text, matching: find.byType(Container)).first,
    );
    expect(counts.right, moreOrLessEquals(bar.right - 24, epsilon: 1));
    await end(tester);
  });

  testWidgets('the engine options buttons end under the field', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    await page(tester, SettingsSections.engineOptions);
    final field = tester.getRect(
      find
          .ancestor(
            of: find.byType(EditableText).last,
            matching: find.byType(Stack),
          )
          .first,
    );
    final apply = tester.getRect(
      find.ancestor(
        of: find.text('Apply on restart'),
        matching: find.byType(BoardTextButton),
      ),
    );
    expect(apply.right, moreOrLessEquals(field.right, epsilon: 2));
    await end(tester);
  });

  testWidgets('the lock-screen editor is as wide and inset as the cards', (
    tester,
  ) async {
    await pump(tester, size: const Size(1920, 1080));
    await page(tester, SettingsSections.session);
    // The page's card, under the heading that names it.
    final section = tester
        .getRect(
          find
              .ancestor(
                of: find.text('Shown controls'),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is ConstrainedBox &&
                      w.constraints.maxWidth == kSettingsCard,
                ),
              )
              .first,
        )
        .deflate(8);
    final shown = tester.getRect(find.text('Shown controls'));
    // The labels run the card's width, 8 in on each side.
    expect(shown.left, section.left);
    final play = tester.getRect(
      find.ancestor(
        of: find.text('Play'),
        matching: find.byType(ShownActionTile),
      ),
    );
    expect(play.left, section.left - 8);
    expect(play.right, section.right + 8);
    await end(tester);
  });

  Rect card(WidgetTester tester, String section) => tester.getRect(
    find.byWidgetPredicate((w) => w is SettingsGroup && w.label == section),
  );

  testWidgets('a wide panel shows the whole group in two columns', (
    tester,
  ) async {
    await pump(tester, size: const Size(1920, 1080));
    await tester.tap(find.bySemanticsLabel(RegExp('^Playback')).first);
    await tester.pump(const Duration(milliseconds: 400));
    final first = card(tester, SettingsSections.playback);
    final track = card(tester, SettingsSections.volume);
    expect(track.left, first.right + kSettingsGap);
    expect(track.top, first.top);
    expect(first.width, moreOrLessEquals(track.width, epsilon: 0.1));
    // 24 from the panel's edge, as on the left.
    expect(track.right, 1920 - 24);
    await end(tester);
  });

  testWidgets('the outline brings a card of the wide panel into view', (
    tester,
  ) async {
    await pump(tester, size: const Size(1920, 620));
    await tester.tap(find.bySemanticsLabel(RegExp('^Network')).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(card(tester, SettingsSections.demuxer).top, greaterThan(620));
    for (final s in [SettingsSections.demuxer, SettingsSections.connection]) {
      await page(tester, s);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(card(tester, s).top, inInclusiveRange(0, 200), reason: s);
    }
    await end(tester);
  });

  testWidgets('a note stands at the edge of the rows\' names', (tester) async {
    final h = await SettingsHarness.create(live: true);
    await pumpStudio(
      tester,
      Scaffold(
        body: h.wrap(
          settingsRows(
            const SingleChildScrollView(child: ConnectionSection(web: true)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.getRect(find.textContaining('In a browser')).left,
      tester.getRect(find.text('Network timeout')).left,
    );
    await end(tester);
  });

  double baseline(WidgetTester tester, Finder text) {
    final p = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    final d = p.getDryBaseline(p.constraints, TextBaseline.alphabetic)!;
    return p.localToGlobal(Offset(0, d)).dy;
  }

  testWidgets('a filter chip sets its count on its label\'s baseline', (
    tester,
  ) async {
    await pump(tester);
    final label = find.text('Modified');
    final count = find
        .descendant(
          of: find.ancestor(of: label, matching: find.byType(Row)).first,
          matching: find.byType(Text),
        )
        .last;
    expect(
      baseline(tester, count),
      moreOrLessEquals(baseline(tester, label), epsilon: 0.01),
    );
    await end(tester);
  });

  testWidgets('on a phone the restart chip, on, keeps its icon in sight', (
    tester,
  ) async {
    await pump(tester, size: const Size(412, 915), phone: true);
    final chip = find.bySemanticsLabel(RegExp('^Needs restart'));
    await tester.tap(chip.first);
    await tester.pump(const Duration(milliseconds: 300));
    final icon = tester.widget<GlyphIcon>(
      find.descendant(
        of: find
            .ancestor(
              of: find.text('Needs restart'),
              matching: find.byType(Row),
            )
            .last,
        matching: find.byType(GlyphIcon),
      ),
    );
    expect(icon.color, Tokens.onAccentContainer);
    // And the empty list says why, across the middle of the page.
    final title = inked(
      tester,
      find.text('Nothing waits for a restart'),
    ).center;
    expect(title.dx, moreOrLessEquals(206, epsilon: 2));
    await end(tester);
  });

  testWidgets('the licenses wait in the middle of the viewer', (tester) async {
    addTearDown(LicenseRegistry.reset);
    LicenseRegistry.reset();
    final never = StreamController<LicenseEntry>();
    addTearDown(never.close);
    LicenseRegistry.addLicense(() => never.stream);
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Advanced')).first);
    await tester.pump(const Duration(milliseconds: 400));
    await page(tester, SettingsSections.about);
    await tester.ensureVisible(find.text('View'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('View'));
    await tester.pump(const Duration(milliseconds: 400));
    final waiting = find.text('Reading the licenses…');
    final viewer = tester.getRect(
      find.ancestor(of: waiting, matching: find.byType(Expanded)).first,
    );
    final at = inked(tester, waiting).center;
    expect(at.dx, moreOrLessEquals(viewer.center.dx, epsilon: 2));
    expect(at.dy, greaterThan(viewer.top + 100));
    await end(tester);
  });
}

/// Where [text]'s glyphs are drawn: a text given the width of its box
/// may set them anywhere in it.
Rect inked(WidgetTester tester, Finder text) {
  final p = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final n = p.text.toPlainText().length;
  final boxes = p.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: n),
  );
  final r = boxes.map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b));
  return r.shift(p.localToGlobal(Offset.zero));
}
