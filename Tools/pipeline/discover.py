"""Things worth seeing: builds the places behind the Discover tab (App/Resources/discover.json).

Sources: DOC walks (doc_walks.py), OpenStreetMap features (viewpoints, waterfalls, hot pools,
beaches, swimming spots, sights) and OSM walking routes. Fame comes from
Wikipedia and Wikidata (wiki.py). Every place gets a notability score from 0 to 100 (see
"Notability" below), junk is dropped, and duplicates between and within sources are merged.
"""

from __future__ import annotations

import json
import re
import unicodedata
from collections import Counter

import doc_walks
import overpass
import wiki
from common import RESOURCES_DIR, GridIndex, clean_text, in_nz, log
from osm_places import address, phone, website

stats: Counter = Counter()

KINDS = ["walk", "viewpoint", "waterfall", "hotPool", "beach", "swimming", "sight"]

# ---------------------------------------------------------------------------
# Notability
# ---------------------------------------------------------------------------
#
#   score = base (by kind, and for sights by category)
#         + fame
#         + 8  when OSM mappers tagged it tourism=attraction (and it is not a tour operator)
#         + 2  per richness tag, at most 10 (description, website, image, opening hours, fee,
#              wheelchair, heritage listing, height, a name in English or Maori)
#         + 8  for a non-walk feature within 300 m of a DOC walk (you can actually get to it)
#   DOC walks: base 30, + 5 when DOC has a photo of it, + 5 for an easy short walk (the kind
#   you pull over for), + 30 for a Great Walk.
#
#   fame = 20 when it has a Wikipedia article (linked from OSM, or an English article of
#          exactly its name with coordinates within 3 km)
#        + sitelink points: Wikipedias in 1 language -> 10, 3 -> 20, 7 or more -> 30
#   A walk named after a famous feature near it ("Huka Falls Lookout Walk", "Franz Josef
#   Glacier Walk") takes that feature's fame when it is higher than its own.
#   Clamped to 0...100.
#
# Bare Wikidata ids are not a signal on their own in New Zealand: a bot created an item for
# almost every feature in the LINZ gazetteer. Sitelinks (articles people wrote) are.

BASE = {"walk": 30, "viewpoint": 15, "waterfall": 20, "hotPool": 30, "beach": 15, "swimming": 15, "sight": 15}
SIGHT_BASE = {
    "Museum": 32, "Gallery": 15, "Geothermal area": 25, "Gondola": 20, "Wildlife": 20, "Garden": 15,
    "Natural feature": 15, "Notable tree": 15, "Church": 15, "Marae": 15, "Māori heritage site": 10, "Zoo": 20, "Aquarium": 20, "Theme park": 15, "Lighthouse": 25, "Cave": 20,
    "Glowworms": 30, "Geyser": 25, "Rock arch": 20, "Volcanic feature": 15, "Geological feature": 15,
    "Botanic garden": 25, "Historic site": 10,
}
UNNAMED_HOT_SPRING_BASE = 10
WIKIPEDIA_POINTS = 20
FAME_CAP = 30
ATTRACTION_POINTS = 8
RICHNESS_POINTS_EACH, RICHNESS_POINTS_CAP = 2, 10
NEAR_WALK_POINTS, NEAR_WALK_M = 8, 300
DOC_PHOTO_POINTS, EASY_SHORT_WALK_POINTS, GREAT_WALK_POINTS = 5, 5, 30
DONOR_RADIUS_M = 8000

# A place must reach this to be kept. Named viewpoints, beaches, swimming spots and museums
# start at it; a bare attraction, a plain historic site or an unnamed hot spring needs more
# (a Wikipedia article, a few real tags, a DOC walk past it).
MIN_SCORE = {"walk": 0, "viewpoint": 15, "waterfall": 20, "hotPool": 20, "beach": 15, "swimming": 15, "sight": 25}

# Famous places the open signals underrate: commercial attractions with no Wikipedia
# article in any language that counts, and headline day walks DOC lists as ordinary tracks.
# Each gets at least this score. Keep this list short and every entry famous in its own
# right: (name regex, kind, floor).
FAMOUS_FLOOR = [
    (r"^Tongariro Alpine Crossing$", "walk", 100),
    (r"^Hooker Valley Track$", "walk", 95),
    (r"^Roys Peak Track$", "walk", 90),
    (r"^Mautohe Cathedral Cove Track$", "walk", 90),
    (r"^Blue Pools Track$", "walk", 80),
    (r"^Hobbiton Movie Set$", "sight", 95),
    (r"^Waitomo Caves$", "sight", 92),
    (r"^Wai-o-Tapu Thermal Wonderland$", "sight", 90),
    (r"^Zealandia$", "sight", 90),
    (r"^Pancake Rocks and Blowholes$", "sight", 88),
    (r"^Te Puia Thermal Park$", "sight", 88),
    (r"^Hanmer Springs Thermal Pools", "hotPool", 88),
    (r"^Polynesian Spa$", "hotPool", 85),
    (r"^Queenstown Skyline Gondola$", "sight", 85),
    (r"^Skyline Rotorua$", "sight", 80),
    (r"^Whakarewarewa Living Village$", "sight", 80),
    (r"^Puzzling World$", "sight", 75),
]

RICHNESS_TAGS = [
    ("description",), ("website", "contact:website", "url"), ("image", "wikimedia_commons"),
    ("opening_hours",), ("fee",), ("wheelchair",), ("heritage", "ref:nz:heritage", "HNZPT:list_number"),
    ("height",), ("name:en", "name:mi"),
]


