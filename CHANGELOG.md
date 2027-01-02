## [0.6.6] - 02-01-2027

**Added**
- The "Set rate" effect has its sample rate, which plays a track faster and higher or slower and lower.

**Changed**
- Effects work in floating point, so an equaliser no longer distorts a loud FLAC or WAV before the limiter.
- More of the treble is kept when the sample rate has to be converted.
- A track that a server keeps refusing, with none after it, is tried again after 15, 30 and then every 60 seconds, where it was every 5.
- To build the app you need Flutter 3.50.
- Updated mpv_audio_kit to 0.11.1, dart_smb2 to 0.8.4, dart_jellyfin to 0.6.1 and dart_plex to 0.6.1.

**Fixed**
- A track that opens again after the network drops goes on from where it stopped, with its A-B loop and its chapters.
- A track whose server dropped it during a long pause opens again where it stopped.
- A seek close to the end of a track, or while paused, no longer ends it.
- A seek in an HLS track with AAC goes where you asked, not to the start of the segment.
- The position no longer jumps by up to half a second when the speed changes.
- An MP3 with a large tag at its end no longer shows a longer duration.
- The hard curve of the soft clipper and the "listen" mode of the dynamic equaliser are applied.
- On desktop, the app for Linux starts from glibc 2.35, as on Ubuntu 22.04, where it could ask for a later one.

## [0.6.5] - 31-12-2026

**Changed**
- The waveform zooms in to the samples of HLS and of a server's transcode too, and grows while the track downloads.
- On desktop, "Exclusive mode" says why the player does not have the device for itself, and Engine shows what it really has.
- A notice tells when the audio output cannot be opened, or when exclusive mode is not possible.
- A track without a cover on Jellyfin shows the cover of its album.
- Updated mpv_audio_kit to 0.11.0, dart_smb2 to 0.8.2, dart_jellyfin to 0.6.0 and dart_plex to 0.6.0.

**Fixed**
- When the network drops, a Plex track asked for as a transcode waits and goes on as a transcode, where it could change to the original file.
- A radio is told from a track of unknown size by the engine, and no longer by guesses about its length.
- Jellyfin and Plex get the reports of the playback in order, and the position a resumed track starts from.
- An action a server does not allow says so, and no longer asks to sign in again.
- The addresses of Jellyfin covers hold no token.

## [0.6.4] - 28-12-2026

**Added**
- The waveform zooms in to the single sample: a dot for each one, on the curve they are played back as.
- "To the samples" goes there in one press, and "The whole track" comes back.
- At that zoom the pointer shows the time, the number of the sample and its level, and a click lands on the nearest sample.

**Changed**
- Zoomed in, the waveform is drawn from the samples of the track, where it had 2000 steps for the whole of it. For a track from the network it reads them from 20 seconds across.
- Under 5 seconds across, the waveform runs under the playhead while the track plays.
- Under 0.2 seconds it is an oscilloscope: a steady sound stands still.
- The zoom glides, and Ctrl and the wheel, or a pinch, zoom around the pointer.
- "Follow the playhead" shows as off while you look elsewhere, and one press goes back.
- The time ruler goes down to 10 microseconds, and the menu of the waveform gives the time with as many decimals as the zoom tells apart.
- Updated mpv_audio_kit to 0.10.0, dart_smb2 to 0.8.1, dart_jellyfin to 0.5.3 and dart_plex to 0.5.1.

**Fixed**
- The time beside the pointer is no longer crossed by the playhead.

## [0.6.3] - 26-12-2026

**Changed**
- On Android, the app installs beside the old one: move your settings with a backup, and sign in to your servers again.
- On Android, there is a smaller download for `arm64-v8a` alone.
- A tap on a track of a server or a Samba folder queues the whole list, so Previous works too.
- "Normalize volume" remembers the loudness of a track, and sets it from the start the next time.
- "Normalize volume" turns ReplayGain off while it is on, and gives it back afterwards.
- The meters of Effects say whether OUT is read before or after the volume.
- A queue saved as a playlist holds no tokens or passwords, and still opens in the app.
- The seek bar and the volume can be reached with Tab, and a screen reader can move the seek bar.

