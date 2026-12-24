import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

// The noise models the app bundles. mpv opens files, not assets, so each
// is played from a copy in the temp folder, which a restart can empty.

const _assets = ['assets/models/general.rnnn', 'assets/models/speech.rnnn'];

/// Where the copy of the bundled model [asset] is; the asset itself on
/// the web, which has no files.
String modelCopy(String asset) => kIsWeb
    ? asset
    : '${Directory.systemTemp.path}/mpv_studio_models/${asset.split('/').last}';

/// The bundled model that [path] is a copy of, null for another file. An
/// update can move the temp folder (iOS), so the folder's own name counts.
String? modelAssetOf(String path) => _assets
    .where((a) => path.endsWith('/mpv_studio_models/${a.split('/').last}'))
    .firstOrNull;

/// Copies the bundled model [asset] to a file mpv can open.
Future<String> materializeModel(String asset) async {
  final data = await rootBundle.load(asset);
  final file = File(modelCopy(asset));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
  return file.path;
}
