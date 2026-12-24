import 'package:flutter/foundation.dart';

/// One package of the licenses: its name, the texts that apply to it, and
/// what the app knows of it.
@immutable
class LicensedPackage {
  const LicensedPackage(this.name, this.texts);

  final String name;
  final List<String> texts;

  /// Part of the engine or bundled as a native library or font, rather
  /// than a Dart package.
  bool get native => kNativePackages.containsKey(name);

  String get text => texts.join('\n\n${'—' * 8}\n\n');

  /// The license as an SPDX-like name, read from the text.
  String get license => licenseName(texts.first);

  /// [license] short, for the list: "LGPL-2.1+".
  String get licenseShort => license.replaceAll('-or-later', '+');

  /// Where its source is.
  String get source =>
      kNativePackages[name]?.source ?? 'https://pub.dev/packages/$name';

  /// One line on how the app uses it.
  String get role => kNativePackages[name]?.role ?? 'Dart package';
}

/// The native libraries and fonts the licenses list, with how the app
/// uses each and where its source is; the Dart packages are on pub.dev.
const kNativePackages = <String, ({String role, String source})>{
  'libmpv': (
    role: 'The audio engine, loaded by mpv_audio_kit',
    source: 'https://github.com/ales-drnz/libmpv-scripts',
  ),
  'mpv': (
    role: 'The player inside libmpv',
    source: 'https://github.com/mpv-player/mpv',
  ),
  'FFmpeg': (
    role:
        'Linked dynamically by libmpv, used for decoding, resampling and '
        'the lavfi filters in Effects',
    source: 'https://ffmpeg.org/download.html',
  ),
  'libmpv-scripts': (
    role: 'The scripts that build libmpv',
    source: 'https://github.com/ales-drnz/libmpv-scripts',
  ),
  'libplacebo': (
    role: 'Linked by libmpv',
    source: 'https://code.videolan.org/videolan/libplacebo',
  ),
  'libsmb2': (
    role: 'The SMB client of dart_smb2 and libmpv',
    source: 'https://github.com/sahlberg/libsmb2',
  ),
  'OpenSSL': (
    role: 'Signs and encrypts for libsmb2',
    source: 'https://www.openssl.org/source/',
  ),
  'PipeWire': (
    role: 'The audio output on Linux',
    source: 'https://gitlab.freedesktop.org/pipewire/pipewire',
  ),
  'SpeexDSP': (
    role: 'Resampling, linked by libmpv',
    source: 'https://gitlab.xiph.org/xiph/speexdsp',
  ),
  'zlib': (role: 'Compression, linked by libmpv', source: 'https://zlib.net'),
  'bzip2': (
    role: 'Compression, linked by libmpv',
    source: 'https://sourceware.org/bzip2/',
  ),
  'XZ Utils': (
    role: 'Compression, linked by libmpv',
    source: 'https://tukaani.org/xz/',
  ),
  'libxml2': (
    role: 'Playlists and manifests, linked by libmpv',
    source: 'https://gitlab.gnome.org/GNOME/libxml2',
  ),
  'Mozilla CA certificates': (
    role: 'The certificates TLS trusts',
    source: 'https://curl.se/docs/caextract.html',
  ),
  'musl': (role: 'The C library of a build', source: 'https://musl.libc.org'),
  'mingw-w64-crt': (
    role: 'The Windows C runtime of libmpv',
    source: 'https://www.mingw-w64.org',
  ),
  'winpthreads': (
    role: 'Threads on Windows',
    source: 'https://www.mingw-w64.org',
  ),
  'llvm-runtimes': (
    role: 'The C++ runtime of libmpv',
    source: 'https://github.com/llvm/llvm-project',
  ),
  'Implib.so': (
    role: 'Loads libraries on demand',
    source: 'https://github.com/yugr/Implib.so',
  ),
  'emscripten': (
    role: 'The web build of libmpv',
    source: 'https://github.com/emscripten-core/emscripten',
  ),
  'Roboto': (
    role: 'The app font, bundled',
    source: 'https://github.com/googlefonts/roboto',
  ),
  'Roboto Mono': (
    role: 'The app monospace font, bundled',
    source: 'https://github.com/googlefonts/RobotoMono',
  ),
};

/// The license [text] is under, by its wording: "MIT", "BSD-3",
/// "Apache-2.0", "LGPL-2.1+"…; "Other" when none matches.
String licenseName(String text) {
  final t = text.toLowerCase();
  final head = t.length > 600 ? t.substring(0, 600) : t;
  final spdx = RegExp(
    r':\s*([a-z0-9.+-]*(?:lgpl|gpl|mit|bsd|apache|isc|zlib)[a-z0-9.+-]*)',
  ).firstMatch(head);
  if (spdx != null) {
    return spdx
        .group(1)!
        .toUpperCase()
        .replaceAll('-OR-LATER', '-or-later')
        .replaceAll('-ONLY', '-only')
        .replaceAll('APACHE', 'Apache')
        .replaceAll('ZLIB', 'Zlib');
  }
  bool has(String s) => t.contains(s);
  if (has('gnu lesser general public license')) {
    final v = has('version 3') ? '3.0' : '2.1';
    final later =
        has('or (at your option) any later version') ||
        has('$v or later') ||
        has('${v.substring(0, 1)} or later');
    return 'LGPL-$v${later ? '-or-later' : ''}';
  }
  if (has('gnu general public license')) {
    return has('version 3') ? 'GPL-3.0' : 'GPL-2.0';
  }
  if (has('apache license') && has('version 2.0')) return 'Apache-2.0';
  if (has('mozilla public license')) return 'MPL-2.0';
  if (has('permission is hereby granted, free of charge')) return 'MIT';
  if (has('redistribution and use in source and binary forms')) {
    return has('neither the name') || has('the names of its contributors')
        ? 'BSD-3'
        : 'BSD-2';
  }
  if (has('permission to use, copy, modify, and/or distribute')) return 'ISC';
  if (has("provided 'as-is'")) return 'Zlib';
  if (has('sil open font license')) return 'OFL-1.1';
  return 'Other';
}

/// Reads the licenses Flutter's registry holds: the Dart packages', the
/// libmpv texts mpv_audio_kit registers and the app's own.
Future<List<LicensedPackage>> loadLicensedPackages() async {
  final texts = <String, List<String>>{};
  await for (final entry in LicenseRegistry.licenses) {
    final text = entry.paragraphs
        .map((p) => '${'  ' * p.indent.clamp(0, 8)}${p.text}')
        .join('\n\n');
    for (final p in entry.packages) {
      (texts[p] ??= []).add(text);
    }
  }
  final out = [
    for (final MapEntry(:key, :value) in texts.entries)
      LicensedPackage(key, value),
  ];
  // The native libraries in the order the licenses name them in
  // [kNativePackages], then the Dart packages by name.
  final order = kNativePackages.keys.toList();
  out.sort((a, b) {
    if (a.native != b.native) return a.native ? -1 : 1;
    if (a.native) return order.indexOf(a.name) - order.indexOf(b.name);
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}