**Fixed**
- Adding a band to Parametric EQ, or an item to FIR EQ, Echo or Chorus, no longer breaks the Effects page.
- "Reset" in Effects starts the peaks and the integrated loudness over.
- The clip light of Effects turns on at full scale, and not just below it.
- The search of "Add stage" takes the keys as soon as it opens, and "/" opens it from anywhere on the page.
- Importing a backup keeps the saved chains that the file does not have.
- An empty or damaged settings file no longer replaces the good copy or stops the app from starting.
- A queue whose files cannot be reached at launch keeps its place, with one notice for all of them.
- A new error notice replaces those still waiting.
- A queue of thousands of tracks scrolls to any point at once, and End shows the last track.
- The albums, artists and playlists of a large library scroll smoothly and take less memory.
- On Linux, closing the window no longer ends in a crash with some graphics drivers.
- On Linux with Wayland, a minimised window stops drawing and uses far less of the processor.

## [0.6.2] - 25-12-2026

**Changed**
- Updated mpv_audio_kit to 0.9.5 and dart_smb2 to 0.7.7.

**Fixed**
- The spectrum and the spectrogram move below 1 kHz with tracks at 88.2 kHz and above, where they stood still.
- A zoomed waveform stays where it is scrolled while the track plays, and follows the playhead again once it comes into view, after a seek, or when Follow is pressed.
- The queue of the last session comes back at launch, where it had been emptied on the way.
- An effects chain that the engine refuses at launch stays saved.
- A stage that the engine refuses when the bypass ends leaves the chain bypassed, with every edit in place, where the whole chain could be switched off.
- Levels, spectrum and spectrogram count every sample once at high sample rates, after a pause and when frames come late.
- The levels of a stage show the loudest of all the channels, not the first two alone.
- One faulty sample no longer leaves the meters blank.
- The notice of a track that cannot play names that track, and not the one before it.
- The notice of a radio that stops, with "Play again", shows for every radio.
- The playhead of the waveform waits during a slow seek or a slow start.
- The seek line moves on after a drag that ends while the next track loads.
- The library loads all of its items in a large window, and offers "Retry" when the next ones cannot be read.
- The counts and the formats of a server that was off at launch are read once it is back.
- Jellyfin is told which transcode is playing when a track is queued more than once.
- Signing in to a Samba share right after leaving another keeps the new login.
- A Samba folder closed to the user says so and keeps the login.
- Two adds at the same moment both reach the queue, and Undo puts each track back in its place.
- "Remove duplicates" keeps the copy that plays.
- Folders with links to other files or folders add what the links point to.
- A star that the server refuses goes back to what the server has.
- Turning Resume off also deletes the saved queue.
- On desktop, a settings file cut short by a crash no longer stops the app from starting: the last good copy takes its place.

## [0.6.1] - 25-12-2026

**Changed**
- Working out the spectrum takes about half the processor time it did.

**Fixed**
- On the web, a folder dropped on the window adds the audio in it, through every level.
- On the web, a drop with no audio says so.
- On the web, text or a link dragged over the window no longer leaves it dimmed.
- On the web, the playhead waits with the sound until the first click or key, where it ran on in silence.
- On the web, Now Playing moves smoothly on a large or 4K screen, where it was held to about 10 frames a second.

## [0.6.0] - 25-12-2026

**Added**
- Now Playing shows the sound in four views: Spectrum, Spectrogram, Stereo and Loudness.
- The spectrum can hold its peaks, and can be tilted by 3 or 4.5 dB per octave to follow the balance of music.
- The spectrogram shows the sound heard in the last seconds, on a logarithmic or linear scale.
- The stereo view shows the width of the sound and the correlation of the two channels over the last 600 ms.
- The loudness view draws the momentary, short-term and integrated loudness against the target, with a gap wherever the measure starts over.
- "Match level" in Effects plays the chain and its bypass at the same measured loudness, and also the A and B of a stage.
- "Hold to listen" plays only the frequencies that a band of an equalizer, a bass or a treble works on, for as long as you hold it.
- The transport bar says "Band" while a single band is heard.

**Fixed**
- Loudness normalisation raises quiet tracks to the target.

## [0.5.9] - 24-12-2026

**Added**
- On Linux, `install.sh` in the app's folder adds MPV Studio to the menu and gives its window an icon.
- The track info shows the peak of the ReplayGain tags.

**Changed**
- The waveform reaches both sides of its card, also when it is zoomed.
- On iPhones, iPads and Macs, the icon has the light and dark background of the system.
- Jellyfin and Plex logins are kept in the system's protected storage on phones and Windows.
- Signing out of Jellyfin or Plex also ends the session on the server.
- Loudness normalisation also works on tracks transcoded by Jellyfin or Plex.
- On Android, the S/PDIF passthrough setting lists only the formats the connected output takes.
- On Android, the app's data is left out of cloud backups.
- The libraries are mpv_audio_kit 0.9.4 and dart_smb2 0.7.6.