def richness(tags: dict) -> int:
    n = sum(1 for keys in RICHNESS_TAGS if any(tags.get(k) for k in keys))
    return min(RICHNESS_POINTS_CAP, n * RICHNESS_POINTS_EACH)


# ---------------------------------------------------------------------------
# OSM classification
# ---------------------------------------------------------------------------

# Somewhere to bathe: hot pools, thermal pools, a soakable hot spring.
BATHING_NAME = re.compile(
    r"\b(hot|thermal|mineral|geothermal|natural) (pools?|springs?|baths?|spa)\b|\bpolynesian spa\b|\bhot tubs?\b|"
    r"\bhot (stream|river|creek)\b",
    re.I,
)
# Geothermal features to look at, not to bathe in.
GEOTHERMAL_NAME = re.compile(
    r"crater|thermal valley|volcanic|terrace|geyser|\bmud\b|fumarole|steaming|boiling|scalding|inferno|cauldron|"
    r"wonderland|thermal (park|area|reserve|walk|village)|geothermal area|champagne pool|sulphur|ink ?pots|artist'?s palette",
    re.I,
)
# Mapped with a hot spring or bath tag but something else: campgrounds (places.json has
# them), reserves and islands mis-tagged as springs.
NOT_A_HOT_POOL_NAME = re.compile(r"holiday park|camp ?ground|camp ?site|motor camp|top ?10|scenic reserve|\bisland\b", re.I)
GLOWWORM = re.compile(r"glow ?worm", re.I)
NOT_A_SIGHT = {"restaurant", "cafe", "fast_food", "bar", "pub", "parking", "toilets", "fuel", "bench", "shelter", "waste_basket"}
HISTORIC_SKIP = {
    "memorial", "wayside_cross", "wayside_shrine", "boundary_stone", "milestone", "grave", "tomb",
    "plaque", "memorial_plaque", "district", "railway", "rail", "yes;memorial", "cannon",
}
SIGHT_TOURISM = {"museum": "Museum", "gallery": "Gallery", "zoo": "Zoo", "aquarium": "Aquarium", "theme_park": "Theme park"}
# Businesses that sell an activity are tagged tourism=attraction as often as the sights are.
# Discover is about places, so operators are left out (the place they take you to is in).
OPERATOR_NAME = re.compile(
    r"\b(tours?|charters?|cruises?|kayaks?|kayaking|canoes?|safaris?|adventures?|bungy|escape|skydiv\w*|hire|"
    r"rentals?|fishing|jet ?boats?|jet ?skis?|jetski|disc golf|trekking|paddle|luge|zip ?lines?|zipride|flights?|"
    r"helicopters?|heli\w*|rafting|quest|star ?gazing|roast\w*|coffee|winery|brewery|cafe|ice arena|"
    r"indoor|trailhead|hole \d+|hole in one|mini ?golf|go ?karts?|paintball|laser|segway|e-?bikes?|"
    r"vineyards?|winery|wines|water activities|shop|store|jet|fear factory|haunted|prawn park|ballooning|"
    r"horses|horse treks?|festival|ride|zorb|ticket office|booking office|ale cart)\b|jetski",
    re.I,
)
OPERATOR_TAGS = ("office", "craft", "club", "shop")
OPERATOR_LEISURE = {
    "sports_centre", "ice_rink", "fitness_centre", "escape_game", "amusement_arcade", "miniature_golf",
    "disc_golf_course", "golf_course", "pitch", "track", "stadium", "playground",
}
OPERATOR_LANDUSE = {"aquaculture", "farmyard", "industrial", "commercial", "retail"}
# Working buildings that happen to be heritage listed: a police station, a hotel, a bank.
# Not sights unless they are also tagged as a museum, gallery or attraction.
WORKING_AMENITY = {
    "police", "bank", "courthouse", "townhall", "post_office", "school", "hospital", "fire_station",
    "library", "community_centre", "pharmacy", "doctors", "clinic", "social_facility", "prison",
}
WORKING_BUILDING = {"hotel", "office", "commercial", "retail", "bank", "industrial", "warehouse", "house", "apartments"}
WORKING_TOURISM = {"hotel", "motel", "hostel", "guest_house", "apartment", "chalet"}
# Infrastructure mapped as attractions: a cairn, a survey mark, a mast.
MAN_MADE_SKIP = {"cairn", "survey_point", "mast", "monitoring_station", "water_tower", "pipeline", "silo", "antenna", "tower"}
# Bare tourism=attraction entries that are not places to visit.
JUNK_ATTRACTION = re.compile(
    r"interplanetary|\bintake\b|feeder|meteorological|monitoring|walkwire|bivouac|\bderelict\b|\bhuts?\b|"
    r"\btracks?\b|\btrail\b|\bsign\b|that damn square|x marks the spot|radial gate|mine vent",
    re.I,
)
# A finer label for a sight with no category tag, from its other tags and its name.
CATEGORY_RULES: list[tuple[str, re.Pattern]] = [
    ("Geothermal area", re.compile(r"geothermal|thermal (park|area|valley|wonderland)|geyser|mud pools?|fumarole|crater|sulphur", re.I)),
    ("Gondola", re.compile(r"gondola|cable ?car|skyline", re.I)),
    ("Wildlife", re.compile(r"sanctuary|wildlife|\bbirds?\b|kiwi|penguin|\bseals?\b|rooker|aviary|\beels?\b|animal|farm park|dolphin|albatross|gannet", re.I)),
    ("Notable tree", re.compile(r"kauri|\btrees?\b|\bgrove\b|t[aā]ne mahuta|totara|rimu", re.I)),
    ("Garden", re.compile(r"garden|conservatory|arboretum|rosarium", re.I)),
    ("Church", re.compile(r"church|cathedral|chapel", re.I)),
    ("Marae", re.compile(r"\bmarae\b", re.I)),
    ("Historic site", re.compile(
        r"bridge|viaduct|trestle|tunnel|incline|tramway|railway|battery|\bmine\b|workings|kiln|\bdams?\b|woolshed|"
        r"emplacement|radar|ruins|historic|\bold\b|site of|battle|redoubt|\bp[aā]\b|homestead|cottage|wreck|"
        r"submarine|gunboat|monument|memorial|stamper|gold", re.I)),
    ("Natural feature", re.compile(r"\brocks?\b|\barch\b|blowhole|resurgence|\bsprings?\b|\bpools?\b|\blakes?\b|gorge|canyon|boulders|split apple|\bcaves?\b|stacks|\bbluffs?\b", re.I)),
    ("Observatory", re.compile(r"observatory|planetarium", re.I)),
    ("Family attraction", re.compile(r"\bmaze\b|miniature railway|puzzl|playground", re.I)),
]
TAG_CATEGORY = [
    (("natural", "rock"), "Natural feature"), (("natural", "bare_rock"), "Natural feature"),
    (("natural", "blowhole"), "Natural feature"), (("natural", "spring"), "Natural feature"),
    (("natural", "tree"), "Notable tree"), (("natural", "tree_stump"), "Notable tree"),
    (("man_made", "bridge"), "Historic site"), (("man_made", "tunnel"), "Historic site"),
    (("man_made", "observatory"), "Observatory"), (("man_made", "pier"), "Pier"),
    (("building", "ruins"), "Historic site"), (("building", "conservatory"), "Garden"),
    (("building", "church"), "Church"), (("amenity", "place_of_worship"), "Church"),
    (("leisure", "garden"), "Garden"), (("attraction", "formal_garden"), "Garden"),
    (("leisure", "nature_reserve"), "Nature reserve"), (("leisure", "park"), "Park"),
    (("attraction", "animal"), "Wildlife"), (("attraction", "maze"), "Family attraction"),
    (("amenity", "arts_centre"), "Arts centre"),
]


