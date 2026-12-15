#!/usr/bin/env python3
"""Build App/Resources/places.json, towns.json and discover.json for Sally.

    python3 Tools/pipeline/build.py                  # rebuild from the on-disk cache
    python3 Tools/pipeline/build.py --refresh        # refetch every source, then rebuild
    python3 Tools/pipeline/build.py --discover-only  # rebuild discover.json only
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import common  # noqa: E402
from common import RESOURCES_DIR, GridIndex, clean_text, haversine_m, iso_today, log  # noqa: E402

FACILITY_ORDER = [
    "toilets", "showers", "hotShowers", "drinkingWater", "dumpStation", "power", "kitchen",
    "laundry", "wifi", "dogsAllowed", "wheelchair", "rubbish",
]
PLACE_KEYS = [
    "id", "kind", "name", "brand", "lat", "lon", "address", "locality", "region", "phone", "website",
    "hours", "facilities", "camp", "fuel", "gym", "sight", "supermarket", "note", "source",
]
SIGHT_KEYS = ["notability", "category", "summary", "walk", "heightMeters", "fee", "wikipedia", "wikidata"]
WALK_KEYS = [
    "type", "durationText", "minMinutes", "maxMinutes", "minDays", "maxDays", "route", "distanceMeters",
    "difficulty", "maxDifficulty", "dogs",
]
CAMP_KEYS = ["type", "fee", "costText", "selfContainedOnly", "maxStayNights", "bookingRequired", "docCategory", "sites", "venue"]
SOURCE_PRIORITY = {"doc": 0, "council": 1, "snap": 2, "cityfitness": 3, "osm": 4}
merge_stats: Counter = Counter()


# ---------------------------------------------------------------------------
# Name matching and merging
# ---------------------------------------------------------------------------

STOP_WORDS = re.compile(
    r"\b(campsite|camp ?site|camp ?ground|camping ground|camping area|camping|camp|freedom|doc|the|"
    r"car ?park|parking|area|site|nzmca|park|overnight|campervan|motorhome|rest|reserve)\b"
)


def norm_name(name: str | None) -> str:
    if not name:
        return ""
    s = unicodedata.normalize("NFKD", name.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = STOP_WORDS.sub(" ", s)
    return re.sub(r"[^a-z0-9]+", "", s)


def names_match(a: str | None, b: str | None) -> bool:
    na, nb = norm_name(a), norm_name(b)
    if not na or not nb:
        return False
    if na == nb:
        return True
    shorter, longer = sorted((na, nb), key=len)
    return len(shorter) >= 4 and shorter in longer


def merge_into(target: dict, other: dict) -> None:
    """Fold `other` (usually OSM) into `target` (the preferred source), filling gaps only."""
    target["facilities"] = sorted(set(target.get("facilities") or []) | set(other.get("facilities") or []))
    for key in ("address", "locality", "phone", "website", "hours"):
        if not target.get(key) and other.get(key):
            target[key] = other[key]
    if not target.get("name") and other.get("name"):
        target["name"] = other["name"]
        target.pop("_name_template", None)
    if other.get("note") and not target.get("note"):
        target["note"] = other["note"]
    tc, oc = target.get("camp"), other.get("camp")
    if tc and oc:
        for key in ("costText", "selfContainedOnly", "maxStayNights", "bookingRequired", "sites", "venue"):
            if tc.get(key) is None and oc.get(key) is not None:
                tc[key] = oc[key]
        if tc.get("fee") == "unknown" and oc.get("fee") != "unknown":
            tc["fee"] = oc["fee"]


def merge_camps(doc_camps, doc_status, docfc, council_sites, osm_camps) -> list[dict]:
    doc_by_floc = {p["id"].split(":", 1)[1].upper(): p for p in doc_camps}
    doc_by_floc.update({p["_asset"]: p for p in doc_camps if p.get("_asset")})
    doc_index = GridIndex(0.05)
    for p in doc_camps:
        doc_index.add(p["lat"], p["lon"], p)

    remaining = []
    for o in osm_camps:
        ref = (o.get("_ref_doc") or "").upper().strip()
        if ref and ref in doc_by_floc:
            merge_into(doc_by_floc[ref], o)
            merge_stats["osm_merged_into_doc_by_ref"] += 1
            continue
        if ref and ref in doc_status:
            merge_stats[f"osm_dropped_doc_says_{doc_status[ref].replace(' ', '_')}"] += 1
            continue
        if o["camp"]["type"] in ("doc", "other", "freedom"):
            match = None
            for d, p in sorted(doc_index.near(o["lat"], o["lon"], 600), key=lambda x: x[0]):
                if names_match(o.get("name"), p["name"]) or d < 120:
                    match = p
                    break
            if match:
                merge_into(match, o)
                merge_stats["osm_merged_into_doc_by_proximity"] += 1
                continue
        if o["camp"]["type"] == "doc":
            t = {k: (v or "").lower() for k, v in o["_tags"].items()}
            if not (t.get("caravans") == "yes" or t.get("motorhome") == "yes" or t.get("tourism") == "caravan_site"):
                # DOC runs it but the DOC feed does not list it as a vehicle campsite.
                merge_stats["osm_doc_camp_not_in_doc_feed_dropped"] += 1
                continue
        remaining.append(o)

    # Council and DOC freedom sites take precedence over OSM freedom/other entries nearby.
    official = []
    for s in docfc + council_sites:
        if any(d < 150 for d, _ in doc_index.near(s["lat"], s["lon"], 150)):
            merge_stats["freedom_site_dropped_next_to_doc_campsite"] += 1
            continue
        official.append(s)
    off_index = GridIndex(0.05)
    for s in official:
        off_index.add(s["lat"], s["lon"], s)
    kept_osm = []
    for o in remaining:
        if o["camp"]["type"] in ("freedom", "other"):
            match = None
            for d, s in sorted(off_index.near(o["lat"], o["lon"], 400), key=lambda x: x[0]):
                if names_match(o.get("name"), s.get("name")) or d < 150:
                    match = s
                    break
            if match:
                merge_into(match, o)
                merge_stats[f"osm_merged_into_{match['source']}_freedom_site"] += 1
                continue
        kept_osm.append(o)

    # Several council polygons can describe one site; collapse same-name official sites.
    official.sort(key=lambda s: (SOURCE_PRIORITY[s["source"]], s["id"]))
    deduped: list[dict] = []
    idx = GridIndex(0.05)
    for s in official:
        dup = next((x for d, x in idx.near(s["lat"], s["lon"], 500) if names_match(s.get("name"), x.get("name"))), None)
        if dup:
            merge_into(dup, s)
            merge_stats["official_freedom_duplicates_merged"] += 1
            continue
        idx.add(s["lat"], s["lon"], s)
        deduped.append(s)
    return doc_camps + deduped + kept_osm


# ---------------------------------------------------------------------------
# Finishing: names, localities, regions, final de-duplication
# ---------------------------------------------------------------------------

def fold(text: str) -> str:
    """Lowercase, macrons and other diacritics removed, punctuation collapsed to spaces."""
    s = unicodedata.normalize("NFKD", text.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def strip_marks(text: str) -> str:
    s = unicodedata.normalize("NFKD", text)
    return unicodedata.normalize("NFC", "".join(ch for ch in s if not unicodedata.combining(ch)))


WORD_RE = re.compile(r"[^\W\d_]+(?:['\u2019][^\W\d_]+)*", re.UNICODE)
macron_stats: Counter = Counter()
locality_examples: list[tuple] = []
macron_examples: list[tuple[str, str]] = []


class Macroniser:
    """Restores official macronised spellings of place names from the gazetteer.

    A word sequence is replaced only when it is exactly the gazetteer spelling with the marks
    removed (same case), the gazetteer spelling carries a macron, and the gazetteer has no
    conflicting spelling for the same folded name (for example both "Ohope" and "Ōhope").
    """

    NEAR_M = 60000  # a spelling only counts if the place it names is this close

    def __init__(self, towns: list[dict]):
        self.by_plain: dict[str, list[dict]] = {}
        for t in towns:
            if strip_marks(t["name"]) != t["name"]:
                self.by_plain.setdefault(strip_marks(t["name"]), []).append(t)
        # Every spelling per folded name, to detect conflicts ("Ohope" and "Ōhope").
        self.forms: dict[str, list[dict]] = {}
        for t in towns:
            self.forms.setdefault(fold(t["name"]), []).append(t)
        self.known = {t["name"] for t in towns}
        self.max_words = max((len(re.split(r"[ -]", k)) for k in self.known), default=1)

    def _target(self, span: str, lat: float, lon: float) -> str | None:
        candidates = self.by_plain.get(span)
        if not candidates:
            return None
        nearby = [t for t in self.forms[fold(span)] if haversine_m(lat, lon, t["lat"], t["lon"]) <= self.NEAR_M]
        spellings = {t["name"] for t in nearby}
        if len(spellings) != 1:
            return None  # nothing close by, or conflicting spellings close by
        target = next(iter(spellings))
        return target if strip_marks(target) == span and target != span else None

    def apply(self, text: str, lat: float, lon: float, protected_prefix: str | None = None) -> str:
        start = 0
        if protected_prefix and text.startswith(protected_prefix):
            start = len(protected_prefix)
        words = [m for m in WORD_RE.finditer(text) if m.start() >= start]
        out, pos, i = [], 0, 0
        while i < len(words):
            replaced = False
            for n in range(min(self.max_words, len(words) - i), 0, -1):
                a, b = words[i].start(), words[i + n - 1].end()
                span = text[a:b]
                # Only plain spaces or hyphens between the words of a multi-word name.
                if n > 1 and not re.fullmatch(r"[^\W\d_]+(?:['\u2019][^\W\d_]+)*(?:[ -][^\W\d_]+(?:['\u2019][^\W\d_]+)*)*", span):
                    continue
                target = self._target(span, lat, lon)
                if target is not None:
                    out.append(text[pos:a] + target)
                    pos, i, replaced = b, i + n, True
                    break
                if n > 1 and span in self.known:
                    # A longer gazetteer name without macrons ("Taupo Bay") wins over its
                    # first word ("Taupo" -> "Taupō"); keep it as written.
                    out.append(text[pos:b])
                    pos, i, replaced = b, i + n, True
                    break
            if not replaced:
                i += 1
        out.append(text[pos:])
        return "".join(out)


def finalise(places: list[dict], gazetteer, macroniser: Macroniser) -> list[dict]:
    for p in places:
        town = gazetteer.locality(p["lat"], p["lon"])
        if p["source"] == "cityfitness" and town:
            # CityFitness pages give the city ("Auckland"); the suburb is the useful label.
            # Prefer a nearby place the club is named after ("CityFitness Albany" -> Albany).
            named = gazetteer.named_in(p["name"], p["lat"], p["lon"], 5000)
            p["locality"] = (named or town)["name"]
        if p.get("locality") and not gazetteer.plausible_locality(p["locality"], p["lat"], p["lon"]):
            # A tagged suburb or city that names a place far away ("addr:city=Auckland" on a
            # Coromandel campground): trust the position, not the tag.
            merge_stats["tagged_locality_replaced_far_away"] += 1
            locality_examples.append((p["id"], p.get("name") or "", p["locality"], town["name"] if town else None))
            p["locality"] = None
        if not p.get("locality") and town:
            p["locality"] = town["name"]
        if p.get("locality"):
            # "Wellington Central, Wellington" -> "Wellington Central"; "Auckland 627" -> "Auckland".
            p["locality"] = re.sub(r"\s+\d+$", "", p["locality"].split(",")[0]).strip() or None
        if p.get("locality"):
            p["locality"] = macroniser.apply(p["locality"], p["lat"], p["lon"])
        # Region always comes from the gazetteer so spellings are consistent (Snap says
        # "Hawkes Bay" and "Manawatu-Whanganui"; OSM says "Hawke's Bay", "Manawatū-Whanganui").
        p["region"] = (town or {}).get("region") or gazetteer.region(p["lat"], p["lon"]) or p.get("region")

        if not p.get("name"):
            p["_generated"] = True
            template = p.get("_name_template") or "Unnamed"
            street = None
            if p.get("address"):
                street = re.sub(r"^\d+[A-Za-z]?(/\d+)?\s+", "", p["address"])
            if p["kind"] in ("fuel", "supermarket"):
                p["name"] = f"{template} {p['locality']}" if p.get("locality") else template
            else:
                where = street or p.get("locality")
                if where:
                    p["name"] = f"{template}, {where}"
                else:
                    far = gazetteer.nearest_town(p["lat"], p["lon"], 40000)
                    p["name"] = f"{template} near {far['name']}" if far else template
        else:
            p["name"] = tidy_trailing_locality(clean_text(p["name"]), p, gazetteer)
        before = clean_text(p["name"])
        after = macroniser.apply(before, p["lat"], p["lon"], p.get("brand"))
        if after != before:
            macron_stats["names_changed"] += 1
            macron_examples.append((before, after))
        p["name"] = after
    return places


def tidy_trailing_locality(name: str, p: dict, gazetteer) -> str:
    """Drop a trailing ", <place>" when locality, the rest of the name or the nearby city already says it."""
    m = re.match(r"^(.*\S),\s*([^,()]+)$", name)
    if not m:
        return name
    head, tail = m.group(1), m.group(2).strip()
    ft = fold(tail)
    loc = fold(p.get("locality") or "")
    repeats = (
        ft == loc
        or re.search(rf"\b{re.escape(ft)}\b", fold(head)) is not None
        or any(fold(t["name"]) == ft and t["rank"] in ("city", "town") for _, t in gazetteer.index.near(p["lat"], p["lon"], 25000))
    )
    if repeats:
        merge_stats["trailing_locality_dropped"] += 1
        return head
    return name


CAMP_TYPE_RANK = {"doc": 0, "nzmca": 1, "holidayPark": 2, "freedom": 3, "other": 4}


def merge_duplicate(keep: dict, other: dict) -> None:
    merge_into(keep, other)
    kc, oc = keep.get("camp"), other.get("camp")
    if kc and oc and CAMP_TYPE_RANK[oc["type"]] < CAMP_TYPE_RANK[kc["type"]]:
        kc["type"] = oc["type"]
        if oc.get("fee") != "unknown":
            kc["fee"] = oc["fee"]
    kf, of = keep.get("fuel"), other.get("fuel")
    if kf and of:
        for k in ("diesel", "unmanned", "truckStop"):
            if kf.get(k) is None and of.get(k) is not None:
                kf[k] = of[k]


NAMED_DUPLICATE_M = 150
GENERATED_DUPLICATE_M = 30


def final_dedupe(places: list[dict]) -> list[dict]:
    """Same kind and same folded name: 150 m for source names, 30 m for generated names.

    Generated names ("Public toilets, Wellington", "Z Wellington") are shared by genuinely
    different places a few hundred metres apart, so they only merge when nearly on top of
    each other.
    """
    places.sort(key=lambda p: (SOURCE_PRIORITY[p["source"]], -len(p.get("facilities") or []), p["id"]))
    idx = GridIndex(0.01)
    out = []
    for p in places:
        key = fold(p["name"])
        dup = None
        for d, q in sorted(idx.near(p["lat"], p["lon"], NAMED_DUPLICATE_M), key=lambda x: x[0]):
            if q["kind"] != p["kind"] or fold(q["name"]) != key:
                continue
            limit = GENERATED_DUPLICATE_M if (p.get("_generated") or q.get("_generated")) else NAMED_DUPLICATE_M
            if d <= limit:
                dup = q
                break
        if dup:
            merge_duplicate(dup, p)
            merge_stats[f"duplicate_{p['kind']}_merged"] += 1
            continue
        idx.add(p["lat"], p["lon"], p)
        out.append(p)
    return out


def disambiguate_by_street(places: list[dict]) -> None:
    """Same-brand fuel or supermarkets sharing "<Brand> <locality>" get "<Brand> <street>"."""
    groups: dict[tuple[str, str], list[dict]] = {}
    for p in places:
        if p["kind"] in ("fuel", "supermarket") and p.get("brand") and p.get("locality"):
            if fold(p["name"]) == fold(f"{p['brand']} {p['locality']}"):
                groups.setdefault((p["kind"], fold(p["name"])), []).append(p)
    for members in groups.values():
        if len(members) < 2:
            continue
        for p in members:
            if p.get("address"):
                # Drop numbers, units and levels: "L 2 / 107 Bentley Avenue" -> "Bentley Avenue".
                street = re.sub(r"^.*\d\S*\s+", "", p["address"]).strip()
                if street:
                    p["name"] = f"{p['brand']} {street}"
                    p.pop("_generated", None)  # a street name is specific: 150 m rule applies
                    merge_stats["renamed_by_street"] += 1


def clean_place(p: dict) -> dict:
    out = {}
    for key in PLACE_KEYS:
        v = p.get(key)
        if key == "facilities":
            fac = sorted(set(v or []), key=FACILITY_ORDER.index)
            out[key] = sorted(fac)
            continue
        if key == "camp" and v:
            v = {k: v[k] for k in CAMP_KEYS if v.get(k) is not None and v.get(k) != ""}
        if key == "sight" and v:
            v = {k: v[k] for k in SIGHT_KEYS if v.get(k) is not None and v.get(k) != "" and v.get(k) != {}}
            if v.get("walk"):
                v["walk"] = {k: v["walk"][k] for k in WALK_KEYS if v["walk"].get(k) is not None}
                for k in ("durationText",):
                    if k in v["walk"]:
                        v["walk"][k] = clean_text(v["walk"][k])
            if not v.get("walk"):
                v.pop("walk", None)
            for k in ("summary", "category"):
                if k in v:
                    v[k] = clean_text(v[k])
        if isinstance(v, dict):
            v = {k: x for k, x in v.items() if x is not None and x != ""}
        if isinstance(v, str):
            v = clean_text(v)
        if v is None or v == "" or v == {}:
            continue
        out[key] = v
    return out


def write_json(path: Path, obj: object) -> None:
    text = json.dumps(obj, ensure_ascii=False, separators=(",", ":"), sort_keys=False)
    if "\u2014" in text:
        raise SystemExit("em dash found in output")
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)
    log(f"wrote {path.relative_to(common.REPO_ROOT)} ({path.stat().st_size / 1024:.0f} KB)")


DISCOVER_KIND_RANK = ["walk", "hotPool", "waterfall", "viewpoint", "beach", "swimming", "sight"]


def build_discover(town_list: list[dict], gazetteer) -> None:
    """Write App/Resources/discover.json: things worth seeing, in the PlacesFile shape."""
    import discover

    places = discover.build(gazetteer, Macroniser(town_list), town_list)
    cleaned = [clean_place(p) for p in places]
    # Ids must not collide with places.json, so the two files can share one catalog: an OSM
    # element in both (a museum that is also a toilet block, rarely) gets a -<kind> suffix,
    # as places.json does for its own second kinds.
    try:
        taken = {p["id"] for p in json.loads((RESOURCES_DIR / "places.json").read_text(encoding="utf-8"))["places"]}
    except (OSError, ValueError, KeyError):
        taken = set()
    seen: set[str] = set()
    for p in sorted(cleaned, key=lambda p: (p["id"], DISCOVER_KIND_RANK.index(p["kind"]))):
        if p["id"] in seen or p["id"] in taken:
            p["id"] = f"{p['id']}-{p['kind']}"
        seen.add(p["id"])
    cleaned.sort(key=lambda p: p["id"])
    ids = Counter(p["id"] for p in cleaned)
    dupes = [i for i, n in ids.items() if n > 1]
    if dupes:
        raise SystemExit(f"discover: duplicate ids: {dupes[:10]}")
    counts = dict(sorted(Counter(p["source"] for p in cleaned).items()))
    write_json(RESOURCES_DIR / "discover.json", {"version": 1, "generated": iso_today(), "counts": counts, "places": cleaned})
    log("discover by source: " + ", ".join(f"{k} {v}" for k, v in counts.items()))
    log("discover by kind: " + ", ".join(f"{k} {v}" for k, v in sorted(Counter(p["kind"] for p in cleaned).items())))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--refresh", action="store_true", help="refetch all sources instead of using the cache")
    ap.add_argument("--discover-only", action="store_true", help="rebuild discover.json only, leaving places.json and towns.json alone")
    args = ap.parse_args()
    common.REFRESH = args.refresh

    import cityfitness
    import council
    import doc
    import osm_places
    import snap
    import towns

    town_list = towns.build()
    gazetteer = towns.Gazetteer(town_list)
    if args.discover_only:
        build_discover(town_list, gazetteer)
        return

    import names

    def tidy(places: list[dict]) -> list[dict]:
        return names.apply(places, osm_places.generic_camp_name)

    gyms = tidy(snap.load() + cityfitness.load())
    doc_camps, doc_status = doc.campsites()
    doc_camps = tidy(doc_camps)
    docfc = tidy(doc.freedom_sites())
    council_sites = tidy(council.load())
    osm_camps = tidy(osm_places.camp_places())
    camps = merge_camps(doc_camps, doc_status, docfc, council_sites, osm_camps)

    places = (
        gyms
        + camps
        + tidy(osm_places.fuel_places())
        + tidy(osm_places.supermarket_places())
        + tidy(osm_places.amenity_places())
    )
    places = finalise(places, gazetteer, Macroniser(town_list))
    places = final_dedupe(places)
    disambiguate_by_street(places)
    places = final_dedupe(places)  # node and way of one station can now share a street name
    cleaned = sorted((clean_place(p) for p in places), key=lambda p: p["id"])

    # One OSM element can, rarely, be two kinds (a fuel station tagged as a supermarket).
    # The second kind gets a stable suffix.
    seen: set[str] = set()
    kind_rank = ["gym", "camp", "supermarket", "fuel", "toilet", "shower", "dumpStation", "water"]
    for p in sorted(cleaned, key=lambda p: (p["id"], kind_rank.index(p["kind"]))):
        if p["id"] in seen:
            p["id"] = f"{p['id']}-{p['kind']}"
        seen.add(p["id"])
    cleaned.sort(key=lambda p: p["id"])
    ids = Counter(p["id"] for p in cleaned)
    dupes = [i for i, n in ids.items() if n > 1]
    if dupes:
        raise SystemExit(f"duplicate ids: {dupes[:10]}")

    today = iso_today()
    counts = dict(sorted(Counter(p["source"] for p in cleaned).items()))
    write_json(RESOURCES_DIR / "places.json", {"version": 1, "generated": today, "counts": counts, "places": cleaned})
    write_json(RESOURCES_DIR / "towns.json", {"version": 1, "generated": today, "towns": [
        {k: v for k, v in t.items() if v is not None} for t in town_list
    ]})

    build_discover(town_list, gazetteer)

    log(f"macrons: {macron_stats['names_changed']} names changed")
    log("names: " + ", ".join(f"{k} {v}" for k, v in sorted(names.stats.items())))
    (common.CACHE_DIR / "name_changes.txt").write_text("\n".join(f"{a} -> {b}" for a, b in sorted(names.examples)), encoding="utf-8")
    (common.CACHE_DIR / "locality_changes.txt").write_text("\n".join(" | ".join(str(x) for x in e) for e in locality_examples), encoding="utf-8")
    log("osm: " + ", ".join(f"{k} {v}" for k, v in sorted(osm_places.stats.items())))
    examples_path = common.CACHE_DIR / "macron_changes.txt"
    examples_path.write_text("\n".join(f"{a} -> {b}" for a, b in sorted(macron_examples)), encoding="utf-8")
    log("merge: " + ", ".join(f"{k} {v}" for k, v in sorted(merge_stats.items())))
    log("by source: " + ", ".join(f"{k} {v}" for k, v in counts.items()))
    log("by kind: " + ", ".join(f"{k} {v}" for k, v in sorted(Counter(p["kind"] for p in cleaned).items())))
    log("camp types: " + ", ".join(f"{k} {v}" for k, v in sorted(Counter(p["camp"]["type"] for p in cleaned if p["kind"] == "camp").items())))


if __name__ == "__main__":
    main()