**Fixed**
- On Macs, saving a backup of the settings or the log of the Console to a file works.
- On Macs, resizing the window no longer risks a crash.
- The spectrum and the meters go on to the end of the last track.
- Plex stops a transcode when you leave its track or stop playback.
- Jellyfin shows when a track is being transcoded.
- Jellyfin and Plex show the right version of the app.
- Hidden and system files no longer appear in the folders of a Samba share.
- Leaving a slow Samba folder stops loading it.

## [0.5.8] - 24-12-2026

**Added**
- On iPads, files dragged from another app beside MPV Studio are added to the queue.

**Changed**
- A section that was opened once uses almost nothing while another one is on screen, so the meters and the battery cost less over a long session.
- A queue of thousands of tracks opens again in about half the time.
- Large covers take less graphics memory.
- The spectrum rests while the app is minimised.
- With nothing to measure, the loudness in Effects and the figures of Engine show a small dash in line with their unit.

**Fixed**
- The Console no longer shows the password of an address, or what an Authorization or Cookie header carries, in its log, its watched values, its reference and its history.
- The presets of the noise reduction load their model, which also comes back after a restart.
- The Tab key no longer goes to a section that is not on screen.
- After an undo, Redo stays available when the file of an effect is gone.
- The Lossless and Hi-res filters no longer use the album formats of the account that was signed in before.
- On a Samba share, Retry reads the folder that failed, and the arrow goes back up from it.
- The buttons beside a slider in Settings stop at its ends.
- "Reset all settings" keeps its Cancel and confirm buttons in a narrow window.
- The chapter marks on the seek line change with the track, even when both have the same number of chapters.
- On a pause, the playhead of the waveform stops where it is drawn.
- In the Console, the link from the reference to Settings works after a command, and the list of watched properties opens again when it is empty.

## [0.5.7] - 24-12-2026

**Added**
- On Android, files dragged from another app beside MPV Studio are added to the queue.
- On phones, Now Playing follows the finger as it rises from the mini-player and as it closes.
- Ctrl+U goes to the address field of the Lab from anywhere in the Library.

**Changed**
- The time ruler of the waveform has marks of three heights and finer divisions at each zoom, down to a hundredth of a second.
- The level, the loudness and the track info look the same in Now Playing on phones and on desktop.
- The first screen is one large button that opens files, with a folder, a server and a demo stream under it.
- The Lab is the first source of the Library, no longer a section of its own, and Ctrl+1 to Ctrl+7 open the sections.
- The Lab is the one place to paste a URL, in place of the separate Open URL page.
- On phones, the mini-player and the navigation bar are two pills that float over the page.
- Sections and pages change with a short fade.
- The meters, the waveform and the counters use less of the processor while music plays.

**Fixed**
- The menu of a right click opens at the pointer everywhere in the window, and goes above it near the foot.
- The menu of a button or a field lines up with it and no longer covers it near the foot of the window.
- On phones, the end of the lists of the Library is no longer hidden under the mini-player.
- The command palette no longer says that nothing matches while it is still searching.
- When a server does not answer, the Library says so in plain words, with the details on request.
- On phones, no black bar cuts the foot of Now Playing.

## [0.5.6] - 24-12-2026

**Added**
- On desktop, the main parameters of the effects are rotary knobs: drag up or down, hold Shift for a fine turn, double-click to reset, or type the value.
- Each knob has a scale with its two ends, and the one of the compressor threshold shows the level that comes in, amber where it goes past.
- A knob also turns with the wheel and the arrow keys, and one turn is one step of undo.
- On phones, Now Playing has the waveform that zooms, with two fingers or its buttons, the A-B loop under it and the volume.
- On phones, Engine shows the signal path, the buffers and the figures of the desktop page.
- On phones, the Console has the history and the watched properties of the desktop page, with its filters and its search.
- On phones, the Queue has the search, the groups and the selection of several tracks.
- On phones, the Lab has the probe, the chapters and the recent URLs of the desktop page.
- An effect written by hand can be edited again on its page, with its FFmpeg options.
- A stage can go back to its defaults from its menu, and the change can be undone.
- On desktop, Alt with the up and down arrows moves the selected stage, and Delete removes it.
- On phones, Effects has Redo and can add an effect written by hand.
- An effect that needs a file or a value says what is missing while it is off.
- Effects says when the player refuses the chain, and why.
- The Play button shows that the track is loading or waiting for data.
- The A-B loop shows how many repeats are left.

