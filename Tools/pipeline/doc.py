"""Department of Conservation open data: campsites, and DOC freedom camping sites."""

from __future__ import annotations

import re
from collections import Counter

from common import BROWSER_UA, centroid, clean_text, fetch_json, in_nz, log

CAMPSITES_URL = (
    "https://services1.arcgis.com/3JjYDyG3oajxU6HO/arcgis/rest/services/DOC_Campsites_Open_Data/"
    "FeatureServer/0/query?where=1%3D1&outFields=*&outSR=4326&f=json&resultRecordCount=2000"
)
# Listed on data.govt.nz as "DOC Freedom Camping Sites" (CC BY 4.0): conservation land where
# freedom camping is prohibited or restricted. Only the restricted (allowed with conditions)
# sites are used.
FREEDOM_URL = (
    "https://doc-deptconservation.opendata.arcgis.com/api/download/v1/items/"
    "25e0950229b54e6d8a79d671aa108033/geojson?layers=0"
)

VEHICLE_ACCESS = {"car", "campervan", "caravan"}
stats: Counter = Counter()


def _chars(attrs: dict) -> dict[str, str | None]:
    out = {}
    for i in range(1, 30):
        name = attrs.get(f"CharName{i}")
        if name:
            out[name] = clean_text(attrs.get(f"CharValue{i}"))
    return out


def _split(value: str | None) -> list[str]:
    return [s.strip() for s in re.split(r"\s*,\s*", value or "") if s.strip()]


def _facilities(items: list[str], dogs: str | None) -> tuple[set[str], list[str]]:
    fac: set[str] = set()
    notes = []
    joined = " | ".join(items).lower()
    if "toilets" in joined:
        fac.add("toilets")
    if "water from tap - treated" in joined or "water suitable for drinking" in joined:
        fac.add("drinkingWater")
    elif "water from tap - not treated" in joined or "water boil before use" in joined:
        notes.append("Tap water is not treated, boil before drinking.")
    elif "water from stream" in joined:
        notes.append("Water from stream, treat before drinking.")
    if "shower - hot" in joined:
        fac.update({"showers", "hotShowers"})
    elif "shower - cold" in joined:
        fac.add("showers")
    if "powered sites" in joined:
        fac.add("power")
    if "dump station" in joined:
        fac.add("dumpStation")
    if "cookers/electric stove" in joined or "shelter for cooking" in joined:
        fac.add("kitchen")
    if "wheelchair access" in joined:
        fac.add("wheelchair")
    if dogs and re.search(r"leash|allowed|under control", dogs, re.I) and "permit" not in dogs.lower():
        fac.add("dogsAllowed")
    return fac, notes


