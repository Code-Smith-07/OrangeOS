#!/usr/bin/env python3
"""Bake OrangeOS's icons into userland/libs/desktop-ui/icons.bin.

    PYTHONPATH=build/svg-tools DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib \\
      python3 tools/iconconv/desktop_icons.py

Sources (assets/icons, see BRIEF.md there for how each was made):
  art/*.png      photoreal artwork: app icons (opaque squares; the corners
                 are cut here, so every app has exactly the same shape) and
                 objects on a transparent background
  symbols/*.svg  one-colour symbols on a 24-unit grid
  cursors/*.svg  the pointer and the resize arrows

Every icon is stored at the sizes it is shown at (LEVELS, in pixels), made
here with a good filter; ui.zig picks the right one. The guest never shrinks
a large picture by itself, which is what made small icons rough.

Format, little endian: for each icon, in the order of ui.Icon, a 52-byte
header: colour (u32: 0xFFRRGGBB for a symbol, stored as alpha only; 0 for
artwork, stored as premultiplied RGBA), then six levels of width u16, height
u16, offset u32 (unused ones 0), largest first. Then the pixels.
"""
import io
import pathlib
import re
import struct

import cairosvg
import numpy as np
from PIL import Image, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
ICONS = ROOT / "assets/icons"
SLOTS = 6
APP = (192, 88, 60, 40)
OBJECT = (192, 128, 88, 60, 36)
SYMBOL = (48, 40, 36, 32, 28, 20)
NEUTRAL, CALM = 0x5B6472, 0x2F7FD6

# name in ui.Icon: (kind, source, pixel sizes, colour when drawn untinted)
TABLE = [(n, "app", s, APP, 0) for n, s in (
    ("welcome", "welcome"), ("terminal", "terminal"), ("clock", "clock"), ("about", "about"), ("windows", "windows"),
    ("appearance", "settings"), ("files", "files"), ("browser", "browser"), ("editor", "editor"), ("viewer", "viewer"),
    ("calculator", "calculator"), ("activity", "activity"))]
TABLE += [(n, "object", s, OBJECT, 0) for n, s in (
    ("trash", "trash_empty"), ("trash_full", "trash_full"), ("folder", "folder"), ("document", "document"), ("image_file", "picture_file"))]
TABLE += [("brand", "object", "brand", (80, 40), 0)]
TABLE += [(n, "symbol", s, SYMBOL, c) for n, s, c in (
    ("chevron_left", "chevron_left", NEUTRAL), ("chevron_right", "chevron_right", NEUTRAL), ("chevron_up", "chevron_up", NEUTRAL),
    ("close", "close", NEUTRAL), ("minimize", "minus", NEUTRAL), ("maximize", "maximize", NEUTRAL), ("search", "search", NEUTRAL),
    ("wifi", "wifi", NEUTRAL), ("bluetooth", "bluetooth", NEUTRAL), ("speaker", "speaker", NEUTRAL), ("sun", "sun", NEUTRAL),
    ("battery_charging", "battery_charging", NEUTRAL), ("battery_plain", "battery", NEUTRAL), ("controls", "controls", NEUTRAL),
    ("sidebar_home", "home", CALM), ("sidebar_apps", "apps", CALM), ("sidebar_system", "system", CALM), ("sidebar_trash", "trash", CALM),
    ("sidebar_documents", "document", CALM),
    ("sym_bell", "bell", NEUTRAL), ("sym_lock", "lock", NEUTRAL), ("sym_user", "user", NEUTRAL), ("sym_display", "display", NEUTRAL),
    ("sym_keyboard", "keyboard", NEUTRAL), ("sym_clock", "clock", NEUTRAL), ("sym_info", "info", NEUTRAL), ("sym_eye", "eye", NEUTRAL),
    ("sym_pencil", "pencil", NEUTRAL), ("sym_folder_plus", "folder_plus", NEUTRAL), ("sym_restore", "restore", NEUTRAL),
    ("sym_save", "save", NEUTRAL), ("sym_image", "image", NEUTRAL), ("sym_disk", "disk", NEUTRAL), ("sym_reload", "reload", NEUTRAL), ("sym_plus", "plus", NEUTRAL), ("sym_minus", "minus", NEUTRAL))]
TABLE += [(n, "cursor", n, (44, 40), 0) for n in ("pointer", "cursor_resize_h", "cursor_resize_v", "cursor_resize_nwse", "cursor_resize_nesw")]
# The lock screen shows this one large.
EXTRA = {"sym_user": (104, 48, 40, 36, 32, 28)}