**Changed**
- On tablets, the pages have the form of the phone ones, and a wide tablet has the Now Playing of the desktop.
- On phones held sideways, Now Playing and the page of an effect stand in two columns.
- Boxes, buttons and chips have no outline: each stands out by its own tone.
- The waveform of a radio slides under a playhead that stays still, and the audio already received reaches the right edge.
- On desktop, the rows of the queue and of the Lab have a space between them, and the current one has no bar at its left.
- On desktop, a wide Settings window shows a whole group in two columns.
- On desktop, a wide window keeps the columns of the queue, the Lab and the Console close together.
- The graphs of the effects and the output spectrum have a finer grid, with a line for each step of a decade.
- The equalizers show the sound that comes in as a soft shape and the one that goes out as a thin line over it.
- On desktop, the scale of the effects meters stands between the bars it reads, with the peaks under them.
- The ratio of the compressor and of the gate has finer steps at low values, where they are heard most.
- The sliders of the effects cover only the values each effect accepts.
- The ring of the app icon stops short of the triangle, on every platform and inside the app.
- On iOS and macOS, the app icon is made of glass, with light on its edges.
- The app icon has a light look, shown when the system is in light mode, and the mark inside the app follows the theme.
- The app has one set of icons, the same on phones and on desktop.
- On tablets, the Library has the search, the views and the grid of covers of the phone one, with more covers on each row.
- On tablets, the sections are in the same order as on desktop.
- The first screen says the same things on phones and on desktop, and each server has its own button on both.
- Updated mpv_audio_kit to 0.9.3 and dart_smb2 to 0.7.4.

**Fixed**
- The position line of a radio no longer jumps back and forth.
- The meters of the effects miss no samples of audio above 96 kHz, up to 384 kHz.
- The effects no longer offer three options that asked for a picture and made the player refuse the whole chain.
- On phones, a row of the queue shows the whole format after the artist.
- The hint of the Console prompt no longer overlaps what you type.
- The queue shows the short name of the format with its sample rate, not a long name cut at the end.
- On desktop, the names of the streams in the Lab are no longer cut in a small window.
- Buttons, tags and values are as far from the bottom of their box as from its side.
- Labels and values share the same baseline in the meters, the effects and the engine figures.
- The search of the Console brings each result into view when long lines wrap.
- On desktop, the formats and the icon of the drop zone on the first screen can be seen again.
- In a narrow window, Escape goes from a group of Settings back to the list.

## [0.5.5] - 23-12-2026

**Added**
- When the connection drops, the track stays where it stopped and goes on from there once the server is back.
- While a track waits for the network, Now Playing says why, when the next attempt is due, and lets you try at once.
- Settings, Connection: how long to try again after a lost connection, or not at all.
- The level meter shows the average level (RMS) and the sample peak on one bar, so the distance between them can be seen.
- On desktop, figures beside the level meter give the highest peak, the highest true peak and the RMS of each channel.
- The keys 0 to 9 go to the start and to each tenth of the track.
- Settings, Output: 36 channel layouts instead of 7, and the sample rates 176.4, 352.8 and 384 kHz.
- Settings, Audio track: the codec and the decoder in use, and which tracks are the default or an audio description.
- On Linux, the media controls of the desktop show the icon of MPV Studio.

**Changed**
- The highest peaks stay until the next track or a click, instead of falling after a moment.
- The scale of the level meter has a tick for each dB down to -10, and a mark at -3.
- The loudness boxes give the full name of each reading.
- The reading of the spectrum stands still while its values change.
- The progress of the waveform scan stands beside the controls, no longer over the waveform.
- On tablets, the level meter has the scale and the tones of the desktop one.
- The network timeout is 15 seconds instead of 60, unless you had chosen another.
- On phones and on the web, the cache holds 64 MiB ahead and 16 MiB behind, unless you had chosen another size.
- Samba connections are checked when the app comes back to the foreground, and rest in the background.
- Updated mpv_audio_kit to 0.9.2, dart_smb2 to 0.7.2, dart_jellyfin to 0.5.1 and dart_plex to 0.4.2.

**Fixed**
- The waveform no longer fails to draw where the track is almost silent.
- The waveform of a radio shows and keeps growing when Now Playing opens after the radio started.
- A radio shows LIVE on every player bar and on the waveform, not the length of its cache.
- The zoom of a radio's waveform stays where it was set.
- The playhead of the waveform stands still while the playback waits for data.
- The clip light turns on only when a sample reaches full scale, not just below it.
- The ReplayGain of Opus files shows in the track's details.
- The channel layout called 4.0 is now called Quad, which is what it sets.
- Times past an hour read in hours on the waveform.
- Times past ten hours are no longer cut in the bottom bar.
- The volume in the bottom bar stays on one line.

