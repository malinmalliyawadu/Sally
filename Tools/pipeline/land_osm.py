"""OpenStreetMap inputs for the land layer: coastline, lakes, rivers, main roads and peaks.

Each is one Overpass query with full geometry, cached by overpass.py as
.cache/overpass/land_<name>.json, so a clean checkout refetches them and a rebuild never does.
"""

from __future__ import annotations

import overpass

BBOX = overpass.BBOX

# Not river, canal, stream or pond: those are lines or too small for the land layer.
_STILL_WATER = '["natural"="water"]["name"]["water"!~"^(river|canal|stream|pond|wastewater)$"]'

QUERIES = {
    "coast": 'way["natural"="coastline"];out ids geom;',
    "roads": 'way["highway"~"^(motorway|trunk|primary|secondary)$"];out tags geom;',
    "lakes": f"(way{_STILL_WATER};relation{_STILL_WATER};);out geom;",
    "rivers": 'way["waterway"="river"]["name"];out tags geom;',
    "peaks": 'node["natural"~"^(peak|volcano)$"]["name"]["ele"];out;',
}


def query_text(name: str) -> str:
    return f"[out:json][timeout:400]{BBOX};{QUERIES[name]}"


def load(name: str) -> list[dict]:
    return overpass.load(f"land_{name}", query_text(name))
