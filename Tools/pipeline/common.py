"""Shared helpers for the Sally data pipeline: cached HTTP, geometry and text cleanup."""

from __future__ import annotations

import hashlib
import html
import json
import math
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

PIPELINE_DIR = Path(__file__).resolve().parent
REPO_ROOT = PIPELINE_DIR.parent.parent
CACHE_DIR = PIPELINE_DIR / ".cache"
RESOURCES_DIR = REPO_ROOT / "App" / "Resources"

BROWSER_UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/18.0 Safari/605.1.15"
)
PIPELINE_UA = "SallyDataPipeline/1.0 (personal offline van-life app; NZ dataset build)"

# Mainland NZ plus Stewart Island and nearby islands. Chathams are out of scope.
NZ_BBOX = (-47.6, 166.0, -34.0, 179.0)  # south, west, north, east

REFRESH = False  # set by build.py --refresh


def log(*args: object) -> None:
    print(*args, file=sys.stderr, flush=True)


# ---------------------------------------------------------------------------
# HTTP with an on-disk cache
# ---------------------------------------------------------------------------

_last_request: dict[str, float] = {}


def _cache_path(namespace: str, key: str, suffix: str) -> Path:
    digest = hashlib.sha1(key.encode("utf-8")).hexdigest()[:16]
    safe = re.sub(r"[^A-Za-z0-9]+", "-", key.split("//", 1)[-1])[:60].strip("-")
    return CACHE_DIR / namespace / f"{safe}-{digest}{suffix}"


def fetch(
    url: str,
    *,
    namespace: str = "http",
    data: bytes | None = None,
    headers: dict[str, str] | None = None,
    user_agent: str = PIPELINE_UA,
    delay: float = 1.0,
    retries: int = 4,
    timeout: float = 120,
    cache_key: str | None = None,
    validate=None,
) -> str:
    """GET (or POST when data is given) a URL, caching the body on disk.

    Cached bodies are reused unless REFRESH is set. `validate(body)` may raise to reject a
    response (for example an Overpass error page), which triggers a retry with backoff.
    """
    key = cache_key or (url + ("?" + hashlib.sha1(data).hexdigest() if data else ""))
    path = _cache_path(namespace, key, ".txt")
    if path.exists() and not REFRESH:
        return path.read_text(encoding="utf-8")

    host = urllib.parse.urlparse(url).netloc
    wait = 5.0
    last_error: Exception | None = None
    for attempt in range(retries + 1):
        since = time.time() - _last_request.get(host, 0)
        if since < delay:
            time.sleep(delay - since)
        req_headers = {"User-Agent": user_agent, "Accept-Language": "en-NZ,en;q=0.8"}
        if headers:
            req_headers.update(headers)
        req = urllib.request.Request(url, data=data, headers=req_headers)
        try:
            _last_request[host] = time.time()
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read()
                charset = resp.headers.get_content_charset() or "utf-8"
            body = raw.decode(charset, errors="replace")
            if validate:
                validate(body)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(body, encoding="utf-8")
            return body
        except (urllib.error.URLError, TimeoutError, ValueError, ConnectionError) as exc:
            last_error = exc
            if isinstance(exc, urllib.error.HTTPError) and exc.code == 404:
                break
            if attempt < retries:
                log(f"  retry {attempt + 1}/{retries} for {url[:90]} after {exc!s:.80}; waiting {wait:.0f}s")
                time.sleep(wait)
                wait *= 2
    if path.exists():
        log(f"  WARNING: refetch failed for {url[:90]} ({last_error}); using the cached copy")
        return path.read_text(encoding="utf-8")
    raise RuntimeError(f"fetch failed for {url}: {last_error}")


def fetch_json(url: str, **kwargs) -> object:
    def _validate(body: str) -> None:
        json.loads(body)

    kwargs.setdefault("validate", _validate)
    return json.loads(fetch(url, **kwargs))


# ---------------------------------------------------------------------------
# Geometry
# ---------------------------------------------------------------------------

def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def in_nz(lat: float, lon: float) -> bool:
    s, w, n, e = NZ_BBOX
    return s <= lat <= n and w <= lon <= e


class GridIndex:
    """Tiny spatial hash for nearest-neighbour lookups over a few thousand points."""

    def __init__(self, cell_deg: float = 0.1):
        self.cell = cell_deg
        self.cells: dict[tuple[int, int], list] = {}

    def _key(self, lat: float, lon: float) -> tuple[int, int]:
        return (int(math.floor(lat / self.cell)), int(math.floor(lon / self.cell)))

    def add(self, lat: float, lon: float, item) -> None:
        self.cells.setdefault(self._key(lat, lon), []).append((lat, lon, item))

    def near(self, lat: float, lon: float, radius_m: float):
        """Yield (distance_m, item) within radius, unsorted."""
        span = int(math.ceil(radius_m / (self.cell * 78000))) + 1  # 78 km per degree lon at NZ latitudes (approx lower bound)
        ky, kx = self._key(lat, lon)
        for dy in range(-span, span + 1):
            for dx in range(-span, span + 1):
                for plat, plon, item in self.cells.get((ky + dy, kx + dx), ()):
                    d = haversine_m(lat, lon, plat, plon)
                    if d <= radius_m:
                        yield d, item

    def nearest(self, lat: float, lon: float, radius_m: float, key=None):
        best = None
        for d, item in self.near(lat, lon, radius_m):
            score = key(d, item) if key else d
            if best is None or score < best[0]:
                best = (score, d, item)
        return (best[1], best[2]) if best else (None, None)


