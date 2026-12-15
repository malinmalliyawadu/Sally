"""OpenStreetMap categories turned into Sally places: fuel, supermarkets, top-ups and camps."""

from __future__ import annotations

import re
from collections import Counter

import overpass
from common import clean_text, in_nz, log, truncate_sentences

stats: Counter = Counter()

# ---------------------------------------------------------------------------
# Shared tag helpers
# ---------------------------------------------------------------------------

BLOCKED_ACCESS = {"private", "no", "customers", "permit", "guests", "members", "delivery", "employees", "passengers"}


def tag(tags: dict, *keys: str) -> str | None:
    for k in keys:
        v = clean_text(tags.get(k))
        if v:
            return v
    return None


def first_value(value: str | None) -> str | None:
    if not value:
        return None
    return clean_text(value.split(";")[0])


def website(tags: dict) -> str | None:
    url = first_value(tag(tags, "website", "contact:website", "url"))
    if not url:
        return None
    if not re.match(r"^https?://", url, re.I):
        if re.match(r"^[\w.-]+\.[a-z]{2,}(/.*)?$", url, re.I):
            url = "https://" + url
        else:
            return None
    return url


def phone(tags: dict) -> str | None:
    return first_value(tag(tags, "phone", "contact:phone", "phone:NZ", "contact:mobile", "mobile"))


def address(tags: dict) -> str | None:
    street = tag(tags, "addr:street")
    if not street:
        return None
    number = tag(tags, "addr:housenumber")
    return f"{number} {street}" if number else street


def tagged_locality(tags: dict) -> str | None:
    return tag(tags, "addr:suburb", "addr:city", "addr:hamlet", "addr:town", "addr:village", "addr:place")


def base(el: dict, kind: str) -> dict | None:
    c = overpass.coords(el)
    if not c or not in_nz(*c):
        return None
    tags = el.get("tags", {})
    return {
        "id": overpass.osm_id(el),
        "kind": kind,
        "lat": round(c[0], 6),
        "lon": round(c[1], 6),
        "address": address(tags),
        "locality": tagged_locality(tags),
        "phone": phone(tags),
        "website": website(tags),
        "source": "osm",
    }


def yes(v: str | None) -> bool:
    return (v or "").lower() in ("yes", "designated", "only", "true")


# ---------------------------------------------------------------------------
# Fuel
# ---------------------------------------------------------------------------

# alias (lowercase, punctuation-light) -> (display brand, tier)
FUEL_BRANDS: list[tuple[tuple[str, ...], str, str]] = [
    (("z energy", "z"), "Z", "major"),
    (("bp",), "BP", "major"),
    (("mobil", "exxonmobil", "exxon", "exxon mobil"), "Mobil", "major"),
    (("caltex",), "Caltex", "major"),
    (("shell",), "Shell", "major"),
    (("gull petroleum", "gull"), "Gull", "discount"),
    (("waitomo",), "Waitomo", "discount"),
    (("npd", "nelson petroleum distributors"), "NPD", "discount"),
    (("allied petroleum", "allied petroluem", "allied fuel", "allied gas", "allied"), "Allied", "discount"),
    (("u-go", "u go", "ugo"), "U-GO", "discount"),
    (("pak'nsave fuel", "paknsave fuel", "pak n save fuel", "pak'nsave", "paknsave"), "PAK'nSAVE Fuel", "discount"),
    (("mckeown",), "McKeown", "discount"),
    (("rd petroleum",), "RD Petroleum", "discount"),
    (("southfuels", "south fuels"), "Southfuels", "discount"),
    (("nelson petroleum",), "Nelson Petroleum", "discount"),
    (("tasman fuels", "tasmanfuels"), "Tasman Fuels", "discount"),
    (("costco",), "Costco", "discount"),
    (("g.a.s.", "g.a.s", "gas", "gasoline alley services"), "G.A.S.", "standard"),
    (("challenge!", "challenge"), "Challenge", "standard"),
    (("new world fuel", "new world"), "New World Fuel", "standard"),
    (("farmlands",), "Farmlands", "standard"),
    (("fern",), "Fern", "standard"),
    (("totalenergies", "total"), "TotalEnergies", "standard"),
]
UNMANNED_BRANDS = {"U-GO", "McKeown", "RD Petroleum", "Southfuels", "Tasman Fuels", "Nelson Petroleum"}
GENERIC_FUEL_NAMES = {
    "fuel", "petrol station", "gas station", "gasoline station", "service station", "petrol", "diesel",
    "truck stop", "truckstop", "fuel station", "filling station", "fuel stop",
}


def _match_brand(text: str | None) -> tuple[str, str, str] | None:
    """(display, tier, matched alias) when text is or starts with a known brand alias."""
    if not text:
        return None
    t = text.lower().strip()
    for aliases, display, tier in FUEL_BRANDS:
        for a in aliases:
            if t == a or re.match(rf"^{re.escape(a)}(\s|$|[-,(])", t):
                return display, tier, a
    return None


