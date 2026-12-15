"""Openly licensed photos for the places worth seeing, from Wikimedia Commons.

For each place in discover.json, best first:
1. the image Wikidata holds for it (P18), or
2. a Commons photo taken close by whose file name carries the place's own name.

Only CC0, public domain, CC BY and CC BY-SA files are used, and every one keeps its
photographer, licence and source page in App/Resources/photos.json, which Settings and the
photo itself show. Responses and originals are cached under .cache/photos/.

    python3 Tools/pipeline/photos.py            # find, download, resize, write
"""

from __future__ import annotations

import hashlib
import html
import json
import re
import subprocess
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

from common import CACHE_DIR, PIPELINE_UA, RESOURCES_DIR, log

COMMONS = "https://commons.wikimedia.org/w/api.php"
SPARQL = "https://query.wikidata.org/sparql"
CACHE = CACHE_DIR / "photos"
LICENCE = re.compile(r"^(cc0|cc[- ]by(-sa)?[- ]\d|public domain|pd\b)", re.I)
NOT_A_PHOTO = re.compile(r"\b(map|logo|locator|diagram|plan|sign|plaque|stamp|coat of arms|painting|drawing|engraving|satellite|\w*landsat\w*)\b", re.I)
GENERIC = {
    "the", "and", "of", "to", "walk", "track", "lake", "beach", "bay", "falls", "waterfall", "lookout",
    "viewpoint", "point", "mount", "mt", "river", "pools", "pool", "hot", "museum", "reserve", "scenic",
    "loop", "circuit", "island", "valley", "head", "north", "south", "east", "west", "historic", "memorial",
    "great", "short", "road", "park", "national", "nz", "new", "zealand", "cave", "caves", "rock", "rocks",
}
# Originals to fetch in all, in bytes: about 170 of the best places. Raise it for more.
DOWNLOAD_BUDGET = 45_000_000
PHOTO_WIDTH = 960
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
    """One polite request: at most one every two seconds, backing off when told to."""
    body = urllib.parse.urlencode({"format": "json", **({} if post else {"formatversion": "2"}), **params})
    url, data = (base, body.encode()) if post else (f"{base}?{body}", None)
    wait = 20.0
    for attempt in range(7):
        pause = 2.0 - (time.time() - _last[0])
        if pause > 0:
            time.sleep(pause)
        _last[0] = time.time()
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": PIPELINE_UA, "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.loads(resp.read())
        except (urllib.error.URLError, TimeoutError, ConnectionError, ValueError) as exc:
            log(f"  photos: {exc!s:.80}, waiting {wait:.0f}s")
            time.sleep(wait)
            wait = min(wait * 2, 120)
    raise RuntimeError(f"photos request failed: {url[:120]}")


def cached(name: str, build):
    path = CACHE / f"{name}.json"
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    data = build()
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return data


def chunks(items: list, size: int):
    for i in range(0, len(items), size):
        yield items[i : i + size]


def plain(text: str) -> str:
    text = unicodedata.normalize("NFD", text.lower())
    return "".join(c for c in text if not unicodedata.combining(c))


def tokens(name: str) -> set[str]:
    return {w for w in re.findall(r"[a-z]{3,}", plain(name)) if w not in GENERIC}


def wikidata_images(qids: list[str]) -> dict[str, str]:
    """Each item's image (P18), from the query service in a few large requests."""
    out: dict[str, str] = {}
    for group in chunks(qids, 400):
        values = " ".join(f"wd:{q}" for q in group)
        query = f"SELECT ?item ?image WHERE {{ VALUES ?item {{ {values} }} ?item wdt:P18 ?image }}"
        rows = api(SPARQL, {"query": query}, post=True)["results"]["bindings"]
        for row in sorted(rows, key=lambda r: r["image"]["value"]):
            title = urllib.parse.unquote(row["image"]["value"].rsplit("/", 1)[-1]).replace("_", " ")
            out.setdefault(row["item"]["value"].rsplit("/", 1)[-1], title)
    return out


def nearby_files(lat: float, lon: float) -> list[str]:
    data = api(COMMONS, {
        "action": "query", "list": "geosearch", "gscoord": f"{lat}|{lon}", "gsradius": "2500",
        "gslimit": "200", "gsnamespace": "6",
    })
    return [hit["title"].removeprefix("File:") for hit in data.get("query", {}).get("geosearch", [])]


def file_info(titles: list[str], width: int) -> dict[str, dict]:
    out = {}
    for group in chunks(titles, 50):
        data = api(COMMONS, {
            "action": "query", "titles": "|".join("File:" + t for t in group), "prop": "imageinfo",
            "iiprop": "url|size|mime|extmetadata", "iiurlwidth": str(width),
            "iiextmetadatafilter": "Artist|LicenseShortName|LicenseUrl|Credit",
        })
        renamed = {n["to"]: n["from"] for n in data["query"].get("normalized", [])}
        for page in data["query"]["pages"]:
            info = (page.get("imageinfo") or [None])[0]
            if not info:
                continue
            meta = {k: v["value"] for k, v in info.get("extmetadata", {}).items()}
            title = renamed.get(page["title"], page["title"]).removeprefix("File:")
            out[title] = {
                "width": info["width"], "height": info["height"], "mime": info["mime"],
                "thumb": info.get("thumburl"), "page": info["descriptionurl"],
                "licence": meta.get("LicenseShortName", ""), "licenceURL": meta.get("LicenseUrl", ""),
                "author": clean_author(meta.get("Artist", "")),
            }
    return out


