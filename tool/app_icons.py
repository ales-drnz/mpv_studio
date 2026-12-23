#!/usr/bin/env python3
"""Writes the app icon of every platform from the logo's two layers, the ring
and the play triangle of ios/Runner/AppIcon.icon (macos/ holds the same files).

    python3 tool/app_icons.py

Run it from the repository root. Needs Pillow and rsvg-convert.

The icon has two looks: DARK, the usual one, and LIGHT, shown where the system
is in light mode. A platform that cannot choose keeps the dark one.

Drawn elsewhere, to change together with the layers:

- the two AppIcon.icon, which iOS and macOS build their glass icon from; their
  icon.json holds both looks.
- StudioMark, the mark inside the app, in lib/shell/nav_parts.dart.

Written here:

- android/: the adaptive icon and the launch logo as vectors, coloured by
  icon_ground, icon_ring and icon_play of values/ and values-night/colors.xml,
  and the dark icon as a picture for Android 7.
- windows/runner/resources/: app_icon.ico and app_icon_light.ico, 16 to 256.
- linux/: the window icon and the icon of the desktop's menu, dark.
- web/: the two favicons, and the dark icons of the installed app.
"""

import io
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
LAYERS = ROOT / "ios" / "Runner" / "AppIcon.icon" / "Assets"
CANVAS = 1024

DARK = {"ground": "#24282D", "ring": "#BFBFBF", "play": "#FFFFFF"}
LIGHT = {"ground": "#FFFFFF", "ring": "#BFBFBF", "play": "#24282D"}


def layer(name):
    return re.search(r'\sd="([^"]+)"', (LAYERS / name).read_text()).group(1)


RING, PLAY = layer("2 2.svg"), layer("1 2.svg")


def draw(look, square=False):
    """The ring, then the triangle, on the disc or on a full square."""
    ground = (
        f'<rect width="{CANVAS}" height="{CANVAS}" fill="{look["ground"]}"/>'
        if square
        else f'<circle cx="512" cy="512" r="512" fill="{look["ground"]}"/>'
    )
    svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}">'
        f'{ground}<path fill="{look["ring"]}" d="{RING}"/>'
        f'<path fill="{look["play"]}" d="{PLAY}"/></svg>'
    )
    png = subprocess.run(
        ["rsvg-convert", "-w", str(CANVAS), "-h", str(CANVAS)],
        input=svg.encode(),
        capture_output=True,
        check=True,
    ).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def shadowed(logo):
    """An 824 px disc in the middle of 1024, with a soft shadow."""
    body, at = 824, (CANVAS - 824) // 2
    disc = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    disc.alpha_composite(logo.resize((body, body), Image.LANCZOS), (at, at))
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    shadow.putalpha(disc.split()[3].point(lambda v: v * 3 // 10))
    shadow = shadow.filter(ImageFilter.GaussianBlur(14))
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.alpha_composite(shadow, (0, 10))
    canvas.alpha_composite(disc)
    return canvas


def save(image, size, path):
    image.resize((size, size), Image.LANCZOS).save(path)


def vector(dp, logo_dp, disc=False):
    """An Android vector of [dp], the logo's disc [logo_dp] wide in it."""
    paths = [("ring", RING), ("play", PLAY)]
    if disc:
        circle = "M0 512A512 512 0 1 1 1024 512A512 512 0 1 1 0 512Z"
        paths.insert(0, ("ground", circle))
    shapes = "".join(
        f'        <path\n            android:fillColor="@color/icon_{name}"\n'
        f'            android:pathData="{d}" />\n'
        for name, d in paths
    )
    scale, move = logo_dp / CANVAS, (dp - logo_dp) / 2
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Written by tool/app_icons.py: change it there. -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        f'    android:width="{dp}dp"\n    android:height="{dp}dp"\n'
        f'    android:viewportWidth="{dp}"\n    android:viewportHeight="{dp}">\n'
        f'    <group\n        android:scaleX="{scale:.6f}"\n'
        f'        android:scaleY="{scale:.6f}"\n'
        f'        android:translateX="{move:g}"\n'
        f'        android:translateY="{move:g}">\n'
        f"{shapes}    </group>\n</vector>\n"
    )


def main():
    dark, light = draw(DARK), draw(LIGHT)

    res = ROOT / "android" / "app" / "src" / "main" / "res"
    # A launcher shows the middle 72 dp of 108: a round one, the logo's disc.
    (res / "drawable" / "ic_launcher_foreground.xml").write_text(vector(108, 72))
    (res / "drawable" / "launch_logo.xml").write_text(vector(96, 96, disc=True))
    for density, size in (
        ("mdpi", 48),
        ("hdpi", 72),
        ("xhdpi", 96),
        ("xxhdpi", 144),
        ("xxxhdpi", 192),
    ):
        save(dark, size, res / f"mipmap-{density}" / "ic_launcher.png")

    sizes = [(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)]
    windows = ROOT / "windows" / "runner" / "resources"
    dark.save(windows / "app_icon.ico", sizes=sizes)
    light.save(windows / "app_icon_light.ico", sizes=sizes)

    linux = ROOT / "linux"
    save(dark, 256, linux / "runner" / "resources" / "app_icon.png")
    save(dark, 512, linux / "packaging" / "studio.mpv.mpv_studio.png")

    web = ROOT / "web"
    save(shadowed(dark), 32, web / "favicon.png")
    save(shadowed(light), 32, web / "favicon-light.png")
    full = draw(DARK, square=True).convert("RGB")
    for size in (192, 512):
        save(shadowed(dark), size, web / "icons" / f"Icon-{size}.png")
        save(full, size, web / "icons" / f"Icon-maskable-{size}.png")


if __name__ == "__main__":
    main()
