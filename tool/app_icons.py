#!/usr/bin/env python3
"""Writes the app icon of every platform from the one drawing below, a ring and
a play triangle.

    python3 tool/app_icons.py

Run it from the repository root. Needs Pillow and rsvg-convert. Nothing else in
the repo holds a copy to edit: change the shapes or the colours here.

The icon has two looks: DARK, the usual one, and LIGHT, shown where the system
is in light mode. A platform that cannot choose keeps the dark one.

- ios/, macos/: AppIcon.icon, which Xcode builds the glass icon from, with both
  looks. Its grounds are the system's own, as in the other apps there.
- lib/ui/studio_mark_paths.dart: the shapes and colours of StudioMark, the mark
  inside the app.
- android/: the adaptive icon and the launch logo as vectors, coloured by
  icon_ground, icon_ring and icon_play of values/ and values-night/colors.xml,
  and the dark icon as a picture for Android 7.
- windows/runner/resources/: app_icon.ico and app_icon_light.ico, 16 to 256.
- linux/: the window icon and the icon of the desktop's menu, dark.
- web/: the two favicons, and the dark icons of the installed app.
"""

import io
import json
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
CANVAS = 1024

DARK = {"ground": "#24282D", "ring": "#BFBFBF", "play": "#FFFFFF"}
LIGHT = {"ground": "#FFFFFF", "ring": "#BFBFBF", "play": "#24282D"}


# On a grid of [CANVAS]. The ring is cut where the triangle passes, so that the
# two never touch.
RING = "M829.7 608.9C804.5 692.2 747.6 762.3 671.2 804.1C594.8 845.9 505.1 856.1 421.3 832.5L429.5 828.1L437.8 823.5L446.4 818.8L455.2 814.0L464.2 809.1L473.6 803.9L483.4 798.6L493.7 792.9C546.8 796.3 599.8 784.5 646.5 759.0C693.2 733.4 731.6 695.1 757.4 648.5L767.7 642.9L777.4 637.5L786.8 632.4L795.9 627.4L804.7 622.6L813.2 617.9L821.6 613.4ZM254.0 722.9C205.5 663.5 179.0 589.2 179.0 512.5C179.0 435.8 205.5 361.5 254.0 302.1L254.0 312.5L254.0 323.1L254.0 334.2L254.0 345.8L254.0 358.0L254.0 370.9L254.0 384.8L254.0 400.0C238.5 435.5 230.5 473.8 230.5 512.5C230.5 551.2 238.5 589.5 254.0 625.0L254.0 640.2L254.0 654.1L254.0 667.0L254.0 679.2L254.0 690.8L254.0 701.9L254.0 712.5ZM422.6 192.1C506.0 168.9 595.2 179.3 671.2 220.9C747.2 262.5 803.9 332.1 829.3 414.9L821.2 410.4L812.8 405.8L804.2 401.1L795.4 396.3L786.3 391.3L776.8 386.1L766.9 380.7L756.6 375.0C730.8 329.1 692.7 291.3 646.5 266.0C600.3 240.7 547.9 228.9 495.3 232.0L485.0 226.3L475.1 220.9L465.6 215.7L456.5 210.7L447.7 205.9L439.1 201.2L430.7 196.6Z"
PLAY = "M 369.100006 197.040833 C 351.274994 187.265808 329.712494 187.697083 312.175018 198.047058 C 294.637482 208.397034 284 227.228333 284 247.49707 L 284 776.49707 C 284 796.765747 294.78125 815.597107 312.175018 825.947083 C 329.568756 836.296997 351.274994 836.728333 369.100006 826.953247 L 852.100037 562.453369 C 870.5 552.390869 882 532.984619 882 511.99707 C 882 491.009583 870.5 471.603333 852.100037 461.540833 L 369.100006 197.040833 Z"

