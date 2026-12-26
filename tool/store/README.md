# The stores

What each store asks for, ready to paste, in English and in Italian.

## Texts

**Name:** MPV Studio

**Short description (Play, 80 characters):**
- en: `An audio player with a live waveform, spectrum, meters and a rack of effects.`
- it: `Lettore audio con forma d'onda, spettro, misuratori ed effetti dal vivo.`

**Full description, en:**

> MPV Studio plays your own music, wherever it is: on a Jellyfin or Plex server, on a network share or on this device.
>
> - The waveform is the seekbar, with chapters and an A-B loop
> - Spectrum, peak meter and loudness follow the track live
> - A rack of effects: equalizer, compressor, crossfeed, convolution and many more
> - A page that follows the signal from the file to the driver, and says which step alters it
> - A console for any mpv command, with autocomplete
>
> No account, no advertising, no tracking. The app comes with no music: you need your own.
>
> MPV Studio is an independent project, not affiliated with or endorsed by Jellyfin, Plex or the mpv project. The names say what it works with.

**Full description, it:**

> MPV Studio suona la tua musica, ovunque sia: su un server Jellyfin o Plex, in una cartella di rete o su questo dispositivo.
>
> - La forma d'onda è la barra di avanzamento, con i capitoli e un loop A-B
> - Spettro, livelli e loudness seguono il brano dal vivo
> - Una catena di effetti: equalizzatore, compressore, crossfeed, convoluzione e molti altri
> - Una pagina che segue il segnale dal file al driver e dice quale passaggio lo altera
> - Una console per qualsiasi comando di mpv, con completamento automatico
>
> Niente account, pubblicità o tracciamento. L'app non contiene musica: serve la tua.
>
> MPV Studio è un progetto indipendente, non affiliato a Jellyfin, Plex o al progetto mpv né approvato da loro. I nomi dicono con che cosa funziona.

**App Store, 30 characters each:**

| | en | it |
| :--- | :--- | :--- |
| Name | MPV Studio | MPV Studio |
| Subtitle | See and shape your music | Guarda e modella la tua musica |

**App Store, keywords (100 characters), with no name of another product:**
- en: `player,audio,waveform,spectrum,equalizer,effects,flac,gapless,replaygain,loudness,nas,samba,meter`
- it: `lettore,audio,spettro,equalizzatore,effetti,flac,gapless,replaygain,loudness,nas,samba,misuratore`

Linux has its own in [the metainfo file](../../linux/packaging/studio.mpv.mpv_studio.metainfo.xml).

## Answers

- **Privacy policy:** [PRIVACY.md](../../PRIVACY.md), at a public address.
- **Data safety (Play) and app privacy (Apple):** no data collected.
- **Foreground service, media playback:** "Plays music while the app is in the background, started by the user pressing Play and stopped from the notification."
- **Content rating:** a music player, no content of its own.
- **For the reviewers:** "No account is needed. Press Demo on the first screen to hear a stream, or Open files to choose an audio file."

## Before the first upload

- **The name:** "mpv" is the name of another project. Ask the mpv developers, or choose another name for the stores.
- **The identifiers** cannot change after the first upload. Today they are `io.github.ales_drnz.mpv_studio` on Android, `studio.mpv.mpv_studio` on Linux, and `com.ales.drnz.mpvstudio` on Apple systems.
- **Android** needs a release key, kept in two safe places outside the repository: see [building](../../doc/building.md#continuous-integration). The version code comes from the version: 509 for 0.5.9.
- **Apple** needs a paid developer account and a Mac. App Store Connect also asks about encryption at each upload.
- **Licences:** libmpv and libsmb2 are LGPL. The app keeps them as separate libraries and says where their sources are.
