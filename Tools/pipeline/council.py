"""Council freedom camping open data (CC BY 4.0, via data.govt.nz). Permitted sites only.

Each layer has its own field names, so each has its own small parser. A layer is used only
when its permitted sites can be told apart from prohibited ones without guessing.
"""

from __future__ import annotations

import re

from common import BROWSER_UA, centroid, clean_text, fetch_json, in_nz, log

LAYERS = {
    "gisborne": "https://geoportal-gizzy.opendata.arcgis.com/api/download/v1/items/57242f229e6c4d099e1497ca5d47382e/geojson?layers=0",
    "marlborough": "https://gis.marlborough.govt.nz/server/rest/services/OpenData/OpenData2/MapServer/8/query?where=1%3D1&outFields=*&outSR=4326&f=geojson",
    "waikato-colab": "https://data-waikatolass.opendata.arcgis.com/api/download/v1/items/affec209982c4f15b50fe63b2d43ea8b/geojson?layers=0",
    "npdc": "https://geohub.npdc.govt.nz/api/download/v1/items/06ae5e511bc64db5a6644a3a9c139785/geojson?layers=0",
}

report: dict[str, str] = {}

NUMBER_WORDS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7}


def _num(word: str) -> int | None:
    return int(word) if word.isdigit() else NUMBER_WORDS.get(word.lower())


def _bullets(text: str | None) -> list[str]:
    if not text:
        return []
    parts = re.split(r"\s*[••]\s*", text.replace("\t", " "))
    return [clean_text(p).rstrip(".") for p in parts if clean_text(p)]


def _place(pid: str, name: str, lat: float, lon: float, camp: dict, note: str | None, website: str | None = None) -> dict:
    return {
        "id": pid,
        "kind": "camp",
        "name": name,
        "lat": round(lat, 6),
        "lon": round(lon, 6),
        "website": website,
        "facilities": [],
        "camp": camp,
        "note": note,
        "source": "council",
    }


def _load(key: str) -> list[dict] | None:
    try:
        data = fetch_json(LAYERS[key], namespace="council", user_agent=BROWSER_UA)
    except RuntimeError as exc:
        report[key] = f"skipped: download failed ({exc})"
        return None
    feats = data.get("features")
    if not feats:
        report[key] = "skipped: no features"
        return None
    return feats


def gisborne() -> list[dict]:
    """Tairāwhiti Freedom Camping Locations 2021 (points)."""
    feats = _load("gisborne")
    if feats is None:
        return []
    out = []
    for f in feats:
        p = f["properties"]
        cls = (p.get("Class") or "").strip()
        if cls not in ("Restricted", "Restricted Seasonal"):
            continue
        name = clean_text(p.get("NAME"))
        c = centroid(f.get("geometry") or {})
        if not name or not c or not in_nz(*c):
            continue
        bullets = _bullets(p.get("Details"))
        text = " ".join(bullets)
        camp: dict = {"type": "freedom", "fee": "free"}
        if re.search(r"self[\s-]*contained", text, re.I):
            camp["selfContainedOnly"] = True
        m = re.search(r"(\w+) nights? max", text, re.I)
        if m and _num(m.group(1)):
            camp["maxStayNights"] = _num(m.group(1))
        m = re.search(r"(\d+) parks", text)
        if m:
            camp["sites"] = int(m.group(1))
        notes = [b for b in bullets if not re.match(r"^\d+ parks$", b) and not re.search(r"nights? max", b)]
        notes = [re.sub(r"Self-contained vehicles only, must clearly display NZS5465:2001 certification", "Certified self-contained vehicles only", b) for b in notes]
        if (p.get("SubClass") or "").strip() == "Winter Only":
            notes.insert(0, "Winter only")
        note = ". ".join(notes) + "." if notes else None
        note = (note + " " if note else "") + "Gisborne District Council data, 2021."
        out.append(_place(f"council:gisborne-{p['FID']}", name, c[0], c[1], camp, note))
    report["gisborne"] = f"used: {len(out)} restricted or seasonal sites (Tairawhiti Freedom Camping Locations 2021); closed and prohibited entries skipped"
    return out


def marlborough() -> list[dict]:
    feats = _load("marlborough")
    if feats is None:
        return []
    out = []
    for f in feats:
        p = f["properties"]
        name = clean_text(p.get("Name"))
        c = centroid(f.get("geometry") or {})
        if not name or not c or not in_nz(*c) or (p.get("Type") or "") == "Prohibited":
            continue
        camp: dict = {"type": "freedom", "fee": "free"}
        if p.get("FullySelfContainedVehicles") == "Yes" and p.get("NonSelfContainedVehicles") == "No":
            camp["selfContainedOnly"] = True
        elif p.get("NonSelfContainedVehicles") == "Yes":
            camp["selfContainedOnly"] = False
        if isinstance(p.get("NightsAllowed"), int) and p["NightsAllowed"] > 0:
            camp["maxStayNights"] = p["NightsAllowed"]
        if isinstance(p.get("SpacesAvailable"), int) and p["SpacesAvailable"] > 0:
            camp["sites"] = p["SpacesAvailable"]
        notes = []
        cond = clean_text(p.get("Conditions"))
        if cond:
            notes.append(cond.rstrip(".") + ".")
        times = clean_text(p.get("PermittedTimes"))
        if times and times.lower() != "all":
            notes.append(f"Camping hours {times}.")
        notes.append("Marlborough District Council data.")
        out.append(_place(f"council:marlborough-{p['OBJECTID']}", name, c[0], c[1], camp, " ".join(notes)))
    report["marlborough"] = f"used: {len(out)} restricted sites (Freedom Camping Sites)"
    return out


