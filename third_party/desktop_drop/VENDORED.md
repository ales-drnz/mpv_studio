# desktop_drop 0.8.4, patched

A copy of [desktop_drop 0.8.4](https://pub.dev/packages/desktop_drop/versions/0.8.4)
(Apache-2.0, see LICENSE) with upstream
[MixinNetwork/flutter-plugins#505](https://github.com/MixinNetwork/flutter-plugins/pull/505)
applied: on Linux the drag stays open until the XDG FileTransfer portal has
resolved the dropped files. Without it a drop from KDE (Dolphin, Plasma
Wayland) arrives as a portal key that has already expired
("failed to resolve portal transfer: AccessDenied: Invalid transfer"), and
no file reaches the app.

The fix ships in desktop_drop 0.9.0, which needs cross_file 0.4; file_selector
1.1 still needs cross_file 0.3. Go back to `desktop_drop: ^0.9.x` from pub.dev
once file_selector accepts cross_file 0.4, minding what is ours below.

Ours, not upstream:

- Android: a dropped file is copied into the cache while the app may read it,
  and its path is handed over. Upstream releases the permission first and gives
  a `content://` address.
- iOS: `ios/`, which upstream does not have.
- `DesktopDrop.isBesideAnotherApp`, on both.
- Web: a drop of text or of a link ends with no files. Upstream throws, so the
  app never hears that the drag is over.

So going back to pub.dev also needs these four upstream, or somewhere of
their own.

Removed from the copy: `example/`.
