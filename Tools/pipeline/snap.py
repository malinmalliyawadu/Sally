"""Snap Fitness NZ clubs from the club list embedded in snapfitness.com/nz/gyms."""

from __future__ import annotations

import json
import re

from common import BROWSER_UA, clean_text, fetch, in_nz, log

URL = "https://www.snapfitness.com/nz/gyms"


def _validate(body: str) -> None:
    if body.count("urlPath") < 20:
        raise ValueError("Snap gyms page did not contain the club list")


def load() -> list[dict]:
    body = fetch(URL, user_agent=BROWSER_UA, validate=_validate)
    text = body.replace('\\"', '"').replace("\\\\", "\\")
    decoder = json.JSONDecoder()
    clubs: dict[int, dict] = {}
    for m in re.finditer(r'\{"id":\d+,"name":"', text):
        try:
            obj, _ = decoder.raw_decode(text, m.start())
        except json.JSONDecodeError:
            continue
        props = obj.get("customProperties") or {}
        contact = props.get("contactDetails")
        if not isinstance(contact, dict) or not str(obj.get("urlPath", "")).startswith("/gyms/"):
            continue
        if (contact.get("country") or "New Zealand") != "New Zealand":
            continue
        clubs[obj["id"]] = obj

    places = []
    for cid, obj in sorted(clubs.items()):
        props = obj["customProperties"]
        contact = props["contactDetails"]
        try:
            lat, lon = float(props["latitude"]), float(props["longitude"])
        except (KeyError, TypeError, ValueError):
            log(f"  snap: no coordinates for {obj.get('name')}")
            continue
        if not in_nz(lat, lon):
            log(f"  snap: {obj.get('name')} outside NZ, skipped")
            continue
        name = clean_text(obj["name"]) or ""
        # Some club names already carry the brand ("Snap Fitness Bush Inn - Riccarton").
        name = re.sub(r"^snap\s*fitness\s*", "", name, flags=re.I).strip(" -")
        city = clean_text(contact.get("city"))
        locality = city.split(",")[0].strip() if city else None
        address = clean_text(" ".join(filter(None, [contact.get("address"), contact.get("address2")])))
        places.append(
            {
                "id": f"snap:{cid}",
                "kind": "gym",
                "name": f"Snap Fitness {name}",
                "brand": "Snap Fitness",
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "address": address,
                "locality": locality,
                "region": clean_text(contact.get("state")),
                "phone": clean_text(contact.get("phone")),
                "website": "https://www.snapfitness.com/nz" + obj["urlPath"],
                "hours": "24/7",
                "facilities": ["showers", "toilets"],
                "gym": {"chain": "snap", "access24h": True},
                "source": "snap",
            }
        )
    log(f"snap: {len(places)} clubs")
    return places
