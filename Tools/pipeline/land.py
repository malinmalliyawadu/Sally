"""Builds the land layer the app draws its maps from, into App/Resources/Land/.

    python3 Tools/pipeline/land.py

heights.bin (cleaned heights), water.bin (signed distance to the sea and lake edges),
lines.bin (state highways, main roads, major rivers) and peaks.json (named peaks by
prominence). The formats are described in README.md. Everything comes from the cache
(.cache/terrain and .cache/overpass); terrain.py and land_osm.py fetch it when it is missing.
Output is deterministic and each file is written atomically.
"""

from __future__ import annotations

import time

import land_heights
import land_lines
import land_peaks
import land_water
from common import RESOURCES_DIR, log
from land_geo import write_atomic

OUT_DIR = RESOURCES_DIR / "Land"


def main() -> None:
    started = time.time()
    if not land_heights.RAW.exists():
        import terrain

        terrain.build()

    log("land: water")
    water = land_water.build()
    tiles = land_water.sdf_tiles(water)
    write_atomic(OUT_DIR / "water.bin", land_water.encode(tiles))

    log("land: heights")
    h = land_heights.load_raw()
    land_heights.clean(h, water.land)
    levels = land_heights.settle_water(h, water)
    log("  lake levels: " + ", ".join(f"{name} {level:.0f} m" for name, level in levels[:5]))
    write_atomic(OUT_DIR / "heights.bin", land_heights.encode(h))

    log("land: peaks")
    write_atomic(OUT_DIR / "peaks.json", land_peaks.encode(land_peaks.build(h)))

    log("land: lines")
    write_atomic(OUT_DIR / "lines.bin", land_lines.encode(land_lines.build()))

    for name in ("heights.bin", "water.bin", "lines.bin", "peaks.json"):
        log(f"  {name}: {(OUT_DIR / name).stat().st_size / 1e6:.2f} MB")
    log(f"land: done in {time.time() - started:.0f} s")


if __name__ == "__main__":
    main()