def derive_category(t: dict, name: str) -> str | None:
    """A label for a sight that has no category of its own: from its tags, then its name."""
    if t.get("aerialway"):
        return "Gondola"
    text = " ".join(filter(None, [name, t.get("alt_name"), t.get("name:en"), t.get("official_name"), t.get("description")]))
    if re.search(r"geyser", text, re.I):
        return "Geyser"
    for (k, v), label in TAG_CATEGORY:
        if t.get(k) == v:
            return label
    for label, pattern in CATEGORY_RULES:
        if pattern.search(text):
            return label
    return None


def _hot_classification(t: dict, name: str) -> tuple[str, str | None] | None | bool:
    """Hot springs, pools and baths: bathing (hotPool), a geothermal area to look at (sight),
    nothing (None), or False when the element is not a hot water feature at all."""
    hot_tag = t.get("natural") == "hot_spring" or t.get("leisure") == "hot_spring"
    bath_type = t.get("bath:type", "")
    bath = (
        t.get("amenity") == "public_bath" or t.get("leisure") == "hot_pools"
        or bath_type in ("hot_spring", "thermal", "onsen")
    )
    hot_named_pool = bool(BATHING_NAME.search(name)) and t.get("leisure") in ("water_park", "swimming_pool", "sports_centre", "swimming_area")
    if not (hot_tag or bath or hot_named_pool or (BATHING_NAME.search(name) and (t.get("tourism") or t.get("amenity")))):
        return False
    if NOT_A_HOT_POOL_NAME.search(name) or t.get("boundary") or t.get("protect_class"):
        stats["hot_dropped_not_a_pool"] += 1
        return None
    hot_evidence = hot_tag or bath_type in ("hot_spring", "thermal", "onsen") or BATHING_NAME.search(name) or t.get("leisure") == "hot_pools"
    if t.get("amenity") == "public_bath" and not hot_evidence:
        # A public swimming pool ("Takapuna Pool and Leisure Centre") or a sauna ("Sink").
        stats["hot_dropped_swimming_pool_or_sauna"] += 1
        return None
    if hot_tag and not bath and not BATHING_NAME.search(name):
        # Too hot to bathe, or named for what you look at: a geothermal feature.
        temp = t.get("temperature", "").lower()
        scalding = temp == "boiling" or (re.match(r"^\d+(\.\d+)?$", temp) and float(temp) > 50)
        hot_single_pool = temp in ("hot", "very_hot") and re.search(r"\bpool\b", name, re.I)
        if scalding or hot_single_pool or (name and GEOTHERMAL_NAME.search(name)):
            stats["hot_spring_is_geothermal_sight"] += 1
            return "sight", "Geothermal area"
        return "hotPool", "Hot spring"
    commercial = bath or t.get("leisure") in ("hot_pools", "water_park", "swimming_pool", "sports_centre") or t.get("opening_hours") or t.get("website")
    return "hotPool", "Hot pools" if commercial else "Hot spring"


