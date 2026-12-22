# MPV Studio

#### Cross-platform audio player built on mpv_audio_kit.

[![](https://img.shields.io/badge/built%20with-mpv__audio__kit-orange.svg?style=for-the-badge)](https://pub.dev/packages/mpv_audio_kit)
[![](https://img.shields.io/badge/Flutter-3.47+-blue.svg?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![](https://img.shields.io/github/stars/ales-drnz/mpv_studio?style=for-the-badge&logo=github&logoColor=white)](https://github.com/ales-drnz/mpv_studio)
[![](https://img.shields.io/discord/1485588004029333516?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/g2Qf4Mq9MP)
[![](https://img.shields.io/badge/Patreon-F96854?style=for-the-badge&logo=patreon&logoColor=white)](https://www.patreon.com/cw/ales_drnz)
[![](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/ales.drnz)

<table>
<tr>
<td valign="middle" width="90"><img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/assets/mpv_studio.png" width="70" alt="logo"></td>
<td valign="middle"><b>MPV Studio</b> is the reference app for the <a href="https://pub.dev/packages/mpv_audio_kit"><code>mpv_audio_kit</code></a> engine: an audio player with an effects rack, live visualizers, Jellyfin, Plex and Samba streaming, an engine inspector and an mpv console. It fits any window, from a phone to an ultrawide desktop, in dark or light.</td>
</tr>
</table>

**[Try it in your browser](https://ales-drnz.github.io/mpv_studio/)**: the full app, with libmpv running as WebAssembly. Best in Chrome or Edge.

---

## Platforms

| Platform  | Minimum | Architectures |
| :--- | :--- | :--- |
| **Android** | 7.0 (SDK 24) | arm64-v8a, armeabi-v7a, x86_64 |
| **iOS** | 15.6 | arm64, x86_64 |
| **macOS** | 12.0 | arm64, x86_64 |
| **Windows**| 10 | arm64, x86_64 |
| **Linux** | glibc 2.31 (Ubuntu 20.04, Debian 11) | aarch64, x86_64 |
| **Web** | Chrome or Edge 137 (WebAssembly) | wasm32 |

In the browser a few things are not available:

- **Samba**: a web page cannot open an SMB connection.
- **`http://` addresses**: the HTTPS page blocks them as mixed content (only the machine itself is allowed: `localhost`, `127.0.0.1`, `::1`). Use the server's `https://` address.
- **Add folder**: pick or drop the files instead.

---

## Contents

- [Guide](#guide)
  - [1. Now Playing](#1-now-playing)
  - [2. Library](#2-library)
  - [3. Queue](#3-queue)
  - [4. Effects](#4-effects)
  - [5. Engine](#5-engine)
  - [6. Settings](#6-settings)
  - [7. Console](#7-console)
  - [8. Lab](#8-lab)
  - [9. Desktop and mobile](#9-desktop-and-mobile)
  - [10. Building from source](#10-building-from-source)
- [License](#license)
- [Project background](#project-background)

---

## Guide

The sidebar groups the sections under **Listen** (Now Playing, Library, Queue), **Process** (Effects) and **Tools** (Engine, Console, Lab), with Settings at its foot; Ctrl+1 to Ctrl+8 open them in that order. On wide windows the transport bar runs along the whole window, the status bar under it shows the signal path from the decoded format to the audio driver, and a side panel (Ctrl+I) keeps Up next, the track info and the chapters in view. Ctrl+K opens the command palette: the sections, every command with its key, the server's albums and tracks, the settings by name, and mpv commands after `>`.

### 1. Now Playing

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/playback.gif" width="100%">
</p>

The cover, the title and the technical chips (format, rate, channels, loudness, how the track is delivered) across the top, then:

- **Waveform**: the seekbar, with zoom, follow, an A-B loop with a repeat count, and the chapters as a lane over it. It fills in as a network track decodes.
- **Spectrum**: a precise real-time curve, for all channels or one, with its FFT settings.
- **PPM**: the stereo peak meter with held peaks and clip lights.
- **Loudness**: momentary, short-term and integrated, live.

Speed and pitch, with presets from 0.5x to 2x, and the volume sit in the transport bar.

---

### 2. Library

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/stream.gif" width="100%">
</p>

A column of sources, Jellyfin, Plex and Samba, each with its state, its views and their counts: Songs, Albums, Artists, Playlists, Favourites and Recently added.

- Albums as a grid or as rows, with the format each one is in, and quick filters: Lossless, Hi-res, Favourites, Genre and Year.
- Search, order and quality are kept per server. Playback is reported back to the server.
- **Samba**: browse a share. The password is kept in the system keychain.
- **Open URL** (Ctrl+U) plays any address.

---

### 3. Queue

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/queue.gif" width="100%">
</p>

A table of what plays next, grouped by where it came from, with the format the engine read for each entry and whether it played, was skipped or failed (and why).

- Several entries at once (Ctrl or Shift click, Ctrl+A): Play next, Move, Save as playlist, Remove.
- Find in queue (Ctrl+F), drag to reorder, Remove duplicates and Shuffle once, each with its undo.

---

### 4. Effects

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/effects.gif" width="100%">
</p>

A signal chain you edit while the music plays: a wire of live tiles, each with its meters, and an inspector for the stage picked.

- Quick editors for the 18-band equalizer, compressor, bass, treble, sub boost, stereo width, crossfeed, clarity and loudness; beyond those, the whole lavfi catalog, convolution with a bundled or your own impulse response, headphones that place stereo, 5.1 or 7.1 speakers around your head, and raw lavfi stages, from a browser with search, categories and what each filter does.
- An EQ node to drag over the live spectrum, the compressor's transfer curve, presets and A/B.
- Every change undoes and redoes (Ctrl+Z, Ctrl+Shift+Z). Chains are saved by name; a global bypass compares the chain on and off.

---

### 5. Engine

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/engine.gif" width="100%">
</p>

What the engine is doing right now:

- the state, the library builds and the uptime, with Freeze (F) and Copy diagnostics
- output rate, buffer, buffer ahead, underruns and CPU
- the signal path, with its verdict (bit-perfect or what alters it) and a link from each step to its setting
- cache, prefetch and network on one time axis
- the waveform and loudness scans

---

### 6. Settings

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/settings.gif" width="100%">
</p>

| Group | What it holds |
| :--- | :--- |
| **General** | Theme, the session and resume |
| **Playback** | Playback, volume, audio tracks, the steps of the controls, files and languages |
| **Loudness** | Normalization, ReplayGain and downmix |
| **Output** | Device, driver, passthrough, the resampler and the output's state |
| **Network** | Connection, streaming, cache, demuxer and the quality of each media server |
| **Visuals** | The visualizers and cover art |
| **Advanced** | Logging, raw engine options, restart, reset, backup and about |

A search finds any setting; Modified and Needs restart filter the list, and every change undoes and redoes. The raw engine options are an editor that checks each line as it is typed. Settings read only at startup apply with **Restart player**, which keeps the queue and the position.

**Open source licenses**, under Advanced, opens as a page inside Settings: the license texts of every Dart package and, from libmpv-r20 on, those of the bundled libmpv, which `mpv_audio_kit` registers: mpv, FFmpeg and the libraries they link, each under its own license. libmpv as built by [libmpv-scripts](https://github.com/ales-drnz/libmpv-scripts) is LGPL, version 3 or later; the `README.txt` of its release's `licenses.zip` names the sources it was built from. The app also bundles libsmb2 (LGPL, version 2.1 or later) through `dart_smb2` on Android, iOS, macOS, Windows and Linux: the page lists it under libsmb2, with where the source of that build is and the texts of its COPYING and of the LGPL 2.1, and lists under OpenSSL the license (Apache 2.0) of the libcrypto linked into it.

---

### 7. Console

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/console.gif" width="100%">
</p>

An mpv command console with the live engine log since launch.

- The log as a table of time, level, module and message, with counts per level, a module filter and a search with case and regular expressions that finds without filtering.
- A command line with a catalog, autocomplete and mpv's own quoting rules; a side panel with the reference for the command being typed, the history with pins, and watches of live values.
- Commands that change what plays keep the app's controls in step. Credentials in URLs never show in the log.

---

### 8. Lab

<p align="center">
  <img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/lab.gif" width="100%">
</p>

A workbench for the engine's network side, in three tools:

- **Streams**: reference streams in every common codec, grouped by what they test, with filters (Live, HLS, Lossless, Chapters). One URL field plays any address with its own user agent, headers and chunk size (`Media.httpHeaders`, `Media.httpChunkSize`). The side panel probes the stream playing: demuxer, codec, formats, live bitrate, cache, the ICY title and the headers sent.
- **Resolver**: `setSourceResolver` renewing signed links that expire. Turn on the expiry and the first link fails, so the retry (`isRetry`) fetches a fresh one; every call shows in a table.
- **Live PCM**: a signal generated in Dart and played as raw PCM.

Any resolver plugs in the same way, for example one that finds the audio behind a web page:

```dart
final cache = <String, String>{};

await player.setSourceResolver((request) async {
  final page = request.media.extras?['pageUrl'] as String?;
  if (page == null) return null; // not ours: keep the URL
  if (!request.isRetry && cache[page] != null) return cache[page];
  final direct = await myExtractor.audioUrlFor(page); // your extractor
  return cache[page] = direct;
});

await player.open(Media('page:track-42', extras: {
  'pageUrl': 'https://media.example/watch/track-42',
  'title': 'My track',
}));
```

---

### 9. Desktop and mobile

<table>
<tr>
<td width="25%"><img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/mobile-playback.gif" width="100%" alt="Now Playing on a phone"></td>
<td width="25%"><img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/mobile-stream.gif" width="100%" alt="Library on a phone"></td>
<td width="25%"><img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/mobile-queue.gif" width="100%" alt="Queue on a phone"></td>
<td width="25%"><img src="https://raw.githubusercontent.com/ales-drnz/mpv_studio/main/imgs/mobile-effects.gif" width="100%" alt="Effects on a phone"></td>
</tr>
</table>

| Window | Layout |
| :--- | :--- |
| **Phone** | Tabs for Library, Queue, Effects and More; Now Playing full screen from the mini-player; the Android back button |
| **Tablet, phone in landscape** | A navigation rail |
| **Desktop** | A collapsible sidebar, the transport and status bars, the side panel, right-click menus and keyboard shortcuts (press **?** or **F1** for the list) |

The theme is dark, light or follows the system. On first launch Now Playing (on a phone, the Library) shows how to start, until something is queued.

---

### 10. Building from source

#### 10.1 Requirements

- **Flutter** 3.47 or newer (3.47.4 or newer for iOS).
- The toolchain for your target: Xcode for Apple, the Android SDK and NDK, or the desktop build tools for Linux and Windows.
- **Linux**: `libsecret-1-dev` to build. At runtime, ALSA, plus PipeWire or PulseAudio when installed. To save the Samba password you need a secret service such as GNOME Keyring or KWallet; without one it is kept for the session only.

#### 10.2 Run

```bash
flutter pub get
flutter run -d macos        # or windows, linux, <android-device>, <ios-device>
```

Build a release with `flutter build <platform>`.

For the browser:

```bash
flutter run -d chrome --wasm --cross-origin-isolation
flutter build web --wasm --no-web-resources-cdn
```

The page must be cross-origin isolated. Where the server cannot send the COOP and COEP headers, as on GitHub Pages, `web/coi-serviceworker.js` adds them.

While the app depends on `mpv_audio_kit` by path, get the library's web files by running `scripts/update_libmpv.sh <release>` (for example `scripts/update_libmpv.sh r20`) in its checkout.

#### 10.3 Continuous integration

GitHub Actions analyzes the code on the oldest supported Flutter and on the current stable, checks formatting, runs the widget and golden tests, and builds the Linux app, an Android APK and the web app, checking with `tool/web_smoke.sh` that the web app boots in Chromium, on every push to main and every pull request. Pushes to main also build Windows, macOS and iOS. That workflow publishes nothing: each run keeps its Linux, Android, Windows and macOS builds as artifacts for a week. A separate workflow, `pages.yml`, makes the same web build and publishes it on GitHub Pages.

---

## License

The code of MPV Studio is BSD-3-Clause ([LICENSE](LICENSE)). The app bundles libmpv through `mpv_audio_kit` (LGPL, version 3 or later, from libmpv-r20 on) and libsmb2 through `dart_smb2` (LGPL, version 2.1 or later, with OpenSSL's libcrypto, Apache 2.0, inside it), each under its own license.

`web/coi-serviceworker.js` is coi-serviceworker v0.1.7 by Guido Zuidhof and contributors, under the MIT license (see [web/coi-serviceworker.LICENSE](web/coi-serviceworker.LICENSE)).

`assets/models/general.rnnn` and `speech.rnnn` are the `mp` and `sh` models of [rnnoise-models](https://github.com/GregorR/rnnoise-models) by Gregor Richards, whose README says they are not subject to copyright.

---

## Project background

The app was implemented through the use of Claude Code.

---

*Developed by Alessandro Di Ronza*
