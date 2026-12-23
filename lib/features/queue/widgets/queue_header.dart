import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

/// Whether folders can be picked here: file_selector has no folder picker
/// on iOS (or the web).
bool get canPickFolder =>
    !kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;
