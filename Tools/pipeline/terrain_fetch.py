"""Downloads the Terrarium elevation tiles that cover New Zealand into .cache/terrain/.

Source: AWS Open Data "Terrain Tiles" (Mapzen / Tilezen joerd), zoom 10. Zoom 8 is read
first to find which zoom 10 tiles hold any land, so open sea is never fetched.
"""

from __future__ import annotations

import concurrent.futures as cf
import math
import time
import urllib.error
import urllib.request

from common import CACHE_DIR, NZ_BBOX, PIPELINE_UA, log
from png import decode_rgb

URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
TILE_DIR = CACHE_DIR / "terrain"
ZOOM = 10
PROBE_ZOOM = 8
LAND_M = 0.5


def tile_of(lat: float, lon: float, z: int) -> tuple[int, int]:
    n = 2**z
    y = (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n
    return int((lon + 180) / 360 * n), int(y)


def tile_path(z: int, x: int, y: int):
    return TILE_DIR / str(z) / f"{x}_{y}.png"


def fetch_tile(z: int, x: int, y: int) -> None:
    path = tile_path(z, x, y)
    if path.exists():
        return
    for attempt in range(5):
        try:
            req = urllib.request.Request(URL.format(z=z, x=x, y=y), headers={"User-Agent": PIPELINE_UA})
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
            return
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if attempt == 4:
                raise
            time.sleep(2**attempt)


def fetch_all(tiles: list[tuple[int, int, int]]) -> None:
    with cf.ThreadPoolExecutor(12) as pool:
        for done, _ in enumerate(pool.map(lambda t: fetch_tile(*t), tiles), 1):
            if done % 200 == 0:
                log(f"  terrain: {done}/{len(tiles)} tiles")


def land_tiles() -> list[tuple[int, int, int]]:
    """The zoom 10 tiles that hold land, sorted."""
    s, w, n, e = NZ_BBOX
    x0, y0 = tile_of(n, w, PROBE_ZOOM)
    x1, y1 = tile_of(s, e, PROBE_ZOOM)
    probe = [(PROBE_ZOOM, x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)]
    fetch_all(probe)
    scale = 2 ** (ZOOM - PROBE_ZOOM)
    cell = 256 // scale
    out = []
    for _, px, py in probe:
        _, _, rgb = decode_rgb(tile_path(PROBE_ZOOM, px, py).read_bytes())
        for j in range(scale):
            for i in range(scale):
                land = any(
                    rgb[o] * 256 + rgb[o + 1] + rgb[o + 2] / 256 - 32768 > LAND_M
                    for r in range(j * cell, (j + 1) * cell)
                    for o in range((r * 256 + i * cell) * 3, (r * 256 + (i + 1) * cell) * 3, 3)
                )
                if land:
                    out.append((ZOOM, px * scale + i, py * scale + j))
    return sorted(out)


if __name__ == "__main__":
    tiles = land_tiles()
    log(f"terrain: {len(tiles)} zoom {ZOOM} tiles hold land")
    fetch_all(tiles)
    total = sum(tile_path(*t).stat().st_size for t in tiles)
    log(f"terrain: {total / 1e6:.0f} MB on disk")
