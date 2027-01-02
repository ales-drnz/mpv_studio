import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../generated/filter_catalog.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';

/// A model file of the user's own, for a file-backed filter.
class ModelFilePicker extends StatelessWidget {
  final FilterDescriptor d;
  final AudioEffect e;

  /// The stage with the model picked, switched on.
  final ValueChanged<AudioEffect> onPick;
  final ValueChanged<String> onError;
  const ModelFilePicker({
    super.key,
    required this.d,
    required this.e,
    required this.onPick,
    required this.onError,
  });

  Future<void> _choose(StringParam p) async {
    final XFile? file;
    try {
      file = await openFile();
    } on Object catch (err) {
      onError('The file picker could not open: $err');
      return;
    }
    if (file == null) return;
    onPick(d.setEnabled(p.set(e, file.path), true));
  }

  @override
  Widget build(BuildContext context) {
    final p = d.params
        .whereType<StringParam>()
        .where((p) => p.name == d.fileParam)
        .firstOrNull;
    if (p == null) return const SizedBox.shrink();
    final cur = p.get(e);
    return SettingTile(
      title: 'Model file',
      description: cur.isEmpty
          ? 'No file selected'
          : cur.split(RegExp(r'[/\\]')).last,
      trailing: TextButton.icon(
        onPressed: () => _choose(p),
        icon: const StudioIcon(Icons.folder_open_rounded, size: 16),
        label: const Text('Choose'),
        style: TextButton.styleFrom(
          foregroundColor: Tokens.accent,
          textStyle: Tokens.label,
        ),
      ),
    );
  }
}
