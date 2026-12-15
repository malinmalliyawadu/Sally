"""Heights for the land layer: spike removal, sea at sea level, flat lakes, tiled encoding.

Input is terrain.py's grid (.cache/terrain/heights-z9.raw, UInt16 sixteenths of a metre).
The source has artefacts near the coast: clusters of 4096 m spikes, fences along tile seams
and holes at sea level inland. They are found with robust local statistics (median and
median absolute deviation of the land samples in a 5 x 5 window) and replaced by the local
median, which leaves real summits and steep Fiordland walls alone.
"""

from __future__ import annotations

import array
import multiprocessing as mp
import struct
import zlib

from common import log
from land_geo import HEIGHT, TILE, TILES_X, TILES_Y, WIDTH
from terrain_fetch import TILE_DIR

RAW = TILE_DIR / "heights-z9.raw"
# Quarter metres: no terracing in hillshade on the plains, and still well inside UInt16.
METRES_PER_UNIT = 0.25
SIXTEENTHS = 16

# Outlier rules, in metres.
SPIKE_MIN = 350  # a sample this far above its neighbourhood median, and
SPIKE_MAD = 4.0  # this many median absolute deviations above it, is a spike
LOW_SPIKE_MIN = 150  # in low country: this far above the median, more than the median
LOW_SPIKE_MAD = 8.0  # itself, and this many deviations above it (coastal spike remnants)
NEVER_ABOVE = 3780  # nothing in New Zealand is higher (Aoraki is 3724 m)
HOLE_BELOW = 5  # a sample this low on land ...
HOLE_MEDIAN = 60  # ... with a neighbourhood median above this is a hole
SEAM_BELOW = 25  # a sample this low on land, under a quarter of the median and this many
SEAM_MAD = 5.0  # deviations below it, is a hole too (the seams the source has in places)
PASSES = 6

_h: array.array | None = None
_land: bytearray | None = None


def load_raw() -> array.array:
    grid = array.array("H")
    grid.frombytes(RAW.read_bytes())
    if len(grid) != WIDTH * HEIGHT:
        raise ValueError(f"{RAW} has {len(grid)} samples, expected {WIDTH * HEIGHT}")
    return grid


def _land_near(h, land, i: int, j: int, r: int) -> list[int]:
    """Heights of the land samples within r of (i, j), not counting (i, j)."""
    k = j * WIDTH + i
    i0, i1 = max(0, i - r), min(WIDTH - 1, i + r)
    near = []
    for jj in range(max(0, j - r), min(HEIGHT - 1, j + r) + 1):
        base = jj * WIDTH
        for kk in range(base + i0, base + i1 + 1):
            if land[kk] and kk != k:
                near.append(h[kk])
    return near