## [0.5.4] - 22-12-2026

**Added**
- Settings choose how far the arrow keys, the skip buttons, the volume keys and the speed keys go.
- Settings have the quality of the resampler, the audio languages to prefer and the playback quality of Jellyfin and Plex.
- Export and import the settings and the effect chains, without passwords or the queue. An import can be undone.
- Settings choose the visualizer's rise, fall, floor, ceiling and frequency range.
- A client certificate for servers that ask for one, the transport of RTSP streams and the range compression of Dolby AC-3 tracks.
- The spectrum shows one channel, the mid or the side signal, in full detail or averaged over part of an octave.
- On desktop, opening one file on an empty queue can bring the rest of its folder. It is off by default.

**Changed**
- The spectrum draws 1024 points instead of a few bands, with a finer resolution in the bass.
- The level meters fall 20 dB in 1.7 seconds, as broadcast peak meters do.
- The skip buttons show the seconds they skip where an icon has them.
- The app rests while paused, and uses less of the processor while playing.

**Fixed**
- Fallback to null output does what it says, instead of running the null output at full speed.
- A sound in opposite phase on the two channels no longer vanishes from the spectrum.
- Narrow equalizer peaks reach their full height on the curve.
- The meters no longer miss short peaks, or samples at high sample rates.
- A value that is cleared, such as a loop point, no longer stays on screen.

## [0.5.3] - 22-12-2026

**Added**
- Every effect has its own display, with curves computed as FFmpeg computes them.
- The Parametric EQ, the FIR equalizer, the Echo, the Chorus and the Compander are edited on their display.
- The limiter draws its gain reduction over time.
- Undo the last seek with the U key, the command palette or the phone's menu.
- AI noise reduction takes a model file of your own.
- Samba lists the shares of a host when none is typed.
- On iOS and Android, a setting lets the app play along with other apps.
- On phones, Now Playing has the spectrum, the peak meter, the loudness and the chapters.

**Changed**
- Effects have plain names, units and scales instead of FFmpeg's option names.
- A double click on a slider resets it.
- All level meters share one scale, amber from -6 dBFS.
- The Engine calls the path bit-perfect only in exclusive mode, with nothing that changes the sound.
- A length that is only an estimate is marked with ~.
- A Samba host that does not answer is given up after 8 seconds.
- `mpv_audio_kit` is now 0.8.4 and `dart_smb2` 0.6.1.

**Fixed**
- The volume gain you set is no longer lost at a change of track.
- Loudness normalization no longer boosts a track past -1 dBTP.
- The spectrum reads true levels up to 0 dBFS, instead of stopping at -30 dB.
- The peak meter no longer misses short transients.
- The certificate file in Settings adds to the built-in authorities instead of replacing them.
- Sub boost, Crossfeed and Clarity draw their real response.
- The cache view no longer invents a waveform for the part not analysed yet.

## [0.5.2] - 16-12-2026

**Changed**
- The waveform shows the true minimum and maximum of the samples under each pixel, with their RMS.
- Notices are a capsule at the foot of the window, with a ring that runs out with the time.
- The Engine's signal path is a row of cards, with the quality of each step.
- On desktop, each Settings section is a page of its own, and the last one shown is remembered.
- On desktop, Enter in the Settings search opens the first result.
- On desktop, scroll bars are thinner and never cover a row.

**Fixed**
- On desktop, Settings no longer flash empty between two sections, and their outline no longer moves.
- On desktop, the compact sidebar no longer shows the name twice.

## [0.5.1] - 15-12-2026

**Added**
- A Convolution stage plays the sound through a room, a hall or a guitar cabinet, or a WAV or FLAC response of your own.
- A Headphones stage places stereo, 5.1 or 7.1 speakers around the head.

**Changed**
- `mpv_audio_kit` is now 0.8.3, `dart_jellyfin` 0.5.0, `dart_plex` 0.4.0 and `dart_smb2` 0.6.0.

**Fixed**
- The effects no longer click between two gapless tracks.

## [0.5.0] - 14-12-2026

