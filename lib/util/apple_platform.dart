import 'package:flutter/foundation.dart';

/// Whether the app runs on macOS or iOS (or in a browser there), where
/// Command does what Ctrl does elsewhere.
bool get onApple =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;
