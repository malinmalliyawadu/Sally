"""Sea and lakes: a land mask at sample centres and a signed distance field to the water edge.

The OSM coastline ways join into closed rings around land (land on the left of each way).
Lakes are named still water, ways or multipolygons with their inner rings (islands such as
Mokoia and Motutaiko), kept only when big enough to read on a 230 m grid. Inside/outside is
decided exactly at each sample centre by an even-odd scanline fill of the vector rings, and
the distance is measured to the vector edges themselves, so the coast is finer than the grid.
"""

from __future__ import annotations

import array
import math
import multiprocessing as mp
import struct
import zlib

import land_osm
from common import log
from land_geo import HEIGHT, TILE, TILES_X, TILES_Y, WIDTH, join_chains, ring_area, simplify, span_rows, to_grid

# Rings are simplified this finely (grid units) before filling: well under one SDF step (1/16).
RING_TOLERANCE = 0.02
# A lake must cover at least this many grid cells (about 0.3 km2) to be drawn.
MIN_LAKE_CELLS = 6.0
STEPS_PER_UNIT = 16
REACH = 127 / STEPS_PER_UNIT  # distances beyond this clamp to 0 or 255

# Set before the worker pool forks.
_water: bytearray | None = None
_tile_segments: dict | None = None


class Water:
    def __init__(self, land: bytearray, lake_id: array.array, lakes: list[dict], segments: list):
        self.land = land  # 1 where the sample centre is inside the coastline
        self.lake_id = lake_id  # lake index + 1 where the sample is in a kept lake on land
        self.lakes = lakes  # [{"name", "area"}]
        self.segments = segments  # water edge segments (x1, y1, x2, y2) in grid units


def _key_chain(geometry: list[dict]) -> list[tuple[float, float]]:
    return [(p["lat"], p["lon"]) for p in geometry]


def _project_ring(chain) -> list[tuple[float, float]]:
    pts = [to_grid(lat, lon) for lat, lon in chain]
    pts = simplify(pts, RING_TOLERANCE)
    if pts[0] == pts[-1]:
        pts = pts[:-1]
    return pts


def coast_rings() -> list[list[tuple[float, float]]]:
    ways = land_osm.load("coast")
    chains = join_chains([_key_chain(w["geometry"]) for w in ways if len(w.get("geometry", [])) >= 2])
    rings, open_count = [], 0
    for c in chains:
        if c[0] != c[-1]:
            open_count += 1  # cut by the query box; closing it straight is the best we can do
        ring = _project_ring(c)
        if len(ring) >= 3:
            rings.append(ring)
    log(f"  coast: {len(ways)} ways into {len(rings)} rings ({open_count} open, closed straight)")
    return rings


def lake_polygons() -> list[dict]:
    """[{"name", "rings": [ring, ...], "area"}] for lakes big enough to draw, largest first."""
    out = []
    for el in land_osm.load("lakes"):
        name = el.get("tags", {}).get("name", "")
        if el["type"] == "way":
            parts = [(_key_chain(el.get("geometry", [])), "outer")]
        else:
            parts = [
                (_key_chain(m["geometry"]), m.get("role") or "outer")
                for m in el.get("members", [])
                if m.get("type") == "way" and m.get("geometry")
            ]
        rings, area = [], 0.0
        for role in ("outer", "inner"):
            for chain in join_chains([c for c, r in parts if (r == "inner") == (role == "inner")]):
                if len(chain) < 4 or chain[0] != chain[-1]:
                    continue
                ring = _project_ring(chain)
                if len(ring) < 3:
                    continue
                a = abs(ring_area(ring))
                area += a if role == "outer" else -a
                rings.append(ring)
        if rings and area >= MIN_LAKE_CELLS:
            out.append({"name": name, "rings": rings, "area": area, "osm": f"{el['type'][0]}{el['id']}"})
    out.sort(key=lambda lk: (-lk["area"], lk["osm"]))
    return out


def _segments(rings):
    for ring in rings:
        n = len(ring)
        for k in range(n):
            (x1, y1), (x2, y2) = ring[k], ring[(k + 1) % n]
            if (x1, y1) != (x2, y2):
                yield x1, y1, x2, y2


def build() -> Water:
    rings = coast_rings()
    land = bytearray(WIDTH * HEIGHT)
    for r, spans in span_rows(rings):
        base = r * WIDTH
        for i0, i1 in spans:
            land[base + i0 : base + i1] = b"\x01" * (i1 - i0)
    log(f"  land: {sum(land) / len(land) * 100:.1f}% of samples")

    lakes = lake_polygons()
    lake_id = array.array("H", bytes(WIDTH * HEIGHT * 2))
    kept = []
    for lake in lakes:
        idx = len(kept) + 1
        cells = 0
        for r, spans in span_rows(lake["rings"]):
            base = r * WIDTH
            for i0, i1 in spans:
                for k in range(base + i0, base + i1):
                    if land[k] and not lake_id[k]:
                        lake_id[k] = idx
                        cells += 1
        # A lake with no sample of its own (all at sea, or inside a bigger lake) is dropped.
        if cells:
            kept.append({"name": lake["name"], "area": lake["area"], "cells": cells, "rings": lake["rings"]})
    log(f"  lakes: {len(kept)} kept of {len(lakes)} big enough; largest {', '.join(lk['name'] for lk in kept[:6])}")

    def lakeish(k):
        return lake_id[k] > 0

    def seaish(k):
        return not land[k]

    def all_around(x, y, test):
        i, j = int(x), int(y)
        for di, dj in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
            ii, jj = i + di, j + dj
            if 0 <= ii < WIDTH and 0 <= jj < HEIGHT and not test(jj * WIDTH + ii):
                return False
        return True

    segments = []
    dropped = 0
    for s in _segments(rings):
        # A coast edge inside a lake polygon (a lagoon mapped both ways) is not a water edge.
        if all_around((s[0] + s[2]) / 2, (s[1] + s[3]) / 2, lakeish):
            dropped += 1
            continue
        segments.append(s)
    for lake in kept:
        for s in _segments(lake["rings"]):
            # A lake edge out at sea (an estuary mapped as water) is not a water edge either.
            if all_around((s[0] + s[2]) / 2, (s[1] + s[3]) / 2, seaish):
                dropped += 1
                continue
            segments.append(s)
    log(f"  water edges: {len(segments)} segments ({dropped} inside other water dropped)")
    for lake in kept:
        del lake["rings"]
    return Water(land, lake_id, kept, segments)


