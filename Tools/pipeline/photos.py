"""Openly licensed photos for the places worth seeing, from Wikimedia Commons.

For each place in discover.json with a notability of at least MIN_NOTABILITY, best first, it
gathers candidates from four sources:
1. the image(s) Wikidata holds for the place (P18), chosen by editors;
2. Commons files whose structured data says they depict the place (P180);
3. files in the place's own Commons category (P373 or its Commons sitelink);
4. files taken within 2.5 km whose title or categories carry the place's own name.

Every candidate must be a colour photograph (a JPEG, not a scan of an old print, a map or a
sign) at least 1000 px on its short side, no wider than 1.9 to 1, with a named photographer
and a CC0, public domain, CC BY or CC BY-SA licence. Of those it keeps the best: Commons'
own assessments (featured, quality and valued images) first, then a source the place's
editors chose, then resolution, a landscape shape that crops well both to the detail
screen's tall header and to a list's wide band, and a recent camera. A photo already used for
another place loses points, so neighbours (a fall and the walk to it) differ when they can.

photo_picks.json overrides choices by hand after looking at the contact sheet: "picks" names a
better file for a place, or none at all, and "rejects" lists files never to use, so their places
take their next best. Close-ups of a species (a gull on the beach, a weevil on the track) are
left out by rule.

Photos are saved as HEIC, at most PHOTO_SIDE on their long side, in App/Resources/Photos/,
most notable first until APP_BUDGET bytes, and listed in App/Resources/photos.json with
photographer, licence and source page, which Settings and the photo itself show. Responses and
originals are cached under .cache/photos/.

    python3 Tools/pipeline/photos.py            # find, download, resize, write
"""

from __future__ import annotations

import hashlib
import html
import json
import re
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from common import CACHE_DIR, PIPELINE_DIR, RESOURCES_DIR, log

# Wikimedia allows a client 10 requests a minute unless its user agent says who to contact,
# then 200 (mediawiki.org/wiki/Wikimedia_APIs/Rate_limits).
PHOTOS_UA = f"SallyDataPipeline/1.1 (https://github.com/malinmalliyawadu/Sally) python-urllib/{sys.version_info[0]}.{sys.version_info[1]}"
COMMONS = "https://commons.wikimedia.org/w/api.php"
SPARQL = "https://query.wikidata.org/sparql"
CACHE = CACHE_DIR / "photos"
PICKS = PIPELINE_DIR / "photo_picks.json"
# Files never to use, from photo_picks.json's "rejects": the place takes its next best.
REJECTS: set[str] = set()

MIN_NOTABILITY = 40
# Bytes of HEIC in the app, filled most notable place first.
APP_BUDGET = 150_000_000
# Long side of a saved photo. The detail header is about 1320 by 1580 px on the largest
# iPhone, so a 3:2 photo at 1920 by 1280 is shown at close to its own size.
PHOTO_SIDE = 1920
HEIC_QUALITY = "40"
MIN_SHORT_SIDE = 1000
MAX_ASPECT = 1.9
NEARBY_RADIUS = 2500
# Seconds between requests, one at a time: about 120 a minute, inside Wikimedia's 200.
PACE = 0.5

LICENCE = re.compile(r"^(cc0|cc[- ]by(-sa)?[- ]\d|public domain|pd\b)", re.I)
NOT_A_PHOTO = re.compile(
    r"\b(maps?|logos?|locator|diagrams?|plans?|signs?|signage|plaques?|stamps?|coats? of arms|paintings?|"
    r"drawings?|engravings?|illustrations?|satellite|\w*landsat\w*|screenshots?|aerial photographs? by whites|"
    r"svg|charts?|posters?|brochures?|documents?|text)\b",
    re.I,
)
# Scans of old prints and archive pictures: lovely history, wrong for a poster of today.
HISTORICAL = re.compile(
    r"black and white|monochrome|historical (images|photographs)|\b1[89]\d0s\b|\b(circa|c\.) ?1[89]\d\d\b|"
    r"burton brothers|alexander turnbull|te papa collections|auckland libraries|archives new zealand|"
    r"hocken|whites aviation|postcards|negatives|glass plate|lantern slides|sepia|old photographs",
    re.I,
)
INDOORS = re.compile(r"\b(interiors?|exhibits?|exhibitions?|displays?|collections? of)\b", re.I)
ASSESSED = (
    (re.compile(r"^featured pictures\b", re.I), 40),
    (re.compile(r"^quality images\b", re.I), 25),
    (re.compile(r"^valued images?\b", re.I), 15),
)
SOURCE_POINTS = {"wikidata": 20, "depicts": 12, "category": 10, "nearby": 0}
GENERIC = {
    "the", "and", "of", "to", "walk", "track", "lake", "beach", "bay", "falls", "waterfall", "lookout",
    "viewpoint", "point", "mount", "mt", "river", "pools", "pool", "hot", "museum", "reserve", "scenic",
    "loop", "circuit", "island", "valley", "head", "north", "south", "east", "west", "historic", "memorial",
    "great", "short", "road", "park", "national", "nz", "new", "zealand", "cave", "caves", "rock", "rocks",
    "walkway", "trail", "route", "jpg", "jpeg", "img", "dsc", "dscn", "photo", "panoramio", "flickr",
}
EXTMETA = "Artist|LicenseShortName|LicenseUrl|DateTimeOriginal"
_last = [0.0]