def usable(title: str, info: dict | None) -> bool:
    return bool(
        info and info["mime"] == "image/jpeg" and "/1280px-" in (info["thumb"] or "") and info["author"]
        and LICENCE.match(info["licence"]) and info["width"] >= 1200 and info["height"] >= 800
        and info["width"] / info["height"] < 2.6 and not NOT_A_PHOTO.search(title)
    )


def download(url: str, path) -> None:
    """One original, paced and cached."""
    wait = 20.0
    for _ in range(7):
        pause = 1.0 - (time.time() - _last[0])
        if pause > 0:
            time.sleep(pause)
        _last[0] = time.time()
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": PIPELINE_UA}), timeout=90) as resp:
                path.write_bytes(resp.read())
            return
        except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
            log(f"  photos: {exc!s:.80}, waiting {wait:.0f}s")
            time.sleep(wait)
            wait = min(wait * 2, 120)
    raise RuntimeError(f"photo download failed: {url[:120]}")


def export(places: list[dict], chosen: dict[str, str], info: dict[str, dict]) -> None:
    """Downloads the best PHOTO_LIMIT photos, writes them as HEIC and lists their credits."""
    originals = CACHE / "originals"
    originals.mkdir(parents=True, exist_ok=True)
    out_dir = RESOURCES_DIR / "Photos"
    out_dir.mkdir(exist_ok=True)
    records, files, spent = [], {}, 0
    for p in places:
        title = chosen.get(p["id"])
        if not title or (title not in files and spent >= DOWNLOAD_BUDGET):
            continue
        if title not in files:
            stem = "p" + hashlib.sha1(title.encode()).hexdigest()[:12]
            source = originals / f"{stem}.jpg"
            if not source.exists():
                download(re.sub(r"/1280px-", f"/{PHOTO_WIDTH}px-", info[title]["thumb"]), source)
            spent += source.stat().st_size
            target = out_dir / f"{stem}.heic"
            if not target.exists():
                subprocess.run(
                    ["sips", "-s", "format", "heic", "-s", "formatOptions", "40", str(source), "--out", str(target)],
                    check=True, capture_output=True,
                )
            files[title] = stem
            if len(files) % 50 == 0:
                log(f"  photos: {len(files)} saved")
        facts = info[title]
        records.append({
            "placeID": p["id"], "file": files[title], "author": clean_author(facts["author"])[:120], "licence": facts["licence"],
            "licenceURL": facts["licenceURL"], "page": facts["page"],
        })
    for stale in set(out_dir.glob("*.heic")) - {out_dir / f"{stem}.heic" for stem in files.values()}:
        stale.unlink()
    records.sort(key=lambda r: r["placeID"])
    text = json.dumps({"version": 1, "photos": records}, ensure_ascii=False, indent=0)
    (RESOURCES_DIR / "photos.json").write_text(text + "\n", encoding="utf-8")
    size = sum(f.stat().st_size for f in out_dir.glob("*.heic")) / 1e6
    log(f"photos: {len(files)} photos for {len(records)} places, {size:.0f} MB in the app")


if __name__ == "__main__":
    places = json.loads((RESOURCES_DIR / "discover.json").read_text())["places"]
    places.sort(key=lambda p: (-p["sight"]["notability"], p["id"]))
    qids = sorted({p["sight"]["wikidata"] for p in places if p["sight"].get("wikidata")})
    images = cached("p18", lambda: wikidata_images(qids))
    log(f"photos: {len(images)} of {len(qids)} Wikidata items have an image")

    bare = [p for p in places if p["sight"].get("wikidata") not in images and p["sight"]["notability"] >= 55 and tokens(p["name"])]
    log(f"photos: looking near {len(bare)} places with no Wikidata image")
    near = {}
    for i, p in enumerate(bare, 1):
        files = cached("near/" + re.sub(r"\W", "_", p["id"]), lambda p=p: nearby_files(p["lat"], p["lon"]))
        want = tokens(p["name"])
        hits = [f for f in files if want & tokens(f) and not NOT_A_PHOTO.search(f)]
        hits.sort(key=lambda f: -len(want & tokens(f)))
        if hits:
            near[p["id"]] = hits[:8]
        if i % 100 == 0:
            log(f"  {i}/{len(bare)}")
    titles = sorted(set(images.values()) | {t for hits in near.values() for t in hits})
    info = cached("info", lambda: file_info(titles, 1280))
    chosen = {}
    for p in places:
        options = [images[p["sight"]["wikidata"]]] if p["sight"].get("wikidata") in images else near.get(p["id"], [])
        good = [t for t in options if usable(t, info.get(t))]
        if good:
            best = max(good, key=lambda t: (len(tokens(p["name"]) & tokens(t)), info[t]["width"] >= info[t]["height"], info[t]["width"]))
            chosen[p["id"]] = best
    cached_path = CACHE / "chosen.json"
    cached_path.write_text(json.dumps(chosen, ensure_ascii=False, indent=0))
    log(f"photos: {len(chosen)} places have a usable photo")
    export(places, chosen, info)
