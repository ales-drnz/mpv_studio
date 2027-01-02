<picture><img src="imgs/figures/banner.svg" width="100%" alt="MPV Studio. Audio player for every screen, built on mpv_audio_kit."></picture>

<p>
<a href="https://github.com/ales-drnz/mpv_studio/releases/latest"><picture><img src="imgs/figures/badge_release.svg" width="114" alt="release 0.6.6"></picture></a>
<a href="https://flutter.dev"><picture><img src="imgs/figures/badge_engine.svg" width="104" alt="Flutter 3.50"></picture></a>
<a href="LICENSE"><picture><img src="imgs/figures/badge_license.svg" width="120" alt="BSD-3-Clause"></picture></a>
<a href="https://github.com/ales-drnz/mpv_studio"><picture><img src="imgs/figures/badge_stars.svg" width="64" alt="Star"></picture></a>
<a href="https://discord.gg/g2Qf4Mq9MP"><picture><img src="imgs/figures/badge_discord.svg" width="86" alt="Discord"></picture></a>
<a href="https://www.patreon.com/cw/ales_drnz"><picture><img src="imgs/figures/badge_patreon.svg" width="86" alt="Patreon"></picture></a>
<a href="https://www.buymeacoffee.com/ales.drnz"><picture><img src="imgs/figures/badge_coffee.svg" width="136" alt="Buy Me a Coffee"></picture></a>
</p>