def clean_author(markup: str) -> str:
    """The photographer's name from Commons' author field, without the boilerplate round it."""
    text = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", markup))).strip()
    if m := re.match(r"No machine-readable author provided\. (.+?)(?:~commonswiki)? assumed\b", text):
        return m[1]
    if m := re.match(r"The original uploader was (.+?) ?\.?$", text):
        return m[1]
    text = re.sub(r"\s*\( ?Original text:.*$", "", text)
    text = re.sub(r"\. Released into public domain.*$", "", text)
    text = re.sub(r"^Photographer: ", "", text)
    text = re.sub(r" \((?:English user page|deutsche Benutzerseite)\).*$", "", text)
    return re.sub(r"\bUser:", "", text).strip()


def api(base: str, params: dict, post: bool = False) -> dict:
    """One polite request: at most one every PACE seconds, backing off as long as told to."""
    body = urllib.parse.urlencode({"format": "json", **({} if post else {"formatversion": "2"}), **params})
    url, data = (base, body.encode()) if post else (f"{base}?{body}", None)
    wait = 30.0
    for _ in range(8):
        pause = PACE - (time.time() - _last[0])
        if pause > 0:
            time.sleep(pause)
        _last[0] = time.time()
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": PHOTOS_UA, "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=90) as resp:
                return json.loads(resp.read())
        except urllib.error.HTTPError as exc:
            told = exc.headers.get("Retry-After", "")
            pause = float(told) if told.isdigit() else wait
            log(f"  photos: {exc.code} from {urllib.parse.urlsplit(url).netloc}, waiting {pause:.0f}s")
            time.sleep(pause)
        except (urllib.error.URLError, TimeoutError, ConnectionError, ValueError) as exc:
            log(f"  photos: {exc!s:.80}, waiting {wait:.0f}s")
            time.sleep(wait)
        wait = min(wait * 2, 300)
    raise RuntimeError(f"photos request failed: {url[:120]}")


def cached(name: str, build):
    path = CACHE / f"{name}.json"
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    data = build()
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return data


def cache_key(text: str) -> str:
    return re.sub(r"\W", "_", text)[:60] + "-" + hashlib.sha1(text.encode()).hexdigest()[:8]


def chunks(items: list, size: int):
    for i in range(0, len(items), size):
        yield items[i : i + size]


def plain(text: str) -> str:
    text = unicodedata.normalize("NFD", text.lower())
    return "".join(c for c in text if not unicodedata.combining(c))


def tokens(name: str) -> set[str]:
    return {w for w in re.findall(r"[a-z]{3,}", plain(name)) if w not in GENERIC}


# ---------------------------------------------------------------------------
# Candidates
# ---------------------------------------------------------------------------


def wikidata_facts(qids: list[str]) -> dict[str, dict]:
    """Each item's images (P18) and Commons category (P373, else its Commons sitelink)."""
    out: dict[str, dict] = {}
    for group in chunks(qids, 300):
        values = " ".join(f"wd:{q}" for q in group)
        query = f"""SELECT ?item ?image ?cat ?link WHERE {{
          VALUES ?item {{ {values} }}
          OPTIONAL {{ ?item wdt:P18 ?image }}
          OPTIONAL {{ ?item wdt:P373 ?cat }}
          OPTIONAL {{ ?link schema:about ?item; schema:isPartOf <https://commons.wikimedia.org/> }}
        }}"""
        rows = api(SPARQL, {"query": query}, post=True)["results"]["bindings"]
        for row in rows:
            facts = out.setdefault(row["item"]["value"].rsplit("/", 1)[-1], {"images": [], "category": None})
            if "image" in row:
                title = urllib.parse.unquote(row["image"]["value"].rsplit("/", 1)[-1]).replace("_", " ")
                if title not in facts["images"]:
                    facts["images"].append(title)
            if "cat" in row and not facts["category"]:
                facts["category"] = row["cat"]["value"]
            if "link" in row and not facts["category"]:
                title = urllib.parse.unquote(row["link"]["value"].rsplit("/", 1)[-1]).replace("_", " ")
                if title.startswith("Category:"):
                    facts["category"] = title.removeprefix("Category:")
    for facts in out.values():
        facts["images"].sort()
    return out


