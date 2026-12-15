"""Overpass API queries, one per category, cached under .cache/overpass/<name>.json."""

from __future__ import annotations

import json
import time
import urllib.error
import urllib.parse
import urllib.request

import common
from common import CACHE_DIR, PIPELINE_UA, log

ENDPOINT = "https://overpass-api.de/api/interpreter"
BBOX = "[bbox:-47.6,166.0,-34.0,179.0]"

QUERIES = {
    "fuel": 'nwr["amenity"="fuel"];',
    "camps": 'nwr["tourism"~"^(camp_site|caravan_site)$"];',
    "amen": 'nwr["amenity"~"^(toilets|shower|drinking_water|sanitary_dump_station)$"];',
    "supermarket": 'nwr["shop"="supermarket"];',
    "towns": 'node["place"~"^(city|town|village|suburb|hamlet)$"]["name"];',
    # Things worth seeing (discover.json). Broad on purpose: discover.py decides what to keep.
    "discover_nature": (
        'nwr["tourism"="viewpoint"];'
        'nwr["waterway"="waterfall"];'
        'nwr["natural"~"^(waterfall|hot_spring|geyser|cave_entrance|arch|glacier)$"];'
        'nwr["natural"="beach"]["name"];'
        'nwr["leisure"~"^(swimming_area|hot_pools)$"];'
        'nwr["amenity"="public_bath"];'
        'nwr["sport"="swimming"]["leisure"!~"^(swimming_pool|sports_centre|fitness_centre)$"]["building"!~"."];'
        'nwr["name"~"([Hh]ot|[Tt]hermal|[Gg]eothermal) ([Pp]ools?|[Ss]prings?)|[Gg]low ?worm"];'
    ),
    "discover_culture": (
        'nwr["tourism"~"^(attraction|museum|gallery|zoo|aquarium|theme_park)$"];'
        'nwr["historic"]["name"];'
        'nwr["man_made"="lighthouse"];'
        'nwr["geological"];'
        'nwr["leisure"="garden"]["garden:type"="botanical"];'
    ),
    # Named walking routes: Great Walks DOC's walking layer lacks, and Wikipedia links that
    # mark a DOC walk as well known.
    "discover_routes": 'relation["route"~"^(hiking|foot)$"]["name"];',
}


# Region membership for place nodes: each region area's tags, then the ids of the place
# nodes inside it. Cheap to run, and avoids shipping region polygons.
REGIONS_QUERY = (
    '[out:json][timeout:600];'
    'area["boundary"="administrative"]["admin_level"="4"]["ISO3166-2"~"^NZ-"]->.regs;'
    'foreach.regs->.r(.r out tags;'
    'node(area.r)["place"~"^(city|town|village|suburb|hamlet)$"]["name"];out ids;);'
)


def _query_text(name: str) -> str:
    if name == "regions":
        return REGIONS_QUERY
    return f"[out:json][timeout:300]{BBOX};({QUERIES[name]});out tags center;"


def load(name: str, query: str | None = None) -> list[dict]:
    """Return the elements of a cached category, fetching it if needed (or on --refresh).

    `query` overrides the query text for one-off lookups whose text is built from other data
    (the cache is still keyed by `name`, so the caller must keep the text deterministic).
    """
    path = CACHE_DIR / "overpass" / f"{name}.json"
    if path.exists() and not common.REFRESH:
        cached = json.loads(path.read_text(encoding="utf-8"))
        if query is None or cached.get("_query") in (None, query):
            return cached["elements"]

    data = urllib.parse.urlencode({"data": query or _query_text(name)}).encode()
    wait = 15.0
    for attempt in range(8):
        req = urllib.request.Request(ENDPOINT, data=data, headers={"User-Agent": PIPELINE_UA})
        try:
            with urllib.request.urlopen(req, timeout=400) as resp:
                body = resp.read().decode("utf-8")
            parsed = json.loads(body)
            if "elements" not in parsed:
                raise ValueError("no elements in response")
            if parsed.get("remark") and "error" in parsed["remark"].lower():
                raise ValueError(parsed["remark"])
            path.parent.mkdir(parents=True, exist_ok=True)
            if query is not None:
                parsed["_query"] = query
                body = json.dumps(parsed, ensure_ascii=False, separators=(",", ":"))
            path.write_text(body, encoding="utf-8")
            log(f"overpass {name}: {len(parsed['elements'])} elements fetched")
            return parsed["elements"]
        except (urllib.error.URLError, TimeoutError, ValueError, ConnectionError) as exc:
            log(f"  overpass {name} attempt {attempt + 1} failed: {exc!s:.100}; waiting {wait:.0f}s")
            time.sleep(wait)
            wait = min(wait * 2, 240)
    if path.exists():
        log(f"  WARNING: Overpass refetch of {name} failed; using the cached copy")
        return json.loads(path.read_text(encoding="utf-8"))["elements"]
    raise RuntimeError(f"Overpass query {name} failed after retries")


def coords(el: dict) -> tuple[float, float] | None:
    if "lat" in el:
        return el["lat"], el["lon"]
    c = el.get("center")
    if c:
        return c["lat"], c["lon"]
    return None


def osm_id(el: dict) -> str:
    return f"osm:{el['type'][0]}{el['id']}"