NOTICE = "Written by tool/app_icons.py: change it there."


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
        f"<!-- {NOTICE} -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        f'    android:width="{dp}dp"\n    android:height="{dp}dp"\n'
        f'    android:viewportWidth="{dp}"\n    android:viewportHeight="{dp}">\n'
        f'    <group\n        android:scaleX="{scale:.6f}"\n'
        f'        android:scaleY="{scale:.6f}"\n'
        f'        android:translateX="{move:g}"\n'
        f'        android:translateY="{move:g}">\n'
        f"{shapes}    </group>\n</vector>\n"
    )


def apple():
    def fills(light, dark):
        def value(colour):
            if not colour.startswith("#"):
                return colour
            r, g, b = (int(colour[i : i + 2], 16) / 255 for i in (1, 3, 5))
            return {"solid": f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"}

        return [
            {"value": value(light)},
            {"appearance": "dark", "value": value(dark)},
        ]

    # Top layer first.
    layers = [("play", PLAY), ("ring", RING)]
    icon = {
        # Icon Composer's names for Apple's grounds: colours of ours stood out
        # among the other icons.
        "fill-specializations": fills("system-light", "system-dark"),
        "groups": [
            {
                "layers": [
                    {
                        "fill-specializations": fills(LIGHT[name], DARK[name]),
                        "glass": True,
                        "image-name": f"{name}.svg",
                        "name": name,
                    }
                    for name, _ in layers
                ],
                "name": "Icon",
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "specular": True,
                "translucency": {"enabled": False, "value": 0.5},
            }
        ],
        "supported-platforms": {"squares": "shared"},
    }
    for platform in ("ios", "macos"):
        base = ROOT / platform / "Runner" / "AppIcon.icon"
        (base / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
        for name, d in layers:
            (base / "Assets" / f"{name}.svg").write_text(
                '<svg xmlns="http://www.w3.org/2000/svg" width="1024" '
                f'height="1024" viewBox="0 0 1024 1024"><path d="{d}"/></svg>\n'
            )


def mark():
    """The shapes as Dart paths, for StudioMark."""

    def dart(name, d):
        calls = {"M": "moveTo", "L": "lineTo", "C": "cubicTo", "Z": "close"}
        steps = "".join(
            f"\n  ..{calls[op]}({', '.join(f'{float(n):g}' for n in args.split())})"
            for op, args in re.findall(r"([MLCZ])([^MLCZ]*)", d)
        )
        return f"final Path {name} = Path(){steps};\n"

    colours = (
        ("markGraphite", DARK["ground"]),
        ("markRing", DARK["ring"]),
        ("markWhite", LIGHT["ground"]),
    )
    out = ROOT / "lib" / "ui" / "studio_mark_paths.dart"
    out.write_text(
        f"// {NOTICE}\nimport 'dart:ui';\n\n"
        "/// The grid the mark is drawn on.\n"
        f"const double markGrid = {CANVAS};\n\n"
        "/// The ring, cut where the triangle passes so the two never touch.\n"
        f"{dart('markRingPath', RING)}\n"
        "/// The play triangle.\n"
        f"{dart('markPlayPath', PLAY)}\n"
        "/// The mark's colours: graphite and white swap with the theme.\n"
        + "".join(f"const Color {n} = Color(0xFF{c[1:]});\n" for n, c in colours)
    )
    subprocess.run(["dart", "format", str(out)], check=True, capture_output=True)


def main():
    assert DARK["ground"] == LIGHT["play"] and DARK["play"] == LIGHT["ground"]
    dark, light = draw(DARK), draw(LIGHT)
    apple()
    mark()

    res = ROOT / "android" / "app" / "src" / "main" / "res"
    # A launcher shows the middle 72 dp of 108: a round one, the logo's disc.
    (res / "drawable" / "ic_launcher_foreground.xml").write_text(vector(108, 72))
    (res / "drawable" / "launch_logo.xml").write_text(vector(96, 96, disc=True))
    for folder, look in (("values", LIGHT), ("values-night", DARK)):
        colors = res / folder / "colors.xml"
        text = colors.read_text()
        for name, colour in look.items():
            text, found = re.subn(
                rf'(<color name="icon_{name}">)[^<]*', rf"\g<1>{colour}", text
            )
            assert found == 1, f"icon_{name} is not in {colors}"
        colors.write_text(text)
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