**Added**
- Every page is redrawn, with no dialogs or bottom sheets.
- The Lab section has Streams, Resolver and Live PCM, with a probe of the stream that plays.
- The Engine page shows the output, the buffers, the CPU and the signal path, and copies the diagnostics.
- Effects undo and redo every change to the chain, and have presets and an A/B comparison.
- The Queue selects several entries, finds, groups by source, and removes failed entries and duplicates.
- The Library has a column of sources with their counts, and quick filters.
- The Console is a table with a search by regular expression, a reference, a history with pins and watches.
- Settings have undo and redo, a search, and filters for what is modified or needs a restart.
- Speed presets go from 0.5x to 2x.
- On desktop, the command palette (Ctrl+K, or Cmd+K on Apple) finds sections, commands, settings, and the server's albums and tracks.
- On desktop, a status bar shows the output, the signal path, the cache, the memory and new errors.
- On desktop, a side panel shows what is up next, the track info and the chapters.

**Changed**
- The sections are Now Playing, Library, Queue, Effects, Engine, Console, Lab and Settings.
- Reset all settings asks for a second press, and the settings can be restored after the restart.
- Raw engine options apply when the player starts again.
- On desktop, the transport bar is on every section, and Ctrl+1 to Ctrl+8 follow the sidebar.
- On phones, the tabs are Library, Queue, Effects and More, and Now Playing opens full screen from the mini-player.

**Fixed**
- A track that a Plex server plays directly says Direct, not Transcoded.
- The meters, the spectrum and the Console take less work while sound plays.
- Nothing overflows on phones from 320x568 or in windows from 640x480 to 3440x1440.
- Drag and drop from KDE on Wayland works.

## [0.4.12] - 29-11-2026

**Changed**
- `mpv_audio_kit` is now 0.8.1.

**Fixed**
- On Android, playback resumes after a call.

## [0.4.11] - 24-11-2026

**Changed**
- TLS certificates are verified by default.
- Stop keeps the queue on the same track, and play starts it from its beginning.
- `mpv_audio_kit` is now 0.8.0 and `dart_smb2` 0.5.0.

## [0.4.10] - 16-11-2026

**Changed**
- The player runs on mpv 0.42 and FFmpeg 9, and the Console knows the new commands.
- `mpv_audio_kit` is now 0.7.2.

**Fixed**
- A track added while another one loads shows its title at once.
- A track restored paused shows its audio format.

## [0.4.9] - 15-11-2026

**Changed**
- The spectrum moves more slowly with the same smoothing.
- On Linux, the desktop controls offer only the actions chosen in the Session settings.
- The licence page lists libsmb2, with its licence text.
- `mpv_audio_kit` is now 0.7.1, `dart_smb2` 0.4.1, `dart_plex` 0.3.2 and `dart_jellyfin` 0.4.3.

**Fixed**
- A Samba server can no longer stop the app, and one that stops answering midway fails with a timeout.
- Plex and Jellyfin tokens never go to another host, not even after a redirect.

## [0.4.8] - 10-11-2026

**Changed**
- `mpv_audio_kit` is now 0.7.0.

**Fixed**
- A track that repeats keeps its waveform instead of drawing it again at every pass.

## [0.4.7] - 8-11-2026

**Changed**
- Encrypted Samba connections use OpenSSL, which the licence page lists.
- `dart_smb2` is now 0.3.0, `dart_plex` 0.3.0 and `dart_jellyfin` 0.4.0.

**Fixed**
- The search finds artists on Jellyfin 12.
- Plex tracks that recent servers refused to play directly are transcoded instead.

## [0.4.6] - 8-11-2026

**Changed**
- `mpv_audio_kit` is now 0.6.4.

**Fixed**
- A queue that comes back on launch shows its list at once.
- A pause in the last moments of a track keeps the rest.
- On the web, closing a player no longer holds the page.

## [0.4.5] - 7-11-2026

**Added**
- Changes to the queue and to the effect stages can be undone.
- Effect chains can be saved with a name, loaded, and copied and pasted as text.
- The queue comes back on launch, paused on its track, when Resume is on.
- The app opens on the section, the sidebar and the tabs as you left them.
- Live streams show LIVE instead of a length, and Live brings playback back to the present.
- A live stream that drops says so, with Play again.
- The waveform zooms with a pinch, or with Ctrl and the wheel.
- Keyboard shortcuts open the sections, bypass the effects and move queue entries and effect stages. F1 lists them all.
- The Console has a command history, also with Up and Down.

**Changed**
- Stop keeps the queue on the same track.
- Open files adds to the queue instead of replacing it.
- Page Up and Page Down scroll the page, and with Shift they step through the chapters.
- Errors say what to do next.
- Settings search says which word found a result and suggests a close word.
- Charts, buttons and fields follow the text size.
- On phones, the waveform is taller.

