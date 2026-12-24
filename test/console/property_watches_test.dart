import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/property_watches.dart';

import 'console_fixture.dart';

/// The watches: read while kept, flashing as they change.
void main() {
  testWidgets('a change flashes for 600 ms, the first read does not', (
    tester,
  ) async {
    var now = DateTime(2026);
    final player = consolePlayer()..rawProperties['volume'] = '70';
    final watches = PropertyWatches(player, clock: () => now);
    addTearDown(watches.dispose);
    WatchItem volume() => watches.items.singleWhere((w) => w.name == 'volume');
    expect(volume().value, '…');

    watches.keep(true);
    await tester.pump();
    expect((volume().value, volume().changed), ('70', false));

    player.rawProperties['volume'] = '80';
    await tester.pump(PropertyWatches.every);
    await tester.pump();
    expect((volume().value, volume().changed), ('80', true));
    now = now.add(const Duration(milliseconds: 700));
    expect(volume().changed, isFalse);

    watches.keep(false);
    player.rawProperties['volume'] = '90';
    await tester.pump(const Duration(seconds: 1));
    expect(volume().value, '80');
  });

  testWidgets('none left to read tells nobody as it is kept', (tester) async {
    final watches = PropertyWatches(consolePlayer());
    addTearDown(watches.dispose);
    for (final w in watches.items) {
      watches.remove(w.name);
    }
    var told = 0;
    watches
      ..addListener(() => told++)
      ..keep(true);
    await tester.pump(const Duration(seconds: 1));
    expect(told, 0);
    watches.keep(false);
  });
}