# Structures, not falls: "Fish Ladder Waterfall" is a 1 m step on a stream in Wellington.
MAN_MADE_WATER = re.compile(r"fish (ladder|pass)|\bweir\b|spillway|\bculvert\b|\bflume\b", re.I)
# A tagged drop under this is a riffle, not something to pull over for.
MIN_WATERFALL_M = 3


GENERIC_NAME = re.compile(
    r"(?i)(the )?(scenic |summit |upper |lower |top |main )?(lookout|look out|viewpoint|view point|view|lookout point|"
    r"waterfall|falls|beach|swimming hole|hot spring|hot pool|geothermal pool|historic site|attraction|museum|cave|"
    r"thermal area|geothermal area)s?"
)


def classify(tags: dict) -> tuple[str, str | None] | None:
    """(kind, category label) for an OSM element, or None when it is not a Discover place.

    Kind "donor" marks a feature Discover does not list (a glacier) whose fame a walk named
    after it can take.
    """
    t = {k: (v or "") for k, v in tags.items()}
    name = t.get("name", "")
    if t.get("highway") or t.get("place") or t.get("landuse") == "residential":
        return None
    if t.get("amenity") in NOT_A_SIGHT and t.get("tourism") not in SIGHT_TOURISM:
        return None
    if t.get("access") in ("private", "no"):
        return None
    if t.get("natural") == "glacier":
        return "donor", None
    if t.get("sport") == "mtb":
        return None
    visitor = t.get("tourism") in ("museum", "gallery", "attraction", "zoo", "aquarium", "theme_park")
    if not visitor and (
        t.get("amenity") in WORKING_AMENITY or t.get("building") in WORKING_BUILDING or t.get("tourism") in WORKING_TOURISM
        or t.get("stars") or t.get("shop") or t.get("office")
    ):
        stats["osm_working_building_skipped"] += 1
        return None
    hot = _hot_classification(t, name)
    if hot is not False:
        return hot
    if MAN_MADE_WATER.search(name) and not t.get("wikipedia"):
        stats["osm_man_made_water_skipped"] += 1  # a fish ladder, weir or spillway
        return None
    if t.get("waterway") == "waterfall" or t.get("natural") == "waterfall":
        height = _int_tag(t.get("height"))
        if height is not None and height < MIN_WATERFALL_M and not t.get("wikipedia"):
            stats["osm_waterfall_too_small"] += 1
            return None
        return "waterfall", None
    if t.get("natural") == "beach":
        return "beach", None
    if t.get("tourism") == "viewpoint":
        return "viewpoint", None
    if t.get("leisure") == "swimming_area" or (t.get("sport") == "swimming" and t.get("leisure") not in ("swimming_pool", "sports_centre", "fitness_centre", "water_park")):
        return "swimming", None
    if GLOWWORM.search(name) and (t.get("tourism") or t.get("natural") or t.get("leisure")):
        return "sight", "Glowworms"
    if t.get("tourism") in SIGHT_TOURISM:
        return "sight", SIGHT_TOURISM[t["tourism"]]
    if t.get("man_made") == "lighthouse":
        return "sight", "Lighthouse"
    if t.get("natural") == "cave_entrance":
        return "sight", "Cave"
    if t.get("natural") == "geyser":
        return "sight", "Geyser"
    if t.get("natural") == "arch":
        return "sight", "Rock arch"
    if t.get("geological"):
        return "sight", "Volcanic feature" if "volcan" in t["geological"] else "Geological feature"
    if t.get("leisure") == "garden" and t.get("garden:type") == "botanical":
        return "sight", "Botanic garden"
    if t.get("man_made") in MAN_MADE_SKIP and not t.get("wikipedia"):
        return None
    operator = (
        any(t.get(k) for k in OPERATOR_TAGS) or t.get("leisure") in OPERATOR_LEISURE or t.get("amenity")
        or t.get("landuse") in OPERATOR_LANDUSE or OPERATOR_NAME.search(name)
    )
    if t.get("historic"):
        if t["historic"] in HISTORIC_SKIP and not t.get("wikipedia"):
            return None
        if operator and not t.get("wikipedia"):
            return None
        maori = t.get("historic:civilization") == "maori" or t["historic"] in ("pa", "pā")
        return "sight", "Māori heritage site" if maori else "Historic site"
    if t.get("tourism") == "attraction":
        if operator and not t.get("wikipedia"):
            return None
        if JUNK_ATTRACTION.search(name) and not t.get("wikipedia"):
            stats["osm_junk_attraction_skipped"] += 1
            return None
        return "sight", derive_category(t, name)
    return None


def _int_tag(value: str | None) -> int | None:
    m = re.match(r"^\s*(\d+(?:\.\d+)?)\s*(m)?\s*$", value or "")
    return int(round(float(m.group(1)))) if m and float(m.group(1)) > 0 else None


def _wikipedia(value: str | None) -> str | None:
    """"en:Huka Falls" as tagged; only "<lang>:<title>" values are kept."""
    v = clean_text(value)
    return v if v and re.match(r"^[a-z]{2,3}:\S", v) else None


def _wikidata(value: str | None) -> str | None:
    v = (value or "").strip().split(";")[0]
    return v if re.fullmatch(r"Q\d+", v) else None