def fuel_places() -> list[dict]:
    out = []
    for el in overpass.load("fuel"):
        tags = el.get("tags", {})
        if (tags.get("access") or "").lower() in ("no", "private"):
            stats["fuel_dropped_access"] += 1
            continue
        fuels = {k for k, v in tags.items() if k.startswith("fuel:") and v == "yes"}
        if fuels and fuels <= {"fuel:h2", "fuel:hydrogen", "fuel:lpg", "fuel:cng", "fuel:electricity", "fuel:adblue"} or "H₂" in (tags.get("name") or ""):
            stats["fuel_dropped_nonroad"] += 1
            continue
        aviation = re.search(r"\bavgas\b|\bjet ?a-?1\b|aviation|aero ?club", " ".join(filter(None, [tags.get("name"), tags.get("operator")])), re.I)
        if aviation or (fuels and fuels <= {"fuel:avgas", "fuel:JetA1", "fuel:jeta1"}) or tags.get("aeroway"):
            stats["fuel_dropped_aviation"] += 1
            continue
        if tags.get("boat") == "yes" and tags.get("motorcar") == "no":
            stats["fuel_dropped_nonroad"] += 1
            continue
        p = base(el, "fuel")
        if not p:
            continue
        raw_name = tag(tags, "name")
        m = _match_brand(tag(tags, "brand")) or _match_brand(raw_name) or _match_brand(tag(tags, "operator"))
        if m:
            brand, tier, _ = m
        else:
            brand, tier = clean_text(tags.get("brand")), "standard"
        locality = p["locality"]  # filled in later by the gazetteer if missing; name built in finalise
        name = raw_name
        if name:
            nm = _match_brand(name)
            if nm and name.lower().strip() == nm[2]:
                name = None  # name is just the brand
            elif nm and brand and nm[0] == brand:
                # Normalise the brand spelling at the start of the name ("npd Hornby" -> "NPD Hornby").
                rest = name[len(nm[2]):].strip(" -")
                name = f"{brand} {rest}".strip() if rest else None
            elif name.lower() in GENERIC_FUEL_NAMES:
                name = None
        p["name"] = name
        p["_name_template"] = f"{brand}" if brand else "Fuel"
        p["brand"] = brand
        fuel = {"tier": tier}
        diesel = (tags.get("fuel:diesel") or "").lower()
        if diesel == "yes" or yes(tags.get("fuel:HGV_diesel")):
            fuel["diesel"] = True
        elif diesel == "no":
            fuel["diesel"] = False
        hours = tag(tags, "opening_hours")
        text = " ".join(filter(None, [raw_name, tags.get("brand"), tags.get("operator")])).lower()
        if (
            (tags.get("self_service") or "").lower() == "only"
            or yes(tags.get("automated"))
            or (tags.get("shop") or "").lower() == "no"
            or brand in UNMANNED_BRANDS
            or re.search(r"truck ?stop|cardfuel|card fuel|unmanned", text)
        ):
            fuel["unmanned"] = True
        if re.search(r"truck ?stop|cardfuel|card fuel|card ?lock|truck refuel", text) or yes(tags.get("hgv:only")):
            fuel["truckStop"] = True
            stats["fuel_truck_stop"] += 1
        p["fuel"] = fuel
        p["hours"] = hours
        facilities = []
        if yes(tags.get("toilets")):
            facilities.append("toilets")
        if yes(tags.get("wheelchair")):
            facilities.append("wheelchair")
        p["facilities"] = facilities
        out.append(p)
    log(f"osm fuel: {len(out)}")
    return out


# ---------------------------------------------------------------------------
# Supermarkets
# ---------------------------------------------------------------------------

