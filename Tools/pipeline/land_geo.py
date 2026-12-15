"""Grid geometry shared by the land modules: projection, ring joining, simplification, fills.

The land grid is Web Mercator at zoom 9 pixels, the same grid terrain.py builds. A sample
(i, j) covers grid coordinates [i, i + 1) x [j, j + 1), so its centre is (i + 0.5, j + 0.5).
"""

from __future__ import annotations

import math
import os
from pathlib import Path

# Grid origin in zoom 9 tiles and its size in samples (terrain.py builds the same grid).
X0, Y0 = 492, 307
TILE = 256
WIDTH, HEIGHT = 20 * TILE, 27 * TILE
TILES_X, TILES_Y = WIDTH // TILE, HEIGHT // TILE


def to_grid(lat: float, lon: float) -> tuple[float, float]:
    gx = ((lon + 180) / 360 * 512 - X0) * TILE
    merc = (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2
    return gx, (merc * 512 - Y0) * TILE


def to_lat_lon(gx: float, gy: float) -> tuple[float, float]:
    lon = (gx / TILE + X0) / 512 * 360 - 180
    merc = (gy / TILE + Y0) / 512
    return math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * merc)))), lon


def metres_per_unit(lat: float) -> float:
    return 2 * math.pi * 6378137 / (512 * TILE) * math.cos(math.radians(lat))


def project(geometry: list[dict]) -> list[tuple[float, float]]:
    return [to_grid(p["lat"], p["lon"]) for p in geometry]


def join_chains(chains: list[list]) -> list[list]:
    """Joins polylines that share end points (exactly equal points) into longer ones.

    Chains are joined only through points where exactly two chain ends meet, so a junction of
    three roads or rivers never decides arbitrarily. Closed results repeat their first point.
    Deterministic for a given input order.
    """
    chains = [list(c) for c in chains if len(c) >= 2]
    ends: dict = {}
    for i, c in enumerate(chains):
        ends.setdefault(c[0], []).append(i)
        ends.setdefault(c[-1], []).append(i)
    used = [False] * len(chains)
    out = []

    def partner(point, me):
        ids = ends.get(point, [])
        if len(ids) != 2:
            return None
        other = ids[0] if ids[1] == me else ids[1]
        if other == me or used[other]:
            return None
        return other

    for start in range(len(chains)):
        if used[start]:
            continue
        used[start] = True
        line = list(chains[start])
        cur = start
        # Extend forward from the tail, then backward from the head.
        tail_owner = cur
        while line[0] != line[-1]:
            nxt = partner(line[-1], tail_owner)
            if nxt is None:
                break
            used[nxt] = True
            c = chains[nxt]
            line.extend(c[1:] if c[0] == line[-1] else c[-2::-1])
            tail_owner = nxt
        head_owner = cur
        while line[0] != line[-1]:
            nxt = partner(line[0], head_owner)
            if nxt is None:
                break
            used[nxt] = True
            c = chains[nxt]
            line[:0] = c[:-1] if c[-1] == line[0] else c[:0:-1]
            head_owner = nxt
        out.append(line)
    return out


def simplify(points: list[tuple[float, float]], tolerance: float) -> list[tuple[float, float]]:
    """Douglas-Peucker. Keeps both ends; a closed ring keeps its closing point."""
    n = len(points)
    if n < 3:
        return list(points)
    keep = bytearray(n)
    keep[0] = keep[-1] = 1
    tol2 = tolerance * tolerance
    stack = [(0, n - 1)]
    if points[0] == points[-1]:
        # Split a ring at its farthest point so the first segment is not degenerate.
        x0, y0 = points[0]
        far = max(range(1, n - 1), key=lambda k: (points[k][0] - x0) ** 2 + (points[k][1] - y0) ** 2)
        keep[far] = 1
        stack = [(0, far), (far, n - 1)]
    while stack:
        a, b = stack.pop()
        if b <= a + 1:
            continue
        ax, ay = points[a]
        bx, by = points[b]
        dx, dy = bx - ax, by - ay
        ll = dx * dx + dy * dy
        best, besti = -1.0, -1
        for k in range(a + 1, b):
            px, py = points[k]
            if ll == 0:
                d = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = ((px - ax) * dx + (py - ay) * dy) / ll
                t = 0.0 if t < 0 else 1.0 if t > 1 else t
                d = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d > best:
                best, besti = d, k
        if best > tol2:
            keep[besti] = 1
            stack.append((a, besti))
            stack.append((besti, b))
    return [p for p, k in zip(points, keep) if k]


def ring_area(ring: list[tuple[float, float]]) -> float:
    """Signed shoelace area in grid units squared (ring may or may not repeat its first point)."""
    s = 0.0
    for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
        s += x1 * y2 - x2 * y1
    return s / 2


def length(points: list[tuple[float, float]]) -> float:
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(points, points[1:]))


def span_rows(rings: list[list[tuple[float, float]]], row0: int = 0, row1: int = HEIGHT):
    """Even-odd scanline fill of rings at sample centres.

    Yields (row, [(i0, i1), ...]) for rows in [row0, row1) that have inside samples, where
    samples i0 <= i < i1 have centres inside. Samples are clipped to the grid width.
    """
    buckets: dict[int, list] = {}
    for ring in rings:
        n = len(ring)
        for k in range(n):
            x1, y1 = ring[k]
            x2, y2 = ring[(k + 1) % n]
            if y1 == y2:
                continue
            lo, hi = (y1, y2) if y1 < y2 else (y2, y1)
            # Rows whose centre y = r + 0.5 satisfies lo <= y < hi.
            r_start = max(row0, math.ceil(lo - 0.5))
            r_end = min(row1, math.ceil(hi - 0.5))
            if r_start >= r_end:
                continue
            inv = (x2 - x1) / (y2 - y1)
            for r in range(r_start, r_end):
                buckets.setdefault(r, []).append(x1 + (r + 0.5 - y1) * inv)
    for r in sorted(buckets):
        xs = sorted(buckets[r])
        spans = []
        for a, b in zip(xs[0::2], xs[1::2]):
            i0 = max(0, math.ceil(a - 0.5))
            i1 = min(WIDTH, math.ceil(b - 0.5))
            if i1 > i0:
                spans.append((i0, i1))
        if spans:
            yield r, spans


def write_atomic(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp{os.getpid()}")
    tmp.write_bytes(data)
    os.replace(tmp, path)
