import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What came of [saveText].
enum SaveOutcome {
  /// Written to the file the user chose.
  saved,

  /// Put on the clipboard: the system has no save dialog to ask with.
  copied,

  /// The user gave no place.
  cancelled,
}

/// Whether [saveText] asks for a file here. A phone has no save dialog:
/// the text goes to the clipboard there, to paste or share from.
bool get savesToFile =>
    kIsWeb ||
    (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS);

/// Hands [contents] to the user as a file named [name], or on the
/// clipboard where [savesToFile] is false. Throws when it cannot write.
Future<SaveOutcome> saveText({
  required String name,
  required String contents,
  required XTypeGroup type,
  required String mimeType,
}) async {
  if (!savesToFile) {
    await Clipboard.setData(ClipboardData(text: contents));
    return SaveOutcome.copied;
  }
  final at = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [type],
  );
  if (at == null) return SaveOutcome.cancelled;
  await XFile.fromData(
    Uint8List.fromList(utf8.encode(contents)),
    mimeType: mimeType,
    name: name,
  ).saveTo(at.path);
  return SaveOutcome.saved;
}
