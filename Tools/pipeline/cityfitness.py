"""CityFitness clubs from cityfitness.co.nz: sitemap, then each /club/ page."""

from __future__ import annotations

import re

from common import BROWSER_UA, clean_text, fetch, in_nz, log

SITEMAP = "https://www.cityfitness.co.nz/sitemap.xml"
BASE = "https://www.cityfitness.co.nz"

DAY_KEYS = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
DAY_FROM_LABEL = {"mon": 0, "tue": 1, "wed": 2, "thu": 3, "fri": 4, "sat": 5, "sun": 6}

stats = {"pages": 0, "club_hours": 0, "staffed_hours": 0, "access24h": 0, "failed": []}


def _validate_club(body: str) -> None:
    if "google.maps.LatLng" not in body:
        raise ValueError("club page has no map coordinates")


def _club_urls() -> list[tuple[str, bool]]:
    xml = fetch(SITEMAP, user_agent=BROWSER_UA)
    urls = sorted(set(re.findall(r"<loc>\s*([^<]*/club/[^<]+?)\s*</loc>", xml)))
    out = []
    for url in urls:
        path = re.sub(r"^https?://[^/]+", "", url).rstrip("/")
        parts = path.split("/")  # ['', 'club', slug] or ['', 'club', 'simplicity', slug]
        if len(parts) == 3:
            out.append((path, False))
        elif len(parts) == 4 and parts[2] == "simplicity":
            out.append((path, True))
        else:
            # /club/women/... is a women-only club; not usable by Malin, skipped on purpose.
            log(f"  cityfitness: skipping {path}")
    return out


def _parse_time(s: str) -> str | None:
    m = re.match(r"^\s*(\d{1,2})(?::(\d{2}))?\s*([AaPp])\.?\s*[Mm]\.?\s*$", s)
    if not m:
        return None
    h, mi, ap = int(m.group(1)), int(m.group(2) or 0), m.group(3).lower()
    if h == 12:
        h = 0
    if ap == "p":
        h += 12
    return f"{h:02d}:{mi:02d}"


def _parse_cell(cell: str) -> str | None:
    """One day's text to an OSM time spec: '06:00-22:00', '00:00-24:00', 'off', or None."""
    c = cell.strip().lower()
    if not c:
        return None
    if "24 hour" in c or "24hr" in c or "24/7" in c:
        return "00:00-24:00"
    if "closed" in c or "unstaffed" in c:
        return "off"
    ranges = []
    for part in re.split(r"\s*(?:,|&|and)\s*", cell):
        m = re.match(r"^\s*(.+?)\s*(?:-|to)\s*(.+?)\s*$", part)
        if not m:
            return None
        a, b = _parse_time(m.group(1)), _parse_time(m.group(2))
        if not a or not b:
            return None
        if b == "00:00":
            b = "24:00"
        ranges.append(f"{a}-{b}")
    return ",".join(ranges) if ranges else None


def _week_from_block(block: str) -> list[str | None] | None:
    """Parse one 'times' block (two .child rows: day labels, then values) into Mo..Su."""
    children = re.findall(r'<div class="child">(.*?)</div>\s*(?=<div class="child">|</div>)', block, re.S)
    if len(children) < 2:
        return None
    labels = [clean_text(t) or "" for t in re.findall(r'<div class="text[^"]*">(.*?)</div>', children[0], re.S)]
    values = [clean_text(t) or "" for t in re.findall(r'<div class="text[^"]*">(.*?)</div>', children[1], re.S)]
    if not labels or len(labels) != len(values):
        return None
    # Find one label with a weekday name, then the rest are consecutive days.
    anchor = None
    for i, lab in enumerate(labels):
        key = lab[:3].lower()
        if key in DAY_FROM_LABEL:
            anchor = (i, DAY_FROM_LABEL[key])
            break
    if anchor is None:
        return None
    week: list[str | None] = [None] * 7
    for i, val in enumerate(values[:7]):
        day = (anchor[1] + (i - anchor[0])) % 7
        week[day] = _parse_cell(val)
    return week


def _to_osm(week: list[str | None]) -> str | None:
    if any(v is None for v in week):
        return None
    if all(v == "00:00-24:00" for v in week):
        return "24/7"
    groups: list[tuple[int, int, str]] = []
    for i, v in enumerate(week):
        if groups and groups[-1][2] == v and groups[-1][1] == i - 1:
            groups[-1] = (groups[-1][0], i, v)
        else:
            groups.append((i, i, v))
    parts = []
    for a, b, v in groups:
        days = DAY_KEYS[a] if a == b else (f"{DAY_KEYS[a]},{DAY_KEYS[b]}" if b == a + 1 else f"{DAY_KEYS[a]}-{DAY_KEYS[b]}")
        parts.append(f"{days} {v}")
    return "; ".join(parts)