def file_record(page: dict) -> dict | None:
    """What a candidate needs from one Commons file page in the cheap first pass: its size,
    type and every category (topics, places and Commons' own assessments)."""
    info = (page.get("imageinfo") or [None])[0]
    if not info:
        return None
    coords = page.get("coordinates") or [{}]
    return {
        "title": page["title"].removeprefix("File:"),
        "width": info["width"], "height": info["height"], "mime": info["mime"],
        "categories": sorted(c["title"].removeprefix("Category:") for c in page.get("categories", [])),
        "dist": coords[0].get("dist"),
    }


def query_files(params: dict) -> list[dict]:
    """File records from one Commons query, following the categories' continuation but not the
    generator's, so one request's worth of files comes back whole."""
    base = {"action": "query", "prop": "imageinfo|categories", "iiprop": "size|mime", "cllimit": "max", **params}
    pages: dict[str, dict] = {}
    cont: dict = {}
    for _ in range(20):
        data = api(COMMONS, {**base, **cont})
        for page in data.get("query", {}).get("pages", []):
            merged = pages.setdefault(page["title"], {"categories": []})
            for key, value in page.items():
                if key == "categories":
                    merged["categories"] += value
                elif key not in merged or not merged[key]:
                    merged[key] = value
        cont = {k: v for k, v in data.get("continue", {}).items() if not k.startswith(("gsr", "ggs", "gcm"))}
        if set(cont) <= {"continue"}:
            break
    records = [file_record(p) for p in pages.values()]
    return sorted((r for r in records if r), key=lambda r: r["title"])


def search_files(query: str, limit: int) -> list[dict]:
    return query_files({"generator": "search", "gsrsearch": query, "gsrnamespace": "6", "gsrlimit": str(limit)})


def titled_files(titles: list[str]) -> list[dict]:
    out = []
    for group in chunks(titles, 50):
        out += query_files({"titles": "|".join("File:" + t for t in group)})
    return out


def nearby_files(lat: float, lon: float) -> list[dict]:
    return query_files({
        "generator": "geosearch", "ggscoord": f"{lat}|{lon}", "ggsradius": str(NEARBY_RADIUS),
        "ggslimit": "100", "ggsnamespace": "6", "prop": "imageinfo|categories|coordinates",
        "codistancefrompoint": f"{lat}|{lon}",
    })


class Details:
    """Licence, photographer, date and download link for each file, fetched only for the few
    candidates in the running, fifty at a time, and kept across runs."""

    def __init__(self) -> None:
        self.path = CACHE / "details.json"
        self.known: dict[str, dict | None] = json.loads(self.path.read_text()) if self.path.exists() else {}

    def fetch(self, titles: set[str]) -> None:
        missing = sorted(t for t in titles if t not in self.known)
        for n, group in enumerate(chunks(missing, 50), 1):
            found: dict[str, dict] = {}
            cont: dict = {}
            for _ in range(50):
                data = api(COMMONS, {
                    "action": "query", "titles": "|".join("File:" + t for t in group), "prop": "imageinfo",
                    "iiprop": "url|extmetadata", "iiurlwidth": str(PHOTO_SIDE), "iiextmetadatafilter": EXTMETA, **cont,
                })
                renamed = {r["to"]: r["from"] for r in data.get("query", {}).get("normalized", [])}
                for page in data.get("query", {}).get("pages", []):
                    info = (page.get("imageinfo") or [None])[0]
                    if not info or "extmetadata" not in info:
                        continue
                    meta = {k: v["value"] for k, v in info["extmetadata"].items()}
                    found[renamed.get(page["title"], page["title"]).removeprefix("File:")] = {
                        "thumb": info.get("thumburl"), "page": info["descriptionurl"],
                        "licence": str(meta.get("LicenseShortName", "")), "licenceURL": str(meta.get("LicenseUrl", "")),
                        "author": clean_author(str(meta.get("Artist", ""))), "date": str(meta.get("DateTimeOriginal", ""))[:60],
                    }
                cont = {k: v for k, v in data.get("continue", {}).items()}
                if set(cont) <= {"continue"}:
                    break
            for title in group:
                self.known[title] = found.get(title)
            if n % 10 == 0 or n * 50 >= len(missing):
                self.path.write_text(json.dumps(self.known, ensure_ascii=False), encoding="utf-8")
                log(f"  photos: details for {min(n * 50, len(missing))}/{len(missing)} files")

    def get(self, title: str) -> dict | None:
        return self.known.get(title)