# alias -> (display brand, tier). Tier is the range a shop carries; see SupermarketTier.
SUPERMARKET_BRANDS = [
    (("woolworths", "countdown"), "Woolworths", "fullRange"),
    (("new world",), "New World", "fullRange"),
    (("pak'nsave", "paknsave", "pak n save", "pak'n save", "pak 'n save"), "PAK'nSAVE", "fullRange"),
    (("freshchoice", "fresh choice"), "FreshChoice", "fullRange"),
    (("supervalue", "super value"), "SuperValue", "fullRange"),
    (("four square", "foursquare"), "Four Square", "smallFormat"),
    (("on the spot",), "On the Spot", "smallFormat"),
    (("night 'n day", "night n day"), "Night 'n Day", "smallFormat"),
    (("bin inn",), "Bin Inn", "specialty"),
    (("tai ping",), "Tai Ping", "specialty"),
    (("farro fresh", "farro"), "Farro", "specialty"),
    (("reduced to clear",), "Reduced to Clear", "specialty"),
    (("costco",), "Costco", "specialty"),
    (("commonsense organics", "commonsense"), "Commonsense Organics", "specialty"),
    (("huckleberry",), "Huckleberry", "specialty"),
    (("goodfor",), "GoodFor", "specialty"),
    (("lim chhour",), "Lim Chhour", "specialty"),
    (("yogiji's food mart", "yogijis food mart", "yogiji"), "Yogiji's Food Mart", "specialty"),
    (("japan mart",), "Japan Mart", "specialty"),
    (("crackerjack",), "Crackerjack", "specialty"),
]
# Wikidata ids of the chains, for elements that carry brand:wikidata but no usable brand text.
SUPERMARKET_WIKIDATA = {
    "Q5176845": "Woolworths", "Q7012488": "New World", "Q5475558": "Four Square", "Q7125339": "PAK'nSAVE",
    "Q22271877": "FreshChoice", "Q7642080": "SuperValue", "Q110524077": "Bin Inn",
}
BRAND_TIER = {display: tier for _, display, tier in SUPERMARKET_BRANDS}
METRO = re.compile(r"\bmetro\b", re.I)
# Not supermarkets at all: electronics, stationery, liquor stores, takeaways.
NOT_SUPERMARKETS = re.compile(
    r"noel leeming|warehouse stationery|harvey norman|liquor|cellars|takeaways?\b|click\s*(?:&|\*|and)\s*(?:collect|connect)", re.I
)
# Specialty shops by what their name and tags say, first match wins: (category, pattern).
SPECIALTY: list[tuple[str, re.Pattern]] = [
    ("Clearance store", re.compile(r"reduced to clear|clearance|discounter|discount (house|warehouse)|crackerjack|outlet|frozen direct|bargain", re.I)),
    ("Bulk and refill", re.compile(r"bin inn|\bbulk\b|refill|goodfor|zero waste|package free", re.I)),
    ("Organic store", re.compile(r"organic|wholefoods|health (store|and)|commonsense|huckleberry|wild earth|realfood|wellbeing", re.I)),
    ("Indian grocer", re.compile(r"indian|india\b|desi\b|spice|bombay|punjab|apna|yogiji|shreeji|khyber|raghuveer|kwality|masala|sri lanka|lakdiv|halal", re.I)),
    ("Asian grocer", re.compile(
        r"asian|\basia\b|oriental|chinese|china|korea|japan|ramyun|tofu|\bh\.? ?mart\b|kosco|lianhua|dahua|yimai|tai ping|"
        r"lim chhour|gai lee|ings asian|mandarin|han yang|bok mart|yi cart|kabayan|pinoy|filipino|\bthai\b|indo ?kiwi|"
        r"sunson|hong ke long|bao ho|[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]", re.I)),
    ("International grocer", re.compile(r"persian|middle eastern|mediterranean|hesari|caspian|turkish|lebanese|african|ethnic|international|continental|russian|skazka|european|polish|fiji|pacific|samoan|tongan", re.I)),
    ("Fine food store", re.compile(r"farro|gastronome|\bdeli\b|delicatessen|cheese|vetro|artisan", re.I)),
    ("Fruit and vege", re.compile(r"\bfruit|\bveg(e|es|etables)?\b|produce|greengrocer|farm shop|farmers market|greenhouses?|paddock to pantry|farm to fork", re.I)),
    ("Warehouse club", re.compile(r"costco", re.I)),
]


def _supermarket_brand(*texts: str | None) -> str | None:
    for text in texts:
        if not text:
            continue
        t = text.lower()
        for aliases, display, _ in SUPERMARKET_BRANDS:
            if any(t == a or t.startswith(a + " ") or t.startswith(a + "'") for a in aliases):
                return display
    return None


def supermarket_tier(tags: dict, brand: str | None, raw_name: str | None) -> tuple[str, str | None]:
    """(tier, category) from brand, format and what the name and tags say the shop sells."""
    text = " ".join(filter(None, [raw_name, tags.get("brand"), tags.get("operator"), tags.get("description"), tags.get("official_name")]))
    lower = {k: (v or "").lower() for k, v in tags.items()}
    if brand in BRAND_TIER:
        tier = BRAND_TIER[brand]
        if tier == "fullRange" and any(METRO.search(tags.get(k) or "") for k in ("name", "branch", "official_name", "website")):
            return "smallFormat", None  # Woolworths Metro, New World Metro
        if tier == "specialty":
            return tier, next((c for c, pat in SPECIALTY if pat.search(text) or pat.search(brand)), None)
        return tier, None
    if lower.get("bulk_purchase") in ("yes", "only") or lower.get("zero_waste") in ("yes", "only"):
        return "specialty", "Bulk and refill"
    if lower.get("organic") == "only":
        return "specialty", "Organic store"
    for category, pattern in SPECIALTY:
        if pattern.search(text):
            return "specialty", category
    if lower.get("origin") or lower.get("cuisine"):
        return "specialty", "International grocer"
    return "smallFormat", None  # a general independent: a town's own supermarket or a superette


