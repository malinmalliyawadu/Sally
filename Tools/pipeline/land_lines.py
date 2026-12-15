"""Lines for the land layer: state highways, main roads and the major rivers.

Kinds: 0 state highway (an "SH n" ref, or any motorway or trunk), 1 other primary and
secondary road, 2 river. Ways are joined end to end, the second carriageway of a divided
road is dropped where it runs beside the first, and lines are simplified with
Douglas-Peucker. Nothing is smoothed: every point is a real OSM point.
"""

from __future__ import annotations

import math
import re
import struct

import land_osm
from common import log
from land_geo import join_chains, length, project, simplify

STATE_HIGHWAY, MAIN_ROAD, RIVER = 0, 1, 2
ROAD_TOLERANCE = 0.15  # grid units
RIVER_TOLERANCE = 0.15
RIVER_COUNT = 300  # rivers kept, longest first
TWIN_DISTANCE = 0.7  # a carriageway this close (grid units) to a kept one is its twin
MIN_LINE = 1.0  # grid units; shorter pieces are dropped unless they link two lines

_SH = re.compile(r"^SH ?\d+[A-Z]?$")


def _road_kind(tags: dict) -> int | None:
    hw = tags.get("highway")
    refs = [r.strip() for r in tags.get("ref", "").split(";") if r.strip()]
    if hw in ("motorway", "trunk") or any(_SH.match(r) for r in refs):
        return STATE_HIGHWAY
    if hw in ("primary", "secondary"):
        return MAIN_ROAD
    return None


