import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:mpv_studio/features/effects/board/stage_preset_button.dart';
import 'package:mpv_studio/features/effects/bundled_models.dart';
import 'package:mpv_studio/features/effects/impulse_stages.dart';
import 'package:mpv_studio/features/effects/rack_controller.dart';
import 'package:mpv_studio/features/effects/stage_presets.dart';

import '../support/fake_engine.dart';

/// The noise models that come with the app: mpv opens files, not assets.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final copy = File(modelCopy('assets/models/general.rnnn'));
  void clear() {
    if (copy.existsSync()) copy.deleteSync();
  }

  setUp(clear);
  tearDown(clear);

  test('a preset of the board sets a model mpv can open', () async {
    final rack = RackController(FakeEngine([const ArnndnEffect(model: '')]));
    addTearDown(rack.dispose);
    final stage = rack.chain.stages.single;
    final general = stagePresetsOf(stage.effect).first;
    expect(general.name, 'General');

    expect(await setStage(rack, stage.id, general.apply), isTrue);
    final set = rack.chain.effects.single as ArnndnEffect;
    expect(set.model, copy.path);
    expect(copy.existsSync(), isTrue);
    // The button names it: the preset makes the stage it is.
    expect(general.apply(set), set);
  });

  test('a model whose copy the system cleared is copied out again', () async {
    final chain = [ArnndnEffect(model: copy.path)];
    expect(impulseFilesMissing(chain), isTrue);
    expect(await restoreImpulseFiles(chain), chain);
    expect(copy.existsSync(), isTrue);
    expect(impulseFilesMissing(chain), isFalse);
  });

  test('a copy in a temp folder that moved is found where it is now', () async {
    const chain = [
      ArnndnEffect(model: '/old/tmp/mpv_studio_models/general.rnnn'),
    ];
    expect(impulseFilesMissing(chain), isTrue);
    expect(await restoreImpulseFiles(chain), [ArnndnEffect(model: copy.path)]);
  });

  test('the asset an older version set becomes its copy', () async {
    const chain = [
      ArnndnEffect(model: 'assets/models/general.rnnn', enabled: false),
    ];
    expect(impulseFilesMissing(chain), isTrue);
    expect(await restoreImpulseFiles(chain), [
      ArnndnEffect(model: copy.path, enabled: false),
    ]);
  });

  test("the user's own model is left to them", () {
    const own = [ArnndnEffect(model: '/home/me/mine.rnnn')];
    expect(impulseFilesMissing(own), isFalse);
  });
}
