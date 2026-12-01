#!/usr/bin/env python3
"""Rebuild the prom icon set from the brand picture.

Reads pkgbuild/prom-icon.png and writes src/icons/prom-<size>.png for every
hicolor size plus pkgbuild/prom.svg, which embeds the same picture so the
scalable icon never drifts from the PNGs.

Needs Pillow (python-pillow). Run from anywhere:

    python3 scripts/make-icons.py
"""
import base64
import pathlib

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "pkgbuild" / "prom-icon.png"
ICONS = ROOT / "src" / "icons"
SVG = ROOT / "pkgbuild" / "prom.svg"
SIZES = (16, 24, 32, 48, 64, 128, 256, 512)


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    width, height = source.size

    for size in SIZES:
        source.resize((size, size), Image.LANCZOS).save(
            ICONS / f"prom-{size}.png", optimize=True
        )

    payload = base64.b64encode(SOURCE.read_bytes()).decode("ascii")
    SVG.write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" '
        f'viewBox="0 0 {width} {height}" width="512" height="512">\n'
        f'  <image width="{width}" height="{height}" '
        f'href="data:image/png;base64,{payload}"/>\n'
        "</svg>\n"
    )

    print(f"icons: {', '.join(str(s) for s in SIZES)} px from {SOURCE.name}")


if __name__ == "__main__":
    main()