class _PointIndex:
    """Points sampled along kept lines, bucketed by grid cell, for near-duplicate tests."""

    def __init__(self, cell: float):
        self.cell = cell
        self.buckets: dict[tuple[int, int], list[tuple[float, float]]] = {}

    def add_line(self, pts, step: float = 0.25) -> None:
        for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
            n = max(1, math.ceil(math.hypot(x2 - x1, y2 - y1) / step))
            for s in range(n + 1):
                x, y = x1 + (x2 - x1) * s / n, y1 + (y2 - y1) * s / n
                self.buckets.setdefault((int(x // self.cell), int(y // self.cell)), []).append((x, y))

    def nearest(self, x: float, y: float, r: float) -> tuple[float, float] | None:
        """The closest point within `r`, which must not be more than `cell`."""
        cx, cy = int(x // self.cell), int(y // self.cell)
        best, best_d2 = None, r * r
        for i in (cx - 1, cx, cx + 1):
            for j in (cy - 1, cy, cy + 1):
                for px, py in self.buckets.get((i, j), ()):
                    d2 = (px - x) ** 2 + (py - y) ** 2
                    if d2 <= best_d2:
                        best, best_d2 = (px, py), d2
        return best


def _densify(pts, step: float = 0.3):
    out = [pts[0]]
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        n = max(1, math.ceil(math.hypot(x2 - x1, y2 - y1) / step))
        out.extend((x1 + (x2 - x1) * s / n, y1 + (y2 - y1) * s / n) for s in range(1, n + 1))
    return out


def _uncovered_runs(pts, index: _PointIndex) -> list[list[tuple[float, float]]]:
    """The parts of a line that do not run beside lines already in the index. A part cut short
    by a kept line ends on that line, so a road still meets the one it leaves or joins."""
    runs, cur, meeting = [], [], None
    for p in _densify(pts):
        beside = index.nearest(p[0], p[1], TWIN_DISTANCE)
        if beside is None:
            if not cur and meeting:
                cur.append(meeting)
            cur.append(p)
        else:
            if cur:
                runs.append(cur + [beside])
            cur = []
        meeting = beside
    if len(cur) >= 2:
        runs.append(cur)
    return runs


def _drop_stubs(lines: list[tuple[int, list]]) -> list[tuple[int, list]]:
    """Drops pieces shorter than `MIN_LINE`, except links that meet another line at both ends."""
    touching: dict[tuple[int, int], set[int]] = {}
    for n, (_, pts) in enumerate(lines):
        for x, y in _densify(pts, 0.25):
            touching.setdefault((round(x / 0.25), round(y / 0.25)), set()).add(n)

    def meets(point, me: int) -> bool:
        cx, cy = round(point[0] / 0.25), round(point[1] / 0.25)
        return any(touching.get((i, j), set()) - {me} for i in (cx - 1, cx, cx + 1) for j in (cy - 1, cy, cy + 1))

    return [
        (kind, pts) for n, (kind, pts) in enumerate(lines)
        if length(pts) >= MIN_LINE or (pts[0] != pts[-1] and meets(pts[0], n) and meets(pts[-1], n))
    ]


def roads() -> list[tuple[int, list]]:
    groups: dict[tuple, list] = {}
    for w in land_osm.load("roads"):
        tags = w.get("tags", {})
        kind = _road_kind(tags)
        geom = w.get("geometry") or []
        if kind is None or len(geom) < 2:
            continue
        oneway = tags.get("oneway") in ("yes", "-1", "true", "1")
        if tags.get("junction") in ("roundabout", "circular"):
            continue  # a roundabout is a dot at this scale; the roads meet through it anyway
        key = (kind, oneway, tags.get("ref") or tags.get("name") or "")
        groups.setdefault(key, []).append([(p["lat"], p["lon"]) for p in geom])
    lines = []
    for key in sorted(groups):
        kind, oneway, _ = key
        for chain in join_chains(groups[key]):
            pts = project([{"lat": a, "lon": b} for a, b in chain])
            lines.append((kind, oneway, pts))
    # Two-way roads first, then the longer carriageways; a later one beside a kept one is a twin.
    lines.sort(key=lambda t: (t[0], t[1], -length(t[2])))
    index = {STATE_HIGHWAY: _PointIndex(1.0), MAIN_ROAD: _PointIndex(1.0)}
    kept, twins = [], 0
    for kind, oneway, pts in lines:
        if oneway:
            runs = _uncovered_runs(pts, index[kind])
            if not runs:
                twins += 1
                continue
        else:
            runs = [pts]
        for run in runs:
            index[kind].add_line(run)
            kept.append((kind, run))
    # Main roads that duplicate a state highway (concurrent tagging) go too.
    out = []
    for kind, pts in kept:
        if kind == MAIN_ROAD:
            for run in _uncovered_runs(pts, index[STATE_HIGHWAY]):
                out.append((kind, run))
        else:
            out.append((kind, pts))
    result = _drop_stubs([(kind, simplify(pts, ROAD_TOLERANCE)) for kind, pts in _rejoin(out)])
    log(f"  roads: {sum(1 for k, _ in result if k == 0)} highway and {sum(1 for k, _ in result if k == 1)} main road lines ({twins} twin carriageways dropped)")
    return result


def _rejoin(lines: list[tuple[int, list]]) -> list[tuple[int, list]]:
    """Joins lines of one kind whose ends meet (within a hair) through a two-way meeting point."""
    out = []
    for kind in sorted({k for k, _ in lines}):
        chains = []
        for k, pts in lines:
            if k == kind:
                chains.append([(round(x, 3), round(y, 3)) for x, y in pts])
        for c in join_chains(chains):
            out.append((kind, c))
    return out


def rivers() -> list[tuple[int, list]]:
    by_name: dict[str, list] = {}
    for w in land_osm.load("rivers"):
        name = w.get("tags", {}).get("name", "").strip()
        geom = w.get("geometry") or []
        if name and len(geom) >= 2:
            by_name.setdefault(name, []).append([(p["lat"], p["lon"]) for p in geom])
    clusters = []
    for name in sorted(by_name):
        chains = [project([{"lat": a, "lon": b} for a, b in c]) for c in join_chains(by_name[name])]
        # Chains of one name that lie near each other are one river (braids, gaps in mapping).
        boxes = [_bbox(c, 3.0) for c in chains]
        parent = list(range(len(chains)))

        def find(a):
            while parent[a] != a:
                parent[a] = parent[parent[a]]
                a = parent[a]
            return a

        for a in range(len(chains)):
            for b in range(a + 1, len(chains)):
                if _overlap(boxes[a], boxes[b]):
                    parent[find(a)] = find(b)
        groups: dict[int, list] = {}
        for a in range(len(chains)):
            groups.setdefault(find(a), []).append(chains[a])
        for members in groups.values():
            # Joined length: a river cut by hydro lakes or mapping gaps still counts whole.
            clusters.append((sum(length(c) for c in members), name, members))
    clusters.sort(key=lambda t: (-t[0], t[1]))
    keep = clusters[:RIVER_COUNT]
    out = []
    for _, _, members in keep:
        for c in members:
            pts = simplify(c, RIVER_TOLERANCE)
            if length(pts) >= MIN_LINE:
                out.append((RIVER, pts))
    shortest = keep[-1][0] if keep else 0
    log(f"  rivers: {len(keep)} rivers in {len(out)} lines, from {keep[0][1]} down to {shortest:.0f} grid units")
    return out


def _bbox(pts, pad):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return min(xs) - pad, min(ys) - pad, max(xs) + pad, max(ys) + pad


def _overlap(a, b) -> bool:
    return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]


def encode(lines: list[tuple[int, list]]) -> bytes:
    body = bytearray()
    count = 0
    for kind, pts in lines:
        # A line longer than UInt16 allows is split, sharing the point where it is cut.
        for start in range(0, len(pts) - 1, 65534):
            part = pts[start : start + 65535]
            body += struct.pack("<BH", kind, len(part))
            body += struct.pack(f"<{2 * len(part)}f", *(v for p in part for v in p))
            count += 1
    return b"SLL1" + struct.pack("<I", count) + bytes(body)


def build() -> list[tuple[int, list]]:
    return roads() + rivers()