# ---------------------------------------------------------------------------
# Signed distance field
# ---------------------------------------------------------------------------


def _bucket_segments(segments) -> dict:
    buckets: dict = {}
    for s in segments:
        x1, y1, x2, y2 = s
        tx0 = max(0, int((min(x1, x2) - REACH - 0.5) // TILE))
        tx1 = min(TILES_X - 1, int((max(x1, x2) + REACH) // TILE))
        ty0 = max(0, int((min(y1, y2) - REACH - 0.5) // TILE))
        ty1 = min(TILES_Y - 1, int((max(y1, y2) + REACH) // TILE))
        for ty in range(ty0, ty1 + 1):
            for tx in range(tx0, tx1 + 1):
                buckets.setdefault((tx, ty), []).append(s)
    return buckets


def _sdf_tile(tile: tuple[int, int]) -> tuple[int, int, bytes]:
    tx, ty = tile
    water = _water
    ox, oy = tx * TILE, ty * TILE
    reach2 = REACH * REACH
    d2 = array.array("d", [reach2]) * (TILE * TILE)
    for x1, y1, x2, y2 in _tile_segments.get(tile, ()):
        # Local coordinates in which sample (i, j) sits at (i, j).
        ax, ay = x1 - ox - 0.5, y1 - oy - 0.5
        bx, by = x2 - ox - 0.5, y2 - oy - 0.5
        dx, dy = bx - ax, by - ay
        ll = dx * dx + dy * dy
        inv = 1.0 / ll
        r0 = max(0, math.ceil(min(ay, by) - REACH))
        r1 = min(TILE - 1, math.floor(max(ay, by) + REACH))
        c0 = max(0, math.ceil(min(ax, bx) - REACH))
        c1 = min(TILE - 1, math.floor(max(ax, bx) + REACH))
        if r0 > r1 or c0 > c1:
            continue
        for j in range(r0, r1 + 1):
            py = j - ay
            base = j * TILE
            pyy = py * dy
            for i in range(c0, c1 + 1):
                px = i - ax
                t = (px * dx + pyy) * inv
                if t <= 0.0:
                    e = px * px + py * py
                elif t >= 1.0:
                    qx, qy = px - dx, py - dy
                    e = qx * qx + qy * qy
                else:
                    qx, qy = px - t * dx, py - t * dy
                    e = qx * qx + qy * qy
                if e < d2[base + i]:
                    d2[base + i] = e
    out = bytearray(TILE * TILE)
    for j in range(TILE):
        row = (oy + j) * WIDTH + ox
        base = j * TILE
        land_row = water.land[row : row + TILE]
        lake_row = water.lake_id[row : row + TILE]
        for i in range(TILE):
            steps = round(math.sqrt(d2[base + i]) * STEPS_PER_UNIT)
            if not land_row[i] or lake_row[i]:
                out[base + i] = min(255, 128 + steps)
            else:
                out[base + i] = max(0, 128 - steps)
    return tx, ty, bytes(out)


def sdf_tiles(water: Water) -> dict[tuple[int, int], bytes]:
    """Raw 256 x 256 distance tiles, keyed (tx, ty). Every tile is returned."""
    global _water, _tile_segments
    _water = water
    _tile_segments = _bucket_segments(water.segments)
    tiles = [(tx, ty) for ty in range(TILES_Y) for tx in range(TILES_X)]
    out = {}
    with mp.get_context("fork").Pool() as pool:
        for tx, ty, data in pool.imap_unordered(_sdf_tile, tiles, 4):
            out[(tx, ty)] = data
    _water = _tile_segments = None
    return out


def _deflate(data: bytes) -> bytes:
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(data) + c.flush()


def encode(tiles: dict[tuple[int, int], bytes]) -> bytes:
    """water.bin: open-sea tiles (every sample 255) are left out."""
    sea = b"\xff" * (TILE * TILE)
    body = bytearray()
    count = 0
    for ty in range(TILES_Y):
        for tx in range(TILES_X):
            data = tiles[(tx, ty)]
            if data == sea:
                continue
            packed = _deflate(data)
            body += struct.pack("<HHI", tx, ty, len(packed)) + packed
            count += 1
    return b"SLW1" + struct.pack("<IIII", WIDTH, HEIGHT, TILE, count) + bytes(body)