def supermarket_places() -> list[dict]:
    out = []
    for el in overpass.load("supermarket"):
        tags = el.get("tags", {})
        name = tag(tags, "name")
        brand_raw = tag(tags, "brand")
        if NOT_SUPERMARKETS.search(" ".join(filter(None, [name, brand_raw, tags.get("branch")]))):
            stats["supermarket_dropped_not_food"] += 1
            continue
        if (tags.get("access") or "").lower() in ("private", "no"):
            continue
        p = base(el, "supermarket")
        if not p:
            continue
        brand = (
            _supermarket_brand(brand_raw, name)
            or SUPERMARKET_WIKIDATA.get(tags.get("brand:wikidata") or "")
            or brand_raw
        )
        if not name and not brand:
            stats["supermarket_dropped_unnamed"] += 1
            continue
        tier, category = supermarket_tier(tags, brand, name)
        stats[f"supermarket_tier_{tier}"] += 1
        branch = tag(tags, "branch")
        if name and brand:
            nb = _supermarket_brand(name)
            if name.lower() == brand.lower():
                name = None
            elif nb == brand and brand == "Woolworths" and name.lower().startswith("countdown"):
                name = "Woolworths" + name[len("countdown"):]  # Countdown rebranded to Woolworths
        if not name and brand and branch and brand in BRAND_TIER:
            # "Woolworths" with branch "Albert Street" is "Woolworths Albert Street", which says
            # more than the generated "Woolworths Auckland".
            branch = re.sub(rf"^{re.escape(brand)}\s+", "", branch, flags=re.I)
            if tier == "smallFormat" and BRAND_TIER.get(brand) == "fullRange" and not METRO.search(branch):
                branch = f"Metro {branch}"  # say it is the small format: "Woolworths Metro Albert Street"
            name = f"{brand} {branch}"
            stats["supermarket_named_by_branch"] += 1
        p["name"] = name
        p["_name_template"] = brand
        p["brand"] = brand
        p["hours"] = tag(tags, "opening_hours")
        p["facilities"] = ["wheelchair"] if yes(tags.get("wheelchair")) else []
        p["supermarket"] = {"tier": tier, "category": category}
        out.append(p)
    log(f"osm supermarkets: {len(out)} ({Counter(p['supermarket']['tier'] for p in out)})")
    return out


# ---------------------------------------------------------------------------
# Toilets, showers, drinking water, dump stations
# ---------------------------------------------------------------------------

GENERIC_AMENITY_NAMES = re.compile(
    r"^(public\s+)?(toilets?|restrooms?|loos?|wc|showers?|cold shower|beach shower|drinking water( tap| fountain)?|"
    r"water( tap| fountain)?|fresh water|tap|dump station|dump|drinking fountain|fountain|superloo|exeloo)$",
    re.I,
)
NOT_PUBLIC = re.compile(
    r"not (available )?for (the )?public|only (open )?during (sports )?events|staff only|members only|"
    r"customers only|patrons only|residents only|out of order|permanently closed|demolished|removed",
    re.I,
)
AMENITY_KIND = {"toilets": "toilet", "shower": "shower", "drinking_water": "water", "sanitary_dump_station": "dumpStation"}
AMENITY_LABEL = {"toilet": "Public toilets", "shower": "Public showers", "water": "Drinking water", "dumpStation": "Dump station"}


