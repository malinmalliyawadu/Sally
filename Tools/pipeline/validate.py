#!/usr/bin/env python3
"""Validate App/Resources/places.json, towns.json and discover.json against SallyCore's Models.swift.

Exit code 0 when everything passes, 1 otherwise. Run after build.py:

    python3 Tools/pipeline/validate.py
"""

from __future__ import annotations

import json
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from common import NZ_BBOX, REPO_ROOT, RESOURCES_DIR, GridIndex, haversine_m  # noqa: E402

MODELS = REPO_ROOT / "Packages" / "SallyCore" / "Sources" / "SallyCore" / "Models.swift"

# Plausible ranges per kind, wide enough for OSM growth, tight enough to catch a broken source.
KIND_RANGES = {
    "gym": (110, 160),
    "camp": (900, 2500),
    "supermarket": (700, 1300),
    "fuel": (1100, 2000),
    "toilet": (3000, 6500),
    "shower": (150, 600),
    "dumpStation": (100, 400),
    "water": (900, 2500),
}

# discover.json: plausible ranges per discovery kind.
DISCOVER_KIND_RANGES = {
    "walk": (1000, 1700),
    "viewpoint": (400, 1200),
    "waterfall": (150, 700),
    "hotPool": (30, 250),  # bathing only; geothermal features to look at are sights
    "beach": (300, 1000),
    "swimming": (0, 100),
    "sight": (800, 3500),
}
DISCOVER_MAX_BYTES = 2_500_000
# Places a person travelling New Zealand pulls over for: each must be in discover.json with at
# least this notability. (name regex, kind, minimum notability)
FAMOUS = [
    (r"^Huka Falls$", "waterfall", 70),
    (r"Hot Water Beach", "beach", 60),
    (r"Cathedral Cove", None, 40),
    (r"^Tongariro Alpine Crossing$", "walk", 60),
    (r"^Hooker Valley Track$", "walk", 60),
    (r"^Franz Josef Glacier", "walk", 50),
    (r"Pancake Rocks", None, 35),
    (r"^Church of the Good Shepherd$", "sight", 50),
    (r"^Milford Track$", "walk", 80),
    (r"^Milford Foreshore Walk$", "walk", 30),
    (r"^Museum of New Zealand Te Papa Tongarewa$", "sight", 70),
    (r"^Queenstown Skyline Gondola$", "sight", 85),
    (r"^Zealandia$", "sight", 85),
    (r"^Hanmer Springs Thermal Pools", "hotPool", 85),
    (r"^Polynesian Spa$", "hotPool", 80),
    (r"^Craters of the Moon$", "sight", 60),
    (r"^Pancake Rocks and Blowholes$", "sight", 80),
]

errors: list[str] = []


def fail(msg: str) -> None:
    errors.append(msg)


# ---------------------------------------------------------------------------
# Read the schema out of Models.swift
# ---------------------------------------------------------------------------

def parse_models(text: str):
    enums: dict[str, set[str]] = {}
    for m in re.finditer(r"public enum (\w+): String[^{]*\{(.*?)\n\}", text, re.S):
        body = m.group(2)
        # Cases end where the first member (of any access level) starts.
        body = re.split(r"\n\s*(?:public |private |fileprivate |internal )?(?:var |init|static |func )", body)[0]
        values = set()
        for cm in re.finditer(r"^\s*case\s+([^\n/]+)", body, re.M):
            for part in cm.group(1).split(","):
                part = part.strip()
                if not part:
                    continue
                vm = re.match(r'(\w+)\s*=\s*"([^"]*)"', part)
                values.add(vm.group(2) if vm else re.match(r"\w+", part).group(0))
        enums[m.group(1)] = values
    structs: dict[str, dict[str, tuple[str, bool]]] = {}
    for m in re.finditer(r"public struct (\w+)[^{]*\{(.*?)\n\}", text, re.S):
        fields = {}
        for fm in re.finditer(r"^\s*public (?:let|var) (\w+): ([\w\[\]: ]+?)(\?)?\s*$", m.group(2), re.M):
            fields[fm.group(1)] = (fm.group(2), bool(fm.group(3)))
        structs[m.group(1)] = fields
    return enums, structs