def candidates(place: dict, facts: dict | None, p18: dict[str, dict]) -> list[tuple[str, dict]]:
    """(source, file) pairs for one place, from every source that knows it."""
    out: list[tuple[str, dict]] = []
    qid = place["sight"].get("wikidata")
    if facts:
        out += [("wikidata", p18[t]) for t in facts["images"] if t in p18]
        out += [("depicts", f) for f in cached(
            "depicts/" + qid, lambda: search_files(f"haswbstatement:P180={qid} filemime:image/jpeg", 40))]
        if cat := facts["category"]:
            query = f'incategory:"{cat.replace(" ", "_")}" filemime:image/jpeg filew:>999'
            out += [("category", f) for f in cached("category/" + cache_key(cat), lambda: search_files(query, 60))]
    want = tokens(place["name"])
    if want:
        files = cached("nearby/" + cache_key(place["id"]), lambda: nearby_files(place["lat"], place["lon"]))
        out += [("nearby", f) for f in files if names_place(want, place["name"], f)]
    return out


def names_place(want: set[str], name: str, file: dict) -> bool:
    """A nearby file belongs to the place when its title or categories carry the place's name:
    every distinctive word of a short name, two thirds of a long one, or the name in full as a
    category."""
    name_plain = plain(name)
    if any(plain(c) == name_plain for c in file["categories"]):
        return True
    have = tokens(file["title"]) | {t for c in file["categories"] for t in tokens(c)}
    hit = len(want & have)
    return hit == len(want) if len(want) <= 2 else hit * 3 >= len(want) * 2


# ---------------------------------------------------------------------------
# Choosing
# ---------------------------------------------------------------------------


def year(date: str) -> int | None:
    m = re.search(r"\b(18|19|20)\d\d\b", date)
    return int(m[0]) if m else None


# A Commons species category: a genus, then a Latin epithet or two ("Nestor notabilis",
# "Chroicocephalus novaehollandiae scopulinus"). The ending keeps out English ones such as
# "Hot springs".
TAXON = re.compile(r"([A-Z][a-z]+ [a-z]{3,}(?:us|is|ae|um|ii|i|a|or|ex|ax|ix|on))(?: [a-z]{3,})?")


def names_a_species(file: dict) -> bool:
    """A close-up of a bird, a fish or a fungus that happened to be taken there: the file sits
    in a species category and its title names the species."""
    return any((m := TAXON.fullmatch(c)) and m[1] in file["title"] for c in file["categories"])


def looks_right(file: dict) -> bool:
    """The cheap test, from size, type, title and categories: a colour photograph that crops well."""
    w, h = file["width"], file["height"]
    return bool(
        file["mime"] == "image/jpeg" and min(w, h) >= MIN_SHORT_SIDE and max(w, h) / min(w, h) <= MAX_ASPECT
        and not NOT_A_PHOTO.search(file["title"].rsplit(".", 1)[0])
        and not any(NOT_A_PHOTO.fullmatch(re.split(r" (?:of|in|at|on) ", c)[0]) for c in file["categories"])
        and not HISTORICAL.search(file["title"]) and not any(HISTORICAL.search(c) for c in file["categories"])
        and not names_a_species(file) and file["title"] not in REJECTS
    )


def licensed(details: dict | None) -> bool:
    """The second test, once the file's details are in: an open licence, a named photographer,
    a link to download and no earlier than 1990."""
    taken = year(details["date"]) if details else None
    return bool(
        details and details["thumb"] and details["author"] and LICENCE.match(details["licence"])
        and not (taken and taken < 1990)
    )