def osm_places() -> list[dict]:
    elements = overpass.load("discover_nature") + overpass.load("discover_culture")
    seen: set[str] = set()
    out = []
    for el in elements:
        oid = overpass.osm_id(el)
        if oid in seen:
            continue
        seen.add(oid)
        tags = el.get("tags", {})
        c = overpass.coords(el)
        if not c or not in_nz(*c):
            continue
        cls = classify(tags)
        if not cls:
            stats["osm_not_discover"] += 1
            continue
        kind, category = cls
        name = clean_name(tags.get("name"))
        if name and GENERIC_NAME.fullmatch(name):
            name = None  # "Lookout" says only what it is
        if not name and not (kind == "hotPool" and category == "Hot spring"):
            stats[f"osm_{kind}_dropped_unnamed"] += 1
            continue
        fee = (tags.get("fee") or "").lower()
        sight: dict = {
            "category": category,
            "summary": _osm_summary(tags.get("description")),
            "wikipedia": _wikipedia(tags.get("wikipedia")),
            "wikidata": _wikidata(tags.get("wikidata")),
            "fee": "free" if fee == "no" else "paid" if fee == "yes" else None,
        }
        if kind == "waterfall":
            h = _int_tag(tags.get("height"))
            if h and h <= 1000:
                sight["heightMeters"] = h
        if kind == "hotPool" and not name:
            base = UNNAMED_HOT_SPRING_BASE
        elif kind == "sight":
            base = SIGHT_BASE.get(category or "", BASE["sight"])
        else:
            base = BASE.get(kind, 0)
        attraction = ATTRACTION_POINTS if tags.get("tourism") == "attraction" else 0
        out.append(
            {
                "id": oid,
                "kind": kind,
                "name": name,
                "lat": round(c[0], 6),
                "lon": round(c[1], 6),
                "address": address(tags),
                "phone": phone(tags),
                "website": website(tags),
                "hours": clean_text(tags.get("opening_hours")),
                "facilities": ["wheelchair"] if tags.get("wheelchair") == "yes" else [],
                "source": "osm",
                "sight": sight,
                "_names": _osm_names(tags),
                "_points": base + attraction + richness(tags),
            }
        )
    log(f"osm discover candidates: {len(out)}; " + ", ".join(f"{k} {v}" for k, v in sorted(Counter(p['kind'] for p in out).items())))
    return out


QUOTES = re.compile(r"[\u201e\u201c\u201d\u201f\u00ab\u00bb\u2039\u203a\"]")


def clean_name(value: str | None) -> str | None:
    """Source name with stray quote marks removed ("„Fleur“ Elizabeth Hall")."""
    v = clean_text(value)
    if not v:
        return None
    v = v.split(";")[0].strip()  # "Big rata tree;Rata": the first name
    return clean_text(QUOTES.sub("", v))


def _osm_names(tags: dict) -> list[str]:
    """Names to try as Wikipedia titles: name, name:en, each side of "Maori / English"."""
    names = []
    for key in ("name", "name:en", "official_name", "alt_name"):
        v = clean_text(tags.get(key))
        if not v:
            continue
        names.append(v)
        names += [part for part in re.split(r"\s*/\s*", v) if part != v and len(part) >= 4]
    return list(dict.fromkeys(names))


def _osm_summary(text: str | None) -> str | None:
    s = clean_text(text)
    if not s or len(s) < 12 or re.match(r"^https?://", s):
        return None
    s = s[0].upper() + s[1:]
    if not re.search(r"[.!?]$", s):
        s += "."
    return s if len(s) <= 200 else s[:200].rsplit(" ", 1)[0].rstrip(",;:") + "..."


# ---------------------------------------------------------------------------
# OSM walking routes: fame for DOC walks, and the Great Walks DOC's layer lacks
# ---------------------------------------------------------------------------

ROUTE_PREFIX = re.compile(r"^(?:[A-Z]{2,4}\s*-\s*\d*\s*)")


def route_name(name: str) -> str:
    return ROUTE_PREFIX.sub("", name).strip()


def fold(text: str) -> str:
    s = unicodedata.normalize("NFKD", text.lower())
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def walk_key(name: str) -> str:
    s = fold(route_name(name))
    s = re.sub(r"\b(track|walk|walkway|great walk|trail|circuit|route|the)\b", " ", s)
    return re.sub(r"\s+", "", s)


def osm_routes() -> list[dict]:
    """Walking route relations that link Wikipedia or Wikidata, one per Wikidata item."""
    out: dict[str, dict] = {}
    for el in overpass.load("discover_routes"):
        tags = el.get("tags", {})
        qid = _wikidata(tags.get("wikidata"))
        wp = _wikipedia(tags.get("wikipedia"))
        c = overpass.coords(el)
        if not (qid or wp) or not c:
            continue
        key = qid or wp
        if key in out:
            continue
        # Hump Ridge segments are named "Hump Ridge Trail - 01 ..."; the article names the track.
        title = wp.split(":", 1)[1] if wp else None
        name = clean_text(route_name(tags.get("name", "")))
        out[key] = {"rel": el["id"], "name": name, "title": title, "wikidata": qid, "wikipedia": wp, "lat": c[0], "lon": c[1], "tags": tags}
    return sorted(out.values(), key=lambda r: r["rel"])


def _route_ends(rel_ids: list[int]) -> dict[int, list[tuple[float, float]]]:
    """Way end points of a few route relations, for their trailheads."""
    if not rel_ids:
        return {}
    ids = ",".join(str(i) for i in sorted(rel_ids))
    ways = {w["id"]: w for w in overpass.load("discover_route_ways", f"[out:json][timeout:120];relation(id:{ids});way(r);out geom;") if w.get("type") == "way"}
    rels = overpass.load("discover_route_members", f"[out:json][timeout:120];relation(id:{ids});out body;")
    out: dict[int, list[tuple[float, float]]] = {}
    for r in rels:
        pts = []
        for m in r.get("members", []):
            w = ways.get(m.get("ref")) if m.get("type") == "way" else None
            if w and w.get("geometry"):
                g = w["geometry"]
                pts += [(g[0]["lat"], g[0]["lon"]), (g[-1]["lat"], g[-1]["lon"])]
        out[r["id"]] = pts
    return out


