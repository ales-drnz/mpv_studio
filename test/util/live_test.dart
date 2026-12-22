import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/util/reactive.dart';

void main() {
  late StreamController<int?> source;
  late int builds;
  int? shown;

  setUp(() {
    source = StreamController<int?>.broadcast(sync: true);
    builds = 0;
  });
  tearDown(() => source.close());

  Widget live({bool visible = true, int? initial = 1}) => TickerMode(
    enabled: visible,
    child: Live<int?>(
      stream: source.stream,
      initial: initial,
      builder: (context, v) {
        builds++;
        shown = v;
        return const SizedBox();
      },
    ),
  );

  testWidgets('builds for a new value, not for the same one again', (t) async {
    await t.pumpWidget(live());
    expect((builds, shown), (1, 1));
    source.add(1);
    await t.pump();
    expect(builds, 1);
    source.add(2);
    await t.pump();
    expect((builds, shown), (2, 2));
  });

  testWidgets('a hidden page asks for no frame, and catches up', (t) async {
    await t.pumpWidget(live());
    await t.pumpWidget(live(visible: false));
    final before = builds;
    source.add(7);
    expect(t.binding.hasScheduledFrame, isFalse);
    await t.pump();
    expect(builds, before);
    await t.pumpWidget(live());
    expect(shown, 7);
  });

  testWidgets('a value that goes away is shown as gone', (t) async {
    await t.pumpWidget(live(initial: 5));
    source.add(null);
    await t.pump();
    expect(shown, isNull);
  });
}
