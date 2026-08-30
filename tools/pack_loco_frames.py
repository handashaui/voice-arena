#!/usr/bin/env python3
"""Chroma-key walk/idle frames onto a shared 1024 canvas with a stable foot baseline."""
from __future__ import annotations

from collections import deque
from pathlib import Path

from PIL import Image

OUT_SIZE = 1024
FOOT_Y = 921
SUBJECT_H = 818
MARGIN = 24


def is_key(r: int, g: int, b: int) -> bool:
    return r > 90 and b > 90 and g < 160 and (int(r) + int(b)) > int(g) * 2 + 30


def key_to_alpha(im: Image.Image) -> Image.Image:
    rgba = im.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    visited = [[False] * w for _ in range(h)]
    q: deque[tuple[int, int]] = deque()
    for x, y in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        q.append((x, y))
    while q:
        x, y = q.popleft()
        if x < 0 or y < 0 or x >= w or y >= h or visited[y][x]:
            continue
        visited[y][x] = True
        r, g, b, a = px[x, y]
        if a == 0 or not is_key(r, g, b):
            continue
        px[x, y] = (0, 0, 0, 0)
        q.append((x + 1, y))
        q.append((x - 1, y))
        q.append((x, y + 1))
        q.append((x, y - 1))
    # despill leftover magenta fringe on the silhouette
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a > 0 and r > 110 and b > 110 and g < 150:
                spill = min(r, b) - g
                if spill > 20:
                    px[x, y] = (r, g, b, max(0, a - spill * 2))
    return rgba


def pack(src: Image.Image) -> Image.Image:
    keyed = key_to_alpha(src)
    bbox = keyed.split()[-1].getbbox()
    if not bbox:
        return Image.new("RGBA", (OUT_SIZE, OUT_SIZE), (0, 0, 0, 0))
    sub = keyed.crop(bbox)
    sw, sh = sub.size
    # Same vertical scale for every frame so a stretch pose does not shrink the body.
    scale = SUBJECT_H / float(sh)
    nw = max(1, int(round(sw * scale)))
    nh = max(1, int(round(sh * scale)))
    sub = sub.resize((nw, nh), Image.Resampling.NEAREST)
    out_w = max(OUT_SIZE, nw + MARGIN * 2)
    out_h = OUT_SIZE
    canvas = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    x = (out_w - nw) // 2
    y = FOOT_Y - nh
    canvas.paste(sub, (x, y), sub)
    return canvas


def pack_file(src_path: Path, dest: Path) -> None:
    im = Image.open(src_path)
    packed = pack(im)
    dest.parent.mkdir(parents=True, exist_ok=True)
    packed.save(dest, "PNG")
    print("wrote", dest, packed.size)


def sheet(paths: list[Path], dest: Path, cols: int) -> None:
    frames = [Image.open(p).convert("RGBA") for p in paths]
    w, h = frames[0].size
    rows = (len(frames) + cols - 1) // cols
    cell = 256
    out = Image.new("RGBA", (cell * cols, cell * rows), (24, 18, 28, 255))
    for i, fr in enumerate(frames):
        thumb = fr.resize((cell, cell), Image.Resampling.NEAREST)
        r, c = divmod(i, cols)
        out.paste(thumb, (c * cell, r * cell), thumb)
    dest.parent.mkdir(parents=True, exist_ok=True)
    out.save(dest, "PNG")
    print("wrote", dest)
