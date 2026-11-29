import 'memory_in_use_io.dart'
    if (dart.library.js_interop) 'memory_in_use_web.dart'
    as impl;

/// The memory the app holds, in bytes (its resident set); null where the
/// platform cannot say (the web).
int Function()? get memoryInUse => impl.memoryInUse;