def check_value(value, swift_type: str, path: str, enums, structs) -> None:
    if swift_type.startswith("["):
        inner = swift_type.strip("[]")
        if ":" in inner:  # dictionary [String: Int]
            k, v = (s.strip() for s in inner.split(":"))
            if not isinstance(value, dict):
                fail(f"{path}: expected object")
                return
            for key, item in value.items():
                check_value(item, v, f"{path}.{key}", enums, structs)
            return
        if not isinstance(value, list):
            fail(f"{path}: expected array")
            return
        for i, item in enumerate(value):
            check_value(item, inner, f"{path}[{i}]", enums, structs)
        return
    if swift_type == "String":
        if not isinstance(value, str):
            fail(f"{path}: expected string, got {type(value).__name__}")
        elif value == "":
            fail(f"{path}: empty string")
        return
    if swift_type == "Int":
        if not isinstance(value, int) or isinstance(value, bool):
            fail(f"{path}: expected int")
        return
    if swift_type == "Double":
        if not isinstance(value, (int, float)) or isinstance(value, bool):
            fail(f"{path}: expected number")
        return
    if swift_type == "Bool":
        if not isinstance(value, bool):
            fail(f"{path}: expected bool")
        return
    if swift_type in enums:
        if value not in enums[swift_type]:
            fail(f"{path}: {value!r} is not a {swift_type} raw value")
        return
    if swift_type in structs:
        check_object(value, swift_type, path, enums, structs)
        return
    fail(f"{path}: unknown Swift type {swift_type}")


def check_object(obj, type_name: str, path: str, enums, structs) -> None:
    if not isinstance(obj, dict):
        fail(f"{path}: expected object for {type_name}")
        return
    fields = structs[type_name]
    for key in obj:
        if key not in fields:
            fail(f"{path}: unknown key {key!r} for {type_name}")
    for key, (swift_type, optional) in fields.items():
        if key not in obj:
            if not optional:
                fail(f"{path}: missing required {type_name}.{key}")
            continue
        if obj[key] is None:
            fail(f"{path}.{key}: null (optional fields must be omitted)")
            continue
        check_value(obj[key], swift_type, f"{path}.{key}", enums, structs)


# ---------------------------------------------------------------------------
# Content checks
# ---------------------------------------------------------------------------

TEMPLATE_NAME = re.compile(r"^(Public toilets|Public showers|Drinking water|Dump station|Freedom camping|Campsite)\b")


