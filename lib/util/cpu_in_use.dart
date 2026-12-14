import 'cpu_in_use_io.dart'
    if (dart.library.js_interop) 'cpu_in_use_web.dart'
    as impl;

/// The processor time the app has used so far, all its threads, and how
/// many cores share it; null where the platform cannot say.
({Duration used, int cores})? Function()? get cpuTime => impl.cpuTime;
