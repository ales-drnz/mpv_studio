import 'dart:io';

int Function()? get memoryInUse =>
    () => ProcessInfo.currentRss;