def fold(text: str) -> str:
    s = unicodedata.normalize("NFKD", text.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def generated_name(p: dict) -> bool:
    if TEMPLATE_NAME.match(p["name"]):
        return True
    brand, loc = p.get("brand"), p.get("locality")
    return bool(brand and (fold(p["name"]) == fold(brand) or (loc and fold(p["name"]) == fold(f"{brand} {loc}"))))


MARKUP = re.compile(r"&[a-zA-Z]+;|&#\d+;|<\s*/?\s*[a-zA-Z][^>]*>")


def walk_strings(obj, path=""):
    if isinstance(obj, str):
        yield path, obj
    elif isinstance(obj, dict):
        for k, v in obj.items():
            yield from walk_strings(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            yield from walk_strings(v, f"{path}[{i}]")


def in_bounds(lat, lon) -> bool:
    s, w, n, e = NZ_BBOX
    return s <= lat <= n and w <= lon <= e


def check_places(data, enums, structs) -> list[dict]:
    check_object(data, "PlacesFile", "places.json", enums, structs)
    places = data.get("places", [])
    if data.get("version") != 1:
        fail("places.json: version must be 1")
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", str(data.get("generated", ""))):
        fail("places.json: generated is not an ISO date")
    ids = [p.get("id") for p in places]
    if ids != sorted(ids):
        fail("places.json: places are not sorted by id")
    dup_ids = [i for i, n in Counter(ids).items() if n > 1]
    if dup_ids:
        fail(f"places.json: duplicate ids {dup_ids[:5]}")
    counts = Counter(p.get("source") for p in places)
    if dict(counts) != data.get("counts"):
        fail(f"places.json: counts {data.get('counts')} do not match places {dict(counts)}")

    for p in places:
        pid = p.get("id", "?")
        if not re.match(r"^(osm|doc|snap|cityfitness|council):\S+$", pid):
            fail(f"{pid}: id does not look like <source>:<ref>")
        elif not pid.startswith(p.get("source", "") + ":"):
            fail(f"{pid}: id prefix does not match source {p.get('source')}")
        if not in_bounds(p.get("lat", 0), p.get("lon", 0)):
            fail(f"{pid}: coordinates outside NZ")
        fac = p.get("facilities", [])
        if fac != sorted(set(fac)):
            fail(f"{pid}: facilities not sorted and unique")
        kind = p.get("kind")
        if kind not in KIND_RANGES:
            fail(f"{pid}: kind {kind} does not belong in places.json")
        if "sight" in p:
            fail(f"{pid}: sight block in places.json")
        for sub, k in (("camp", "camp"), ("fuel", "fuel"), ("gym", "gym")):
            if (kind == k) != (sub in p):
                fail(f"{pid}: kind {kind} with {sub} block present={sub in p}")
        if kind == "gym" and p.get("source") not in ("snap", "cityfitness"):
            fail(f"{pid}: gyms must come from Snap or CityFitness")
        for path, s in walk_strings(p):
            if MARKUP.search(s):
                fail(f"{pid}{path}: markup or HTML entity in {s[:60]!r}")
            if "\u2014" in s:
                fail(f"{pid}{path}: em dash")
            if s != s.strip() or "  " in s:
                fail(f"{pid}{path}: untrimmed whitespace in {s[:60]!r}")

    by_kind = Counter(p.get("kind") for p in places)
    for kind, (lo, hi) in KIND_RANGES.items():
        n = by_kind.get(kind, 0)
        if not lo <= n <= hi:
            fail(f"count of {kind} is {n}, expected {lo}-{hi}")

    # Same kind and same folded name: a duplicate within 150 m, or within 30 m for generated
    # names, which genuinely different places share ("Public toilets, Wellington").
    idx = GridIndex(0.01)
    dups = 0
    for p in places:
        key = fold(p["name"])
        for d, q in idx.near(p["lat"], p["lon"], 150):
            if q["kind"] != p["kind"] or fold(q["name"]) != key:
                continue
            limit = 30 if (generated_name(p) or generated_name(q)) else 150
            if d <= limit:
                dups += 1
                if dups <= 5:
                    fail(f"duplicate within {limit} m: {q['id']} and {p['id']} ({p['name']})")
        idx.add(p["lat"], p["lon"], p)
    return places


def spot_checks(places: list[dict]) -> None:
    by_id = {p["id"]: p for p in places}
    snap_timaru = [p for p in places if p["source"] == "snap" and p.get("locality") == "Timaru"]
    if not snap_timaru:
        fail("spot: no Snap Fitness club in Timaru")
    elif snap_timaru[0].get("hours") != "24/7" or not snap_timaru[0]["gym"]["access24h"]:
        fail("spot: Snap Timaru is not 24/7")
    t = by_id.get("cityfitness:thorndon")
    if not t:
        fail("spot: cityfitness:thorndon missing")
    elif haversine_m(t["lat"], t["lon"], -41.2756, 174.7817) > 100:
        fail(f"spot: CityFitness Thorndon at {t['lat']},{t['lon']}, expected about -41.2756,174.7817")
    camps = [p for p in places if p["kind"] == "camp"]
    nzmca = sum(1 for p in camps if p["camp"]["type"] == "nzmca")
    if nzmca < 40:
        fail(f"spot: only {nzmca} NZMCA parks, expected at least 40")
    doc_camps = sum(1 for p in camps if p["camp"]["type"] == "doc")
    if doc_camps < 150:
        fail(f"spot: only {doc_camps} DOC camps, expected at least 150")
    snap = sum(1 for p in places if p["source"] == "snap")
    if snap != 60:
        fail(f"spot: {snap} Snap clubs, expected 60")
    cf = sum(1 for p in places if p["source"] == "cityfitness")
    if not 60 <= cf <= 80:
        fail(f"spot: {cf} CityFitness clubs, expected about 70")
    diesel = sum(1 for p in places if p["kind"] == "fuel" and p["fuel"].get("diesel"))
    if diesel < 500:
        fail(f"spot: only {diesel} fuel stations marked diesel")
    discount = {p.get("brand") for p in places if p["kind"] == "fuel" and p["fuel"]["tier"] == "discount"}
    for brand in ("Gull", "Waitomo", "NPD", "Allied", "PAK'nSAVE Fuel"):
        if brand not in discount:
            fail(f"spot: {brand} not ranked as a discount brand")
    for brand in ("Woolworths", "New World", "PAK'nSAVE", "Four Square"):
        if not any(p.get("brand") == brand for p in places if p["kind"] == "supermarket"):
            fail(f"spot: no {brand} supermarkets")
    for p in places:
        loc = p.get("locality")
        if loc and re.search(rf",\s*{re.escape(loc)}$", p["name"]) and not generated_name(p):
            fail(f"spot: {p['id']} name repeats its locality: {p['name']!r}")
    if any(re.search(r"\bTaupo\b", p["name"]) and p.get("locality") == "Taupō" for p in places):
        fail("spot: 'Taupo' without macron in a name in Taupō")
    zw = [p for p in places if p["kind"] == "fuel" and p.get("brand") == "Z" and p.get("locality") == "Wellington"]
    if len(zw) < 2:
        fail("spot: expected at least two Z stations in Wellington (not merged)")
    if not any(p["source"] == "council" for p in places):
        fail("spot: no council freedom camping sites")
    if not any("ā" in p["name"] or "ō" in p["name"] or "ū" in p["name"] for p in places):
        fail("spot: no macrons in any place name; were they stripped?")
    for p in camps:
        if p["camp"]["type"] == "freedom" and p["camp"]["fee"] == "paid":
            fail(f"spot: freedom camp {p['id']} is marked paid")


def check_towns(data, enums, structs) -> None:
    check_object(data, "TownsFile", "towns.json", enums, structs)
    towns = data.get("towns", [])
    if not 1000 <= len(towns) <= 4000:
        fail(f"towns: {len(towns)} towns, expected 1000-4000")
    ids = Counter(t.get("id") for t in towns)
    if any(n > 1 for n in ids.values()):
        fail("towns: duplicate ids")
    ranks = {"city", "town", "village", "suburb", "hamlet", "locality"}
    for t in towns:
        if t.get("rank") not in ranks:
            fail(f"towns: {t.get('id')} has rank {t.get('rank')!r}")
        if not in_bounds(t.get("lat", 0), t.get("lon", 0)):
            fail(f"towns: {t.get('id')} outside NZ")
        if not re.match(r"^osm:(city|town|village|suburb|hamlet)\d+$", t.get("id", "")):
            fail(f"towns: id {t.get('id')!r} is not osm:<type><id>")
    names = {t["name"] for t in towns}
    for must in ("Taupō", "Timaru", "Wellington", "Auckland", "Queenstown", "Christchurch"):
        if must not in names:
            fail(f"towns: {must} missing")


DISCOVERY_KINDS = set(DISCOVER_KIND_RANGES)


def check_discover(raw: str, enums, structs, essential_ids: set[str]) -> list[dict]:
    data = json.loads(raw)
    check_object(data, "PlacesFile", "discover.json", enums, structs)
    places = data.get("places", [])
    if len(raw.encode("utf-8")) > DISCOVER_MAX_BYTES:
        fail(f"discover.json: {len(raw.encode('utf-8'))} bytes, over {DISCOVER_MAX_BYTES}")
    if data.get("version") != 1:
        fail("discover.json: version must be 1")
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", str(data.get("generated", ""))):
        fail("discover.json: generated is not an ISO date")
    ids = [p.get("id") for p in places]
    if ids != sorted(ids):
        fail("discover.json: places are not sorted by id")
    if any(n > 1 for n in Counter(ids).values()):
        fail("discover.json: duplicate ids")
    clash = sorted(set(ids) & essential_ids)
    if clash:
        fail(f"discover.json: ids also used in places.json: {clash[:5]}")
    if dict(Counter(p.get("source") for p in places)) != data.get("counts"):
        fail("discover.json: counts do not match places")
    for p in places:
        pid = p.get("id", "?")
        if not re.match(r"^(osm|doc):\S+$", pid) or not pid.startswith(p.get("source", "") + ":"):
            fail(f"{pid}: id does not look like <source>:<ref> for its source")
        if p.get("kind") not in DISCOVERY_KINDS:
            fail(f"{pid}: kind {p.get('kind')} is not a discovery kind")
        if not in_bounds(p.get("lat", 0), p.get("lon", 0)):
            fail(f"{pid}: coordinates outside NZ")
        for sub in ("camp", "fuel", "gym"):
            if sub in p:
                fail(f"{pid}: discovery place with a {sub} block")
        sight = p.get("sight")
        if not sight:
            fail(f"{pid}: no sight block")
            continue
        if not 0 <= sight.get("notability", -1) <= 100:
            fail(f"{pid}: notability {sight.get('notability')} outside 0...100")
        walk = sight.get("walk")
        if walk and p["kind"] != "walk":
            fail(f"{pid}: walk facts on a {p['kind']}")
        if walk:
            for lo, hi in (("minMinutes", "maxMinutes"), ("minDays", "maxDays")):
                if (lo in walk) != (hi in walk) or (lo in walk and walk[lo] > walk[hi]):
                    fail(f"{pid}: bad {lo}/{hi} {walk.get(lo)}/{walk.get(hi)}")
            if "minMinutes" in walk and "minDays" in walk:
                fail(f"{pid}: both minutes and days")
        if sight.get("wikipedia") and not re.match(r"^[a-z]{2,3}:\S", sight["wikipedia"]):
            fail(f"{pid}: wikipedia {sight['wikipedia']!r} is not <lang>:<title>")
        if sight.get("wikidata") and not re.fullmatch(r"Q\d+", sight["wikidata"]):
            fail(f"{pid}: wikidata {sight['wikidata']!r} is not a Q id")
        if not p.get("region"):
            fail(f"{pid}: no region")
        for path, s in walk_strings(p):
            if MARKUP.search(s):
                fail(f"{pid}{path}: markup or HTML entity in {s[:60]!r}")
            if "\u2014" in s:
                fail(f"{pid}{path}: em dash")
            if s != s.strip() or "  " in s:
                fail(f"{pid}{path}: untrimmed whitespace in {s[:60]!r}")

    by_kind = Counter(p.get("kind") for p in places)
    for kind, (lo, hi) in DISCOVER_KIND_RANGES.items():
        if not lo <= by_kind.get(kind, 0) <= hi:
            fail(f"discover: count of {kind} is {by_kind.get(kind, 0)}, expected {lo}-{hi}")
    idx = GridIndex(0.01)
    dups = 0
    for p in places:
        key = fold(p["name"])
        for d, q in idx.near(p["lat"], p["lon"], 150):
            if q["kind"] == p["kind"] and fold(q["name"]) == key:
                dups += 1
                if dups <= 5:
                    fail(f"discover: duplicate within 150 m: {q['id']} and {p['id']} ({p['name']})")
        idx.add(p["lat"], p["lon"], p)

    for pattern, kind, minimum in FAMOUS:
        hits = [p for p in places if re.search(pattern, p["name"]) and (kind is None or p["kind"] == kind)]
        best = max((p["sight"]["notability"] for p in hits), default=None)
        if best is None:
            fail(f"discover spot: {pattern} ({kind or 'any kind'}) missing")
        elif best < minimum:
            fail(f"discover spot: {pattern} has notability {best}, expected at least {minimum}")
    great = {p["name"] for p in places if (p["sight"].get("walk") or {}).get("type") == "greatWalk"}
    for must in ("Milford Track", "Routeburn Track", "Kepler Track", "Abel Tasman Coast Track", "Heaphy Track",
                 "Tongariro Northern Circuit", "Rakiura Track", "Paparoa Track", "Lake Waikaremoana Track"):
        if must not in great:
            fail(f"discover spot: Great Walk {must} missing or not marked greatWalk")
    if not any("ā" in p["name"] or "ō" in p["name"] for p in places):
        fail("discover spot: no macrons in any name")
    return places


# ---------------------------------------------------------------------------
# Data-quality classes fixed on 2026-12-15, checked so they cannot come back
# ---------------------------------------------------------------------------

from names import ADDRESS_TAIL, KEEP_UPPER  # noqa: E402
from osm_places import (  # noqa: E402
    BRAND_TIER, CAMPGROUND_WORDS, SELF_CONTAINED_ONLY, VENUE_NAMES, nightly_from_text,
)

JUNK_NAME_CHECKS = [
    (re.compile(r"\s-\s\d+[A-Za-z]?\s+\S.*\b(Road|Rd|Street|St|Avenue|Ave|Highway|Hwy|Drive|Lane|Place|Terrace|Crescent|Way|Parade|Quay)$"), "appended street address"),
    (re.compile(r"\((?:[^()]*\b(?:self[\s-]*contained|sc only|csc|closed|paid|attn)\b[^()]*)\)", re.I), "rule or status in brackets"),
    (re.compile(r"\s-\s(?:sc|self[\s-]*contained)(?:\s+only)?$", re.I), "rule after a dash"),
    (re.compile(r"^[A-Z]\d{1,2}\s*(?::|-)\s"), "leading code"),
    (re.compile(r"[,;:/\-]$"), "trailing punctuation"),
    (re.compile(r";"), "several names in one"),
    (re.compile(r"[\u201e\u201c\u201d\u201f\u00ab\u00bb\"]"), "quote marks"),
    (re.compile(r"\s:\s|\s\|\s"), "marketing tail"),
]


def name_problems(name: str) -> list[str]:
    out = [label for pattern, label in JUNK_NAME_CHECKS if pattern.search(name)]
    letters = [c for c in name if c.isalpha()]
    if letters and not any(c.islower() for c in letters):
        words = re.findall(r"[A-Za-z]+", name)
        if any(len(w) >= 4 and w.upper() not in KEEP_UPPER for w in words):
            out.append("all capitals")
    if letters and not any(c.isupper() for c in letters):
        out.append("all lower case")
    return out


def quality_checks(places: list[dict], towns: list[dict]) -> None:
    by_fold: dict[str, list[dict]] = {}
    for t in towns:
        by_fold.setdefault(fold(t["name"]), []).append(t)
    reach = {"city": 45000}
    for p in places:
        pid, kind, name = p["id"], p["kind"], p["name"]
        for problem in name_problems(name):
            fail(f"name: {pid} {name!r}: {problem}")
        loc = p.get("locality")
        if loc and by_fold.get(fold(loc)):
            if all(haversine_m(p["lat"], p["lon"], t["lat"], t["lon"]) > reach.get(t["rank"], 30000) for t in by_fold[fold(loc)]):
                fail(f"locality: {pid} says {loc!r} but every place of that name is far away")
        if ("supermarket" in p) != (kind == "supermarket"):
            fail(f"{pid}: supermarket block present={'supermarket' in p} on a {kind}")
        camp = p.get("camp")
        if camp and not re.match(r"^Freedom camping(, | near |$)", name):  # generated names say the type
            import names as names_module
            if names_module.strip_type_words(name, camp["type"]) != name:
                fail(f"camp: {pid} {name!r} repeats its type in the name")
        if camp:
            venue = camp.get("venue")
            if venue and camp["type"] == "holidayPark":
                fail(f"camp: {pid} {name!r} is a {venue} typed as a holiday park")
            if camp["type"] == "holidayPark" and not CAMPGROUND_WORDS.search(name):
                for v, pattern in VENUE_NAMES:
                    if pattern.search(name) and (v != "club" or "club" in name.lower()):
                        fail(f"camp: {pid} {name!r} looks like a {v}, typed as a holiday park")
                        break
            cost = camp.get("costText") or ""
            if re.search(r"NZD|\$\d+\.00\b", cost):
                fail(f"camp: {pid} untidy cost {cost!r}")
            first = cost.split(",")[0]
            if re.search(r"per (hour|minute)", first) and nightly_from_text(p.get("note")):
                fail(f"camp: {pid} leads with an hourly charge {cost!r} although the note states a nightly price")
            if p.get("note") and SELF_CONTAINED_ONLY.search(p["note"]) and camp.get("selfContainedOnly") is None:
                fail(f"camp: {pid} note says self-contained only but selfContainedOnly is not set")
        if kind == "supermarket":
            sm = p.get("supermarket") or {}
            want = BRAND_TIER.get(p.get("brand") or "")
            if want and sm.get("tier") != want and not (want == "fullRange" and sm.get("tier") == "smallFormat"):
                fail(f"supermarket: {pid} {p.get('brand')} has tier {sm.get('tier')}, expected {want}")
            if sm.get("tier") == "smallFormat" and want == "fullRange" and not re.search(r"metro", name, re.I):
                fail(f"supermarket: {pid} {name!r} is a full-range chain marked small format without Metro in its name")
        if kind == "fuel" and re.search(r"truck ?stop|card ?fuel", name, re.I) and not p["fuel"].get("truckStop"):
            fail(f"fuel: {pid} {name!r} is a truck stop not marked truckStop")
        if kind in ("toilet", "shower") and re.search(r"not (available )?for (the )?public|only during (sports )?events", (p.get("note") or "") + name, re.I):
            fail(f"{kind}: {pid} is not public: {p.get('note') or name!r}")


HOT_POOL_NOT = re.compile(
    r"swimming pool|leisure cent|aquatic|holiday park|camp ?ground|camp ?site|scenic reserve|\bisland\b|crater|"
    r"thermal valley|craters of the moon|scalding|inferno|wonderland|geyser",
    re.I,
)
WORKING_BUILDING_NAME = re.compile(r"\b(police station|private hotel|courthouse)$", re.I)


def discover_quality_checks(places: list[dict]) -> None:
    import doc_walks

    nocat = 0
    for p in places:
        pid, name = p["id"], p["name"]
        for problem in name_problems(name):
            if problem in ("quote marks", "several names in one"):
                fail(f"discover name: {pid} {name!r}: {problem}")
        if p["kind"] == "hotPool" and HOT_POOL_NOT.search(name):
            fail(f"discover: {pid} {name!r} is not somewhere to bathe")
        if p["kind"] == "waterfall" and ((p["sight"].get("heightMeters") or 99) < 3 or re.search(r"fish ladder|\bweir\b|spillway", name, re.I)) and not p["sight"].get("wikipedia"):
            fail(f"discover: {pid} {name!r} is too small or man-made to list as a waterfall")
        if p["kind"] == "sight" and WORKING_BUILDING_NAME.search(name):
            fail(f"discover: {pid} {name!r} is a working building, not a sight")
        if p["kind"] == "sight" and not p["sight"].get("category"):
            nocat += 1
        walk = p["sight"].get("walk") or {}
        text = walk.get("durationText")
        if text and doc_walks.pick_alternative(text, name) != text:
            fail(f"discover: {pid} {name!r} keeps unlabelled alternative times {text!r}")
    if nocat > 250:
        fail(f"discover: {nocat} sights have no category (at most 250)")
    # Same name (with "&" read as "and") and kind within 150 m.
    idx = GridIndex(0.01)
    for p in places:
        key = fold(re.sub(r"\s*&\s*", " and ", p["name"]))
        for d, q in idx.near(p["lat"], p["lon"], 150):
            if q["kind"] == p["kind"] and fold(re.sub(r"\s*&\s*", " and ", q["name"])) == key:
                fail(f"discover: duplicate {q['id']} and {p['id']} ({p['name']})")
        idx.add(p["lat"], p["lon"], p)


def main() -> int:
    enums, structs = parse_models(MODELS.read_text(encoding="utf-8"))
    for needed in ("Place", "CampInfo", "FuelInfo", "GymInfo", "SightInfo", "WalkInfo", "SupermarketInfo", "Town", "PlacesFile", "TownsFile"):
        if needed not in structs:
            fail(f"Models.swift: could not read struct {needed}")
    places_raw = (RESOURCES_DIR / "places.json").read_text(encoding="utf-8")
    towns_raw = (RESOURCES_DIR / "towns.json").read_text(encoding="utf-8")
    for name, raw in (("places.json", places_raw), ("towns.json", towns_raw)):
        if "\n" in raw.strip():
            fail(f"{name}: not minified")
    places = check_places(json.loads(places_raw), enums, structs)
    spot_checks(places)
    check_towns(json.loads(towns_raw), enums, structs)
    quality_checks(places, json.loads(towns_raw)["towns"])
    discover_raw = (RESOURCES_DIR / "discover.json").read_text(encoding="utf-8")
    if "\n" in discover_raw.strip():
        fail("discover.json: not minified")
    sights = check_discover(discover_raw, enums, structs, {p["id"] for p in places})
    discover_quality_checks(sights)

    kinds = Counter(p["kind"] for p in places)
    print("places by kind: " + ", ".join(f"{k} {v}" for k, v in sorted(kinds.items())))
    print("discover by kind: " + ", ".join(f"{k} {v}" for k, v in sorted(Counter(p["kind"] for p in sights).items())))
    print(f"discover.json: {len(discover_raw.encode('utf-8')) / 1024:.0f} KB")
    print(f"enums read from Models.swift: {', '.join(sorted(enums))}")
    if errors:
        print(f"\nFAILED with {len(errors)} problem(s):")
        for e in errors[:60]:
            print(f"  - {e}")
        if len(errors) > 60:
            print(f"  ... and {len(errors) - 60} more")
        return 1
    print("OK: places.json, towns.json and discover.json pass all checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