def score(place: dict, source: str, file: dict, details: dict | None, used: set[str]) -> float:
    w, h = file["width"], file["height"]
    points = SOURCE_POINTS[source]
    for pattern, bonus in ASSESSED:
        if any(pattern.search(c) for c in file["categories"]):
            points += bonus
            break
    points += min(8.0, w * h / 1e6)
    aspect = w / h
    points += 8 if 1.25 <= aspect <= 1.65 else 4 if aspect >= 1.0 else 0
    if details and (taken := year(details["date"])) and taken >= 2012:
        points += 3
    if place["sight"].get("category") not in {"Museum", "Gallery", "Cave", "Glowworms", "Aquarium"}:
        if any(INDOORS.search(c) for c in file["categories"]) or INDOORS.search(file["title"]):
            points -= 10
    points += 2 * len(tokens(place["name"]) & tokens(file["title"]))
    if file["title"] in used:
        points -= 12
    return points


def choose(places: list[dict], facts: dict[str, dict], p18: dict[str, dict], picks: dict) -> dict[str, dict]:
    """The best usable file for each place, most notable first, keyed by place id. Each file
    record comes back with its details merged in."""
    details = Details()
    shortlist: dict[str, list[tuple[str, dict]]] = {}
    for i, place in enumerate(places, 1):
        pick = picks.get(place["id"])
        if pick is not None and not pick.get("file"):
            continue
        options: dict[str, tuple[str, dict]] = {}
        for source, file in candidates(place, facts.get(place["sight"].get("wikidata") or ""), p18):
            if file["title"] not in options or SOURCE_POINTS[source] > SOURCE_POINTS[options[file["title"]][0]]:
                options[file["title"]] = (source, file)
        if pick is not None:
            title = pick["file"]
            if title not in options:
                found = cached("titled/" + cache_key(title), lambda: titled_files([title]))
                if not found:
                    raise SystemExit(f"photo_picks.json: no file {title!r} on Commons")
                options[title] = ("wikidata", found[0])
            shortlist[place["id"]] = [options[title]]
        else:
            ranked = sorted(
                (o for o in options.values() if looks_right(o[1])),
                key=lambda o: (-score(place, o[0], o[1], None, set()), o[1]["title"]),
            )
            shortlist[place["id"]] = ranked[:6]
        if i % 100 == 0:
            log(f"  photos: {i}/{len(places)} places searched")
    details.fetch({f["title"] for options in shortlist.values() for _, f in options})

    chosen: dict[str, dict] = {}
    used: set[str] = set()
    for place in places:
        ranked = sorted(
            ((score(place, s, f, details.get(f["title"]), used), f["title"], f)
             for s, f in shortlist.get(place["id"], []) if licensed(details.get(f["title"]))),
            key=lambda x: (-x[0], x[1]),
        )
        if place["id"] in picks and picks[place["id"]].get("file") and not ranked:
            raise SystemExit(f"photo_picks.json: {picks[place['id']]['file']!r} has no open licence or named photographer")
        if ranked:
            file = ranked[0][2]
            chosen[place["id"]] = {**file, **(details.get(file["title"]) or {})}
            used.add(file["title"])
    return chosen


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------


def download(url: str, path: Path) -> None:
    """One picture, paced like the API and cached."""
    wait = 30.0
    for _ in range(8):
        pause = PACE - (time.time() - _last[0])
        if pause > 0:
            time.sleep(pause)
        _last[0] = time.time()
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": PHOTOS_UA}), timeout=120) as resp:
                body = resp.read()
            if not body.startswith(b"\xff\xd8"):
                raise ValueError("not a JPEG")
            path.write_bytes(body)
            return
        except urllib.error.HTTPError as exc:
            told = exc.headers.get("Retry-After", "")
            pause = float(told) if told.isdigit() else wait
            log(f"  photos: {exc.code} for a download, waiting {pause:.0f}s")
            time.sleep(pause)
        except (urllib.error.URLError, TimeoutError, ConnectionError, ValueError) as exc:
            log(f"  photos: {exc!s:.80}, waiting {wait:.0f}s")
            time.sleep(wait)
        wait = min(wait * 2, 300)
    raise RuntimeError(f"photo download failed: {url[:120]}")


def source_url(file: dict) -> str:
    """Commons' standard thumbnail that gives PHOTO_SIDE on the long side: 1920 wide for a
    landscape, 1280 wide for a portrait (about 1920 tall), else the original when it is smaller."""
    thumb = file["thumb"]
    if file["height"] > file["width"] and f"/{PHOTO_SIDE}px-" in thumb and file["width"] > 1280:
        return thumb.replace(f"/{PHOTO_SIDE}px-", "/1280px-")
    return thumb