def _div(page: str, cls: str) -> str | None:
    m = re.search(rf'<div class="{cls}">(.*?)</div>', page, re.S)
    return clean_text(m.group(1)) if m else None


def _title_case(name: str) -> str:
    small = {"of", "the", "and"}
    words = []
    for w in name.split():
        if w.upper() in ("CBD", "K") or w.lower() == "k-road":
            words.append("K Road" if w.lower() == "k-road" else w.upper())
        elif w.lower() in small and words:
            words.append(w.lower())
        else:
            words.append("-".join(p[:1].upper() + p[1:].lower() for p in w.split("-")))
    return " ".join(words)


def _parse_club(path: str, simplicity: bool) -> dict | None:
    page = fetch(BASE + path, user_agent=BROWSER_UA, delay=1.5, validate=_validate_club)
    stats["pages"] += 1
    slug = path.rsplit("/", 1)[-1]
    m = re.search(r"google\.maps\.LatLng\(\s*'(-?[\d.]+)'\s*,\s*'(-?[\d.]+)'\s*\)", page)
    if not m:
        stats["failed"].append(path)
        return None
    lat, lon = float(m.group(1)), float(m.group(2))
    if not in_nz(lat, lon):
        stats["failed"].append(path)
        return None

    title = None
    hm = re.search(r'<div class="address1">', page)
    if hm:
        spans = re.findall(r"<h3[^>]*>\s*<span>(.*?)</span>", page[max(0, hm.start() - 600):hm.start()], re.S)
        if spans:
            title = clean_text(spans[-1])
    if title:
        title = re.sub(r"^city\s*fitness\s*", "", title, flags=re.I)
        title = re.sub(r"^simplicity\s*(by\s*cityfitness)?\s*", "", title, flags=re.I).strip(" -")
    display = _title_case(title) if title else _title_case(slug.replace("-", " "))

    address = _div(page, "address1")
    city_post = _div(page, "city-post")
    locality = None
    if city_post:
        locality = re.sub(r"\s*\d{4}\s*$", "", city_post).strip(" ,") or None
    phone = None
    pm = re.search(r'<div class="phone">.*?href="tel:([^"]+)"', page, re.S)
    if pm:
        phone = clean_text(pm.group(1))

    club_week = staffed_week = None
    cm = re.search(r'<div id="club-times"(.*?)<div class="tabs-content"', page, re.S)
    if cm:
        club_week = _week_from_block(cm.group(1))
    sm = re.search(r'<div id="staffed-times"(.*?)<div class="tabs-content"', page, re.S)
    if sm:
        staffed_week = _week_from_block(sm.group(1))
    hours = _to_osm(club_week) if club_week else None
    staffed = _to_osm(staffed_week) if staffed_week else None
    if hours:
        stats["club_hours"] += 1
    if staffed:
        stats["staffed_hours"] += 1

    meta = page[:4000].lower()
    copy_24 = bool(re.search(r"24/7|24-hour|24 hour", meta))
    access24 = hours == "24/7" or (hours is None and copy_24)
    if access24:
        stats["access24h"] += 1
        if hours is None:
            hours = "24/7"

    pid = f"cityfitness:{'simplicity-' if simplicity else ''}{slug}"
    name = f"Simplicity {display}" if simplicity else f"CityFitness {display}"
    gym = {"chain": "cityFitness", "access24h": access24}
    if staffed and staffed != hours:
        gym["staffedHours"] = staffed
    if simplicity:
        gym["isSimplicity"] = True
    return {
        "id": pid,
        "kind": "gym",
        "name": name,
        "brand": "CityFitness",
        "lat": round(lat, 6),
        "lon": round(lon, 6),
        "address": address,
        "locality": locality,
        "phone": phone,
        "website": BASE + path,
        "hours": hours,
        "facilities": ["showers", "toilets"],
        "gym": gym,
        "source": "cityfitness",
    }


def load() -> list[dict]:
    places = []
    for path, simplicity in _club_urls():
        try:
            p = _parse_club(path, simplicity)
        except RuntimeError as exc:
            log(f"  cityfitness: {exc}")
            stats["failed"].append(path)
            continue
        if p:
            places.append(p)
    log(
        f"cityfitness: {len(places)} clubs; club hours {stats['club_hours']}, staffed hours "
        f"{stats['staffed_hours']}, 24h {stats['access24h']}, failed {stats['failed']}"
    )
    return places