**Fixed**
- Enter and Delete in the queue act on the focused button, not on the selected row.
- Folders load without freezing the window, and one with no audio says why nothing was added.
- Files can be dropped anywhere on the window.
- Jellyfin and Plex search keep their results while loading, and an expired session keeps the server address.
- Settings are saved when the app goes to the background.
- Screen readers announce titles and tabs, and reduced motion stops every animation.
- On the web, the browser menu no longer opens over the app's menu.

## [0.4.4] - 5-11-2026

**Changed**
- `mpv_audio_kit` is now 0.6.3.

**Fixed**
- A pause in the last moment of a track keeps the rest, instead of starting the track again.

## [0.4.3] - 5-11-2026

**Added**
- Wide windows use three columns, and four in Engine.
- A Live button brings a live waveform back to its newest audio.

**Changed**
- Track info and the catalogue of stages open wider.

**Fixed**
- A live waveform follows its newest audio, instead of showing the oldest part of the cache.
- Menu items light up as a pill, and disabled ones dim their icon.

## [0.4.2] - 5-11-2026

**Added**
- A Live PCM tab plays test signals: a sine, a sweep, pink noise or pulses.
- The speed menu changes the pitch, in semitones.
- The waveform marks what the cache holds of a network source.
- Each effect slider says whether a change applies live or rebuilds the filter.
- A banner tells when no audio device opens, with a button to try again.
- A stream cut by its connection shows as cut short.
- The demo radios reconnect when their connection drops.
- A focus ring shows the control the keyboard is on.
- On the web, a browser that cannot run the player says why, and a note tells when it waits for a click.

**Changed**
- Frequency, time, ratio, speed and pitch sliders use a logarithmic scale.
- The album grid fills the page until an album opens.
- With reduced motion on in the system, the app does not animate.
- On the web, Settings leave out what the browser decides.

**Fixed**
- An image in the file's folder shows as the cover, with Cover art on.
- Large text no longer clips the mini-player, the queue details or the chart labels.
- Slider tracks, switches that are off and chart lines stand out from their background.

## [0.4.1] - 5-11-2026

**Changed**
- The compensation delay effect changes live.
- `mpv_audio_kit` is now 0.6.2.

## [0.4.0] - 2-11-2026

