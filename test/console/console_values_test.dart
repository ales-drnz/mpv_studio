import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/console/console_runner.dart';
import 'package:mpv_studio/features/console/console_values.dart';

import '../queue/queue_fake.dart';

/// How the Console writes what mpv answers.
void main() {
  test('numbers: groups of three past four digits, no trailing zeros', () {
    expect(numberText('70.000000'), '70');
    expect(numberText('1000'), '1000');
    expect(numberText('-1234567'), '-1 234 567');
    expect(numberText('0.250000'), '0.25');
    expect(numberText('yes'), 'yes');
  });

  test('watches: each in its unit', () {
    expect(watchValue('time-pos', '59.999'), '1:00.00');
    expect(watchValue('time-pos', '61.5'), '1:01.50');
    expect(
      watchValue(
        'audio-params',
        '{"format":"s16","samplerate":44100,"channel-count":2}',
      ),
      's16 44.1 kHz 2ch',
    );
    expect(watchValue('audio-params', 'broken'), 'broken');
    expect(watchValue('demuxer-cache-duration', '9.96'), '10.0 s');
    expect(watchValue('cache-buffering-state', '40'), '40 %');
    expect(watchValue('volume', null), '—');
    expect(watchValue('path', ''), '""');
  });

  test('suggestions: empty lists and strings differ', () {
    expect(suggestionValue('x', 'Key/value list', ''), '—');
    expect(suggestionValue('x', 'String', ''), '""');
    expect(suggestionValue('x', 'Double', '2.500000'), '2.5');
  });

  test('answers in a few words', () {
    String of(String t) => answerSummary(ConsoleResult.output(t));
    expect(of('x = {"a":1,"b":2}'), 'returned a map, 2 keys');
    expect(of('x = [1,2,3]'), 'returned a list, 3 items');
    expect(of('volume = 70'), 'volume = 70');
    expect(
      answerSummary(
        const ConsoleResult.error('af is owned by the effects chain'),
      ),
      'Refused by the engine: use Effects',
    );
    expect(
      of('path = smb2://me:secret@nas/a.flac'),
      'path = smb2://nas/a.flac',
    );
  });

  test('a property comes without the credentials in it', () async {
    final player = QueueFakePlayer();
    player.rawProperties['path'] =
        'https://me:secret@host/a?X-Plex-Token=abc&x=1';
    expect(
      await readProperty(player, 'path'),
      'https://host/a?X-Plex-Token=REDACTED&x=1',
    );
  });
}
