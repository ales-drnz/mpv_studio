# Security

## Reporting a vulnerability

Please report it privately through [GitHub Security Advisories](https://github.com/ales-drnz/mpv_studio/security/advisories/new), not in a public issue. Leave out real tokens, and read a log before you attach it: it can hold server addresses and file paths.

A fault in [mpv_audio_kit](https://github.com/ales-drnz/mpv_audio_kit), [dart_jellyfin](https://github.com/ales-drnz/dart_jellyfin), [dart_plex](https://github.com/ales-drnz/dart_plex) or [dart_smb2](https://github.com/ales-drnz/dart_smb2) is best reported to that package.

## What the app protects

- The logins of your servers and your local files.
- Every server, stream and file is treated as untrusted input.

In scope: running code from a file or a stream, writing outside the app's own folders, leaking a login. Out of scope: a compromised operating system, or somebody else using your account on the device.

## Known limits

- A server on plain `http://` receives its token in the clear, as with any client. Use HTTPS where the server offers it.
- The Console runs any mpv command you type, including those that load or write files. Paste only commands you trust.