**Added**
- The app runs in the browser, with a [live demo](https://ales-drnz.github.io/mpv_studio/).
- On the web, files you pick or drop play, and the system media controls work.
- Settings list the open source licences of the packages and of the bundled libraries.

**Changed**
- The Rubber Band stage is gone, because the bundled libmpv is now LGPL instead of GPL.
- The Console describes each mpv command in one line.
- On the web, Samba is not available, and an `http://` address says why it cannot open.
- `mpv_audio_kit` is now 0.6.0, `dart_jellyfin` 0.3.1, `dart_plex` 0.2.1 and `dart_smb2` 0.2.3.

**Fixed**
- Plex counts the plays that the app reports.

## [0.3.2] - 22-10-2026

**Changed**
- Flutter 3.47 is the minimum to build the app.
- `mpv_audio_kit` is now 0.5.3 and `dart_smb2` 0.2.2.

**Fixed**
- A Samba user with an empty password signs in as that user, not anonymously.

## [0.3.1] - 19-10-2026

**Changed**
- `mpv_audio_kit` is now 0.5.2.

**Fixed**
- On Linux, the taskbar shows the logo.
- The meters no longer throw when a page closes before they ran.

## [0.3.0] - 14-10-2026

**Added**
- A new design in graphite, grey and white, with a light theme next to the dark one.
- The layout adapts to phones, tablets and desktop windows.
- A welcome screen opens files, plays a demo stream or connects a server.
- Effects are a chain of stages that you order, switch, duplicate and edit live, with meters and a bypass.
- A loudness gauge shows momentary, short-term and integrated loudness, and the gain applied.
- An Engine section shows the state of the player, the cache, the output and the effects.
- A mini-player is on every section but Playback.
- A Resolver tab shows how a signed link that expired is renewed.
- HTTP options for a URL, and network settings for a certificate file, a proxy, cookies and the user agent.
- Settings are grouped by purpose, with a search.
- A-B loops count their repeats, and chapters have titles and buttons.
- Jellyfin and Plex have album views, and their search finds artists and albums.
- Keyboard shortcuts on desktop, and context menus everywhere.
- Queue rows show the title, artist, source, length and cover, and what played, was skipped or failed.
- Screen readers read the waveform, the meters, the curves and the queue.

**Changed**
- The app is called MPV Studio, with the logo as its icon on every platform.
- The YouTube tab is gone.
- The Samba password is kept in the system keychain.
- The whole effects chain is saved in order, and settings from version 0.2 are converted.
- The waveform shows the whole track at first, with its RMS level inside the peaks.
- The output list shows the id of each device.
- Flutter 3.38 and Dart 3.10 are the minimum to build the app, and Linux builds need libsecret.
- `mpv_audio_kit` is now 0.5.0.

**Fixed**
- A server address typed with `https://` no longer gets the default port added.
- Signing out of Samba with a dead connection removes the saved login.
- The logs no longer show credentials typed into a URL or server tokens.
- A damaged settings value no longer blocks the launch.
- Player calls that fail show a message instead of failing silently.

## [0.2.18] - 24-09-2026

**Changed**
- `mpv_audio_kit` is now 0.4.8, `dart_jellyfin` 0.2.1 and `dart_plex` 0.1.3.

## [0.2.17] - 19-09-2026

**Changed**
- `mpv_audio_kit` is now 0.4.6 and `dart_smb2` 0.1.3.

## [0.2.16] - 9-09-2026

**Changed**
- `dart_plex` is now 0.1.2.

## [0.2.15] - 9-09-2026

**Changed**
- `dart_jellyfin` is now 0.2.0.

## [0.2.14] - 24-08-2026

**Changed**
- `dart_smb2` is now 0.1.2.

## [0.2.13] - 22-08-2026

**Changed**
- `mpv_audio_kit` is now 0.4.5.

## [0.2.12] - 12-08-2026

**Changed**
- `dart_plex`, `dart_jellyfin` and `dart_smb2` are now 0.1.1.

## [0.2.11] - 3-08-2026

**Changed**
- `mpv_audio_kit` is now 0.4.4.

## [0.2.10] - 3-08-2026

**Changed**
- `mpv_audio_kit` is now 0.4.3.

## [0.2.9] - 30-06-2026

**Changed**
- `dart_plex` and `dart_jellyfin` are now 0.1.0.

## [0.2.8] - 29-06-2026

**Fixed**
- On macOS, shutting down or restarting the computer no longer shows a system warning.

## [0.2.7] - 18-06-2026

**Changed**
- `mpv_audio_kit` is now 0.4.2.

## [0.2.6] - 17-06-2026

**Changed**
- `mpv_audio_kit` is now 0.4.1.

## [0.2.5] - 16-06-2026

**Added**
- Loudness normalization brings every track to the level you choose, with or without ReplayGain tags.
- The info sheet shows the integrated loudness, the loudness range, the true peak and the sample peak.

**Changed**
- `mpv_audio_kit` is now 0.4.0.

**Fixed**
- The state reported to Jellyfin and Plex no longer flickers while seeking or buffering.

## [0.2.4] - 9-06-2026

**Changed**
- `mpv_audio_kit` is now 0.3.6.

## [0.2.3] - 9-06-2026

**Added**
- One switch turns all the filters of a category on or off.
- Filter parameters that are text can be typed.
- The `aintegral` and `asetrate` filters.

**Changed**
- `chorus`, `pan`, `channelmap`, `aeval` and `arnndn` have pages of their own.
- The `headphone` filter is gone.
- `mpv_audio_kit` is now 0.3.5.

## [0.2.2] - 8-06-2026

**Changed**
- `mpv_audio_kit` is now 0.3.4.

**Fixed**
- The app no longer hangs on quit.

## [0.2.1] - 7-06-2026

**Fixed**
- Small fixes to the interface.

## [0.2.0] - 7-06-2026

**Added**
- A file can resume from where you left it.
- Volume limits, and the system's own volume and mute for the app.
- Streaming settings for seeking and for the HLS variant.
- Surround sound mixed down to fewer channels can be normalized.
- The cache can live in a folder you choose, and its state shows live.
- A music role for the output on Linux, and the 64-bit integer sample format.
- The queue loads `.m3u`, `.m3u8`, `.pls` and `.cue` playlists.
- An external audio file can be loaded as a track.
- A long press on previous or next goes past the ends of the queue, and the last seek can be undone.

**Changed**
- `mpv_audio_kit` is now 0.3.3.

## [0.1.2] - 5-06-2026

**Changed**
- `mpv_audio_kit` is now 0.3.2.

## [0.1.1] - 5-06-2026

**Fixed**
- A small fix.

## [0.1.0] - 5-06-2026

**Added**
- First release, for macOS, iOS, Android, Windows and Linux.
- Playback with visualizers and a queue you can reorder, with no gap between tracks.
- Jellyfin and Plex streaming.
- Audio effects to turn on and tune live, each with its own diagram.
- An mpv console with autocomplete and the live log.
- Settings for the player.
