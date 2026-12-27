# Guide

This page goes through the app one section at a time. The sidebar has them in three groups: **Listen** with Now Playing, Library and Queue, **Process** with Effects, and **Tools** with Engine and Console. Settings are at its foot. Ctrl+1 to Ctrl+7 open the sections in that order.

On a wide window, three more parts stay in view:

- The transport bar runs along the whole window, with the controls, the speed and the volume.
- The status bar under it shows the signal path, from the decoded format to the audio driver.
- The side panel (Ctrl+I) shows what plays next, the track info and the chapters.

Ctrl+K opens the command palette. It finds the sections, every command with its key, the settings, and the albums and tracks of your server. Type `>` first to run an mpv command.

<picture><img src="../imgs/figures/palette.webp" width="100%" alt="The command palette: an album found and played, then the Effects page opened by name"></picture>

The first time, the window has one large shape that opens your files, or takes them dropped on it. Under it you can pick a folder, connect a server or play a demo stream.

## <picture><img src="../imgs/figures/title_album.svg" width="28" align="absmiddle" alt=""></picture> Now Playing

<picture><img src="../imgs/figures/playback.webp" width="100%" alt="The Now Playing page"></picture>

The cover and the title are at the top, with the format, the rate, the channels and the loudness of the track. Below them:

- **Waveform**: this is the seekbar. You can zoom it down to the single sample, set an A-B loop with a number of repeats, and see the chapters above it. Zoomed in, it runs under the playhead while the track plays, and close to the samples it becomes an oscilloscope. A track from the network fills in as it is decoded.
- **Spectrum**: a precise curve in real time, for all the channels or for one. It can hold its peaks until you clear them, and be tilted by 3 or 4.5 dB per octave around 1 kHz, so that music looks level. The tilt is always written beside it, and at 0 the curve shows the true levels.
- **Spectrogram**: the sound you just heard, with time from left to right and the frequencies from bottom to top, on a logarithmic or linear scale. The lighter the grey, the louder the sound.
- **Stereo**: how wide the sound is, and the correlation of the two channels over the last 600 ms. At +1 the channels are the same, and under 0 they cancel each other in mono. In silence there is no value.
- **Level**: the average level (RMS) and the sample peak of the two channels on one bar, with clip lights. On desktop, figures beside it give the highest peak, the highest true peak and the RMS. The highest levels stay until the next track or a click.
- **Loudness**: momentary, short-term and integrated, live. Its view draws them over time with the target. The measure starts over at a jump, a new track or a change of the chain, and the drawing has a gap there.

Speed and pitch are in the transport bar, with presets from 0.5x to 2x. The keys 0 to 9 go to the start and to each tenth of the track.

When the connection drops, the track keeps its place and goes on from there once the server is back. A line at the top says why it waits and when the next attempt is due, and **Try now** does not wait for it. Settings, under Network, choose for how long the app tries again.

---

## <picture><img src="../imgs/figures/title_library_music.svg" width="28" align="absmiddle" alt=""></picture> Library

<picture><img src="../imgs/figures/stream.webp" width="100%" alt="The Library page"></picture>

The column on the left has your sources: the Lab, then Jellyfin, Plex and Samba. Under each server are its songs, albums, artists, playlists, favourites and what was added recently, with their counts.

- Albums show as a grid or as rows, each with its format. Quick filters keep only what is lossless, hi-res or a favourite, or one genre or year.
- Each server keeps its own search, order and quality, and is told what you play.
- **Samba** lets you browse a share by folder. The password stays in the system keychain.
- Ctrl+U goes to the address field of the Lab, which plays any URL.

---

## <picture><img src="../imgs/figures/title_science.svg" width="28" align="absmiddle" alt=""></picture> Lab

<picture><img src="../imgs/figures/lab.webp" width="100%" alt="The Lab page"></picture>

The Lab is the first source of the Library. It plays any address and is where you try the network side of the engine. It has three tools:

- **Streams** has example streams in every common codec, grouped by what they test. You can play an address of your own with its user agent, headers and chunk size. The side panel shows what the engine knows of the stream: codec, formats, bitrate, cache, title and the headers sent.
- **Resolver** shows how `setSourceResolver` renews a signed link that has expired. Turn on the expiry and the first link fails, then the second try gets a new one. A table lists every call.
- **Live PCM** plays a signal made in Dart as raw PCM.

You can use a resolver of your own in the same way. This one finds the audio behind a web page:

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

## <picture><img src="../imgs/figures/title_queue_music.svg" width="28" align="absmiddle" alt=""></picture> Queue

<picture><img src="../imgs/figures/queue.webp" width="100%" alt="The Queue page"></picture>

A table of what plays next, grouped by where it came from. Each entry shows its format, and whether it played, was skipped or failed, with the reason.

- Select several entries with Ctrl or Shift and a click, or all with Ctrl+A. You can play them next, move them, remove them or save them as a playlist. The playlist holds no tokens or passwords: the app signs in when it opens one.
- Drag an entry to move it, and press Ctrl+F to find one.
- Remove the duplicates or shuffle the queue once. Both can be undone.

---

## <picture><img src="../imgs/figures/title_tune.svg" width="28" align="absmiddle" alt=""></picture> Effects

<picture><img src="../imgs/figures/effects.webp" width="100%" alt="The Effects page"></picture>

Effects are a chain of stages that you build while the music plays. Each stage has its own meters, and the one you choose opens in the editor.

