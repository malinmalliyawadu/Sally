"""Department of Conservation walks for discover.json.

Three DOC open data layers (all CC BY 4.0, Department of Conservation), joined on the DOC
website page id or by name:

- DOC Walking and Tramping Experiences: one point per walk on doc.govt.nz with its name,
  introduction, difficulty and completion time. The point is the centroid of the track.
- DOC Website Walking and Tramping Lines: the track lines behind each walk, keyed by the same
  page id. Gives the track length and the ends of the track, one of which is the trailhead.
- DOC Tracks (asset layer): track segments with dog rules and whether a track is one way,
  a return trip or a loop. Joined by name and proximity, because it has no page id.
"""

from __future__ import annotations

import math
import re
from collections import Counter

from common import GridIndex, clean_text, fetch_json, haversine_m, in_nz, log

ARCGIS = "https://services1.arcgis.com/3JjYDyG3oajxU6HO/arcgis/rest/services"
WALKS_URL = (
    f"{ARCGIS}/DOC_Walking_Experiences/FeatureServer/0/query?where=1%3D1&outFields=*"
    "&outSR=4326&f=json&resultRecordCount=2000"
)
LINES_URL = (
    f"{ARCGIS}/DOC_WebsiteWalkingandTrampingLns_DTO/FeatureServer/0/query?where=1%3D1"
    "&outFields=EPISERVERGUID&outSR=4326&geometryPrecision=5&maxAllowableOffset=0.0003&f=json"
    "&resultRecordCount=2000"
)
TRACKS_URL = (
    f"{ARCGIS}/DOC_Tracks_Open_Data/FeatureServer/0/query?where=1%3D1"
    "&outFields=TechObjectName,CharName2,CharValue2,CharName3,CharValue3,CharName4,CharValue4,"
    "CharName5,CharValue5,CharName6,CharValue6,CharName7,CharValue7,CharName8,CharValue8,"
    "CharName9,CharValue9,CharName14,CharValue14,CharName15,CharValue15"
    "&outSR=4326&geometryPrecision=4&maxAllowableOffset=0.002&f=json&orderByFields=OBJECTID"
    "&resultRecordCount=2000&resultOffset={offset}"
)

# The Great Walks, as DOC names the whole track in the walking layer. Sections of a Great Walk
# ("Routeburn Track: Key Summit Track") are day walks in their own right and are not Great Walks.
# Milford and Heaphy are not in DOC's walking layer; they come from OSM (see discover.py).
GREAT_WALKS = {
    "Lake Waikaremoana Track",
    "Tongariro Northern Circuit",
    "Abel Tasman Coast Track",
    "Heaphy Track",
    "Paparoa Track",
    "Routeburn Track",
    "Milford Track",
    "Kepler Track",
    "Rakiura Track",
    "Hump Ridge Track",
    "Tuatapere Hump Ridge Track",
}

GRADES = ["easiest", "easy", "intermediate", "advanced", "expert"]
SHORT_WALK_MAX_MINUTES = 180  # DOC's "short walk" is a few hours at most
stats: Counter = Counter()


# ---------------------------------------------------------------------------
# Completion time
# ---------------------------------------------------------------------------

_UNIT_MIN = {"min": 1, "hr": 60}


def normalise_duration(text: str | None) -> str | None:
    """Tidy DOC's free-text completion time: units, dashes, truncation at 50 characters."""
    s = clean_text(text)
    if not s:
        return None
    s = s.replace("–", "-")
    s = re.sub(r"\b(hours?|hrs?)\b", "hr", s, flags=re.I)
    s = re.sub(r"\b(minutes?|mins?)\b", "min", s, flags=re.I)
    s = re.sub(r"(\d)\s*mi?\b(?!\w)", r"\1 min", s)  # "30 m" is minutes in this layer
    s = re.sub(r"(\d)(hr|min)\b", r"\1 \2", s)
    s = re.sub(r"\s*-\s*", "-", s)
    s = re.sub(r"(\d)-(\d)", r"\1-\2", s)
    s = re.sub(r"\(\s*(one way|return)\s*\)", r"\1", s, flags=re.I)
    s = re.sub(r"\bone-way\b", "one way", s, flags=re.I)
    s = re.sub(r"\s+", " ", s).strip(" ,;")
    if len(clean_text(text) or "") >= 49:
        # The source cuts the field at 50 characters: keep only whole alternatives.
        pieces = re.split(r"\s*(?:\||,)\s*", s)
        s = pieces[0] if len(pieces) > 1 else s
        s = re.sub(r"\s+\S*$", "", s) if len(pieces) == 1 else s
    s = re.sub(r"\s*\|\s*", " | ", s)
    return s or None