def attach_routes(walks: list[dict], anchors: list[tuple[float, float]]) -> list[dict]:
    """Copy Wikipedia and Wikidata from OSM routes onto DOC walks of the same name, and add the
    Great Walks DOC's walking layer does not have (Milford, Heaphy) as walks of their own."""
    walk_index = GridIndex(0.25)
    for w in walks:
        walk_index.add(w["lat"], w["lon"], w)
    unmatched = []
    for r in osm_routes():
        keys = {walk_key(r["name"])} | ({walk_key(r["title"])} if r["title"] else set())
        keys.discard("")
        match = None
        for _, w in sorted(walk_index.near(r["lat"], r["lon"], 40000), key=lambda x: (x[0], x[1]["id"])):
            if walk_key(w["name"]) in keys:
                match = w
                break
        if match:
            s = match["sight"]
            for k in ("wikipedia", "wikidata"):
                if r[k] and not s.get(k):
                    s[k] = r[k]
            stats["osm_route_matched_doc_walk"] += 1
        else:
            unmatched.append(r)

    great = {walk_key(n) for n in doc_walks.GREAT_WALKS}
    adopt = [r for r in unmatched if walk_key(r["title"] or "") in great or walk_key(r["name"]) in great]
    ends = _route_ends([r["rel"] for r in adopt])
    anchor_idx = GridIndex(0.05)
    for lat, lon in anchors:
        anchor_idx.add(lat, lon, (lat, lon))
    added = []
    for r in adopt:
        name = r["title"] if r["title"] and walk_key(r["title"]) in great else r["name"]
        lat, lon = r["lat"], r["lon"]
        best = None
        for end in ends.get(r["rel"], []):
            d, _ = anchor_idx.nearest(end[0], end[1], 5000)
            if d is not None and (best is None or (d, end) < best):
                best = (d, end)
        if best:
            lat, lon = best[1]
        added.append(
            {
                "id": f"osm:r{r['rel']}",
                "kind": "walk",
                "name": name,
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "website": website(r["tags"]),
                "source": "osm",
                "sight": {"wikipedia": r["wikipedia"], "wikidata": r["wikidata"], "walk": {"type": "greatWalk", "route": "oneWay"}},
                "_photo": False,
                "_line": [(r["lat"], r["lon"])],
            }
        )
        stats["osm_great_walk_added"] += 1
    return added


# ---------------------------------------------------------------------------
# Fame
# ---------------------------------------------------------------------------

TYPE_WORDS = re.compile(
    r"\b(museum|gallery|station|library|centre|center|hall|building|church|school|house|office|park|gardens?|"
    r"pools?|spa|lodge|hotel|track|walk|lookout|monument|memorial|bridge|tunnel|cottage)\b",
    re.I,
)


def broader_article(asked: str, title: str) -> bool:
    """True when a title match landed, through a redirect, on an article about something
    bigger: "Reserve Bank Museum" redirects to "Reserve Bank of New Zealand"."""
    asked_types = {w.lower() for w in TYPE_WORDS.findall(asked)}
    title_types = {w.lower() for w in TYPE_WORDS.findall(title)}
    if asked_types - title_types and fold(title) != fold(asked):
        stats["wikipedia_broader_redirect_rejected"] += 1
        return True
    return False


def apply_fame(places: list[dict], donors: list[dict]) -> None:
    """Sets `_fame` on every place (and donor), and fills wikipedia/wikidata from title matches."""
    everything = places + donors
    # Wikipedia title lookups for names OSM does not link.
    def names_and_points(p: dict) -> tuple[list[str], list[tuple[float, float]]]:
        names = p.get("_names") or ([p["name"]] + [x for x in re.split(r"\s*/\s*", p["name"] or "") if x != p["name"]])
        names = [n for n in names if n and len(n) >= 5 and re.search(r"[A-Za-z]{3}", n)]
        return names, [(p["lat"], p["lon"])] + list((p.get("_line") or [])[::10])

    candidates: dict[str, list[tuple[float, float]]] = {}
    for p in everything:
        if not p["sight"].get("wikipedia"):
            for n in names_and_points(p)[0]:
                candidates.setdefault(n, [])
    matched = wiki.titles(candidates)
    for p in everything:
        s = p["sight"]
        if s.get("wikipedia"):
            continue
        names, points = names_and_points(p)
        for n in names:
            hit = matched.get(n)
            if hit and wiki.is_about(hit, points, s.get("wikidata")) and not broader_article(n, hit["title"]):
                s["wikipedia"] = f"en:{hit['title']}"
                if hit.get("qid") and not s.get("wikidata"):
                    s["wikidata"] = hit["qid"]
                stats["wikipedia_by_title"] += 1
                break

    links = wiki.sitelinks({p["sight"]["wikidata"] for p in everything if p["sight"].get("wikidata")})
    for p in everything:
        s = p["sight"]
        fame = WIKIPEDIA_POINTS if s.get("wikipedia") else 0
        p["_fame"] = fame + wiki.sitelink_points(links.get(s.get("wikidata") or "", 0), FAME_CAP)

    # Walks named after a famous feature nearby take its fame.
    donor_idx = GridIndex(0.05)
    for d in everything:
        if d["kind"] != "walk" and d["_fame"] > 0:
            donor_idx.add(d["lat"], d["lon"], d)
    for w in places:
        if w["kind"] != "walk":
            continue
        key = fold(w["name"])
        best = None
        for _, d in donor_idx.near(w["lat"], w["lon"], DONOR_RADIUS_M):
            forms = {fold(n) for n in (d.get("_names") or [d["name"] or ""]) if n}
            if any(len(f) >= 6 and re.search(rf"\b{re.escape(f)}\b", key) for f in forms):
                if best is None or (d["_fame"], d["id"]) > (best["_fame"], best["id"]):
                    best = d
        if best and best["_fame"] > w["_fame"]:
            w["_fame"] = best["_fame"]
            stats["walk_fame_from_feature"] += 1


