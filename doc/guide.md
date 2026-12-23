# Guide

The sidebar groups the sections under **Listen** (Now Playing, Library, Queue), **Process** (Effects) and **Tools** (Engine, Console, Lab), with Settings at its foot; Ctrl+1 to Ctrl+8 open them in that order. On wide windows the transport bar runs along the whole window, the status bar under it shows the signal path from the decoded format to the audio driver, and a side panel (Ctrl+I) keeps Up next, the track info and the chapters in view. Ctrl+K opens the command palette: the sections, every command with its key, the server's albums and tracks, the settings by name, and mpv commands after `>`.

## <picture><img src="../imgs/figures/title_album.svg" width="28" align="absmiddle" alt=""></picture> Now Playing

<picture><img src="../imgs/figures/playback.webp" width="100%" alt="The Now Playing page"></picture>

The cover, the title and the technical chips (format, rate, channels, loudness, how the track is delivered) across the top, then:

- **Waveform**: the seekbar, with zoom, follow, an A-B loop with a repeat count, and the chapters as a lane over it. It fills in as a network track decodes.
- **Spectrum**: a precise real-time curve, for all channels or one, with its FFT settings.
- **PPM**: the stereo peak meter with held peaks and clip lights.
- **Loudness**: momentary, short-term and integrated, live.

Speed and pitch, with presets from 0.5x to 2x, and the volume sit in the transport bar.

---

## <picture><img src="../imgs/figures/title_library_music.svg" width="28" align="absmiddle" alt=""></picture> Library

<picture><img src="../imgs/figures/stream.webp" width="100%" alt="The Library page"></picture>

A column of sources, Jellyfin, Plex and Samba, each with its state, its views and their counts: Songs, Albums, Artists, Playlists, Favourites and Recently added.

- Albums as a grid or as rows, with the format each one is in, and quick filters: Lossless, Hi-res, Favourites, Genre and Year.
- Search, order and quality are kept per server. Playback is reported back to the server.
- **Samba**: browse a share. The password is kept in the system keychain.
- **Open URL** (Ctrl+U) plays any address.

---

## <picture><img src="../imgs/figures/title_queue_music.svg" width="28" align="absmiddle" alt=""></picture> Queue

<picture><img src="../imgs/figures/queue.webp" width="100%" alt="The Queue page"></picture>

A table of what plays next, grouped by where it came from, with the format the engine read for each entry and whether it played, was skipped or failed (and why).

- Several entries at once (Ctrl or Shift click, Ctrl+A): Play next, Move, Save as playlist, Remove.
- Find in queue (Ctrl+F), drag to reorder, Remove duplicates and Shuffle once, each with its undo.

---

## <picture><img src="../imgs/figures/title_tune.svg" width="28" align="absmiddle" alt=""></picture> Effects

<picture><img src="../imgs/figures/effects.webp" width="100%" alt="The Effects page"></picture>

A signal chain you edit while the music plays: a wire of live tiles, each with its meters, and an inspector for the stage picked.

- Quick editors for the 18-band equalizer, compressor, bass, treble, sub boost, stereo width, crossfeed, clarity and loudness; beyond those, the whole lavfi catalogue, convolution with a bundled or your own impulse response, headphones that place stereo, 5.1 or 7.1 speakers around your head, and raw lavfi stages, from a browser with search, categories and what each filter does.
- An EQ node to drag over the live spectrum, the compressor's transfer curve, presets and A/B.
- Every change undoes and redoes (Ctrl+Z, Ctrl+Shift+Z). Chains are saved by name; a global bypass compares the chain on and off.

---

## <picture><img src="../imgs/figures/title_memory.svg" width="28" align="absmiddle" alt=""></picture> Engine

<picture><img src="../imgs/figures/engine.webp" width="100%" alt="The Engine page"></picture>

What the engine is doing right now:

- the state, the library builds and the uptime, with Freeze (F) and Copy diagnostics
- output rate, buffer, buffer ahead, underruns and CPU
- the signal path, with its verdict (bit-perfect or what alters it) and a link from each step to its setting
- cache, prefetch and network on one time axis
- the waveform and loudness scans

---

## <picture><img src="../imgs/figures/title_terminal.svg" width="28" align="absmiddle" alt=""></picture> Console

<picture><img src="../imgs/figures/console.webp" width="100%" alt="The Console page"></picture>

An mpv command console with the live engine log since launch.

- The log as a table of time, level, module and message, with counts per level, a module filter and a search with case and regular expressions that finds without filtering.
- A command line with a catalogue, autocomplete and mpv's own quoting rules; a side panel with the reference for the command being typed, the history with pins, and watches of live values.
- Commands that change what plays keep the app's controls in step. Credentials in URLs never show in the log.

---

## <picture><img src="../imgs/figures/title_science.svg" width="28" align="absmiddle" alt=""></picture> Lab

<picture><img src="../imgs/figures/lab.webp" width="100%" alt="The Lab page"></picture>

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

## <picture><img src="../imgs/figures/title_settings.svg" width="28" align="absmiddle" alt=""></picture> Settings

<picture><img src="../imgs/figures/settings.webp" width="100%" alt="The Settings page"></picture>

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

**Open source licenses**, under Advanced, has the texts of every [license](#licenses).

---

## Windows and phones

| Window | Layout |
| :--- | :--- |
| **Phone** | Tabs for Library, Queue, Effects and More; Now Playing full screen from the mini-player; the Android back button |
| **Tablet, phone in landscape** | A navigation rail |
| **Desktop** | A collapsible sidebar, the transport and status bars, the side panel, right-click menus and keyboard shortcuts (press **?** or **F1** for the list) |

The theme is dark, light or follows the system. On first launch Now Playing (on a phone, the Library) shows how to start, until something is queued.

---

## In the browser

A few things are not available:

- **Samba**: a web page cannot open an SMB connection.
- **`http://` addresses**: the HTTPS page blocks them as mixed content (only the machine itself is allowed: `localhost`, `127.0.0.1`, `::1`). Use the server's `https://` address.
- **Add folder**: pick or drop the files instead.

---

## Licenses

**Open source licenses** opens as a page inside Settings: the license texts of every Dart package and those of the bundled libmpv, which `mpv_audio_kit` registers: mpv, FFmpeg and the libraries they link, each under its own license. libmpv as built by [libmpv-scripts](https://github.com/ales-drnz/libmpv-scripts) is LGPL, version 3 or later; the `README.txt` of its release's `licenses.zip` names the sources it was built from. The app also bundles libsmb2 (LGPL, version 2.1 or later) through `dart_smb2` on Android, iOS, macOS, Windows and Linux: the page lists it under libsmb2, with where the source of that build is and the texts of its COPYING and of the LGPL 2.1, and lists under OpenSSL the license (Apache 2.0) of the libcrypto linked into it.

`web/coi-serviceworker.js` is coi-serviceworker v0.1.7 by Guido Zuidhof and contributors, under the MIT license (see [web/coi-serviceworker.LICENSE](../web/coi-serviceworker.LICENSE)).

`assets/models/general.rnnn` and `speech.rnnn` are the `mp` and `sh` models of [rnnoise-models](https://github.com/GregorR/rnnoise-models) by Gregor Richards, whose README says they are not subject to copyright.