def amenity_places() -> list[dict]:
    out = []
    for el in overpass.load("amen"):
        tags = el.get("tags", {})
        kind = AMENITY_KIND.get(tags.get("amenity"))
        if not kind:
            continue
        if tags.get("tourism") in ("camp_site", "caravan_site"):
            continue  # a campsite tagged with a facility amenity; the camp entry covers it
        access = (tags.get("access") or "").lower()
        customers_only = False
        if access in BLOCKED_ACCESS:
            if kind in ("dumpStation", "water") and access == "customers":
                # A dump station or tap at a service station or campground for its customers:
                # usable by a van that buys fuel or pays, so kept and labelled.
                customers_only = True
                stats[f"{kind}_kept_customers_only"] += 1
            else:
                stats[f"{kind}_dropped_access"] += 1
                continue
        if NOT_PUBLIC.search(" ".join(filter(None, [tags.get("name"), tags.get("description"), tags.get("note")]))):
            stats[f"{kind}_dropped_not_public"] += 1
            continue
        p = base(el, kind)
        if not p:
            continue
        name = tag(tags, "name")
        template = AMENITY_LABEL[kind]
        if name and GENERIC_AMENITY_NAMES.match(name):
            name = None
        elif name and (host := _match_brand(name)) and name.lower().strip() == host[2]:
            template = f"{template} at {host[0]}"  # a dump station named just "npd"
            name = None
        p["name"] = name
        p["_name_template"] = template
        p["hours"] = tag(tags, "opening_hours")
        fac: set[str] = set()
        notes = []
        fee = (tags.get("fee") or "").lower()
        if customers_only:
            notes.append("Customers only.")
        if kind == "toilet":
            fac.add("toilets")
            if yes(tags.get("drinking_water")):
                fac.add("drinkingWater")
            if (tags.get("shower") or "").lower() in ("yes", "hot", "cold"):
                fac.add("showers")
        elif kind == "shower":
            fac.add("showers")
            if yes(tags.get("hot_water")) or (tags.get("shower") or "").lower() == "hot":
                fac.add("hotShowers")
            if (tags.get("hot_water") or "").lower() == "no" or (tags.get("shower") or "").lower() == "cold":
                notes.append("Cold water only.")
        elif kind == "water":
            fac.add("drinkingWater")
            dw = (tags.get("drinking_water") or "").lower()
            if dw in ("boil", "untreated", "no"):
                fac.discard("drinkingWater")
                notes.append("Untreated water, boil before drinking.")
        elif kind == "dumpStation":
            fac.add("dumpStation")
            if yes(tags.get("water_point")) or yes(tags.get("drinking_water")):
                fac.add("drinkingWater")
        if yes(tags.get("wheelchair")):
            fac.add("wheelchair")
        if fee == "yes" or fee.startswith("$"):
            notes.append("Fee applies.")
        desc = truncate_sentences(clean_text(tags.get("description")), 160)
        if desc and not GENERIC_AMENITY_NAMES.match(desc.rstrip(".")) and desc != name:
            notes.append(desc)
        p["facilities"] = sorted(fac)
        p["note"] = " ".join(notes) or None
        out.append(p)
    log(f"osm top-ups: {Counter(p['kind'] for p in out)}")
    return out


# ---------------------------------------------------------------------------
# Camps
# ---------------------------------------------------------------------------

HOLIDAY_PARK_NAME = re.compile(
    r"holiday park|holiday resort|spa resort|top ?10|motor ?camp|camp ?ground|camping ground|"
    r"motor park|caravan park|campervan park|motorhome park|holiday camp|beach camp|leisure park|"
    r"kiwi holiday|tasman holiday",
    re.I,
)
# Words that make a place a campground whatever else its name says ("Blue Heron Motel and
# Campsite", "Hotel Hari Hari Campground", "Colac Bay Tavern & Holiday Park").
CAMPGROUND_WORDS = re.compile(
    r"holiday park|motor ?camp|camp ?ground|camping|camp ?site|caravan park|campervan park|motorhome park|"
    r"motor park|holiday camp|top ?10|camp\b",
    re.I,
)
# Places that let vans stay but are not campgrounds. Order matters: the first match wins.
VENUE_NAMES: list[tuple[str, re.Pattern]] = [
    ("carPark", re.compile(r"\bcar ?park\b|\bparking\b", re.I)),
    ("motel", re.compile(r"\bmotels?\b|motor inn|motor lodge", re.I)),
    ("hotel", re.compile(r"\bhotel\b", re.I)),
    ("pub", re.compile(r"\btavern\b|\bpub\b|brewpub|\binn\b|\bbar\b", re.I)),
    ("club", re.compile(r"\bclub\b|\brsa\b|bowling|golf course", re.I)),
    ("showground", re.compile(r"showground|\ba ?& ?p\b|racecourse|raceway", re.I)),
]
NOT_A_CLUB_CAMP = re.compile(r"naturist|nudist|sun club|caravan club|campers'? club|scout", re.I)
# Campervan rental depots mapped as caravan sites.
RENTAL_DEPOT = re.compile(r"^(escape campervans?|jucy|britz|maui|apollo|wicked campers|spaceships|mighty campers)\b", re.I)


def camp_venue(tags: dict, name: str | None) -> str | None:
    """What a camp is when it is not a campground: car park, motel, hotel, pub, club or showground."""
    lower = {k: (v or "").lower() for k, v in tags.items()}
    if lower.get("amenity") == "parking" or lower.get("parking"):
        return "carPark"
    if lower.get("amenity") in ("pub", "bar"):
        return "pub"
    if lower.get("tourism") in ("motel",):
        return "motel"
    if lower.get("tourism") == "hotel":
        return "hotel"
    if not name:
        return None
    for venue, pattern in VENUE_NAMES:
        if not pattern.search(name):
            continue
        if venue == "carPark":
            return venue  # "Ocean Beach Car Park Freedom Camping" is still a car park
        if CAMPGROUND_WORDS.search(name):
            return None
        if venue == "club" and NOT_A_CLUB_CAMP.search(name):
            return None
        return venue
    return None