def campsites() -> tuple[list[dict], dict[str, str]]:
    """Returns (kept places, status of every FlocID in the feed: 'kept' or a drop reason)."""
    data = fetch_json(CAMPSITES_URL)
    features = data.get("features", [])
    if data.get("exceededTransferLimit"):
        log("doc: WARNING transfer limit exceeded, feed truncated")
    status: dict[str, str] = {}
    out = []
    for f in features:
        a = f.get("attributes", {})
        g = f.get("geometry") or {}
        floc = clean_text(a.get("FlocID"))
        name = clean_text(a.get("TechObjectName"))
        if not floc or not name or "x" not in g:
            stats["doc_dropped_incomplete"] += 1
            continue
        c = _chars(a)
        lat, lon = g["y"], g["x"]
        # OSM ref:doc carries the DOC asset number, which the feed exposes as SortField.
        asset = str(a.get("SortField") or "").strip()
        if (c.get("USER_STATUS") or "").upper() != "OPEN":
            status[floc] = "closed"
            if asset:
                status[asset] = status[floc]
            stats["doc_dropped_closed"] += 1
            continue
        access = {s.lower() for s in _split(c.get("WEB_ACCESS_CAMP"))}
        if not access & VEHICLE_ACCESS:
            status[floc] = "no vehicle access"
            if asset:
                status[asset] = status[floc]
            stats["doc_dropped_no_vehicle_access"] += 1
            continue
        if not in_nz(lat, lon):
            status[floc] = "outside NZ bounds"
            if asset:
                status[asset] = status[floc]
            stats["doc_dropped_bounds"] += 1
            continue
        sub = clean_text(a.get("SubObjectType")) or clean_text(c.get("WEB_CATEGORY_CAMP")) or ""
        category = {"Services": "Serviced", "Great walk": "Great Walk"}.get(sub, sub)
        if category in ("Great Walk", "Backcountry"):
            status[floc] = f"{category.lower()} campsite"
            if asset:
                status[asset] = status[floc]
            stats["doc_dropped_walk_in"] += 1
            continue
        fac, notes = _facilities(_split(c.get("WEB_FACILITIES_CAMP")), c.get("WEB_DOGS_ALLOWED"))
        camp: dict = {"type": "doc", "fee": "free" if category == "Basic" else "paid"}
        if category in ("Basic", "Standard", "Scenic", "Serviced"):
            camp["docCategory"] = category
        if category in ("Serviced", "Scenic"):
            camp["bookingRequired"] = True
        try:
            sites = int(c.get("WEB_NUM_SITES_NON_POWER") or 0) + int(c.get("WEB_NUM_SITES_POWER") or 0)
        except ValueError:
            sites = 0
        if sites > 0:
            camp["sites"] = sites
        passes = (c.get("WEB_ACCEPTED_PASSES") or "").lower()
        if "nzmca" in passes and camp["fee"] == "paid":
            notes.append("DOC/NZMCA campsite pass accepted.")
        if "dogs with doc permit" in (c.get("WEB_DOGS_ALLOWED") or "").lower():
            notes.append("Dogs only with a DOC permit.")
        status[floc] = "kept"
        if asset:
            status[asset] = "kept"
        out.append(
            {
                "id": f"doc:{floc}",
                "kind": "camp",
                "name": name,
                "brand": "DOC",
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "website": None,
                "facilities": sorted(fac),
                "camp": camp,
                "note": " ".join(notes) or None,
                "source": "doc",
                "_asset": asset,
            }
        )
    log(f"doc campsites: {len(out)} kept of {len(features)}; {dict(stats)}")
    return out, status


def freedom_sites() -> list[dict]:
    """DOC restricted freedom camping sites (self-contained only, short stays)."""
    try:
        data = fetch_json(FREEDOM_URL, namespace="council", user_agent=BROWSER_UA)
    except RuntimeError as exc:
        log(f"doc freedom: unavailable ({exc}); skipped")
        return []
    out = []
    for f in data.get("features", []):
        p = f.get("properties") or {}
        if (p.get("Site_Category_Type") or "").lower() != "restricted" or (p.get("Status") or "").lower() != "current":
            continue
        name = clean_text(p.get("Name"))
        ref = clean_text(p.get("Functional_Location"))
        c = centroid(f.get("geometry") or {})
        if not name or not ref or not c or not in_nz(*c):
            stats["docfc_dropped_incomplete"] += 1
            continue
        conditions = [clean_text(p.get(f"Condition_{i}")) for i in range(1, 5)]
        conditions = [x for x in conditions if x and not re.match(r"^\d+$", x)]
        text = " ".join(conditions)
        camp: dict = {"type": "freedom", "fee": "free"}
        if re.search(r"self[\s-]*contained", text, re.I):
            camp["selfContainedOnly"] = True
        m = re.search(r"no more than (\w+) nights?", text, re.I)
        if m:
            words = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7}
            n = int(m.group(1)) if m.group(1).isdigit() else words.get(m.group(1).lower())
            if n:
                camp["maxStayNights"] = n
        note_bits = []
        for cond in conditions:
            cond = cond.rstrip(".")
            cond = re.sub(r"^Restricted to Self Contained [Vv]ehicles only$", "Certified self-contained vehicles only", cond)
            cond = re.sub(r"^The duration of a stay may be no more than (\w+) nights in any (single|one single|one) calendar month$", r"Up to \1 nights in a calendar month", cond, flags=re.I)
            cond = re.sub(r"^The hours of use are restricted to the period from (.+)$", r"Overnight use only, \1", cond, flags=re.I)
            note_bits.append(cond + ".")
        note_bits.append("DOC freedom camping site.")
        out.append(
            {
                "id": f"doc:{ref}",
                "kind": "camp",
                "name": name,
                "brand": "DOC",
                "lat": round(c[0], 6),
                "lon": round(c[1], 6),
                "facilities": [],
                "camp": camp,
                "note": " ".join(note_bits)[:300],
                "source": "doc",
            }
        )
    log(f"doc freedom camping sites (restricted, current): {len(out)}")
    return out
