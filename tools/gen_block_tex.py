#!/usr/bin/env python3
"""Write 32x32 nearest-neighbor cube textures for the 3D valley grid."""
from __future__ import annotations

import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game" / "assets" / "blocks"
SIZE = 32


def _chunk(tag: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(tag + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)


def write_png(path: Path, pixels: list[tuple[int, int, int]]) -> None:
    raw = b""
    for y in range(SIZE):
        raw += b"\x00"
        for x in range(SIZE):
            r, g, b = pixels[y * SIZE + x]
            raw += bytes((r, g, b, 255))
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr)
    png += _chunk(b"IDAT", zlib.compress(raw, 9)) + _chunk(b"IEND", b"")
    path.write_bytes(png)


def n(x: int, y: int, s: int) -> int:
    v = (x * 374761393 + y * 668265263 + s * 1274126177) & 0xFFFFFFFF
    return (v >> 16) & 255


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return (
        int(a[0] + (b[0] - a[0]) * t),
        int(a[1] + (b[1] - a[1]) * t),
        int(a[2] + (b[2] - a[2]) * t),
    )


def clamp_rgb(c: tuple[int, int, int]) -> tuple[int, int, int]:
    return (max(0, min(255, c[0])), max(0, min(255, c[1])), max(0, min(255, c[2])))


def dirt() -> list[tuple[int, int, int]]:
    base = (168, 132, 88)
    dark = (132, 98, 62)
    light = (196, 164, 112)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = n(x, y, 1)
            c = base
            if v > 210:
                c = light
            elif v < 50:
                c = dark
            if n(x, y, 2) < 18:
                c = mix(c, (110, 82, 50), 0.5)
            px.append(c)
    return px


def cracked() -> list[tuple[int, int, int]]:
    px = dirt()
    crack = (58, 40, 28)
    # polygonal cracks
    segs = [
        (2, 4, 12, 10),
        (12, 10, 22, 6),
        (22, 6, 30, 14),
        (8, 2, 10, 18),
        (10, 18, 4, 28),
        (10, 18, 20, 24),
        (20, 24, 28, 30),
        (18, 8, 16, 22),
        (24, 16, 14, 28),
    ]
    for x0, y0, x1, y1 in segs:
        steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(steps + 1):
            t = i / steps
            x = int(x0 + (x1 - x0) * t)
            y = int(y0 + (y1 - y0) * t)
            for dx in (-1, 0, 1):
                for dy in (0,):
                    xx, yy = x + dx, y + dy
                    if 0 <= xx < SIZE and 0 <= yy < SIZE:
                        px[yy * SIZE + xx] = crack
    return px


def mud() -> list[tuple[int, int, int]]:
    wet = (72, 52, 36)
    gloss = (118, 96, 70)
    slime = (52, 78, 48)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = n(x, y, 7)
            c = wet
            if ((x + y * 2) % 11) < 2:
                c = slime
            if v > 200:
                c = gloss
            if 10 < x < 22 and 8 < y < 14 and n(x, y, 8) > 120:
                c = mix(c, (160, 140, 100), 0.35)
            px.append(c)
    return px


def brick() -> list[tuple[int, int, int]]:
    mortar = (72, 42, 34)
    a = (196, 108, 70)
    b = (176, 88, 52)
    c = (210, 124, 82)
    px = [(0, 0, 0)] * (SIZE * SIZE)
    bh, bw, m = 8, 16, 2
    for y in range(SIZE):
        row = y // bh
        off = (bw // 2) if row % 2 else 0
        ly = y % bh
        for x in range(SIZE):
            lx = (x + off) % bw
            if lx < m or ly < m:
                px[y * SIZE + x] = mortar
            else:
                salt = n(x // 2, y // 2, 11 + row)
                if salt > 180:
                    col = c
                elif salt < 70:
                    col = b
                else:
                    col = a
                px[y * SIZE + x] = col
    return px


def melted() -> list[tuple[int, int, int]]:
    crust = (48, 28, 22)
    glow = (255, 110, 32)
    hot = (255, 200, 70)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = n(x, y, 21)
            c = crust
            if v > 220:
                c = mix(crust, glow, 0.35)
            px.append(c)
    drips = [(6, 0, 10), (14, 2, 18), (22, 0, 14), (28, 4, 12)]
    for cx, top, length in drips:
        for y in range(top, min(SIZE, top + length)):
            w = 1 if y > top + length // 2 else 2
            for dx in range(-w, w + 1):
                x = cx + dx
                if 0 <= x < SIZE:
                    t = (y - top) / max(1, length)
                    px[y * SIZE + x] = mix(hot, glow, t)
    for x, y in ((4, 20), (18, 24), (10, 28), (26, 22)):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            px[y * SIZE + x] = hot
    return px


def nest() -> list[tuple[int, int, int]]:
    straw = (210, 168, 96)
    dark = (150, 102, 58)
    tip = (232, 200, 130)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            # two-direction weave
            d1 = (x + y) % 6
            d2 = (x - y) % 7
            if d1 == 0:
                c = dark
            elif d2 == 0:
                c = mix(straw, dark, 0.4)
            elif n(x, y, 31) > 230:
                c = tip
            else:
                c = straw
            px.append(c)
    return px


def nest_rock() -> list[tuple[int, int, int]]:
    stone = (168, 152, 132)
    dark = (110, 96, 82)
    crack = (150, 72, 58)
    lite = (198, 186, 168)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = n(x, y, 41)
            c = stone
            if v > 200:
                c = lite
            elif v < 40:
                c = dark
            px.append(c)
    segs = [(3, 6, 14, 12), (14, 12, 28, 8), (8, 2, 12, 28), (18, 4, 20, 30), (4, 22, 26, 18)]
    for x0, y0, x1, y1 in segs:
        steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(steps + 1):
            t = i / steps
            x = int(x0 + (x1 - x0) * t)
            y = int(y0 + (y1 - y0) * t)
            if 0 <= x < SIZE and 0 <= y < SIZE:
                px[y * SIZE + x] = crack
    return px


def scorch() -> list[tuple[int, int, int]]:
    char = (38, 32, 28)
    ash = (22, 18, 16)
    ember = (210, 78, 22)
    coal = (12, 10, 9)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            v = n(x, y, 61)
            c = char
            if v > 210:
                c = mix(char, (70, 58, 48), 0.45)
            elif v < 40:
                c = ash
            if n(x, y, 62) < 14:
                c = coal
            if n(x, y, 63) > 248:
                c = ember
            px.append(c)
    return px


def rim() -> list[tuple[int, int, int]]:
    earth = (92, 62, 40)
    dark = (64, 42, 28)
    pebble = (140, 138, 132)
    lite = (120, 88, 58)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            band = (y // 6) % 2
            c = earth if band == 0 else mix(earth, dark, 0.35)
            if n(x, y, 51) < 28:
                c = dark
            if n(x, y, 52) > 242:
                c = pebble
            elif n(x, y, 53) > 220:
                c = lite
            px.append(c)
    return px


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    jobs = {
        "dirt": dirt,
        "cracked": cracked,
        "mud": mud,
        "brick": brick,
        "melted": melted,
        "nest": nest,
        "nest_rock": nest_rock,
        "rim": rim,
        "scorch": scorch,
    }
    for name, fn in jobs.items():
        write_png(OUT / ("%s.png" % name), fn())
        print("wrote", name)


if __name__ == "__main__":
    main()
