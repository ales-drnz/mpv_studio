# Building from source

## Requirements

- **Flutter** 3.47 or newer (3.47.4 or newer for iOS).
- The toolchain for your target: Xcode for Apple, the Android SDK and NDK, or the desktop build tools for Linux and Windows.
- **Linux**: `libsecret-1-dev` to build. To run, the app needs ALSA, and uses PipeWire or PulseAudio when they are installed. To save the Samba password it needs a secret service such as GNOME Keyring or KWallet. Without one, the password is kept until you close the app.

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

Every push to `main` and every pull request is analysed, checked for format and tested. The Linux, Android and web apps are built too, and `tool/web_smoke.sh` checks that the web app starts in Chromium.

An APK is signed with the key named in `android/key.properties`, or in the four `ANDROID_KEYSTORE_*` secrets on GitHub. Without one it takes a debug key, and Android does not update an app whose key has changed.

A push to `main` also builds Windows, macOS and iOS, and publishes the web app on GitHub Pages. A version tag puts all the builds in a GitHub release.
