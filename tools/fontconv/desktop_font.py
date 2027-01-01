#!/usr/bin/env python3
"""Bake Inter and JetBrains Mono for the desktop. Run only when changing them.

    PYTHONPATH=build/svg-tools python3 tools/fontconv/desktop_font.py

Needs Pillow and HarfBuzz's hb-shape; the OS and ordinary builds do not.
Sources and licences live in assets/fonts; the atlases stay under SIL OFL 1.1.

Each text style (STYLES, the same order as typography.zig) is drawn at 1x and
2x. Letters are drawn eight times as large and averaged down, so their shapes
are the designer's, not bent to the pixel grid. Widths keep 1/64 of a pixel
and pairs have the font's own kerning, so spacing is even.

inter-atlas.bin, little endian: for each style, for 1x then 2x, 95 glyphs of
offset u32, width u8, height u8, left i8, top i8 (from the baseline), advance
u16 (1/64 pixel), u16 0; then for each style 95 x 95 kerning bytes in 1/512 of
the size; then the pixels (coverage).
"""
import json
import pathlib
import struct
import subprocess

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
DEST = ROOT / "userland/libs/typography"
OVER = 8
# points, optical size, weight, tracking in 1/1000 of the size
STYLES = (
    (13, 14, 460, 0),    # 1 body
    (24, 28, 640, -18),  # 2 heading
    (36, 32, 620, -20),  # 3 large
    (64, 32, 600, -24),  # 4 hero
    (13, 14, 620, 0),    # 5 strong
    (11, 14, 480, 4),    # 6 small
    (17, 20, 640, -10),  # 7 title
    (11, 14, 620, 10),   # 8 small strong
    (13, 14, 540, 0),    # 9 menu
)
CODES = range(32, 127)


def face(source, size, axes):
    font = ImageFont.truetype(str(ROOT / "assets/fonts" / source), size)
    font.set_variation_by_axes(axes)
    return font


def cover(font, char):
    """One glyph at the final size: coverage, left and top from the origin."""
    left, top, right, bottom = font.getbbox(char, anchor="ls")
    if right <= left or bottom <= top:
        return 0, 0, 0, 0, b""
    x0, y0 = left // OVER, top // OVER
    x1, y1 = -(-right // OVER), -(-bottom // OVER)
    big = Image.new("L", ((x1 - x0) * OVER, (y1 - y0) * OVER))
    ImageDraw.Draw(big).text((-x0 * OVER, -y0 * OVER), char, font=font, anchor="ls", fill=255)
    small = big.resize((x1 - x0, y1 - y0), Image.Resampling.BOX)
    return small.width, small.height, x0, y0, small.tobytes()


def kerning(opsz, weight):
    """Extra advance for each pair, in 1/512 of the size. Pillow alone leaves
    the font's pair spacing out without saying so, so ask HarfBuzz."""
    pairs = "\n".join(chr(a) + chr(b) for a in CODES for b in CODES) + "\n"
    widths = []
    for enabled in (0, 1):
        result = subprocess.run([
            "hb-shape", str(ROOT / "assets/fonts/Inter.ttf"), "--font-size=5120",
            f"--variations=opsz={opsz},wght={weight}", "--direction=ltr", "--script=Latn", "--language=en",
            f"--features=kern={enabled},liga=0,clig=0,calt=0", "--output-format=json"],
            input=pairs, text=True, capture_output=True, check=True)
        rows = result.stdout.splitlines()
        assert len(rows) == 95 * 95
        widths.append([sum(g["ax"] for g in json.loads(row)) for row in rows])
    out = bytes(struct.pack(f"{95 * 95}b", *(max(-128, min(127, round((k - p) / 10))) for p, k in zip(*widths))))
    assert any(out), "no kerning in the font's answer"
    return out


def bake_inter():
    header, pixels, pairs = [], bytearray(), bytearray()
    seen = {}
    base = len(STYLES) * 2 * 95 * 12 + len(STYLES) * 95 * 95
    for points, opsz, weight, tracking in STYLES:
        for backing in (1, 2):
            size = points * backing
            font = face("Inter.ttf", size * OVER, [opsz, weight])
            for code in CODES:
                w, h, x, y, data = cover(font, chr(code))
                advance = round((font.getlength(chr(code)) / OVER + size * tracking / 1000) * 64)
                header.append(struct.pack("<IBBbbHH", base + len(pixels), w, h, x, y, advance, 0))
                pixels += data
        if (opsz, weight) not in seen:
            seen[opsz, weight] = kerning(opsz, weight)
        pairs += seen[opsz, weight]
    out = b"".join(header) + bytes(pairs) + bytes(pixels)
    (DEST / "inter-atlas.bin").write_bytes(out)
    print(f"Inter: {len(STYLES)} styles, {len(out)} bytes")


def bake_mono():
    """The terminal's fixed grid: 8 x 16 points a cell, whole-pixel advance."""
    header, pixels = [], bytearray()
    for size in (13, 26):
        font = face("JetBrainsMono.ttf", size * OVER, [480])
        for code in CODES:
            w, h, x, y, data = cover(font, chr(code))
            header.append(struct.pack("<IBBbbHH", 2 * 95 * 12 + len(pixels), w, h, x, y, round(size * 0.6) * 64, 0))
            pixels += data
    (DEST / "mono-atlas.bin").write_bytes(b"".join(header) + bytes(pixels))


if __name__ == "__main__":
    bake_inter()
    bake_mono()
