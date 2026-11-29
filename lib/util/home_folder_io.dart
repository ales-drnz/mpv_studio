import 'dart:io';

String? homeFolder() =>
    Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
