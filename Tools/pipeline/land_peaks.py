"""Named peaks with an elevation, ranked by prominence so any sparse selection reads well.

Prominence is measured on the cleaned height grid against other named peaks: land samples
are visited from the highest down, joining into regions (union-find); when two regions that
each hold a named peak meet, the lower peak's prominence is its elevation minus the height of
that meeting point (its key col). A peak on an island never meets a higher one, so its
prominence is its elevation. The grid is taken at half resolution (the highest of each 2 x 2)
to keep this quick in pure Python; prominence is only used for ranking.
"""

from __future__ import annotations

import json
import math
import re

import land_osm
from common import log
from land_geo import HEIGHT, WIDTH, to_grid

MAX_PEAKS = 1500
MIN_PROMINENCE = 30  # metres
ELE_TOLERANCE = 250  # an OSM ele further than this from the grid is not trusted
SAME_PEAK_KM = 1.0

_ELE = re.compile(r"^\s*(-?\d+(?:[.,]\d+)?)\s*(m|metres|meters)?\s*$", re.I)
_FEET = re.compile(r"^\s*(\d+(?:\.\d+)?)\s*(ft|feet|')\s*$", re.I)


def parse_ele(text: str) -> float | None:
    m = _ELE.match(text)
    if m:
        return float(m.group(1).replace(",", "."))
    m = _FEET.match(text)
    if m:
        return float(m.group(1)) * 0.3048
    return None


def tidy_name(name: str) -> str:
    name = re.sub(r"\s+", " ", name).strip()
    name = re.sub(r"\s*/\s*", " / ", name)
    return name


def candidates() -> list[dict]:
    out = []
    for el in land_osm.load("peaks"):
        tags = el.get("tags", {})
        name = tidy_name(tags.get("name", ""))
        ele = parse_ele(tags.get("ele", ""))
        if not name or ele is None or not (0 < ele < 3800):
            continue
        out.append({"name": name, "lat": el["lat"], "lon": el["lon"], "ele": ele, "id": el["id"]})
    out.sort(key=lambda p: (-p["ele"], p["id"]))
    return out


def _grid_top(h, gx: float, gy: float) -> float:
    """Highest grid height (metres) within one sample of a point."""
    i, j = int(gx), int(gy)
    best = 0
    for jj in range(max(0, j - 1), min(HEIGHT, j + 2)):
        for ii in range(max(0, i - 1), min(WIDTH, i + 2)):
            best = max(best, h[jj * WIDTH + ii])
    return best / 16


def build(h) -> list[dict]:
    """h: cleaned heights in sixteenths of a metre, sea at 0."""
    peaks = candidates()
    # Trust OSM's ele unless it is far from the ground (a typo, or feet); then use the grid.
    fixed = 0
    for p in peaks:
        p["gx"], p["gy"] = to_grid(p["lat"], p["lon"])
        top = _grid_top(h, p["gx"], p["gy"])
        if abs(p["ele"] - top) > ELE_TOLERANCE and top > 0:
            p["ele"] = top
            fixed += 1
    peaks.sort(key=lambda p: (-p["ele"], p["id"]))

    # Same name close together (a summit mapped twice): keep the higher.
    kept = []
    for p in peaks:
        if any(q["name"] == p["name"] and _km(p, q) < SAME_PEAK_KM for q in kept):
            continue
        kept.append(p)
    peaks = kept

    _prominence(h, peaks)
    peaks = [p for p in peaks if p["prominence"] >= MIN_PROMINENCE]
    peaks.sort(key=lambda p: (-p["prominence"], -p["ele"], p["id"]))
    peaks = peaks[:MAX_PEAKS]
    log(
        f"  peaks: {len(peaks)} kept ({fixed} elevations taken from the grid); "
        f"first {', '.join(p['name'] for p in peaks[:5])}; last prominence {peaks[-1]['prominence']:.0f} m"
    )
    return peaks


def _km(a, b) -> float:
    dy = (a["lat"] - b["lat"]) * 111.2
    dx = (a["lon"] - b["lon"]) * 111.2 * math.cos(math.radians(a["lat"]))
    return math.hypot(dx, dy)


def _prominence(h, peaks: list[dict]) -> None:
    w, ht = WIDTH // 2, HEIGHT // 2
    coarse = [0] * (w * ht)
    for j in range(ht):
        r0, r1 = 2 * j * WIDTH, (2 * j + 1) * WIDTH
        a, b = h[r0 : r0 + WIDTH], h[r1 : r1 + WIDTH]
        base = j * w
        for i in range(w):
            coarse[base + i] = max(a[2 * i], a[2 * i + 1], b[2 * i], b[2 * i + 1])
    # Each named peak sits on the highest coarse cell within one cell of it.
    summit_of: dict[int, int] = {}
    for n, p in enumerate(peaks):
        ci, cj = int(p["gx"] // 2), int(p["gy"] // 2)
        best, bk = -1, None
        for jj in range(max(0, cj - 1), min(ht, cj + 2)):
            for ii in range(max(0, ci - 1), min(w, ci + 2)):
                k = jj * w + ii
                if coarse[k] > best:
                    best, bk = coarse[k], k
        p["prominence"] = 0.0
        if bk is None or best <= 0:
            continue
        # Several peaks on one cell: the highest owns it; the others have no prominence here.
        if bk not in summit_of or peaks[summit_of[bk]]["ele"] < p["ele"]:
            summit_of[bk] = n

    order = sorted((k for k in range(w * ht) if coarse[k] > 0), key=lambda k: -coarse[k])
    parent = {}
    owner = {}  # root -> index of the highest named peak in the region

    def find(a):
        root = a
        while parent[root] != root:
            root = parent[root]
        while parent[a] != root:
            parent[a], a = root, parent[a]
        return root

    for k in order:
        parent[k] = k
        if k in summit_of:
            owner[k] = summit_of[k]
        j, i = divmod(k, w)
        for dj in (-1, 0, 1):
            for di in (-1, 0, 1):
                if not (di or dj):
                    continue
                ii, jj = i + di, j + dj
                if not (0 <= ii < w and 0 <= jj < ht):
                    continue
                nk = jj * w + ii
                if nk not in parent:
                    continue
                ra, rb = find(k), find(nk)
                if ra == rb:
                    continue
                pa, pb = owner.get(ra), owner.get(rb)
                if pa is not None and pb is not None:
                    hi, lo = (pa, pb) if peaks[pa]["ele"] >= peaks[pb]["ele"] else (pb, pa)
                    peaks[lo]["prominence"] = max(0.0, peaks[lo]["ele"] - coarse[k] / 16)
                    winner = hi
                else:
                    winner = pa if pa is not None else pb
                parent[rb] = ra
                if winner is not None:
                    owner[ra] = winner
                else:
                    owner.pop(ra, None)
                owner.pop(rb, None)
    # Region tops that never met a higher peak: islands and the highest peak of all.
    for root, n in owner.items():
        if find(root) == root:
            peaks[n]["prominence"] = peaks[n]["ele"]


def encode(peaks: list[dict]) -> bytes:
    rows = [
        {"name": p["name"], "lat": round(p["lat"], 5), "lon": round(p["lon"], 5), "ele": round(p["ele"])}
        for p in peaks
    ]
    return json.dumps({"version": 1, "peaks": rows}, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