# ---------------------------------------------------------------------------
# De-duplication
# ---------------------------------------------------------------------------

CROSS_KIND_M = 500
SAME_ARTICLE_M = 2000


def _amp(text: str | None) -> str:
    return re.sub(r"\s*&\s*", " and ", text or "")


def names_match(a: str | None, b: str | None) -> bool:
    fa, fb = fold(_amp(a)).replace(" ", ""), fold(_amp(b)).replace(" ", "")
    if not fa or not fb:
        return False
    if fa == fb:
        return True
    shorter, longer = sorted((fa, fb), key=len)
    return len(shorter) >= 6 and shorter in longer


def name_forms(name: str | None) -> set[str]:
    """"Te Puia / Hot Water Beach" -> {"te puia hot water beach", "te puia", "hot water beach"}."""
    if not name:
        return set()
    name = _amp(name)
    forms = {fold(name)}
    forms |= {fold(part) for part in re.split(r"\s*/\s*", name) if len(fold(part)) >= 6}
    return forms


# When two kinds describe one place ("Mautohe Cathedral Cove" is mapped as a beach and as a
# cave), the more specific kind names it.
CROSS_KIND_ORDER = ["beach", "waterfall", "hotPool", "swimming", "viewpoint", "sight"]


def absorb(keep: dict, other: dict) -> None:
    if keep["kind"] != other["kind"] and CROSS_KIND_ORDER.index(other["kind"]) < CROSS_KIND_ORDER.index(keep["kind"]):
        # The other kind is more specific: it takes over identity, the better score stays.
        notability = max(keep["sight"]["notability"], other["sight"]["notability"])
        for k in ("id", "kind", "name", "lat", "lon", "source"):
            keep[k] = other[k]
        keep["sight"]["category"] = other["sight"].get("category")
        keep["sight"].pop("heightMeters", None)
        keep["sight"]["notability"] = notability
    ks, os_ = keep["sight"], other["sight"]
    same_kind = keep["kind"] == other["kind"]
    for k in ("summary", "wikipedia", "wikidata", "fee") + (("heightMeters", "category") if same_kind else ()):
        if not ks.get(k) and os_.get(k):
            ks[k] = os_[k]
    for k in ("address", "phone", "website", "hours"):
        if not keep.get(k) and other.get(k):
            keep[k] = other[k]
    keep["facilities"] = sorted(set(keep.get("facilities") or []) | set(other.get("facilities") or []))


def dedupe(places: list[dict]) -> list[dict]:
    """Same kind within 150 m with matching names; any two non-walk places with the same name
    (or the same side of a "Maori / English" name) within 500 m; and any two non-walk places
    with the same Wikipedia article or Wikidata item within 2 km. The better scored wins."""
    places.sort(key=lambda p: (-p["sight"]["notability"], 0 if p["source"] == "doc" else 1, p["id"]))
    idx = GridIndex(0.01)
    out = []
    for p in places:
        dup = None
        for d, q in sorted(idx.near(p["lat"], p["lon"], CROSS_KIND_M), key=lambda x: (x[0], x[1]["id"])):
            if q["kind"] == p["kind"] and d <= 150 and names_match(p["name"], q["name"]):
                dup = q
                break
            if "walk" not in (p["kind"], q["kind"]) and name_forms(p["name"]) & name_forms(q["name"]):
                dup = q
                break
        if dup is None and p["kind"] != "walk" and (p["sight"].get("wikipedia") or p["sight"].get("wikidata")):
            # Two features with the same Wikipedia article or Wikidata item are one place.
            for d, q in sorted(idx.near(p["lat"], p["lon"], SAME_ARTICLE_M), key=lambda x: (x[0], x[1]["id"])):
                if q["kind"] != "walk" and any(
                    p["sight"].get(k) and p["sight"].get(k) == q["sight"].get(k) for k in ("wikipedia", "wikidata")
                ):
                    dup = q
                    break
        if dup:
            absorb(dup, p)
            stats[f"merged_{p['kind']}_into_{dup['kind']}"] += 1
            continue
        idx.add(p["lat"], p["lon"], p)
        out.append(p)
    return out


SHORT_WALK_MINUTES = 20
WALK_INTO_FEATURE_M = 400
SAME_WALK_M = 500


