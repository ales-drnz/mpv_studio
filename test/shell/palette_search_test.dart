import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/shell/palette_search.dart';
import 'package:mpv_studio/ui/commands.dart';

/// A source that answers when the test says so.
class _Source extends PaletteSource {
  _Source(this.scope, {this.size});

  @override
  final PaletteScope scope;

  @override
  final int? size;

  final asked = <String>[];
  final _answers = <Completer<PaletteGroup?>>[];

  @override
  Future<PaletteGroup?> search(String query) {
    asked.add(query);
    _answers.add(Completer());
    return _answers.last.future;
  }

  void answer(int i, List<String> titles) => _answers[i].complete(
    PaletteGroup('Found', [
      for (final t in titles) PaletteItem(title: t, run: () {}),
    ]),
  );

  void fail(int i) => _answers[i].completeError(StateError('offline'));
}

/// The palette's search without its widgets: the rest before the sources
/// are asked, answers that come late, the scope, and the row picked.
void main() {
  late CommandRegistry registry;
  late PaletteSearch search;
  late List<String> ran;

  List<String> titles() => [
    for (final r in search.rows)
      switch (r) {
        PaletteHeading(:final group) => '# ${group.title}',
        PaletteEntry(:final item) => item.title,
        PaletteOption(:final choice) => '- ${choice.label}',
      },
  ];

  StudioCommand command(
    String id,
    String label, {
    bool enabled = true,
    SingleActivator? shortcut,
    List<PaletteChoice> Function()? choices,
  }) => StudioCommand(
    id: id,
    label: label,
    shortcut: shortcut,
    choices: choices,
    isEnabled: () => enabled,
    run: () => ran.add(id),
  );

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    ran = [];
    registry = CommandRegistry()
      ..register(command(paletteCommandId, 'Search or run a command'))
      ..register(command('a', 'Play next', enabled: false))
      ..register(
        command(
          'b',
          'Play or pause',
          shortcut: const SingleActivator(LogicalKeyboardKey.space),
        ),
      )
      ..register(
        command(
          'c',
          'Play mode',
          choices: () => [
            PaletteChoice('one', selected: true, run: () => ran.add('one')),
            PaletteChoice('all', selected: false, run: () => ran.add('all')),
          ],
        ),
      );
    search = PaletteSearch(registry);
  });

  tearDown(() {
    search.dispose();
    registry.dispose();
  });

  testWidgets('the sources are asked once, when the query rests', (
    tester,
  ) async {
    final source = _Source(PaletteScope.library);
    registry.registerSource(source);
    search.search(text: 'p');
    await tester.pump(const Duration(milliseconds: 100));
    search.search(text: ' pl ');
    expect(search.asking, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    expect(source.asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 20));
    expect(source.asked, ['pl']);
    source.answer(0, ['Plum']);
    await tester.pump();
    expect(titles(), contains('Plum'));
    expect(search.asking, isFalse);
  });

  testWidgets('an answer to an earlier query is dropped', (tester) async {
    final source = _Source(PaletteScope.library);
    registry.registerSource(source);
    search.search(text: 'one');
    await tester.pump(PaletteSearch.debounce);
    search.search(text: 'two');
    await tester.pump(PaletteSearch.debounce);
    expect(source.asked, ['one', 'two']);
    source.answer(1, ['New']);
    await tester.pump();
    source.answer(0, ['Old']);
    await tester.pump();
    expect(titles(), ['# Found', 'New']);
    expect(search.asking, isFalse);
  });

  testWidgets('a source that fails leaves the others to answer', (
    tester,
  ) async {
    final bad = _Source(PaletteScope.library);
    final good = _Source(PaletteScope.settings);
    registry
      ..registerSource(bad)
      ..registerSource(good);
    search.search(text: 'zz');
    await tester.pump(PaletteSearch.debounce);
    bad.fail(0);
    await tester.pump();
    expect(search.asking, isTrue);
    good.answer(0, ['Found it']);
    await tester.pump();
    expect(titles(), ['# Found', 'Found it']);
    expect(search.asking, isFalse);
  });

  testWidgets('the scope says who is asked, and ">" always asks mpv', (
    tester,
  ) async {
    final library = _Source(PaletteScope.library);
    final mpv = _Source(PaletteScope.mpv);
    registry
      ..registerSource(library)
      ..registerSource(mpv);
    search.search(text: '>play', scope: PaletteScope.library);
    expect(titles(), isEmpty);
    await tester.pump(PaletteSearch.debounce);
    library.answer(0, []);
    await tester.pump();
    mpv.answer(0, ['play']);
    await tester.pump();
    expect(titles(), ['# Found', 'play']);
    // Out of the scope again, its answer goes.
    search.search(text: 'play');
    await tester.pump(PaletteSearch.debounce);
    library.answer(1, []);
    await tester.pump();
    expect(mpv.asked, ['>play']);
    expect(titles(), isEmpty);
  });

  testWidgets('disposed while a source answers, it says nothing', (
    tester,
  ) async {
    final source = _Source(PaletteScope.library);
    registry.registerSource(source);
    final other = PaletteSearch(registry)..search(text: 'x');
    await tester.pump(PaletteSearch.debounce);
    other.dispose();
    source.answer(0, ['Late']);
    await tester.pump();
  });

  test('"?" lists the commands with a key, never the palette itself', () {
    search.search(text: '?');
    expect(titles(), ['# Shortcuts', 'Play or pause']);
    search.search(text: '');
    expect(titles(), ['# Commands', 'Play next', 'Play or pause', 'Play mode']);
    expect(search.shown, 3);
    registry.registerSource(_Source(PaletteScope.mpv, size: 40));
    expect(search.total, 43);
    search.stop();
  });

  test('the first entry that can run is picked, the rest passed over', () {
    search.search(text: 'play');
    expect(search.index, 2);
    search.move(-1);
    expect(titles()[search.index], 'Play mode');
    search.move(1);
    expect(titles()[search.index], 'Play or pause');
    search.stop();
  });

  test('choices open in place and run', () {
    search.search(text: 'play mode');
    final done = <VoidCallback>[];
    search.activate(1, done.add);
    expect(titles(), ['# Commands', 'Play mode', '- one', '- all']);
    expect(done, isEmpty);
    search.activate(3, done.add);
    done.single();
    expect(ran, ['all']);
    search.activate(1, done.add);
    expect(titles(), ['# Commands', 'Play mode']);
    search.stop();
  });

  test('neither a heading nor a disabled entry runs', () {
    search.search(text: '');
    final done = <VoidCallback>[];
    search
      ..activate(0, done.add)
      ..activate(1, done.add)
      ..activate(99, done.add);
    expect(done, isEmpty);
    search.stop();
  });
}