An audio player for your own music, wherever it is: on a media server, on a network share or on the device. It is also the reference app of [mpv_audio_kit](https://pub.dev/packages/mpv_audio_kit), so everything the engine can do has a place in it.

<p><a href="https://ales-drnz.github.io/mpv_studio/"><picture><img src="imgs/figures/link_try_it.svg" width="212" alt="Try it in your browser"></picture></a><a href="https://github.com/ales-drnz/mpv_studio/releases/latest"><picture><img src="imgs/figures/link_download.svg" width="136" alt="Download"></picture></a><a href="doc/guide.md"><picture><img src="imgs/figures/link_guide.svg" width="107" alt="Guide"></picture></a><a href="CHANGELOG.md"><picture><img src="imgs/figures/link_changelog.svg" width="140" alt="Changelog"></picture></a></p>

<a href="https://ales-drnz.github.io/mpv_studio/"><picture><img src="imgs/figures/playback.webp" width="100%" alt="Now Playing on a desktop: the cover, the waveform with its chapters, the spectrum and the meters"></picture></a>

---

## Features

<table>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_1.svg" width="28" align="absmiddle" alt=""></picture> One library</h3>
<p><picture><img src="imgs/figures/feature_1.svg" width="100%" alt="The sources of the Library: Jellyfin, Plex, a Samba share, the Lab for any URL, and local files. On the right the albums of the chosen server, filtered to lossless, each with its format"></picture></p>
<p>Jellyfin, Plex and Samba side by side, with your local files and any URL. Filter by lossless, hi-res, genre or year.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_2.svg" width="28" align="absmiddle" alt=""></picture> See the sound</h3>
<p><picture><img src="imgs/figures/feature_2.svg" width="100%" alt="The page of the track, with example values: a waveform with its chapters as a lane over it and an A-B loop around the chorus, the output spectrum from 20 Hz to 20 kHz, and the loudness: momentary, short-term and of the whole file"></picture></p>
<p>The waveform is the seekbar, with chapters and an A-B loop, and zooms down to the single sample. Spectrum, spectrogram, stereo image and loudness follow the track live.</p>
</td>
</tr>
<tr></tr>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_3.svg" width="28" align="absmiddle" alt=""></picture> An effects rack</h3>
<p><picture><img src="imgs/figures/feature_3.svg" width="100%" alt="A chain of effects: the input, bass, compressor, treble and the output, with the compressor chosen. Beside it its computed transfer curve, from minus 60 to 0 dB, with a threshold of minus 18 dB, a ratio of 4 to 1 and a soft knee"></picture></p>
<p>Build a chain while the music plays: equalizer, compressor, crossfeed, convolution and the rest of the FFmpeg catalogue.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_4.svg" width="28" align="absmiddle" alt=""></picture> Know what you hear</h3>
<p><picture><img src="imgs/figures/feature_4.svg" width="100%" alt="The six steps of the signal path, from the source to the output, each with its format and a verdict. Here the volume changes the gain and the output runs at 48 kHz, so the verdict is: not bit-perfect, gain, resampling"></picture></p>
<p>The Engine page follows the signal from the file to the driver, and says which step alters it.</p>
</td>
</tr>
<tr></tr>
<tr>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_5.svg" width="28" align="absmiddle" alt=""></picture> The mpv console</h3>
<p><picture><img src="imgs/figures/feature_5.svg" width="100%" alt="The console: the log line of the audio output, then get volume and its answer, set volume 70, seek 30, and a command being typed that Tab completes to cycle mute"></picture></p>
<p>Type any mpv command, with autocomplete, a reference for each one and the live log of the engine.</p>
</td>
<td width="50%" valign="top">
<h3><picture><img src="imgs/figures/icon_6.svg" width="28" align="absmiddle" alt=""></picture> Fits any window</h3>
<p><picture><img src="imgs/figures/feature_6.svg" width="100%" alt="Three windows at one scale: a phone with tabs and a mini-player, a tablet with a navigation rail, a desktop with a sidebar, a side panel and the transport bar. Ctrl K opens the commands, Ctrl 1 to 8 the sections, the question mark the list of keys"></picture></p>
<p>From a phone to an ultrawide screen, dark or light, with a command palette and a shortcut for nearly everything.</p>
</td>
</tr>
</table>

---

## Install

Every build is on the [releases page](https://github.com/ales-drnz/mpv_studio/releases/latest).

| Platform&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; | Minimum&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; | Download |
| :--- | :--- | :--- |
| <picture><img src="imgs/figures/os_android.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Android | 7.0 (SDK 24) | An `.apk` for `arm64-v8a`, or one that adds `armeabi-v7a` and `x86_64` |
| <picture><img src="imgs/figures/os_apple.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;iOS | 15.6 | An unsigned `.ipa`, to install with AltStore or Sideloadly |
| <picture><img src="imgs/figures/os_apple.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;macOS | 12.0 | One app for Apple silicon and Intel, in a `.tar.gz` |
| <picture><img src="imgs/figures/os_windows.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Windows | 10 | A `.zip` for `x64` or `arm64`, to unpack and run |
| <picture><img src="imgs/figures/os_linux.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Linux | glibc 2.35 | A `.tar.gz` for `x64` or `arm64`, to unpack and run |
| <picture><img src="imgs/figures/os_web.svg" width="20" align="absmiddle" alt=""></picture>&nbsp;Web | Chrome or Edge 137 | Nothing: [open it](https://ales-drnz.github.io/mpv_studio/) |

The Windows and macOS builds are not signed, so the system may ask before it opens them the first time.

On Linux, `./install.sh` in the unpacked folder adds the app to the menu and gives its window an icon.

In the browser there is no Samba, no folder picker and no server on plain `http://`. The [guide](doc/guide.md#in-the-browser) says why.

---

## A look inside

### <picture><img src="imgs/figures/title_library_music.svg" width="28" align="absmiddle" alt=""></picture> Library

<picture><img src="imgs/figures/stream.webp" width="100%" alt="The Library: the albums of a Jellyfin server as a grid, with the filter for lossless on"></picture>

Each server keeps its own search, order and quality, and knows what you played. On a Samba share you browse the folders.

### <picture><img src="imgs/figures/title_tune.svg" width="28" align="absmiddle" alt=""></picture> Effects

<picture><img src="imgs/figures/effects.webp" width="100%" alt="The Effects page: a signal chain on the left, the editor of the chosen stage in the middle, the meters on the right"></picture>

Drag a node over the live spectrum, compare a chain with its bypass at the same loudness, hear one band alone, undo any change. Save the chains you like by name.

### <picture><img src="imgs/figures/title_memory.svg" width="28" align="absmiddle" alt=""></picture> Engine

<picture><img src="imgs/figures/engine.webp" width="100%" alt="The Engine page: output rate, buffer and CPU, the signal path with its verdict, the cache over time and the analysis of the track"></picture>

What the engine is doing now: the format at each step, the cache and the network on one time axis, the loudness of the file.

### <picture><img src="imgs/figures/icon_6.svg" width="28" align="absmiddle" alt=""></picture> On a phone

<table>
<tr>
<td width="25%"><picture><img src="imgs/figures/mobile-playback.webp" width="100%" alt="Now Playing on a phone"></picture></td>
<td width="25%"><picture><img src="imgs/figures/mobile-stream.webp" width="100%" alt="The Library on a phone"></picture></td>
<td width="25%"><picture><img src="imgs/figures/mobile-queue.webp" width="100%" alt="The Queue on a phone"></picture></td>
<td width="25%"><picture><img src="imgs/figures/mobile-effects.webp" width="100%" alt="The Effects on a phone"></picture></td>
</tr>
</table>

The same app, with tabs at the bottom and Now Playing full screen.

---

## Documentation

- [Guide](doc/guide.md): every section of the app, one by one
- [Building from source](doc/building.md): requirements, commands and the web build
- [Privacy](PRIVACY.md) and [security](SECURITY.md): what stays on the device, and what the app connects to
- [CHANGELOG](CHANGELOG.md)

---

## Built with

<picture><img src="imgs/figures/ecosystem.svg" width="100%" alt="dart_jellyfin and dart_plex talk to the media servers, dart_smb2 to the Samba share and mpv_audio_kit plays the sound. MPV Studio puts them in one app for Android, iOS, macOS, Windows, Linux and the web"></picture>

[mpv_audio_kit](https://pub.dev/packages/mpv_audio_kit), [dart_jellyfin](https://pub.dev/packages/dart_jellyfin), [dart_plex](https://pub.dev/packages/dart_plex) and [dart_smb2](https://pub.dev/packages/dart_smb2) are on pub.dev, and work on their own in any app. The source of MPV Studio shows them at work.

---

## License

BSD-3-Clause ([LICENSE](LICENSE)). The app bundles libmpv (LGPL, version 3 or later), libsmb2 (LGPL, version 2.1 or later) and other works under their own licenses. The [guide](doc/guide.md#licenses) lists them, and so does the app under Settings, Advanced, Open source licenses.

Jellyfin, Plex and Samba are trademarks of their respective owners. MPV Studio is not affiliated with them.

If you like the app, you can support the work on [Patreon](https://www.patreon.com/cw/ales_drnz) or [Buy Me a Coffee](https://www.buymeacoffee.com/ales.drnz).

<p><a href="https://ales-drnz.com"><picture><img src="imgs/figures/foot_author.svg" width="50%" alt="Alessandro Di Ronza"></picture></a><a href="https://claude.com/claude-code"><picture><img src="imgs/figures/foot_claude.svg" width="50%" alt="Made with Claude"></picture></a></p>
