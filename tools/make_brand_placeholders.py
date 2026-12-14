"""Placeholder brand images from Resources/Brand/BrandConfig.json (stdlib only; `python -I`).

Writes:
    Resources/Brand/<logo>                                   512x512 RGBA, rounded square + "T" mark
    Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png 1024x1024 RGB (no alpha, App Store rule)
    Resources/Assets.xcassets/AccentColor.colorset/Contents.json  (= primary_color)

A real company replaces the logo and AppIcon with its own files; run this only for demos.

Usage:
    python -I tools/make_brand_placeholders.py
"""

import json
import os
import struct
import zlib

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAND_DIR = os.path.join(REPO, "Resources", "Brand")
ASSETS = os.path.join(REPO, "Resources", "Assets.xcassets")


def hex_rgb(text):
    h = text.strip().lstrip("#")
    if len(h) not in (6, 8):
        raise ValueError(f"bad color {text!r}")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def png_bytes(width, height, rows, alpha):
    """rows: list of bytes objects, each width * (4 if alpha else 3) bytes."""
    def chunk(kind, data):
        c = kind + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    color_type = 6 if alpha else 2
    raw = b"".join(b"\x00" + r for r in rows)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def inside_rounded(x, y, size, radius):
    """Point (pixel center) inside a rounded square [0, size)."""
    cx = min(max(x, radius), size - radius)
    cy = min(max(y, radius), size - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def inside_t(x, y, size):
    """A simple 'T' mark (top bar + stem), proportional to size."""
    bar = (0.24 * size <= x <= 0.76 * size) and (0.26 * size <= y <= 0.38 * size)
    stem = (0.43 * size <= x <= 0.57 * size) and (0.26 * size <= y <= 0.76 * size)
    return bar or stem


def render(size, color, alpha, ss=2):
    """Rounded square in `color` (vertical light gradient) with a white T. 2x2 supersampled edges."""
    light = mix(color, (255, 255, 255), 0.18)
    dark = mix(color, (0, 0, 0), 0.12)
    white = (250, 248, 245)
    radius = size * 0.22
    rows = []
    for y in range(size):
        bg = mix(light, dark, y / max(1, size - 1))
        row = bytearray()
        for x in range(size):
            acc = [0, 0, 0]
            cover = 0
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    py = y + (sy + 0.5) / ss
                    if alpha and not inside_rounded(px, py, size, radius):
                        continue
                    c = white if inside_t(px, py, size) else bg
                    acc[0] += c[0]
                    acc[1] += c[1]
                    acc[2] += c[2]
                    cover += 1
            n = ss * ss
            if alpha:
                if cover == 0:
                    row += b"\x00\x00\x00\x00"
                else:
                    row += bytes((acc[0] // cover, acc[1] // cover, acc[2] // cover, 255 * cover // n))
            else:
                row += bytes((acc[0] // n, acc[1] // n, acc[2] // n))
        rows.append(bytes(row))
    return png_bytes(size, size, rows, alpha)


def main():
    with open(os.path.join(BRAND_DIR, "BrandConfig.json"), encoding="utf-8") as f:
        brand = json.load(f)
    color = hex_rgb(brand["primary_color"])

    logo_path = os.path.join(BRAND_DIR, brand["logo"])
    with open(logo_path, "wb") as f:
        f.write(render(512, color, alpha=True))
    print("wrote", logo_path)

    icon_dir = os.path.join(ASSETS, "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    with open(os.path.join(icon_dir, "AppIcon.png"), "wb") as f:
        # Icons are square without transparency; iOS applies the corner mask itself.
        f.write(render(1024, color, alpha=False, ss=1))
    icon_contents = {
        "images": [
            {"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
        ],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(icon_dir, "Contents.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(icon_contents, f, indent=2)
        f.write("\n")
    print("wrote", os.path.join(icon_dir, "AppIcon.png"))

    accent_dir = os.path.join(ASSETS, "AccentColor.colorset")
    os.makedirs(accent_dir, exist_ok=True)
    r, g, b = color
    accent = {
        "colors": [
            {
                "idiom": "universal",
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "red": f"0x{r:02X}",
                        "green": f"0x{g:02X}",
                        "blue": f"0x{b:02X}",
                        "alpha": "1.000",
                    },
                },
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(accent_dir, "Contents.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(accent, f, indent=2)
        f.write("\n")
    with open(os.path.join(ASSETS, "Contents.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
        f.write("\n")
    print("wrote AccentColor", brand["primary_color"])


if __name__ == "__main__":
    main()
