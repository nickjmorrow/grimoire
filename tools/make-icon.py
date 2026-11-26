#!/usr/bin/env python3
"""Grimoire's app icons: the engraved book-of-spells plate, one per time of day.

    python3 tools/make-icon.py        regenerate every icon under App/ from tools/plates/<variant>.svg

Each plate (dawn, day, dusk, night) is a square 120-unit drawing: the tome with a sky dial on its cover, a marker on
the outer ring where the sun is, and a tile tint that follows the hour. The same art is used for the home-screen
theme on his phone and Mac. Night is the primary icon; the app switches to the others by hour (see TimeOfDay.swift).

  iOS: App/iOS/Assets.xcassets/AppIcon (night) and AppIconDawn/Day/Dusk, a full-bleed 1024 square, no alpha
  Mac: App/Mac/Assets.xcassets/AppIcon (night, every size) and IconDawn/Day/Dusk/Night (the Dock icons the app
       swaps in), an 824 rounded tile centred on the 1024 canvas with a soft shadow, as macOS draws no mask

Needs resvg (Homebrew) and macOS's sips. Replaces tools/make-icon.swift, which drew the earlier sunshine orrery.
"""
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLATES = ROOT / "tools" / "plates"
IOS = ROOT / "App" / "iOS" / "Assets.xcassets"
MAC = ROOT / "App" / "Mac" / "Assets.xcassets"
VARIANTS = ("dawn", "day", "dusk", "night")


def run(*args):
    subprocess.run(args, check=True, capture_output=True)


def render(svg, out, px=1024):
    with tempfile.NamedTemporaryFile("w", suffix=".svg") as f:
        f.write(svg)
        f.flush()
        run("resvg", "-w", str(px), "-h", str(px), f.name, str(out))


def inner(variant):
    src = (PLATES / f"{variant}.svg").read_text()
    return re.sub(r"^.*?<svg[^>]*>|</svg>\s*$", "", src, flags=re.S)


def ios_svg(variant):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 120 120">'
            f'{inner(variant)}</svg>')


def mac_svg(variant):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>'
            '<clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>'
            '<filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">'
            '<feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity="0.3"/></filter></defs>'
            '<rect x="100" y="100" width="824" height="824" rx="185" fill="#000" filter="url(#shadow)"/>'
            f'<g clip-path="url(#tile)"><svg x="100" y="100" width="824" height="824" viewBox="0 0 120 120">'
            f'{inner(variant)}</svg></g>'
            '<rect x="100.5" y="100.5" width="823" height="823" rx="185" fill="none" stroke="#fff" stroke-opacity="0.08"/>'
            '</svg>')


def opaque(png):
    """iOS icons must not carry an alpha channel: round-trip through JPEG at full quality."""
    jpg = png.with_suffix(".jpg")
    run("sips", "-s", "format", "jpeg", "-s", "formatOptions", "100", str(png), "--out", str(jpg))
    run("sips", "-s", "format", "png", str(jpg), "--out", str(png))
    jpg.unlink()


def main():
    for v in VARIANTS:
        ios_set = IOS / ("AppIcon.appiconset" if v == "night" else f"AppIcon{v.title()}.appiconset")
        render(ios_svg(v), ios_set / "icon-1024.png")
        opaque(ios_set / "icon-1024.png")
        render(mac_svg(v), MAC / f"Icon{v.title()}.imageset" / "icon-1024.png")
    big = MAC / "IconNight.imageset" / "icon-1024.png"
    mac_set = MAC / "AppIcon.appiconset"
    for size in (16, 32, 128, 256, 512):
        run("sips", "-z", str(size), str(size), str(big), "--out", str(mac_set / f"icon-{size}@1x.png"))
        run("sips", "-z", str(size * 2), str(size * 2), str(big), "--out", str(mac_set / f"icon-{size}@2x.png"))
    print("icons written for", ", ".join(VARIANTS))


if __name__ == "__main__":
    main()