def merge_walks(places: list[dict]) -> list[dict]:
    """Near-identical walks merge.

    - A short walk (up to 20 minutes) to a feature that is listed itself and named in the
      walk's name, within 400 m: "Huka Falls Lookout Walk" is the Huka Falls entry, so it
      folds into the waterfall (which keeps the DOC link when it has no website).
    - Two walks with the same name once "track", "walk" and the like are removed, within
      500 m: the better scored stays.
    """
    features = GridIndex(0.01)
    for p in places:
        if p["kind"] != "walk":
            features.add(p["lat"], p["lon"], p)
    walks_idx = GridIndex(0.01)
    out = []
    for p in sorted(places, key=lambda p: (p["kind"] != "walk", -p["sight"]["notability"], p["id"])):
        if p["kind"] != "walk":
            out.append(p)
            continue
        walk = p["sight"].get("walk") or {}
        short = (walk.get("maxMinutes") or 10_000) <= SHORT_WALK_MINUTES
        key = fold(p["name"])
        if short:
            target = None
            for d, f in sorted(features.near(p["lat"], p["lon"], WALK_INTO_FEATURE_M), key=lambda x: (x[0], x[1]["id"])):
                forms = name_forms(f["name"])
                if any(len(x) >= 6 and re.search(rf"\b{re.escape(x)}\b", key) for x in forms):
                    target = f
                    break
            if target:
                if not target.get("website") and p.get("website"):
                    target["website"] = p["website"]
                target["sight"]["notability"] = max(target["sight"]["notability"], p["sight"]["notability"])
                stats["short_walk_merged_into_feature"] += 1
                continue
        wk = walk_key(p["name"])
        dup = next((q for d, q in walks_idx.near(p["lat"], p["lon"], SAME_WALK_M) if wk and walk_key(q["name"]) == wk), None)
        if dup:
            absorb(dup, p)
            stats["walk_merged_into_same_walk"] += 1
            continue
        walks_idx.add(p["lat"], p["lon"], p)
        out.append(p)
    return out


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

def _anchor_points(towns: list[dict]) -> list[tuple[float, float]]:
    """Toilets, camps and towns: places a trailhead is usually next to."""
    pts = []
    try:
        data = json.loads((RESOURCES_DIR / "places.json").read_text(encoding="utf-8"))
        pts += [(p["lat"], p["lon"]) for p in data["places"] if p["kind"] in ("toilet", "camp")]
    except (OSError, ValueError, KeyError):
        log("discover: places.json unavailable; trailheads use towns only")
    return pts + [(t["lat"], t["lon"]) for t in towns if t["rank"] in ("city", "town", "village")]


def _far_region(gazetteer, p: dict) -> str | None:
    """Region of the nearest gazetteer place up to 150 km away, for the fiords and the far south."""
    _, t = gazetteer.index.nearest(p["lat"], p["lon"], 150000, key=lambda d, t: d if t.get("region") else 1e12)
    return t.get("region") if t else None


def build(gazetteer, macroniser, towns: list[dict]) -> list[dict]:
    anchors = _anchor_points(towns)
    walks = doc_walks.walks(anchors)
    walks += attach_routes(walks, anchors)
    candidates = osm_places()
    donors = [p for p in candidates if p["kind"] == "donor"]
    osm = [p for p in candidates if p["kind"] != "donor"]

    apply_fame(walks + osm, donors)

    near_walk = GridIndex(0.01)
    for w in walks:
        for lat, lon in w.get("_line") or []:
            near_walk.add(lat, lon, w["id"])
    for p in walks + osm:
        s = p["sight"]
        if p["kind"] == "walk":
            walk = s.get("walk") or {}
            score = BASE["walk"]
            if p.get("_photo"):
                score += DOC_PHOTO_POINTS
            if walk.get("type") == "shortWalk" and walk.get("difficulty") in ("easiest", "easy"):
                score += EASY_SHORT_WALK_POINTS
            if walk.get("type") == "greatWalk":
                score += GREAT_WALK_POINTS
        else:
            score = p["_points"]
            if any(True for _ in near_walk.near(p["lat"], p["lon"], NEAR_WALK_M)):
                score += NEAR_WALK_POINTS
        s["notability"] = max(0, min(100, score + p["_fame"]))
        for pattern, kind, floor in FAMOUS_FLOOR:
            if p["kind"] == kind and p.get("name") and re.search(pattern, p["name"]) and s["notability"] < floor:
                s["notability"] = floor
                stats["famous_floor_applied"] += 1

    kept = []
    for p in walks + osm:
        if p["sight"]["notability"] < MIN_SCORE[p["kind"]]:
            stats[f"dropped_{p['kind']}_below_min_score"] += 1
            continue
        kept.append(p)

    # Localities and regions as places.json does them, but a remote place falls back to the
    # nearest town within 40 km so Discover can say where it is.
    for p in kept:
        town = gazetteer.locality(p["lat"], p["lon"]) or gazetteer.nearest_town(p["lat"], p["lon"], 40000)
        if town:
            p["locality"] = macroniser.apply(town["name"], p["lat"], p["lon"])
        p["region"] = (town or {}).get("region") or gazetteer.region(p["lat"], p["lon"]) or _far_region(gazetteer, p)
        if not p.get("name"):
            p["name"] = f"Hot spring near {p['locality']}" if p.get("locality") else "Hot spring"
        p["name"] = macroniser.apply(clean_text(p["name"]), p["lat"], p["lon"])
        if p["sight"].get("summary"):
            p["sight"]["summary"] = macroniser.apply(p["sight"]["summary"], p["lat"], p["lon"])

    kept = dedupe(kept)
    kept = merge_walks(kept)
    log("discover: " + ", ".join(f"{k} {v}" for k, v in sorted(stats.items())))
    return kept