def _clean_tile(tile: tuple[int, int]) -> list[tuple[int, int]]:
    tx, ty = tile
    h, land = _h, _land
    fixes = []
    spike_min, hole_below, hole_median = SPIKE_MIN * 16, HOLE_BELOW * 16, HOLE_MEDIAN * 16
    never = NEVER_ABOVE * 16
    low_spike_min = LOW_SPIKE_MIN * 16
    seam_below = SEAM_BELOW * 16
    for j in range(ty * TILE, (ty + 1) * TILE):
        row = j * WIDTH
        if not any(land[row + tx * TILE : row + (tx + 1) * TILE]):
            continue
        for i in range(tx * TILE, (tx + 1) * TILE):
            k = row + i
            if not land[k]:
                continue
            v = h[k]
            near = _land_near(h, land, i, j, 2)
            if len(near) < 6:
                # On a spit or a small island: look a little wider.
                near = _land_near(h, land, i, j, 3)
            if len(near) < 3:
                if v > never:
                    fixes.append((k, max(near, default=0)))
                continue
            near.sort()
            n = len(near)
            m = near[n // 2] if n % 2 else (near[n // 2 - 1] + near[n // 2]) // 2
            if v > never:
                fixes.append((k, m))
                continue
            rise = v - m
            if rise > low_spike_min:
                dev = sorted(abs(x - m) for x in near)
                mad = dev[n // 2]
                if (rise > spike_min and rise > SPIKE_MAD * mad) or (rise > m and rise > LOW_SPIKE_MAD * mad):
                    fixes.append((k, m))
            elif v < seam_below and m > hole_median and v * 4 < m:
                if v < hole_below:
                    fixes.append((k, m))
                else:
                    dev = sorted(abs(x - m) for x in near)
                    if m - v > SEAM_MAD * dev[n // 2]:
                        fixes.append((k, m))
    return fixes


def clean(h: array.array, land: bytearray) -> int:
    """Replaces spikes and holes on land in place. Returns how many samples changed."""
    global _h, _land
    tiles = [(tx, ty) for ty in range(TILES_Y) for tx in range(TILES_X)]
    total = 0
    for p in range(PASSES):
        _h, _land = h, land
        fixes = []
        with mp.get_context("fork").Pool() as pool:
            for part in pool.imap_unordered(_clean_tile, tiles, 4):
                fixes.extend(part)
        fixes.sort()
        for k, v in fixes:
            h[k] = v
        total += len(fixes)
        log(f"  heights pass {p + 1}: {len(fixes)} samples replaced")
        if not fixes:
            break
    _h = _land = None
    return total


def settle_water(h: array.array, water) -> list[tuple[str, float]]:
    """Sea to 0, each lake to one level (the median of its samples away from the shore)."""
    land, lake_id = water.land, water.lake_id
    for k in range(WIDTH * HEIGHT):
        if not land[k]:
            h[k] = 0
    cells: dict[int, list[int]] = {}
    for k, lid in enumerate(lake_id):
        if lid:
            cells.setdefault(lid, []).append(k)
    levels = []
    for lid in sorted(cells):
        ks = cells[lid]
        inner = [k for k in ks if _inland(lake_id, k, lid)]
        sample = sorted(h[k] for k in (inner or ks))
        level = sample[len(sample) // 2]
        for k in ks:
            h[k] = level
        levels.append((water.lakes[lid - 1]["name"], level / SIXTEENTHS))
    return levels


def _inland(lake_id, k: int, lid: int) -> bool:
    """True when every sample within two of k belongs to the same lake."""
    j, i = divmod(k, WIDTH)
    if not (2 <= i < WIDTH - 2 and 2 <= j < HEIGHT - 2):
        return False
    for dj in (-2, 0, 2):
        for di in (-2, 0, 2):
            if lake_id[k + dj * WIDTH + di] != lid:
                return False
    return True


# ---------------------------------------------------------------------------
# Encoding
# ---------------------------------------------------------------------------


def _deflate(data: bytes) -> bytes:
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(data) + c.flush()


def _encode_tile(tile: tuple[int, int]) -> tuple[int, int, bytes | None]:
    tx, ty = tile
    h = _h
    scale = SIXTEENTHS * METRES_PER_UNIT
    units = []
    for j in range(ty * TILE, (ty + 1) * TILE):
        row = j * WIDTH + tx * TILE
        units.extend(int(v / scale + 0.5) for v in h[row : row + TILE])
    if not any(units):
        return tx, ty, None
    lo = bytearray(TILE * TILE)
    hi = bytearray(TILE * TILE)
    for j in range(TILE):
        base = j * TILE
        prev_row = base - TILE
        for i in range(TILE):
            k = base + i
            if i:
                prev = units[k - 1]
            elif j:
                prev = units[prev_row]
            else:
                prev = 0
            d = units[k] - prev
            z = d << 1 if d >= 0 else ((-d) << 1) - 1
            lo[k] = z & 255
            hi[k] = z >> 8
    return tx, ty, _deflate(bytes(lo) + bytes(hi))


def encode(h: array.array) -> bytes:
    global _h
    _h = h
    tiles = [(tx, ty) for ty in range(TILES_Y) for tx in range(TILES_X)]
    with mp.get_context("fork").Pool() as pool:
        done = {(tx, ty): data for tx, ty, data in pool.imap_unordered(_encode_tile, tiles, 4)}
    _h = None
    body = bytearray()
    count = 0
    for t in tiles:
        data = done[t]
        if data is None:
            continue
        body += struct.pack("<HHI", t[0], t[1], len(data)) + data
        count += 1
    return b"SLH1" + struct.pack("<IIIfI", WIDTH, HEIGHT, TILE, METRES_PER_UNIT, count) + bytes(body)
