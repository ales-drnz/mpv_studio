import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/param_meta.dart';
import 'package:mpv_studio/generated/filter_catalog.dart';

/// The tracks of the whole numbers.
void main() {
  final asetrate = kFilterCatalog.singleWhere((d) => d.name == 'asetrate');
  final rate = asetrate.params.whereType<IntParam>().single;

  test('the track of Set rate covers the rates of music', () {
    expect(intRange(rate, const AsetrateEffect()), (8000, 192000));
    expect(paramUnit(rate, const AsetrateEffect()), 'Hz');
  });

  test('the ends and the default of a track are values the filter takes', () {
    for (final d in kFilterCatalog) {
      for (final p in d.params.whereType<IntParam>()) {
        final (lo, hi) = intRange(p, d.create());
        final name = '${d.name}.${p.name}';
        expect(lo, inInclusiveRange(p.min, p.max), reason: name);
        expect(hi, inInclusiveRange(p.min, p.max), reason: name);
        expect(p.def, inInclusiveRange(lo, hi), reason: name);
      }
    }
  });
}