- The common effects have quick editors: an 18-band equalizer, a compressor, bass, treble, sub boost, stereo width, crossfeed, clarity and loudness.
- The browser has the rest of the FFmpeg catalogue, by category and with a search. It says what each filter does, and takes a filter written by hand too.
- **Convolution** plays the sound through a recorded room, yours or one of those in the app. **Headphones** places stereo, 5.1 or 7.1 speakers around your head.
- On desktop the main parameters are knobs: drag up or down, hold Shift for a fine turn, double-click to reset, or type the value.
- Drag a node of the equalizer over the live spectrum, start from a preset, or compare two versions with A/B.
- **Match level** compares fairly, since the louder of two sounds seems the better one. It measures the loudness before and after the chain, on the same few seconds, and plays the louder side lower: the chain or its bypass, and the A or the B of a stage. The figure in dB is what it takes off, and a dash means that it is still measuring. Your volume and your chain stay as they are.
- **Hold to listen** plays only the frequencies that a band works on, after the whole chain, for as long as you hold the button, Space or Enter. It is never saved with the chain.
- Every change can be undone (Ctrl+Z) and redone (Ctrl+Shift+Z). Save a chain by name, or bypass it to hear the track without effects.

---

## <picture><img src="../imgs/figures/title_memory.svg" width="28" align="absmiddle" alt=""></picture> Engine

<picture><img src="../imgs/figures/engine.webp" width="100%" alt="The Engine page"></picture>

This page shows what the engine is doing now:

- The output rate, the buffer, the underruns and the CPU.
- The signal path. It says whether the sound is bit-perfect or what alters it, and each step links to its setting.
- The cache, the next track and the network, on one time axis.
- The progress of the waveform and of the loudness scan.

Press F to freeze the page. **Copy diagnostics** copies the values, for example for a bug report.

---

## <picture><img src="../imgs/figures/title_terminal.svg" width="28" align="absmiddle" alt=""></picture> Console

<picture><img src="../imgs/figures/console.webp" width="100%" alt="The Console page"></picture>

Type any mpv command and see the live log of the engine, from the moment the app started.

- The log is a table with the time, the level, the module and the message. You can filter it by level or module, and search it by text or regular expression.
- The command line completes what you type and follows mpv's own rules for quotes.
- The side panel has the reference of the command you are typing, the history, where you can pin commands, and the values you choose to watch.
- A command that changes what plays keeps the controls of the app in step.
- Credentials in a URL never show in the log.

---

## <picture><img src="../imgs/figures/title_settings.svg" width="28" align="absmiddle" alt=""></picture> Settings

<picture><img src="../imgs/figures/settings.webp" width="100%" alt="The Settings page"></picture>

| Group | What it holds |
| :--- | :--- |
| **General** | Theme, the session and resume |
| **Playback** | Playback, volume, audio tracks, the steps of the controls, files and languages |
| **Loudness** | Normalization, ReplayGain and downmix |
| **Output** | Device, driver, channel layout, sample rate, passthrough, the resampler and the state of the output |
| **Network** | Connection, what to do when it drops, streaming, cache, demuxer and the quality of each media server |
| **Visuals** | The visualizers and cover art |
| **Advanced** | Logging, raw engine options, restart, reset, backup and about |

A search finds any setting, and two filters show only those you modified or those that need a restart. Every change can be undone and redone.

Some settings are read only when the player starts. **Restart player** applies them, and keeps the queue and the position. The editor of the raw engine options checks each line as you type it.

---

## Windows and phones

| Window | Layout |
| :--- | :--- |
| **Phone** | Tabs for Library, Queue, Effects and More. Now Playing opens full screen from the mini-player |
| **Tablet, phone in landscape** | A navigation rail, or the sidebar on a wide tablet. The pages have the form of the phone ones |
| **Desktop** | A sidebar that collapses, the transport and status bars, the side panel, right-click menus and keyboard shortcuts |

Press **?** or **F1** for the list of shortcuts.

Every function of the desktop is on the phone too. The theme is dark, light or the one of the system, and the app icon follows the system. The first time you open the app, Now Playing shows how to start. On a phone, the Library does.

---

## In the browser

A few things are not available:

- **Samba**, because a web page cannot open an SMB connection.
- **`http://` addresses**, because the browser blocks them on an HTTPS page. Use the `https://` address of the server. Only your own computer is allowed: `localhost`, `127.0.0.1` and `::1`.
- **Add folder**. Drop the folder on the window instead, or pick its files.

---

## Licenses

**Open source licenses**, in Settings under Advanced, has the texts of every license:

- The Dart packages, each under its own license.
- libmpv is LGPL, version 3 or later, and comes with mpv, FFmpeg and the libraries they link. It is built by [libmpv-scripts](https://github.com/ales-drnz/libmpv-scripts), and the `README.txt` in the `licenses.zip` of its release names the sources.
- libsmb2 is LGPL, version 2.1 or later. It comes with `dart_smb2` on Android, iOS, macOS, Windows and Linux. The page says where its source is.
- OpenSSL is under Apache 2.0. Its libcrypto is linked into libsmb2.

Two more works are in this repository:

- `web/coi-serviceworker.js` is coi-serviceworker v0.1.7 by Guido Zuidhof and contributors, under the [MIT license](../web/coi-serviceworker.LICENSE).
- `assets/models/general.rnnn` and `speech.rnnn` are the `mp` and `sh` models of [rnnoise-models](https://github.com/GregorR/rnnoise-models) by Gregor Richards, whose README says they are not subject to copyright.
