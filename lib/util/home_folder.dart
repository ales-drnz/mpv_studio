import 'home_folder_io.dart'
    if (dart.library.js_interop) 'home_folder_web.dart'
    as impl;

/// The user's home folder, to write `~` for it; null where there is none
/// (the web).
String? homeFolder() => impl.homeFolder();
