import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/effects/board/browser_parts.dart';
import 'package:mpv_studio/features/effects/board/stage_browser_model.dart';
import 'package:mpv_studio/features/effects/rack_catalog.dart';

/// The browser's search, its categories and the result in focus.
void main() {
  late StageBrowserModel model;
  setUp(() {
    recentStages.value = const [];
    model = StageBrowserModel();
  });
  tearDown(() {
    model.dispose();
    recentStages.value = const [];
  });

  test('without a search everything shows, the featured first', () {
    expect(model.results, hasLength(kRackCatalog.length));
    expect(model.results.first, kFeaturedCatalog.first);
    expect(
      model.categories.map((c) => c.$2).fold(0, (a, b) => a + b),
      kRackCatalog.length,
    );
  });

  test('a search starts over: all categories, the first result', () {
    model
      ..pick('Dynamics')
      ..move(2);
    expect(model.focus, 2);
    model.query.text = ' BASS ';
    expect((model.category, model.focus), (null, 0));
    expect(model.q, 'bass');
    expect(model.results, isNotEmpty);
    expect(browserName(model.focused!), 'Bass');
  });

  test('the focus stays among the results', () {
    model.query.text = 'bass';
    model.move(-5);
    expect(model.focus, 0);
    model.move(999);
    expect(model.focused, model.results.last);
    model.query.text = 'nothing is called this';
    expect(model.focused, isNull);
    model.move(1);
    expect(model.focus, 0);
  });

  test('a stage added lately comes first, once, six at most', () {
    for (final d in kRackCatalog.take(7)) {
      noteRecent(d);
    }
    noteRecent(kRackCatalog[3]);
    expect(recentStages.value, hasLength(6));
    expect(recentStages.value.first, kRackCatalog[3].name);
    expect(recentStages.value.toSet(), hasLength(6));
    model.pick(StageBrowserModel.recent);
    expect(
      model.results.map((d) => d.name).toSet(),
      containsAll(recentStages.value),
    );
  });

  test('a stage that cannot run as it is comes in off', () {
    expect(stageOf(descriptorNamed('arnndn')!).enabled, isFalse);
    expect(stageOf(kFeaturedCatalog.first).enabled, isTrue);
  });

  test('the title keeps its own letters around what matches', () {
    String text(String t, String q) => matchedTitle(t, q).toPlainText();
    expect(text('Bass', 'as'), 'Bass');
    expect(matchedTitle('Bass', 'as').children, hasLength(3));
    expect(matchedTitle('Bass', 'x').children, hasLength(1));
    expect(matchedTitle('Bass', '').children, hasLength(1));
  });
}