NZMCA = re.compile(r"\bnzmca\b|new zealand motor caravan", re.I)
DOC_OPERATOR = re.compile(r"department of conservation|^doc$|\bdoc\b", re.I)
SELF_CONTAINED_ONLY = re.compile(
    r"(certified\s+)?self[\s-]*contained\s+(vehicles?\s+|campers?\s+|campervans?\s+|motorhomes?\s+)?only|"
    r"only\s+(for\s+)?(certified\s+)?self[\s-]*contained|must\s+be\s+(certified\s+)?self[\s-]*contained|"
    r"fully\s+self[\s-]*contained\s+(vehicles?\s+)?only|nzs\s*5465|"
    r"\b(?:csv|csc|cscv|scv)\s+(?:vehicles?\s+)?only\b|\bonly\s+(?:for\s+)?(?:csv|csc)\b",
    re.I,
)
FREEDOM_TEXT = re.compile(r"freedom\s*camp|\bfree\s+(self[\s-]*contained\s+)?camp|\(free\)", re.I)
SC_IN_NAME = re.compile(r"self[\s-]*contained|\bc?sc\b|\bc?sc-vehicles", re.I)
GENERIC_CAMP_WORDS = re.compile(
    r"\b(freedom|free|camping|camp|campsite|campground|spot|area|site|for|self|contained|vehicles?|only|"
    r"c?sc|overnight|parking|park|stay|spaces?|the|signs?|between|no|tents?|even|motorhomes?|campervans?|"
    r"certified|cars?|and|with|toilets?)\b|[^a-z]+",
    re.I,
)


def generic_camp_name(name: str) -> bool:
    """True when a camp name says only what it is ("Freedom Camping for Self Contained Vehicles")."""
    return GENERIC_CAMP_WORDS.sub("", name.lower()) == ""


NON_SC_WELCOME = re.compile(r"non[\s-]*self[\s-]*contained\s+(vehicles?\s+|campers?\s+)?(are\s+)?(welcome|allowed|permitted|ok)", re.I)


def parse_maxstay(v: str | None) -> int | None:
    if not v:
        return None
    m = re.match(r"^\s*(\d+)\s*(nights?|days?|n|d)?\s*$", v.lower())
    if not m:
        return None
    n = int(m.group(1))
    return n if 0 < n <= 365 else None


def _tidy_charge(v: str) -> str:
    v = re.sub(r"(\d+(?:\.\d{1,2})?)\s*NZD", r"$\1", v)
    v = re.sub(r"NZD\s*(\d)", r"$\1", v)
    v = re.sub(r"(?<![$\d.])(\d+(?:\.\d{1,2})?)\s*\$", r"$\1", v)  # "5$/night" -> "$5/night"
    v = re.sub(r"(?<=[-\u2013])\s*(?=\d)", "$", v) if re.match(r"^\$?\d", v) else v  # "45-$220" ranges
    v = re.sub(r"^(\d)", r"$\1", v)  # "45.00-$220.00" -> "$45.00-$220.00"
    v = re.sub(r"\$(\d+)\.00\b", r"$\1", v)
    v = re.sub(r"\s*;\s*", ", ", v).strip(" ,")
    return v


UNIT_WORDS = {
    "pp": "person", "person": "person", "adult": "adult", "child": "child", "night": "night", "site": "site",
    "vehicle": "vehicle", "hour": "hour", "hr": "hour", "h": "hour", "day": "day", "week": "week",
    "van": "vehicle", "car": "vehicle", "pitch": "site", "nightly": "night",
}


def parse_charge(v: str | None) -> str | None:
    """'15 NZD/night' -> '$15 per night', '5 NZD/hour' -> '$5 per hour', '15' -> '$15'.
    Falls back to the cleaned source text with currency tidied."""
    v = clean_text(v)
    if not v:
        return None
    if "AUD" in v or "USD" in v:
        return None  # mis-tagged currency; not worth showing
    parts = []
    for chunk in v.split(";"):
        m = re.match(
            r"^\s*(?:NZD\s*)?\$?\s*(\d+(?:\.\d{1,2})?)\s*(?:NZD|\$)?\s*(?:/|per\s+|a\s+)?\s*([a-z /]*)$", chunk.strip(), re.I
        )
        if not m:
            return _tidy_charge(v)
        amount = m.group(1)
        if amount.endswith(".00"):
            amount = amount[:-3]
        raw_units = [u for u in re.split(r"\s*/\s*|\s+per\s+|\s+", m.group(2).strip().lower()) if u and u not in ("nzd", "a", "per")]
        if any(u not in UNIT_WORDS for u in raw_units):
            return _tidy_charge(v)
        units = [UNIT_WORDS[u] for u in raw_units]
        parts.append(f"${amount}" + "".join(f" per {u}" for u in units))
    return ", ".join(parts) if parts else v