def pixel_size(path: Path) -> tuple[int, int]:
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)], check=True, capture_output=True, text=True).stdout
    return int(re.search(r"pixelWidth: (\d+)", out)[1]), int(re.search(r"pixelHeight: (\d+)", out)[1])


def export(places: list[dict], chosen: dict[str, dict]) -> None:
    """Saves the chosen photos as HEIC, most notable place first, within APP_BUDGET, and
    lists their credits in photos.json."""
    originals = CACHE / "originals"
    originals.mkdir(parents=True, exist_ok=True)
    out_dir = RESOURCES_DIR / "Photos"
    out_dir.mkdir(exist_ok=True)
    records, files, sizes, spent = [], {}, {}, 0
    for place in places:
        file = chosen.get(place["id"])
        if not file:
            continue
        title = file["title"]
        if title not in files:
            if spent >= APP_BUDGET:
                continue
            stem = "p" + hashlib.sha1(title.encode()).hexdigest()[:12]
            source = originals / f"{stem}-{PHOTO_SIDE}.jpg"
            if not source.exists():
                download(source_url(file), source)
            target = out_dir / f"{stem}.heic"
            # sips now and then reports success without writing the file; a second try works.
            for _ in range(2):
                if target.exists():
                    break
                subprocess.run(
                    ["sips", "-Z", str(PHOTO_SIDE), "-s", "format", "heic", "-s", "formatOptions", HEIC_QUALITY,
                     str(source), "--out", str(target)],
                    check=True, capture_output=True,
                )
            if not target.exists():
                raise RuntimeError(f"sips wrote no {target.name} from {source.name}")
            spent += target.stat().st_size
            files[title] = stem
            if len(files) % 50 == 0:
                log(f"  photos: {len(files)} saved, {spent / 1e6:.0f} MB")
        width, height = sizes.setdefault(files[title], pixel_size(out_dir / f"{files[title]}.heic"))
        records.append({
            "placeID": place["id"], "file": files[title], "width": width, "height": height,
            "author": file["author"][:120], "licence": file["licence"], "licenceURL": file["licenceURL"],
            "page": file["page"],
        })
    for stale in set(out_dir.glob("*.heic")) - {out_dir / f"{stem}.heic" for stem in files.values()}:
        stale.unlink()
    records.sort(key=lambda r: r["placeID"])
    text = json.dumps({"version": 1, "photos": records}, ensure_ascii=False, indent=0)
    (RESOURCES_DIR / "photos.json").write_text(text + "\n", encoding="utf-8")
    size = sum(f.stat().st_size for f in out_dir.glob("*.heic")) / 1e6
    log(f"photos: {len(files)} photos for {len(records)} places, {size:.0f} MB in the app")
    (CACHE / "chosen.json").write_text(json.dumps(
        [{"id": p["id"], "name": p["name"], "notability": p["sight"]["notability"], "file": chosen[p["id"]]["title"],
          "stem": files.get(chosen[p["id"]]["title"])} for p in places if p["id"] in chosen],
        ensure_ascii=False, indent=0))


def main() -> None:
    places = json.loads((RESOURCES_DIR / "discover.json").read_text())["places"]
    places = [p for p in places if p["sight"]["notability"] >= MIN_NOTABILITY]
    places.sort(key=lambda p: (-p["sight"]["notability"], p["id"]))
    qids = sorted({p["sight"]["wikidata"] for p in places if p["sight"].get("wikidata")})
    facts = cached("wikidata", lambda: wikidata_facts(qids))
    log(f"photos: {len(places)} places, {len(qids)} on Wikidata, "
        f"{sum(bool(f['images']) for f in facts.values())} with an image, "
        f"{sum(bool(f['category']) for f in facts.values())} with a Commons category")
    titles = sorted({t for f in facts.values() for t in f["images"]})
    p18 = {f["title"]: f for f in cached("p18-files", lambda: titled_files(titles))}
    overrides = json.loads(PICKS.read_text()) if PICKS.exists() else {}
    picks = {p["id"]: p for p in overrides.get("picks", [])}
    REJECTS.update(t.removeprefix("File:") for t in overrides.get("rejects", []))
    chosen = choose(places, facts, p18, picks)
    log(f"photos: {len(chosen)} places have a usable photo")
    export(places, chosen)


if __name__ == "__main__":
    main()
