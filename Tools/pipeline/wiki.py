"""Fame signals for discover.json from Wikidata and Wikipedia (both free, no key, CC0 / CC BY-SA).

- Sitelinks: how many language Wikipedias have an article about a Wikidata item.
- English Wikipedia title lookups: a place OSM does not link gets its article when a page of
  exactly its name exists, is not a disambiguation page, and has coordinates within a few
  kilometres of the place (so "Blue Pools" in Wānaka never borrows another Blue Pools).

Pageviews would be a better fame signal still, but the Wikimedia pageviews API throttles a
client without personal contact details in its User-Agent to about one request a minute, so
it is not used.

Only counts and ids are kept, in small JSON caches under .cache/wiki/, so a rebuild is offline
and deterministic. With --refresh everything is fetched again.
"""

from __future__ import annotations

import json
import math
import re
import time
import urllib.error
import urllib.parse
import urllib.request

import common
from common import CACHE_DIR, PIPELINE_UA, haversine_m, log

WIKIDATA_API = "https://www.wikidata.org/w/api.php"
WIKIPEDIA_API = "https://en.wikipedia.org/w/api.php"
CACHE = CACHE_DIR / "wiki"
TITLE_MATCH_M = 3000


def _load(name: str) -> dict:
    path = CACHE / f"{name}.json"
    if path.exists() and not common.REFRESH:
        return json.loads(path.read_text(encoding="utf-8"))
    return {}


def _save(name: str, data: dict) -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    text = json.dumps(dict(sorted(data.items())), ensure_ascii=False, indent=0, separators=(",", ":"))
    (CACHE / f"{name}.json").write_text(text, encoding="utf-8")


_last = [0.0]