def is_parking_charge(cost: str | None) -> bool:
    """True when a charge is for parking by the hour or the day, not for a night."""
    return bool(cost and re.search(r"per (hour|minute)|/h\b|\bhourly\b", cost, re.I))


NIGHTLY_IN_TEXT = [
    # "($30)" or "$30" in a sentence about overnight stays
    re.compile(r"overnight[^.]*?\$\s?(\d+(?:\.\d{1,2})?)", re.I),
    # "$10 a night", "$10/night", "$10 per night", "10$/night", "10 dollars a night", "pitch $10"
    re.compile(r"\$\s?(\d+(?:\.\d{1,2})?)\s*(?:/|per|a)\s*night", re.I),
    re.compile(r"(\d+(?:\.\d{1,2})?)\s*(?:\$|nzd|dollars?)\s*(?:/|per|a)\s*night", re.I),
    re.compile(r"\b(?:pitch|site|night)\s*:?\s*\$\s?(\d+(?:\.\d{1,2})?)", re.I),
]


def nightly_from_text(text: str | None) -> str | None:
    """A nightly price stated in free text ("Overnight parking for CSV only ($30)",
    "10 dollars a night"), as "$30 per night". Nil when none is stated clearly."""
    if not text:
        return None
    for pattern in NIGHTLY_IN_TEXT:
        m = pattern.search(text)
        if m:
            amount = m.group(1)
            if amount.endswith(".00"):
                amount = amount[:-3]
            return f"${amount} per night"
    return None


def camp_cost(tags: dict, fee_raw: str, desc: str | None) -> str | None:
    """The truthful cost line for a camp: the nightly price first when one is known."""
    charge = parse_charge(tags.get("charge")) or (parse_charge(tags.get("fee")) if fee_raw.startswith("$") else None)
    stated = nightly_from_text(" ".join(filter(None, [desc, tags.get("note")])))
    if charge and is_parking_charge(charge):
        stats["camp_cost_hourly_parking"] += 1
        return f"{stated}, day parking {charge}" if stated else charge
    return charge or stated


def camp_facilities(tags: dict) -> set[str]:
    fac: set[str] = set()
    lower = {k: (v or "").lower() for k, v in tags.items()}
    if lower.get("toilets") in ("yes", "separate"):
        fac.add("toilets")
    if lower.get("drinking_water") == "yes":
        fac.add("drinkingWater")
    sh = lower.get("shower")
    if sh in ("yes", "hot", "cold"):
        fac.add("showers")
    if sh == "hot":
        fac.add("hotShowers")
    if lower.get("sanitary_dump_station") in ("yes", "customers"):
        fac.add("dumpStation")
    if lower.get("power_supply") in ("yes", "free") or (lower.get("capacity:powered") or "0") not in ("0", "no"):
        fac.add("power")
    if lower.get("kitchen") == "yes":
        fac.add("kitchen")
    if lower.get("washing_machine") == "yes":
        fac.add("laundry")
    if lower.get("internet_access") in ("wlan", "yes", "wifi"):
        fac.add("wifi")
    if lower.get("dog") in ("yes", "leashed", "unleashed"):
        fac.add("dogsAllowed")
    if lower.get("wheelchair") in ("yes", "designated"):
        fac.add("wheelchair")
    if lower.get("waste_disposal") == "yes" or lower.get("waste_basket") == "yes":
        fac.add("rubbish")
    return fac


def _int(v: str | None) -> int | None:
    if v and re.match(r"^\d+$", v.strip()):
        n = int(v.strip())
        return n if n > 0 else None
    return None


