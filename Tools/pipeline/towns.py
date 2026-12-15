"""Town gazetteer from OSM place nodes, plus nearest-town lookups for every other place."""

from __future__ import annotations

import re

import overpass
from common import GridIndex, clean_text, in_nz, log

RANK_ORDER = {"city": 0, "town": 1, "village": 2, "suburb": 3, "hamlet": 4}
# How far away a place of each rank still makes a sensible "Near X" label, and how much a
# bigger place is preferred over a closer small one.
LABEL_RADIUS_M = {"city": 20000, "town": 12000, "village": 7000, "suburb": 3500, "hamlet": 4000}
LABEL_WEIGHT = {"city": 3.0, "town": 2.5, "village": 1.6, "suburb": 1.3, "hamlet": 1.0}
DUPLICATE_RADIUS_M = 5000
HAMLET_SHADOW_M = 1500  # a hamlet this close to a bigger place adds nothing


def _population(tags: dict) -> int | None:
    raw = (tags.get("population") or "").replace(",", "").replace(" ", "")
    m = re.match(r"^\d+$", raw)
    return int(raw) if m and int(raw) > 0 else None


def _region_map() -> dict[int, str]:
    """node id -> region name, from the regions area query. Empty if it is unavailable."""
    try:
        elements = overpass.load("regions")
    except RuntimeError as exc:
        log(f"towns: region lookup unavailable ({exc}); regions omitted")
        return {}
    out: dict[int, str] = {}
    current = None
    for el in elements:
        if el["type"] == "area":
            tags = el.get("tags", {})
            name = tags.get("name:en") or tags.get("name") or ""
            current = re.sub(r"\s+Region$", "", name).strip() or None
        elif el["type"] == "node" and current:
            out.setdefault(el["id"], current)
    return out


def build() -> list[dict]:
    regions = _region_map()
    raw = []
    for el in overpass.load("towns"):
        tags = el.get("tags", {})
        place = tags.get("place")
        name = clean_text(tags.get("name"))
        if place not in RANK_ORDER or not name or "lat" not in el:
            continue
        if not in_nz(el["lat"], el["lon"]):
            continue
        raw.append(
            {
                "id": f"osm:{place}{el['id']}",
                "name": name,
                "lat": round(el["lat"], 5),
                "lon": round(el["lon"], 5),
                "rank": place,
                "population": _population(tags),
                "region": regions.get(el["id"]),
            }
        )

    # Biggest first, so duplicates and shadowed hamlets lose to the more important node.
    raw.sort(key=lambda t: (RANK_ORDER[t["rank"]], -(t["population"] or 0), t["id"]))
    index = GridIndex(0.1)
    kept: list[dict] = []
    dropped_dup = dropped_shadow = 0
    for t in raw:
        dup = False
        for d, other in index.near(t["lat"], t["lon"], DUPLICATE_RADIUS_M):
            if other["name"].casefold() == t["name"].casefold():
                dup = True
                break
            if t["rank"] == "hamlet" and other["rank"] != "hamlet" and d < HAMLET_SHADOW_M:
                dup = True
                dropped_shadow += 1
                break
        if dup:
            dropped_dup += 1
            continue
        index.add(t["lat"], t["lon"], t)
        kept.append(t)

    # Fill missing regions from the nearest town that has one.
    region_index = GridIndex(0.25)
    for t in kept:
        if t["region"]:
            region_index.add(t["lat"], t["lon"], t)
    for t in kept:
        if not t["region"]:
            _, other = region_index.nearest(t["lat"], t["lon"], 30000)
            if other:
                t["region"] = other["region"]

    kept.sort(key=lambda t: t["id"])
    log(f"towns: {len(kept)} kept of {len(raw)} ({dropped_dup} dropped, {dropped_shadow} of them hamlets beside bigger places)")
    return kept


def _fold(text: str) -> str:
    import unicodedata

    s = unicodedata.normalize("NFKD", text.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


class Gazetteer:
    """Answers 'what is the best locality label for this point'."""

    # How far a tagged locality may be from the gazetteer place of that name before the tag
    # is treated as wrong. Cities sprawl, so they reach further.
    PLAUSIBLE_M = {"city": 45000, "town": 30000, "village": 30000, "suburb": 30000, "hamlet": 30000}

    def __init__(self, towns: list[dict]):
        self.index = GridIndex(0.1)
        self.by_name: dict[str, list[dict]] = {}
        for t in towns:
            self.index.add(t["lat"], t["lon"], t)
            self.by_name.setdefault(_fold(t["name"]), []).append(t)

    def plausible_locality(self, name: str, lat: float, lon: float) -> bool:
        """False when the gazetteer knows places called `name` and every one of them is far
        from the point. Names the gazetteer does not know cannot be checked and pass."""
        from common import haversine_m

        key = _fold(re.sub(r"\s+\d+$", "", name.split(",")[0]))
        known = self.by_name.get(key)
        if not known:
            return True
        return any(haversine_m(lat, lon, t["lat"], t["lon"]) <= self.PLAUSIBLE_M[t["rank"]] for t in known)

    def locality(self, lat: float, lon: float) -> dict | None:
        best = None
        for d, t in self.index.near(lat, lon, 20000):
            if d > LABEL_RADIUS_M[t["rank"]]:
                continue
            score = d / LABEL_WEIGHT[t["rank"]]
            if best is None or score < best[0]:
                best = (score, t)
        return best[1] if best else None

    def region(self, lat: float, lon: float) -> str | None:
        _, t = self.index.nearest(lat, lon, 40000, key=lambda d, t: d if t.get("region") else 1e12)
        return t.get("region") if t else None

    def named_in(self, text: str, lat: float, lon: float, radius_m: float) -> dict | None:
        """Nearest place within radius whose name appears as words in text."""
        best = None
        for d, t in self.index.near(lat, lon, radius_m):
            if re.search(rf"\b{re.escape(t['name'])}\b", text) and (best is None or d < best[0]):
                best = (d, t)
        return best[1] if best else None

    def nearest_town(self, lat: float, lon: float, radius_m: float) -> dict | None:
        """Nearest village, town or city, for naming remote places ("Public toilets near Haast")."""
        _, t = self.index.nearest(
            lat, lon, radius_m, key=lambda d, t: d / LABEL_WEIGHT[t["rank"]] if t["rank"] in ("city", "town", "village") else 1e12
        )
        return t if t and t["rank"] in ("city", "town", "village") else None
