"""Renders PNG previews of the built land layer, read back through validate.py's reader.

    python3 Tools/pipeline/land_preview.py <out dir> [region ...]

For checking the files by eye: hillshaded heights, water from the distance field (edges
anti-aliased at the preview scale), lines and the first peaks. Regions are listed in REGIONS.
"""

from __future__ import annotations

import math
import multiprocessing as mp
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from png import encode_rgb  # noqa: E402
from validate import LAND_DIR, LandHeights, LandWater, land_grid, read_land_lines  # noqa: E402

# name: (lat, lon, span in grid units, pixels per grid unit)
REGIONS = {
    "country": (-41.0, 173.0, 5120, 0.16),
    "taupo": (-38.80, 175.90, 170, 4),
    "wakatipu": (-45.05, 168.55, 220, 3),
    "milford": (-44.62, 167.86, 70, 10),
    "marlborough": (-41.12, 174.05, 300, 2.4),
    "auckland": (-36.86, 174.78, 220, 3),
    "banks": (-43.72, 172.85, 220, 3),
    "wellington": (-41.28, 174.80, 120, 6),
    "coromandel": (-36.12, 175.40, 150, 4),
}

COLOURS = {0: (200, 40, 40), 1: (235, 160, 40), 2: (40, 110, 220)}

_heights = _water = _lines = _peaks = None


def _load():
    global _heights, _water, _lines, _peaks
    import json

    _heights = LandHeights((LAND_DIR / "heights.bin").read_bytes())
    _water = LandWater((LAND_DIR / "water.bin").read_bytes())
    _lines = read_land_lines((LAND_DIR / "lines.bin").read_bytes())
    _peaks = json.loads((LAND_DIR / "peaks.json").read_text(encoding="utf-8"))["peaks"]


def _bilinear(sample, x: float, y: float) -> float:
    x, y = x - 0.5, y - 0.5
    i, j = math.floor(x), math.floor(y)
    fx, fy = x - i, y - j
    a, b, c, d = sample(i, j), sample(i + 1, j), sample(i, j + 1), sample(i + 1, j + 1)
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def render(name: str, out_dir: Path) -> Path:
    lat, lon, span, scale = REGIONS[name]
    cx, cy = land_grid(lat, lon)
    if name == "country":
        cx, cy = 2560, 3456
        size_w, size_h = int(5120 * scale), int(6912 * scale)
    else:
        size_w = size_h = int(span * scale)
    x0, y0 = cx - size_w / scale / 2, cy - size_h / scale / 2
    hs, ws = _heights.sample, _water.sample
    rgb = bytearray(size_w * size_h * 3)
    step = 1 / scale
    for py in range(size_h):
        gy = y0 + (py + 0.5) * step
        for px in range(size_w):
            gx = x0 + (px + 0.5) * step
            h = _bilinear(hs, gx, gy)
            e = 1.0 if scale < 1 else max(step, 0.5)
            dzdx = (_bilinear(hs, gx + e, gy) - _bilinear(hs, gx - e, gy)) / (2 * e * 230)
            dzdy = (_bilinear(hs, gx, gy + e) - _bilinear(hs, gx, gy - e)) / (2 * e * 230)
            shade = max(0.0, min(1.0, 0.75 + (-dzdx + -dzdy) * 0.9))
            base = 120 + min(110, h / 3000 * 110)
            land = (base * shade * 0.95, base * shade, base * shade * 0.85)
            d = (_bilinear(ws, gx, gy) - 128) / 16  # grid units, positive in water
            cover = max(0.0, min(1.0, 0.5 + d * scale))
            sea = (60, 90, 130)
            o = (py * size_w + px) * 3
            for c in range(3):
                rgb[o + c] = int(land[c] * (1 - cover) + sea[c] * cover)

    def plot(x, y, colour):
        px, py = int((x - x0) * scale), int((y - y0) * scale)
        if 0 <= px < size_w and 0 <= py < size_h:
            o = (py * size_w + px) * 3
            rgb[o : o + 3] = bytes(colour)

    for kind, pts in _lines:
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            n = max(1, int(math.hypot(bx - ax, by - ay) * scale * 2))
            for s in range(n + 1):
                plot(ax + (bx - ax) * s / n, ay + (by - ay) * s / n, COLOURS[kind])
    for p in _peaks[:300]:
        gx, gy = land_grid(p["lat"], p["lon"])
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                plot(gx + dx / scale, gy + dy / scale, (255, 255, 255))
    path = out_dir / f"{name}.png"
    path.write_bytes(encode_rgb(size_w, size_h, rgb))
    return path


def main() -> None:
    out_dir = Path(sys.argv[1])
    out_dir.mkdir(parents=True, exist_ok=True)
    names = sys.argv[2:] or list(REGIONS)
    _load()
    with mp.get_context("fork").Pool() as pool:
        for path in pool.starmap(render, [(n, out_dir) for n in names]):
            print(path)


if __name__ == "__main__":
    main()