def waikato_colab() -> list[dict]:
    """Waikato LASS shared layer. Hauraki and Waikato District entries are labelled clearly.

    Thames-Coromandel entries use undocumented numeric codes (Type '3', Restriction 0/1/2)
    and several are areas the TCDC bylaw prohibits, so they are skipped rather than guessed.
    """
    feats = _load("waikato-colab")
    if feats is None:
        return []
    out = []
    skipped_tcdc = 0
    for f in feats:
        p = f["properties"]
        council = p.get("Council") or ""
        ftype = (p.get("Type") or "").strip()
        if council.startswith("Thames"):
            skipped_tcdc += 1
            continue
        if ftype not in ("One Night Stay", "Two Night Stay", "Restricted", "Non Self Contained"):
            continue
        c = centroid(f.get("geometry") or {})
        if not c or not in_nz(*c):
            continue
        name = clean_text(p.get("Name"))
        location = clean_text(p.get("Location"))
        desc = clean_text(p.get("Descriptio"))
        org = {"HaurakiDC": "hauraki", "WaikatoDC": "waikato-district"}.get(council)
        if not org:
            continue
        if not name:
            # Hauraki often puts the site in the description ("HDC Carpark behind Waihi Fire Station").
            if desc and len(desc) <= 60 and not re.search(r"\.\s|maximum|open to", desc, re.I):
                name = re.sub(r"^HDC\s+", "", desc)
                desc = None
            else:
                name = None
        camp: dict = {"type": "freedom", "fee": "free"}
        if ftype == "One Night Stay":
            camp["maxStayNights"] = 1
        elif ftype == "Two Night Stay":
            camp["maxStayNights"] = 2
        m = re.search(r"(?:restricted to|maximum of)\s+(\w+)[\s-]nights?", desc or "", re.I)
        if m and _num(m.group(1)):
            camp["maxStayNights"] = _num(m.group(1))
        if ftype == "Non Self Contained" or re.search(r"open to all vehicles", desc or "", re.I):
            camp["selfContainedOnly"] = False
        m = re.search(r"(\d+) parks", desc or "")
        if m:
            camp["sites"] = int(m.group(1))
        council_name = {"hauraki": "Hauraki District Council", "waikato-district": "Waikato District Council"}[org]
        note = (desc.rstrip(".") + ". " if desc else "") + f"{council_name} data."
        place = _place(f"council:{org}-{p['OneViewID']}", name or "", c[0], c[1], camp, note, clean_text(p.get("WebPage")))
        if not name:
            place["name"] = None
            place["_name_template"] = "Freedom camping"
            if location:
                place["locality"] = location
        out.append(place)
    report["waikato-colab"] = (
        f"used: {len(out)} Hauraki and Waikato District permitted sites; skipped {skipped_tcdc} "
        "Thames-Coromandel features (undocumented numeric Type/Restriction codes, some are prohibited areas)"
    )
    return out


def npdc() -> list[dict]:
    feats = _load("npdc")
    if feats is None:
        return []
    out = []
    for f in feats:
        p = f["properties"]
        if (p.get("Type") or "") != "Restricted" or (p.get("Status") or "") != "Operative":
            continue
        name = clean_text(re.sub(r"\s*\((restricted|banned)\)\s*$", "", p.get("Label") or "", flags=re.I))
        c = centroid(f.get("geometry") or {})
        if not name or not c or not in_nz(*c):
            continue
        desc = clean_text(p.get("Description")) or ""
        camp: dict = {"type": "freedom", "fee": "free"}
        if re.search(r"without toilets are welcome", desc, re.I):
            camp["selfContainedOnly"] = False
        if re.search(r"up to 24 hours", desc, re.I):
            camp["maxStayNights"] = 1
        m = re.search(r"\b(\w+) parking spaces", desc, re.I)
        if m and _num(m.group(1)):
            camp["sites"] = _num(m.group(1))
        note = "Six spaces reserved for vehicles that are not self-contained, up to 24 hours. New Plymouth District Council data."
        if not camp.get("sites"):
            note = "New Plymouth District Council data."
        out.append(_place(f"council:npdc-{p['OBJECTID']}", name, c[0], c[1], camp, note))
    report["npdc"] = f"used: {len(out)} restricted sites (NPDC Policy: Bylaws - Freedom Camping (centroid)); prohibited entries skipped"
    return out


def load() -> list[dict]:
    places = gisborne() + marlborough() + waikato_colab() + npdc()
    report.setdefault(
        "gisborne-current",
        "skipped: the current Gisborne 'Permitted Freedom Camping Locations/Areas' FeatureServer layers return 0 features",
    )
    report.setdefault("christchurch", "skipped by design: management zone polygon, not a list of sites")
    for k, v in report.items():
        log(f"council {k}: {v}")
    return places
