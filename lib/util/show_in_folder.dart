import 'show_in_folder_io.dart'
    if (dart.library.js_interop) 'show_in_folder_web.dart'
    as impl;

/// Opens the system's file manager on [path] (selected where it can);
/// null where there is none (the web, a phone).
Future<void> Function(String path)? get showInFolder => impl.showInFolder;
