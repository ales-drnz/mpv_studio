import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/features/settings/engine_options_check.dart';
import 'package:mpv_studio/features/settings/licenses_panel.dart';

void main() {
  group('checkEngineOptions', () {
    test('a line without "=" is an error that says how to write it', () {
      final issues = checkEngineOptions('# note\n\nvolume-max 150');
      expect(issues, hasLength(1));
      expect(issues.single.line, 3);
      expect(issues.single.error, isTrue);
      expect(issues.single.message, 'Missing "=": write volume-max=150');
      expect((issues.single.start, issues.single.end), (0, 14));
    });

    test('a yes/no option with another value is an error on the value', () {
      final issues = checkEngineOptions('replaygain-clip=maybe');
      expect(issues.single.message, 'replaygain-clip takes yes or no');
      expect((issues.single.start, issues.single.end), (16, 21));
      expect(checkEngineOptions('replaygain-clip=no'), isEmpty);
    });

    test('a name Settings sets is a warning that names where', () {
      final issues = checkEngineOptions(
        'audio-buffer=0.25',
        setElsewhere: (n) =>
            n == 'audio-buffer' ? 'Output › Output buffer (300 ms)' : null,
      );
      expect(issues.single.error, isFalse);
      expect(
        issues.single.message,
        'Also set in Output › Output buffer (300 ms). This line wins',
      );
      expect((issues.single.start, issues.single.end), (0, 12));
    });

    test('a name set twice warns on the later line', () {
      final issues = checkEngineOptions('speed=1.0\nspeed=1.5');
      expect(issues.single.line, 2);
      expect(issues.single.message, 'Also set on line 1. This line wins');
    });

    test('comments, blank lines and good lines pass', () {
      expect(
        checkEngineOptions('# x=\n\n  demuxer-max-bytes = 256MiB'),
        isEmpty,
      );
      expect(checkEngineOptions('=1').single.error, isTrue);
      expect(checkEngineOptions('Volume=1').single.error, isTrue);
    });

    test('parse, count and the fix line', () {
      expect(parseEngineOptions('# c\na = 1\n\nb=2'), [('a', '1'), ('b', '2')]);
      expect(engineOptionLines('a=1\n\n# c\n'), 2);
      expect(fixLinesText([4]), 'Fix line 4 to apply');
      expect(fixLinesText([4, 6]), 'Fix lines 4 and 6 to apply');
      expect(fixLinesText([2, 4, 6]), 'Fix lines 2, 4 and 6 to apply');
    });
  });

  group('licenseName', () {
    test('reads the license from its wording', () {
      expect(licenseName('mpv: LGPL-2.1-or-later\n...'), 'LGPL-2.1-or-later');
      expect(
        licenseName('GNU LESSER GENERAL PUBLIC LICENSE Version 2.1 ...'),
        'LGPL-2.1',
      );
      expect(
        licenseName(
          'licensed under the GNU Lesser General Public License, '
          'version 2.1 or later.',
        ),
        'LGPL-2.1-or-later',
      );
      expect(
        licenseName('Apache License\nVersion 2.0, January 2004'),
        'Apache-2.0',
      );
      expect(
        licenseName('Permission is hereby granted, free of charge'),
        'MIT',
      );
      expect(
        licenseName(
          'Redistribution and use in source and binary forms ... '
          'Neither the name of',
        ),
        'BSD-3',
      );
      expect(
        licenseName('Redistribution and use in source and binary forms'),
        'BSD-2',
      );
      expect(licenseName("This software is provided 'as-is'"), 'Zlib');
      expect(licenseName('whatever'), 'Other');
    });

    test('natives first, then Dart packages; short names for the list', () {
      const ff = LicensedPackage('FFmpeg', ['x: LGPL-2.1-or-later']);
      expect(ff.native, isTrue);
      expect(ff.licenseShort, 'LGPL-2.1+');
      expect(ff.source, 'https://ffmpeg.org/download.html');
      const gr = LicensedPackage('go_router', ['MIT']);
      expect(gr.native, isFalse);
      expect(gr.source, 'https://pub.dev/packages/go_router');
      expect(gr.role, 'Dart package');
    });
  });
}