def tile(art):
    """An app icon: the artwork cut to the shared shape, with light along its
    top edge, a dark line that holds it on light surfaces, and a soft shadow."""
    canvas, side = 1024, 920
    left, top = (canvas - side) // 2, (canvas - side) // 2 - 10
    # A superellipse: corners that flow into the sides, as on a polished case.
    axis = np.abs((np.arange(side * 2) + 0.5) / side - 1) ** 5
    mask = Image.fromarray((((axis[:, None] + axis[None, :]) <= 1) * 255).astype(np.uint8)).resize((side, side), Image.Resampling.LANCZOS)
    inner = Image.fromarray(((((np.abs((np.arange(side * 2) + 0.5) / side - 1) * side / (side - 9)) ** 5)[:, None] +
                              ((np.abs((np.arange(side * 2) + 0.5) / side - 1) * side / (side - 9)) ** 5)[None, :] <= 1) * 255).astype(np.uint8)).resize((side, side), Image.Resampling.LANCZOS)
    face = np.asarray(art.convert("RGB").resize((side, side), Image.Resampling.LANCZOS)).astype(float)
    rim = (np.asarray(mask).astype(float) - np.asarray(inner)) / 255
    down = np.linspace(0, 1, side)[:, None]
    # Dark artwork gets a brighter edge, all the way round: without it a navy
    # or black icon disappears into a dark dock.
    gloom = 1 - min(1, face[rim > 0.5].mean() / 110)
    light = (rim * np.maximum(np.clip(1 - down * 2.2, 0, 1) * (0.42 + 0.2 * gloom), 0.34 * gloom))[..., None]
    dark = (rim * np.clip(down * 1.6 - 0.5, 0, 1) * 0.30 * (1 - gloom))[..., None]
    face = face * (1 - light) + 255 * light
    face = face * (1 - dark)
    out = Image.new("RGBA", (canvas, canvas))
    shadow = Image.new("L", (canvas, canvas))
    shadow.paste(mask, (left, top + 16))
    shadow = shadow.filter(ImageFilter.GaussianBlur(16)).point(lambda v: int(v * 0.34))
    out.putalpha(shadow)
    front = Image.fromarray(face.clip(0, 255).astype(np.uint8)).convert("RGBA")
    front.putalpha(mask)
    layer = Image.new("RGBA", (canvas, canvas))
    layer.paste(front, (left, top))
    return Image.alpha_composite(out, layer)


def thing(art):
    """An object: nearly solid pixels made solid, or the desktop shows through."""
    pixels = np.asarray(art.convert("RGBA")).copy()
    pixels[..., 3] = np.minimum(255, pixels[..., 3].astype(int) * 255 // 250)
    return Image.fromarray(pixels)


def svg(path, size, view=None):
    text = path.read_text()
    if view:
        text = re.sub(r'viewBox="[^"]*"', f'viewBox="{view}"', text, count=1)
    big = cairosvg.svg2png(bytestring=text.encode(), output_width=size * 4, output_height=size * 4)
    return Image.open(io.BytesIO(big)).convert("RGBA").convert("RGBa").resize((size, size), Image.Resampling.BOX)


def levels(kind, source, sizes):
    if kind in ("app", "object"):
        art = Image.open(ICONS / "art" / f"{source}.png")
        master = (tile(art) if kind == "app" else thing(art)).convert("RGBa")
        for size in sizes:
            small = master.resize((size, size), Image.Resampling.LANCZOS)
            if size <= 88:  # a little crispness lost by making it this small
                alpha = small.getchannel(3)
                sharp = Image.merge("RGB", small.split()[:3]).filter(ImageFilter.UnsharpMask(0.6, 45, 0))
                small = Image.merge("RGBa", (*sharp.split(), alpha))
            yield small
    elif kind == "symbol":
        # The drawings keep two units clear all round; one is enough here.
        for size in sizes:
            yield svg(ICONS / "symbols" / f"{source}.svg", size, "1 1 22 22")
    else:
        for size in sizes:
            yield svg(ICONS / "cursors" / f"{source}.svg", size)


def main():
    zig = (ROOT / "userland/libs/desktop-ui/ui.zig").read_text()
    declared = [n.strip() for n in re.search(r"pub const Icon = enum \{(.*?)\};", zig, re.S)[1].split(",") if n.strip()]
    assert declared == [row[0] for row in TABLE], "ui.Icon and TABLE must list the same icons in the same order"
    header, data, base = bytearray(), bytearray(), len(TABLE) * (4 + SLOTS * 8)
    for name, kind, source, sizes, colour in TABLE:
        sizes = EXTRA.get(name, sizes)
        slots = []
        for image in levels(kind, source, sizes):
            pixels = np.asarray(image)
            slots.append((image.width, image.height, base + len(data)))
            if colour:
                data += pixels[..., 3].tobytes()
            else:
                premultiplied = pixels.copy()
                premultiplied[..., :3] = np.minimum(premultiplied[..., :3], premultiplied[..., 3:4])
                data += premultiplied.tobytes()
        header += struct.pack("<I", 0xFF000000 | colour if colour else 0)
        for slot in slots + [(0, 0, 0)] * (SLOTS - len(slots)):
            header += struct.pack("<HHI", *slot)
    dest = ROOT / "userland/libs/desktop-ui/icons.bin"
    dest.write_bytes(header + data)
    print(f"{len(TABLE)} icons, {dest.stat().st_size} bytes")


if __name__ == "__main__":
    main()