LABELLED_PART = re.compile(
    r":|\b(up|down|uphill|downhill|to|from|via|loop|beach|summit|hut|lookout|return trip|each way|nov|dec|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|summer|winter)\b",
    re.I,
)
GROUP_NAME = re.compile(r"\b(tracks|walks|walking tracks|trails)\b", re.I)


def pick_alternative(text: str | None, name: str | None) -> str | None:
    """DOC sometimes lists bare alternatives for one walk: "10 min | 2 hr" for the Huka Falls
    to Aratiatia Rapids Track, where the 10 minutes is a side trip. For a single walk whose
    alternatives carry no labels, the walk's own time is the longest one. Labelled
    alternatives ("Nov-Apr: 7-8 hr | May-Oct: 9 hr", "Up 5-6 hr | down 3-4 hr") and groups of
    tracks ("Lake Heron tracks") keep the whole range."""
    if not text or " | " not in text or (name and GROUP_NAME.search(name)):
        return text
    parts = text.split(" | ")
    if any(LABELLED_PART.search(re.sub(r"\b(one way|return)\b", "", p, flags=re.I)) for p in parts):
        return text
    timed = [(parse_duration(p), p) for p in parts]
    timed = [(d.get("maxDays", 0) * 1440 + d.get("maxMinutes", 0), p) for d, p in timed if d]
    if len(timed) < 2:
        return text
    stats["walk_duration_alternative_picked"] += 1
    return max(timed)[1]


_TOKEN_RE = re.compile(r"(\d+(?:\.\d+)?)|\b(days?|nights?|hr|min)\b|([-|,/+]|\bor\b|\band\b|\bto\b)")


def parse_duration(text: str | None) -> dict:
    """{"minMinutes", "maxMinutes"} or {"minDays", "maxDays"}, plus "route" when stated.

    Every number takes the next unit after it ("2-3 hr" is 120 to 180 minutes), and a
    minutes figure straight after an hours figure adds to it ("1 hr 30 min" is 90).
    """
    out: dict = {}
    if not text:
        return out
    low = text.lower()
    if re.search(r"\bone way\b", low):
        out["route"] = "oneWay"
    elif re.search(r"\breturn\b|\bround trip\b|\beach way\b", low):
        out["route"] = "return"
    elif re.search(r"\bloop\b|\bcircuit\b", low):
        out["route"] = "loop"
    minutes: list[float] = []
    days: list[float] = []
    pending: list[float] = []
    last_hours = False  # the previous figure was hours, with no separator since
    for m in _TOKEN_RE.finditer(low):
        number, unit, sep = m.groups()
        if number:
            pending.append(float(number))
        elif unit:
            unit = unit.rstrip("s")
            if unit == "night":
                days += [n + 1 for n in pending]  # "3 days/2 nights"
                last_hours = False
            elif unit == "day":
                days += pending
                last_hours = False
            elif unit == "hr":
                minutes += [n * 60 for n in pending]
                last_hours = bool(pending)
            elif unit == "min":
                if last_hours and len(pending) == 1 and minutes:
                    minutes[-1] += pending[0]
                else:
                    minutes += pending
                last_hours = False
            pending = []
        elif sep:
            last_hours = False
    minutes = [m for m in minutes if 0 < m <= 20 * 60]  # a longer "hours" figure is a typo
    if days:
        out["minDays"], out["maxDays"] = int(min(days)), int(math.ceil(max(days)))
    elif minutes:
        out["minMinutes"], out["maxMinutes"] = int(round(min(minutes))), int(round(max(minutes)))
    return out


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

