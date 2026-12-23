# Building from source

## Requirements

- **Flutter** 3.47 or newer (3.47.4 or newer for iOS).
- The toolchain for your target: Xcode for Apple, the Android SDK and NDK, or the desktop build tools for Linux and Windows.
- **Linux**: `libsecret-1-dev` to build. At runtime, ALSA, plus PipeWire or PulseAudio when installed. To save the Samba password you need a secret service such as GNOME Keyring or KWallet; without one it is kept for the session only.

## Run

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

## Continuous integration

Every push to `main` and every pull request is analysed, formatted and tested, on the oldest supported Flutter and on the current stable. The Linux, Android and web apps are built too, and `tool/web_smoke.sh` checks that the web app starts in Chromium.

A push to `main` also builds Windows, macOS and iOS, and publishes the web app on GitHub Pages. A version tag puts all the builds in a GitHub release.
