import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/queue/entry_ref.dart';
import 'package:mpv_studio/features/queue/queue_filter.dart';
import 'package:mpv_studio/features/queue/queue_keys.dart';
import 'package:mpv_studio/features/queue/queue_picks.dart';
import 'package:mpv_studio/features/queue/queue_totals.dart';

void main() {
  Media song(String uri, {String? title, String? artist, int? ms}) => Media(
    uri,
    extras: {'title': ?title, 'artist': ?artist, 'durationMs': ?ms},
  );

  group('the filter', () {
    final items = [
      song('/a.flac', title: 'Kveld', artist: 'Nordlys'),
      song('/b.flac', title: 'Paper Lanterns'),
      song('/c.flac', title: 'Northern', artist: 'Kveldulf'),
    ];

    test('keeps what the title or the artist holds, in any case', () {
      expect(QueueFilter(' kVeld ').rowsOf(items, const {}), [0, 2]);
      expect(QueueFilter('nothing').rowsOf(items, const {}), isEmpty);
    });

    test('spaces alone are no filter', () {
      expect(QueueFilter('  ').isOn, isFalse);
      expect(QueueFilter('  ').rowsOf(items, const {}), [0, 1, 2]);
    });
  });

  group('the picks', () {
    test('a Ctrl click brings the selected entry along, once', () {
      final p = QueuePicks()..toggleBeside(1, 3);
      expect(p.inOrder, [1, 3]);
      p.toggleBeside(1, 1);
      expect(p.inOrder, [3]);
      // On the selected entry itself it lets go of it.
      p.toggleBeside(1, 3);
      p.toggleBeside(1, 1);
      expect(p.isEmpty, isTrue);
    });

    test('a Shift click runs over the rows shown, either way', () {
      final p = QueuePicks()..toggle(9);
      const rows = [0, 2, 5, 7];
      p.pickRun(rows, anchor: 5, index: 0);
      expect(p.inOrder, [0, 2, 5]);
      p.pickRun(rows, anchor: 2, index: 7);
      expect(p.inOrder, [2, 5, 7]);
      p.pickRun(rows, anchor: 4, index: 5);
      expect(p.inOrder, [5], reason: 'the anchor is hidden');
    });

    test('a narrower filter lets go of what it hides', () {
      final p = QueuePicks()..pickOnly([0, 1, 2, 3]);
      p.keepOnly([1, 3, 4]);
      expect(p.inOrder, [1, 3]);
    });
  });

  group('the keys', () {
    QueueKeyAction? press(
      LogicalKeyboardKey key, {
      List<int> rows = const [1, 3, 4],
      int? selected = 3,
      bool control = false,
      bool alt = false,
      bool shift = false,
      bool repeated = false,
      bool onButton = false,
      bool anyPicked = false,
      bool filtering = false,
    }) => queueKeyAction(
      key,
      held: (control: control, alt: alt, shift: shift),
      repeated: repeated,
      onButton: onButton,
      rows: rows,
      count: 6,
      selected: selected,
      anyPicked: anyPicked,
      filtering: filtering,
    );
    Matcher selects(int i) =>
        isA<SelectEntry>().having((a) => a.index, 'index', i);
    Matcher moves(int from, int to) => isA<MoveEntry>()
        .having((a) => a.from, 'from', from)
        .having((a) => a.to, 'to', to);

    const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown;
    const delete = LogicalKeyboardKey.delete, enter = LogicalKeyboardKey.enter;

    test('the arrows step over the hidden rows and stop at the ends', () {
      expect(press(down), selects(4));
      expect(press(up), selects(1));
      expect(press(down, selected: 4), selects(4));
      expect(press(up, selected: 1), selects(1));
      expect(press(LogicalKeyboardKey.home), selects(1));
      expect(press(LogicalKeyboardKey.end), selects(4));
      // From a hidden selection they start at the near end.
      expect(press(down, selected: 2), selects(1));
      expect(press(up, selected: null), selects(4));
      expect(press(down, onButton: true), selects(4));
      expect(press(down, rows: const []), isNull);
    });

    test('Alt moves the entry, but while a filter hides rows', () {
      expect(press(down, alt: true), moves(3, 4));
      expect(press(up, alt: true), moves(3, 2));
      expect(press(up, alt: true, selected: 0), isA<NoQueueKey>());
      expect(press(down, alt: true, selected: 5), isA<NoQueueKey>());
      expect(press(down, alt: true, filtering: true), isA<NoQueueKey>());
    });

    test('Delete takes one entry a press, or the picked ones', () {
      expect(press(delete), isA<RemoveEntry>());
      expect(press(delete, repeated: true), isA<NoQueueKey>());
      expect(press(delete, onButton: true), isNull);
      expect(press(delete, selected: 2), isNull, reason: 'it is hidden');
      expect(press(delete, anyPicked: true), isA<RemovePicks>());
      expect(press(LogicalKeyboardKey.backspace), isNull);
    });

    test('Enter plays, but on a button; the menu has two keys', () {
      expect(press(enter), isA<PlayEntry>());
      expect(press(LogicalKeyboardKey.numpadEnter), isA<PlayEntry>());
      expect(press(enter, onButton: true), isNull);
      expect(press(LogicalKeyboardKey.contextMenu), isA<OpenEntryMenu>());
      expect(press(LogicalKeyboardKey.f10), isNull);
      expect(press(LogicalKeyboardKey.f10, shift: true), isA<OpenEntryMenu>());
    });

    test('Ctrl+A picks all, Escape lets go only of a pick', () {
      expect(press(LogicalKeyboardKey.keyA, control: true), isA<PickAllRows>());
      expect(press(LogicalKeyboardKey.keyA), isNull);
      expect(
        press(LogicalKeyboardKey.escape, anyPicked: true),
        isA<ClearPicks>(),
      );
      expect(press(LogicalKeyboardKey.escape), isNull);
    });
  });

  test('an entry is found where it went, the nearest of its twins', () {
    final a = song('/a'), b = song('/b');
    expect(EntryRef(a, 1).resolve([b, a, a]), 1);
    expect(EntryRef(a, 1).resolve([a, b, b, a]), 0);
    expect(EntryRef(a, 5).resolve([a, b, a]), 2);
    expect(EntryRef(a, 0).resolve([b]), isNull);
  });

  test('the length counts what is known and how many are not', () {
    expect(
      lengthOf([song('/a', ms: 60000), song('/b'), song('/c', ms: 500)], {}),
      (const Duration(milliseconds: 60500), 1),
    );
  });
}