def _get(url: str, delay: float = 1.0, allow_404: bool = False) -> dict | None:
    """GET JSON with polite pacing and backoff on 429 and 5xx. None for an allowed 404."""
    wait = 10.0
    for attempt in range(7):
        since = time.time() - _last[0]
        if since < delay:
            time.sleep(delay - since)
        _last[0] = time.time()
        req = urllib.request.Request(url, headers={"User-Agent": PIPELINE_UA, "Accept": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            if exc.code == 404 and allow_404:
                return None
            if exc.code not in (429, 500, 502, 503, 504):
                raise
            retry_after = exc.headers.get("Retry-After")
            pause = float(retry_after) if retry_after and retry_after.isdigit() else wait
            log(f"  wiki: HTTP {exc.code}, waiting {pause:.0f}s (attempt {attempt + 1})")
            time.sleep(pause)
            wait = min(wait * 2, 120)
        except (urllib.error.URLError, TimeoutError, ConnectionError, ValueError) as exc:
            log(f"  wiki: {exc!s:.80}, waiting {wait:.0f}s (attempt {attempt + 1})")
            time.sleep(wait)
            wait = min(wait * 2, 120)
    raise RuntimeError(f"wiki request failed: {url[:120]}")


# Wikipedias where bots wrote an article for nearly every mapped feature (Cebuano, Waray,
# Swedish, Egyptian Arabic): an article there says nothing about fame.
BOT_WIKIS = {"cebwiki", "warwiki", "svwiki", "arzwiki"}
NOT_WIKIPEDIA = {"commonswiki", "specieswiki", "metawiki", "wikidatawiki", "sourceswiki", "mediawikiwiki"}


def sitelinks(qids: set[str]) -> dict[str, int]:
    """Wikipedia article count per Wikidata item, leaving out bot-written Wikipedias.

    The cache keeps each item's list of Wikipedias, so the count rule can change offline.
    """
    cache = _load("sitelinks")
    cache = {q: v for q, v in cache.items() if isinstance(v, str)}  # older caches kept counts only
    missing = sorted(q for q in qids if re.fullmatch(r"Q\d+", q) and q not in cache)
    for i in range(0, len(missing), 50):
        batch = missing[i : i + 50]
        url = WIKIDATA_API + "?" + urllib.parse.urlencode(
            {"action": "wbgetentities", "props": "sitelinks", "format": "json", "ids": "|".join(batch)}
        )
        data = _get(url, delay=1.5) or {}
        for qid in batch:
            cache.setdefault(qid, "")
        for qid, ent in (data.get("entities") or {}).items():
            sites = sorted(site for site in (ent.get("sitelinks") or {}) if site.endswith("wiki") and site not in NOT_WIKIPEDIA)
            cache[qid] = ",".join(sites)
            frm = (ent.get("redirects") or {}).get("from")
            if frm:
                cache[frm] = cache[qid]
        if (i // 50) % 10 == 9:
            _save("sitelinks", cache)
    if missing:
        log(f"wiki: sitelinks fetched for {len(missing)} items")
        _save("sitelinks", cache)
    return {q: sum(1 for s in (cache.get(q) or "").split(",") if s and s not in BOT_WIKIS) for q in qids}


def titles(candidates: dict[str, list[tuple[float, float]]]) -> dict[str, dict]:
    """English Wikipedia articles for names: name -> {"title", "qid", "lat", "lon"}. Check
    that an article is about a given place with `is_about`."""
    cache = _load("titles")
    missing = sorted(t for t in candidates if t not in cache and len(t) <= 200 and "|" not in t)
    for i in range(0, len(missing), 50):
        batch = missing[i : i + 50]
        url = WIKIPEDIA_API + "?" + urllib.parse.urlencode(
            {
                "action": "query", "format": "json", "redirects": "1", "prop": "coordinates|pageprops",
                "ppprop": "wikibase_item|disambiguation", "titles": "|".join(batch),
            }
        )
        data = (_get(url, delay=1.0) or {}).get("query", {})
        # Follow normalisation and redirects back to every asked title ("Pancake Rocks" and
        # "Pancake Rocks and Blowholes" can land on the same page in one batch).
        back: dict[str, set[str]] = {t: {t} for t in batch}
        for n in data.get("normalized", []):
            back.setdefault(n["to"], set()).update(back.get(n["from"], {n["from"]}))
        for r in data.get("redirects", []):
            back.setdefault(r["to"], set()).update(back.get(r["from"], {r["from"]}))
        for t in batch:
            cache[t] = None
        for page in (data.get("pages") or {}).values():
            if "missing" in page or "invalid" in page:
                continue
            props = page.get("pageprops") or {}
            if "disambiguation" in props:
                continue
            coords = page.get("coordinates") or []
            for asked in sorted(back.get(page["title"], ())):
                if asked in batch:
                    cache[asked] = _hit(page["title"], props.get("wikibase_item"), coords)
        if (i // 50) % 10 == 9:
            _save("titles", cache)
    if missing:
        log(f"wiki: {len(missing)} names looked up on Wikipedia")
        _save("titles", cache)
    # A page found through another name is also the answer for its own title (repairs
    # caches written before redirects were mapped to every asked name).
    for hit in [h for h in cache.values() if h]:
        if hit["title"] in cache and cache[hit["title"]] is None:
            cache[hit["title"]] = hit
    return {name: cache[name] for name in candidates if cache.get(name)}


def _hit(title: str, qid: str | None, coords: list) -> dict:
    return {
        "title": title,
        "qid": qid,
        "lat": round(coords[0]["lat"], 5) if coords else None,
        "lon": round(coords[0]["lon"], 5) if coords else None,
    }


def is_about(hit: dict, positions: list[tuple[float, float]], qid: str | None) -> bool:
    """True when an article found by name is about this place: it is the article of the
    place's own Wikidata item, or its coordinates are within TITLE_MATCH_M of the place."""
    if qid and hit.get("qid") == qid:
        return True
    if hit.get("lat") is None:
        return False
    return any(haversine_m(lat, lon, hit["lat"], hit["lon"]) <= TITLE_MATCH_M for lat, lon in positions)


def sitelink_points(n: int, cap: int) -> int:
    """1 article -> 10, 3 -> 20, 7 or more -> 30."""
    return min(cap, round(10 * math.log2(1 + n))) if n > 0 else 0

