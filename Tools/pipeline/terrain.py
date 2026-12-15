"""Joins the cached elevation tiles into one height grid for the whole country.

The grid is Web Mercator at zoom 9 pixels (about 230 m on the ground in the middle of New
Zealand), each sample the mean of four zoom 10 pixels. Heights are UInt16 in sixteenths of a
metre, sea level and below is 0. Written raw to .cache/terrain/heights-z9.raw for land.py.
"""

from __future__ import annotations

import array
import multiprocessing as mp

from common import log
from png import decode_rgb
from terrain_fetch import TILE_DIR, ZOOM, fetch_all, land_tiles, tile_path

GRID_ZOOM = 9
# Grid origin and size in zoom 9 tiles: covers 165.9 to 179.3 E, 33.7 to 47.6 S.
X0, Y0, COLS, ROWS = 492, 307, 20, 27


def half_tile(tile: tuple[int, int, int]) -> tuple[int, int, bytes]:
    z, x, y = tile
    _, _, rgb = decode_rgb(tile_path(z, x, y).read_bytes())
    metres = [rgb[i] * 256 + rgb[i + 1] + rgb[i + 2] / 256 - 32768 for i in range(0, len(rgb), 3)]
    out = array.array("H")
    for r in range(0, 256, 2):
        a, b = r * 256, (r + 1) * 256
        for c in range(0, 256, 2):
            mean = (metres[a + c] + metres[a + c + 1] + metres[b + c] + metres[b + c + 1]) / 4
            out.append(0 if mean <= 0 else min(65535, round(mean * 16)))
    return x, y, out.tobytes()


def build():
    tiles = land_tiles()
    fetch_all(tiles)
    width, height = COLS * 256, ROWS * 256
    grid = array.array("H", bytes(width * height * 2))
    with mp.Pool() as pool:
        for x, y, data in pool.imap_unordered(half_tile, tiles, 8):
            half = array.array("H", data)
            ox, oy = x * 128 - X0 * 256, y * 128 - Y0 * 256
            for r in range(128):
                start = (oy + r) * width + ox
                if 0 <= oy + r < height and 0 <= ox <= width - 128:
                    grid[start : start + 128] = half[r * 128 : (r + 1) * 128]
    path = TILE_DIR / "heights-z9.raw"
    path.write_bytes(grid.tobytes())
    log(f"terrain: {width} x {height} grid, highest {max(grid) / 16:.0f} m, {path.stat().st_size / 1e6:.0f} MB raw")


if __name__ == "__main__":
    build()