def camp_places() -> list[dict]:
    """OSM camps after vehicle-access and junk filtering. Each carries `_tags` for merging."""
    out = []
    for el in overpass.load("camps"):
        tags = el.get("tags", {})
        lower = {k: (v or "").lower() for k, v in tags.items()}
        name = tag(tags, "name")
        text_id = " ".join(filter(None, [name, tags.get("operator"), tags.get("brand")]))
        is_nzmca = bool(NZMCA.search(text_id))
        access = lower.get("access", "")
        if access in ("private", "no", "permit") or (access == "members" and not is_nzmca):
            stats["camp_dropped_access"] += 1
            continue
        if lower.get("group_only") == "yes":
            stats["camp_dropped_group_only"] += 1
            continue
        if lower.get("backcountry") == "yes":
            stats["camp_dropped_backcountry"] += 1
            continue
        if lower.get("caravans") == "no" and lower.get("motorhome") != "yes":
            stats["camp_dropped_no_vehicles"] += 1
            continue
        if lower.get("motor_vehicle") == "no":
            stats["camp_dropped_no_vehicles"] += 1
            continue
        if name and RENTAL_DEPOT.match(name) and not ({"fee", "charge", "toilets", "capacity"} & set(tags)):
            stats["camp_dropped_rental_depot"] += 1
            continue
        p = base(el, "camp")
        if not p:
            continue

        fee_raw = lower.get("fee", "")
        if fee_raw in ("no", "no;donation", "donation"):
            fee = "free"
        elif fee_raw in ("yes", "varies", "interval") or fee_raw.startswith("$"):
            fee = "paid"
        else:
            fee = "unknown"
        is_doc = bool(DOC_OPERATOR.search(tags.get("operator") or "")) or "ref:doc" in tags
        desc_text = tags.get("description") or ""
        says_freedom = bool(FREEDOM_TEXT.search(name or "") or FREEDOM_TEXT.search(desc_text))
        if is_nzmca:
            ctype = "nzmca"
        elif says_freedom and fee != "paid":
            ctype = "freedom"
            fee = "free"
        elif is_doc:
            ctype = "doc"
        elif (name and HOLIDAY_PARK_NAME.search(name)) or (
            fee == "paid"
            and (
                lower.get("power_supply") in ("yes", "free")
                or lower.get("reservation") in ("required", "yes", "recommended")
                or lower.get("cabins") == "yes"
                or lower.get("tourism") == "caravan_site"
            )
        ):
            ctype = "holidayPark"
            if fee == "unknown":
                fee = "paid"
        elif fee == "free":
            ctype = "freedom"
        else:
            ctype = "other"
        venue = camp_venue(tags, name) if ctype in ("holidayPark", "other", "freedom") else None
        if venue and ctype == "holidayPark":
            # A car park, motel, pub or club with van sites is a real option, not a holiday park.
            ctype = "other"
            stats[f"camp_venue_not_holiday_park_{venue}"] += 1
        if venue and venue != "carPark" and fee == "unknown" and ctype == "other":
            fee = "paid"  # motels, pubs and clubs charge for a van site

        if name and generic_camp_name(name):
            p["_name_template"] = "Freedom camping" if ctype == "freedom" else "Campsite"
            name = None
        if not name and p.get("_name_template"):
            p["name"] = None
        elif not name:
            real_tags = {"toilets", "drinking_water", "caravans", "motorhome", "maxstay", "description", "capacity", "capacity:caravans", "sanitary_dump_station", "fee"}
            if ctype == "freedom" and len(real_tags & set(tags)) >= 2:
                p["_name_template"] = "Freedom camping"
                p["name"] = None
            else:
                stats["camp_dropped_unnamed"] += 1
                continue
        else:
            p["name"] = name

        desc = clean_text(tags.get("description"))
        camp = {"type": ctype, "fee": fee}
        if venue:
            camp["venue"] = venue
            stats[f"camp_venue_{venue}"] += 1
        cost = camp_cost(tags, fee_raw, desc)
        if cost:
            camp["costText"] = cost
            if fee == "unknown":
                camp["fee"] = "paid"
        sc = lower.get("self_contained") or lower.get("self_contained_only")
        if sc in ("yes", "only", "required"):
            camp["selfContainedOnly"] = True
        elif sc == "no":
            camp["selfContainedOnly"] = False
        elif desc and SELF_CONTAINED_ONLY.search(desc):
            camp["selfContainedOnly"] = True
        elif SC_IN_NAME.search(tags.get("name") or ""):
            camp["selfContainedOnly"] = True
        elif desc and NON_SC_WELCOME.search(desc):
            camp["selfContainedOnly"] = False
        ms = parse_maxstay(tags.get("maxstay"))
        if ms:
            camp["maxStayNights"] = ms
        res = lower.get("reservation")
        if res == "required":
            camp["bookingRequired"] = True
        elif res == "no":
            camp["bookingRequired"] = False
        if ctype == "doc" and lower.get("camp_site") in ("basic", "standard", "serviced", "scenic"):
            camp["docCategory"] = lower["camp_site"].capitalize()
        sites = _int(tags.get("capacity:caravans")) or _int(tags.get("capacity"))
        if sites:
            camp["sites"] = sites
        p["camp"] = camp
        p["brand"] = "NZMCA" if is_nzmca else None
        p["hours"] = tag(tags, "opening_hours") if lower.get("opening_hours") not in ("24/7",) else None
        p["facilities"] = sorted(camp_facilities(tags))
        p["note"] = truncate_sentences(desc)
        p["_tags"] = tags
        p["_ref_doc"] = clean_text(tags.get("ref:doc"))
        out.append(p)
    log(f"osm camps kept: {len(out)} ({Counter(p['camp']['type'] for p in out)}); drops {dict((k, v) for k, v in stats.items() if k.startswith('camp_'))}")
    return out