def nztm_to_wgs84(easting: float, northing: float) -> tuple[float, float]:
    """NZTM2000 (EPSG:2193) to (lat, lon). Inverse transverse Mercator on GRS80, sub-metre."""
    a = 6378137.0
    f = 1 / 298.257222101
    k0 = 0.9996
    lon0 = math.radians(173.0)
    fe, fn = 1600000.0, 10000000.0
    e2 = f * (2 - f)
    ep2 = e2 / (1 - e2)
    e1 = (1 - math.sqrt(1 - e2)) / (1 + math.sqrt(1 - e2))
    m = (northing - fn) / k0
    mu = m / (a * (1 - e2 / 4 - 3 * e2**2 / 64 - 5 * e2**3 / 256))
    phi1 = (
        mu
        + (3 * e1 / 2 - 27 * e1**3 / 32) * math.sin(2 * mu)
        + (21 * e1**2 / 16 - 55 * e1**4 / 32) * math.sin(4 * mu)
        + (151 * e1**3 / 96) * math.sin(6 * mu)
        + (1097 * e1**4 / 512) * math.sin(8 * mu)
    )
    sin1, cos1, tan1 = math.sin(phi1), math.cos(phi1), math.tan(phi1)
    n1 = a / math.sqrt(1 - e2 * sin1**2)
    r1 = a * (1 - e2) / (1 - e2 * sin1**2) ** 1.5
    c1 = ep2 * cos1**2
    t1 = tan1**2
    d = (easting - fe) / (n1 * k0)
    lat = phi1 - (n1 * tan1 / r1) * (
        d**2 / 2
        - (5 + 3 * t1 + 10 * c1 - 4 * c1**2 - 9 * ep2) * d**4 / 24
        + (61 + 90 * t1 + 298 * c1 + 45 * t1**2 - 252 * ep2 - 3 * c1**2) * d**6 / 720
    )
    lon = lon0 + (
        d - (1 + 2 * t1 + c1) * d**3 / 6 + (5 - 2 * c1 + 28 * t1 - 3 * c1**2 + 8 * ep2 + 24 * t1**2) * d**5 / 120
    ) / cos1
    return math.degrees(lat), math.degrees(lon)


def centroid(geometry: dict) -> tuple[float, float] | None:
    """(lat, lon) centroid of a GeoJSON geometry, area weighted for polygons.

    Coordinates in NZTM2000 metres (some council and DOC downloads ignore the WGS84 request)
    are detected by magnitude and converted.
    """
    c = _centroid_raw(geometry)
    if c is None:
        return None
    y, x = c
    if abs(x) > 1000 or abs(y) > 1000:
        return nztm_to_wgs84(x, y)
    return c


def _centroid_raw(geometry: dict) -> tuple[float, float] | None:
    gtype = geometry.get("type")
    coords = geometry.get("coordinates")
    if not coords:
        return None
    if gtype == "Point":
        return coords[1], coords[0]
    if gtype == "MultiPoint":
        return sum(c[1] for c in coords) / len(coords), sum(c[0] for c in coords) / len(coords)
    rings: list = []
    if gtype == "Polygon":
        rings = [coords[0]]
    elif gtype == "MultiPolygon":
        rings = [poly[0] for poly in coords]
    elif gtype in ("LineString", "MultiLineString"):
        pts = coords if gtype == "LineString" else [p for line in coords for p in line]
        return sum(p[1] for p in pts) / len(pts), sum(p[0] for p in pts) / len(pts)
    total_a = cx = cy = 0.0
    for ring in rings:
        for (x0, y0, *_), (x1, y1, *_) in zip(ring, ring[1:]):
            cross = x0 * y1 - x1 * y0
            total_a += cross
            cx += (x0 + x1) * cross
            cy += (y0 + y1) * cross
    if abs(total_a) < 1e-14:
        pts = [p for ring in rings for p in ring]
        return sum(p[1] for p in pts) / len(pts), sum(p[0] for p in pts) / len(pts)
    total_a *= 0.5
    return cy / (6 * total_a), cx / (6 * total_a)


# ---------------------------------------------------------------------------
# Text
# ---------------------------------------------------------------------------

_TAG_RE = re.compile(r"<[^>]+>")
_WS_RE = re.compile(r"\s+")


def clean_text(value: object) -> str | None:
    """Strip markup and entities, normalise whitespace and dashes. None for empty."""
    if value is None:
        return None
    s = str(value)
    s = _TAG_RE.sub(" ", s)
    s = html.unescape(html.unescape(s))
    s = s.replace("\u2014", "-").replace("\u2013", "-").replace("\u00a0", " ")
    s = s.replace("\u2018", "'").replace("\u2019", "'").replace("\u201c", '"').replace("\u201d", '"')
    s = _WS_RE.sub(" ", s).strip()
    if s.lower() in ("", "null", "none", "n/a", "-"):
        return None
    return s


def truncate_sentences(text: str | None, max_len: int = 220) -> str | None:
    """Keep the first one or two sentences, under max_len characters."""
    if not text:
        return None
    sentences = re.split(r"(?<=[.!?])\s+", text)
    out = ""
    for s in sentences[:2]:
        candidate = (out + " " + s).strip()
        if len(candidate) > max_len:
            break
        out = candidate
    if not out:
        cut = text[:max_len].rsplit(" ", 1)[0].rstrip(",;:")
        out = cut + "..."
    return out


def iso_today() -> str:
    return time.strftime("%Y-%m-%d")