def _guid(text: str | None) -> str | None:
    m = re.search(r"([0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12})", text or "")
    return m.group(1).replace("-", "").lower() if m else None


def _grades(text: str | None) -> list[str]:
    found = {g.strip().lower() for g in (text or "").split(",")}
    return [g for g in GRADES if g in found]


def _lines() -> dict[str, dict]:
    """page id -> {"length": metres, "ends": [(lat, lon), ...], "points": [...]}"""
    data = fetch_json(LINES_URL)
    out: dict[str, dict] = {}
    for f in data.get("features", []):
        g = _guid(f["attributes"].get("EPISERVERGUID"))
        paths = (f.get("geometry") or {}).get("paths") or []
        if not g or not paths:
            continue
        entry = out.setdefault(g, {"length": 0.0, "ends": [], "points": []})
        for path in paths:
            pts = [(p[1], p[0]) for p in path]
            entry["length"] += sum(haversine_m(*a, *b) for a, b in zip(pts, pts[1:]))
            entry["ends"] += [pts[0], pts[-1]]
            entry["points"] += pts[:: max(1, len(pts) // 20)] + [pts[-1]]
    return out


def _segments() -> list[dict]:
    """DOC track asset segments: name, a representative point, dogs and track type."""
    out = []
    for offset in (0, 2000, 4000):
        data = fetch_json(TRACKS_URL.format(offset=offset))
        feats = data.get("features", [])
        for f in feats:
            a = f.get("attributes", {})
            chars = {}
            for i in range(1, 16):
                if a.get(f"CharName{i}"):
                    chars[a[f"CharName{i}"]] = clean_text(a.get(f"CharValue{i}"))
            paths = (f.get("geometry") or {}).get("paths") or []
            pts = [(p[1], p[0]) for path in paths for p in path]
            name = clean_text(a.get("TechObjectName"))
            if not pts or not name or (chars.get("USER_STATUS") or "OPEN") != "OPEN":
                continue
            out.append({"name": name, "pts": pts[:: max(1, len(pts) // 8)], "chars": chars})
        if not data.get("exceededTransferLimit") and len(feats) < 2000:
            break
    return out


def _fold(text: str) -> str:
    import unicodedata

    s = unicodedata.normalize("NFKD", text.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = re.sub(r"\b(track|walk|walkway|loop|circuit|route|the|to|and|nature|scenic|reserve)\b", " ", s)
    return re.sub(r"[^a-z0-9]+", "", s)


DOGS = {
    "No Dogs": "no",
    "Dogs on a leash only": "onLeash",
    "Dogs allowed - under control": "underControl",
    "Dogs with DOC permit -hunting": "permitOnly",
}
ROUTE = {"One way": "oneWay", "Return via same track": "return", "Loop": "loop"}


def _segment_facts(walk_name: str, lat: float, lon: float, seg_index: GridIndex) -> dict:
    """Dog rules and route type from DOC track segments with the walk's name nearby."""
    key = _fold(walk_name)
    if len(key) < 4:
        return {}
    dogs: Counter = Counter()
    routes: Counter = Counter()
    seen: set[int] = set()
    for _, seg in seg_index.near(lat, lon, 6000):
        if id(seg) in seen:
            continue
        seen.add(id(seg))
        sk = _fold(seg["name"])
        if not sk or not (sk == key or (len(sk) >= 6 and (sk in key or key in sk))):
            continue
        for v in (seg["chars"].get("WEB_DOGS_ALLOWED") or "").split(","):
            if v.strip() in DOGS:
                dogs[DOGS[v.strip()]] += 1
        r = ROUTE.get(seg["chars"].get("WEB_TRACK_TYPE") or "")
        if r:
            routes[r] += 1
    out = {}
    if dogs:
        # The strictest rule that any matched segment states wins: a walk is only as dog
        # friendly as its least dog friendly section.
        for rule in ("no", "permitOnly", "onLeash", "underControl"):
            if dogs[rule]:
                out["dogs"] = rule
                break
    if len(routes) == 1:
        out["route"] = next(iter(routes))
    return out


def walks(anchor_points: list[tuple[float, float]]) -> list[dict]:
    """DOC walks as raw discover places.

    `anchor_points` are places a trailhead is usually next to (toilets, camps, car parks,
    towns): the end of a long track that is closest to one of them is taken as the trailhead.
    """
    data = fetch_json(WALKS_URL)
    feats = data.get("features", [])
    lines = _lines()
    segments = _segments()
    seg_index = GridIndex(0.05)
    for seg in segments:
        for p in seg["pts"][:: max(1, len(seg["pts"]) // 3)]:
            seg_index.add(p[0], p[1], seg)
    anchors = GridIndex(0.05)
    for lat, lon in anchor_points:
        anchors.add(lat, lon, (lat, lon))

    out = []
    for f in feats:
        a = f.get("attributes", {})
        g = f.get("geometry") or {}
        name = clean_text(a.get("name"))
        guid = _guid(a.get("walkingAndTrampingWebPage"))
        if not name or not guid or "x" not in g:
            stats["walk_dropped_incomplete"] += 1
            continue
        lat, lon = g["y"], g["x"]
        line = lines.get(guid)
        length = line["length"] if line else None
        # Trailhead: for a track longer than 2 km, the end of the line nearest an anchor
        # (a toilet, camp or town). Shorter walks keep DOC's point, which is close enough.
        if line and length and length > 2000:
            best = None
            for end in line["ends"]:
                d, _ = anchors.nearest(end[0], end[1], 5000)
                score = d if d is not None else 5000 + haversine_m(lat, lon, *end) / 1000
                if best is None or score < best[0]:
                    best = (score, end)
            if best:
                lat, lon = best[1]
                stats["walk_trailhead_from_line"] += 1
        if not in_nz(lat, lon):
            stats["walk_dropped_bounds"] += 1
            continue
        duration_text = pick_alternative(normalise_duration(a.get("completionTime")), name)
        parsed = parse_duration(duration_text)
        grades = _grades(a.get("difficulty"))
        facts = _segment_facts(name, g["y"], g["x"], seg_index)

        walk: dict = {}
        if duration_text:
            walk["durationText"] = duration_text
        for k in ("minMinutes", "maxMinutes", "minDays", "maxDays"):
            if k in parsed:
                walk[k] = parsed[k]
        if length:
            walk["distanceMeters"] = int(round(length / 100.0) * 100) if length >= 1000 else int(round(length / 10.0) * 10)
        if grades:
            walk["difficulty"] = grades[0]
            if grades[-1] != grades[0]:
                walk["maxDifficulty"] = grades[-1]
        if name in GREAT_WALKS:
            walk["type"] = "greatWalk"
        elif "minDays" in walk or re.search(r"\bnights?\b", (duration_text or "").lower()):
            walk["type"] = "multiDay"
        elif "maxMinutes" in walk:
            walk["type"] = "shortWalk" if walk["maxMinutes"] <= SHORT_WALK_MAX_MINUTES else "dayWalk"
        route = parsed.get("route") or facts.get("route")
        if route:
            walk["route"] = route
        if facts.get("dogs"):
            walk["dogs"] = facts["dogs"]

        thumb = a.get("introductionThumbnail") or ""
        out.append(
            {
                "id": f"doc:{guid}",
                "kind": "walk",
                "name": name,
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "website": f"https://www.doc.govt.nz/link/{guid}.aspx",
                "source": "doc",
                "sight": {"summary": _summary(a.get("introduction")), "walk": walk},
                "_photo": bool(thumb) and "no-photo" not in thumb,
                "_line": line["points"] if line else [(g["y"], g["x"])],
            }
        )
        stats["walk_kept"] += 1
    log(f"doc walks: {len(out)} kept of {len(feats)}; {dict(stats)}")
    return out


def _summary(text: str | None) -> str | None:
    s = clean_text(text)
    if not s:
        return None
    s = re.sub(r"\s*\.\.\.$", ".", s)
    if not re.search(r"[.!?]$", s):
        s += "."
    if len(s) > 200:
        cut = s[:200].rsplit(" ", 1)[0].rstrip(",;:")
        s = cut + "..."
    return s
