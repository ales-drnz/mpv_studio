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
once file_selector accepts cross_file 0.4, and delete this folder.

Removed from the copy: `example/`.
