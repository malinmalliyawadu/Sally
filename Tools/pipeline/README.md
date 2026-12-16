# Sally data pipeline

Builds the offline New Zealand dataset the app ships with:

- `App/Resources/places.json`: a `PlacesFile` (gyms, camps, supermarkets, fuel, toilets, showers, dump stations, drinking water)
- `App/Resources/towns.json`: a `TownsFile` (gazetteer for "Near X" labels and planning)
- `App/Resources/discover.json`: a `PlacesFile` of things worth seeing for the Discover tab (walks, viewpoints, waterfalls, hot pools, beaches, swimming spots, sights), each with a `sight` block and a notability score
- `App/Resources/Land/`: the land layer the maps are drawn from: `heights.bin`, `water.bin`, `lines.bin` and `peaks.json` (see "Land layer" below)

The schema is `Packages/SallyCore/Sources/SallyCore/Models.swift`. JSON keys are spelled exactly as the Swift properties, optional fields are omitted when unknown, and enums use their raw strings.

## Run

```bash
python3 Tools/pipeline/build.py            # rebuild from the cache (about 2 s)
python3 Tools/pipeline/build.py --refresh  # refetch every source, then rebuild
python3 Tools/pipeline/build.py --discover-only  # rebuild discover.json only
python3 Tools/pipeline/validate.py         # schema, bounds, duplicates, counts, spot checks
python3 Tools/pipeline/terrain.py          # fetch the elevation tiles if missing, join them into the height grid
python3 Tools/pipeline/land.py             # build App/Resources/Land from the cache (about 1.5 min)
python3 Tools/pipeline/validate.py --land  # read the land files back and check them
python3 Tools/pipeline/land_preview.py <dir> [region ...]  # PNG previews of the land layer, for checking by eye
```

Python 3.10 or later, standard library only. Every raw response is cached under `Tools/pipeline/.cache/` (git-ignored), so a rebuild never touches the network. With `--refresh`, a source that fails after retries falls back to its cached copy with a warning, so a busy Overpass server does not break a build. Output is deterministic: the same cache always gives byte-identical files.

`validate.py` reads the field names, optionality and enum raw values straight out of `Models.swift`, so it fails when the schema and the data drift apart. It also checks unique ids, NZ bounds, sorted unique facilities, no empty strings, no markup or HTML entities, no em dashes, per-kind count ranges, no same-kind same-name places within 30 m, and spot checks (Snap Timaru, CityFitness Thorndon, at least 40 NZMCA parks, at least 150 DOC camps, discount fuel brands, macrons intact).

## Modules

| File | Does |
|---|---|
| `common.py` | cached HTTP with retries and backoff, geometry (haversine, grid index, centroids, NZTM2000 to WGS84), text cleanup |
| `overpass.py` | one Overpass query per category, cached as `.cache/overpass/<name>.json` |
| `snap.py` | Snap Fitness clubs from the Next.js payload on snapfitness.com/nz/gyms |
| `cityfitness.py` | CityFitness clubs: sitemap, then each club page (coordinates, address, phone, club and staffed hours) |
| `doc.py` | DOC campsites (ArcGIS FeatureServer) and DOC restricted freedom camping sites |
| `council.py` | council freedom camping layers, one small parser per layer |
| `osm_places.py` | OSM fuel, supermarkets, toilets, showers, water, dump stations and camps |
| `towns.py` | gazetteer from OSM place nodes, region membership, nearest-locality lookups |
| `doc_walks.py` | DOC walks: walking experiences, track lines (length, trailhead) and track segments (dogs, one way / return / loop) |
| `discover.py` | OSM sights, walking routes, notability, de-duplication for discover.json |
| `wiki.py` | Wikidata sitelink counts and English Wikipedia title matches, cached as small JSON under `.cache/wiki/` |
| `photos.py` | openly licensed Wikimedia Commons photos for the best places in discover.json, run on its own after `build.py` |
| `names.py` | name cleaning for every source: addresses, codes, rules and type words out of names, case fixes |
| `build.py` | merges and de-duplicates, names unnamed places, writes the files |
| `validate.py` | checks the output, including an independent reader for the land layer's binary files |
| `png.py` | a tiny PNG reader (8-bit RGB and RGBA) and writer, standard library only |
| `terrain_fetch.py` | fetches the zoom 10 Terrarium elevation tiles that hold land (probing zoom 8 first) |
| `terrain.py` | joins them into the zoom 9 height grid `.cache/terrain/heights-z9.raw` |
| `land.py` | builds the land layer: water, then heights, peaks and lines, each file written atomically |
| `land_geo.py` | grid projection, joining ways end to end, Douglas-Peucker, scanline fill, atomic writes |
| `land_osm.py` | the land layer's Overpass queries (coastline, lakes, rivers, main roads, peaks) |
| `land_water.py` | coastline and lake polygons, land mask, signed distance field, `water.bin` |
| `land_heights.py` | spike and hole removal, sea level, flat lakes, `heights.bin` |
| `land_lines.py` | state highways, main roads and major rivers, `lines.bin` |
| `land_peaks.py` | named peaks ranked by prominence, `peaks.json` |
| `land_preview.py` | PNG previews of the built land layer |

## Sources and licences

| Source | What | Licence |
|---|---|---|
| OpenStreetMap via overpass-api.de | camps, fuel, supermarkets, toilets, showers, water, dump stations, towns, regions | ODbL, "OpenStreetMap contributors" |
| DOC Campsites Open Data (ArcGIS) | vehicle-accessible DOC campsites | CC BY 4.0, Department of Conservation |
| DOC Freedom Camping Sites (data.govt.nz) | restricted DOC freedom camping sites | CC BY 4.0, Department of Conservation |
| Gisborne District Council | Tairāwhiti Freedom Camping Locations 2021 | CC BY 4.0 |
| Marlborough District Council | Freedom Camping Sites | CC BY 4.0 (data.govt.nz) |
| Waikato LASS colab layer | Hauraki and Waikato District permitted sites | CC BY 4.0 |
| New Plymouth District Council | Bylaws - Freedom Camping (centroid) | CC BY 4.0 |
| DOC Walking and Tramping Experiences (ArcGIS `DOC_Walking_Experiences`) | walk names, introductions, difficulty, completion time, DOC page links | CC BY 4.0, Department of Conservation |
| DOC Website Walking and Tramping Lines (ArcGIS `DOC_WebsiteWalkingandTrampingLns_DTO`) | track length and ends (trailheads) | CC BY 4.0, Department of Conservation |
| DOC Tracks (ArcGIS `DOC_Tracks_Open_Data`) | dog rules, one way / return / loop | CC BY 4.0, Department of Conservation |
| OpenStreetMap via overpass-api.de | viewpoints, waterfalls, hot pools, beaches, swimming spots, sights, walking routes | ODbL, "OpenStreetMap contributors" |
| Wikidata API | number of Wikipedia articles per item (a count only) | CC0 |
| Wikimedia Commons | photos of places, with photographer, licence and file page | CC0, public domain, CC BY or CC BY-SA, per photo in `photos.json` |
| English Wikipedia API | article titles, coordinates and Wikidata ids (no text) | facts only; article text is CC BY-SA and is not copied |
| AWS Open Data Terrain Tiles (Terrarium, zoom 10) | heights | see below |
| OpenStreetMap via overpass-api.de | coastline, lakes, rivers, state highways and main roads, named peaks (land layer) | ODbL, "OpenStreetMap contributors" |
| snapfitness.com/nz | Snap Fitness club list | club facts from the chain's own site |
| cityfitness.co.nz | CityFitness club pages | club facts from the chain's own site |

Gyms come only from the two chains' own sites. OSM gyms are never used.

The elevation tiles are the AWS Open Data Terrain Tiles (Mapzen / Tilezen joerd). That dataset asks for this attribution, which the app's credits must carry: "Terrain Tiles: Mapzen, with data from LINZ (Land Information New Zealand, CC BY 4.0), SRTM and GMTED2010 (USGS), ETOPO1 (NOAA) and others", per https://github.com/tilezen/joerd/blob/master/docs/attribution.md. In New Zealand the dataset draws on LINZ's elevation data.

## Rules worth knowing

- **Ids** are stable `<source>:<ref>`: `osm:n123` / `osm:w123` / `osm:r123`, `doc:<FlocID>` for campsites and `doc:<Functional_Location>` for DOC freedom sites, `snap:<id>`, `cityfitness:<slug>` (`simplicity-<slug>` for Simplicity), `council:<org>-<feature id>`. If one OSM element yields two kinds, the second gets a `-<kind>` suffix.
- **Camps** are vehicle-accessible only. DOC campsites must be OPEN and list Car, Campervan or Caravan access; Great Walk and Backcountry sites are dropped. OSM camps drop `backcountry=yes`, `caravans=no`, `group_only=yes`, `access=private|no|permit`, and `members` unless NZMCA. Unnamed OSM camps are kept only when they are free and carry real tags, named "Freedom camping, <street or locality>".
- **Camp type**: NZMCA by name or operator; freedom when the name or description says freedom camping and no fee is tagged; DOC by operator or `ref:doc`; holiday park by name (Holiday Park, Holiday Resort, Spa Resort, Top 10, Motor Camp, Motor Lodge, Campground, Camping Ground, Motorhome Park...), fee paid when unknown, or paid with power, reservations, cabins or `tourism=caravan_site`; freedom when `fee=no`; else other.
- **Merging**: OSM `ref:doc` is the DOC asset number, which the DOC feed exposes as `SortField`; matched OSM camps fold into the DOC record (DOC wins on facts, facilities are unioned). OSM camps whose `ref:doc` points at a closed or walk-in DOC site are dropped. Remaining OSM camps merge into a DOC campsite within 600 m with a matching name, or within 120 m regardless. Council and DOC freedom sites absorb OSM freedom/other camps within 400 m by name or 150 m regardless. Finally places of the same kind with the same folded name (case and macrons ignored) merge within 150 m, keeping the more specific camp type (doc, nzmca, holidayPark, freedom, other) and a known fee. Generated names ("Public toilets, Wellington", "Z Wellington") are shared by genuinely different places, so they merge only within 30 m.
- **Names**: same-brand fuel stations or supermarkets in one locality that would share "<Brand> <locality>" are renamed "<Brand> <street>" when `addr:street` is tagged ("Z Vivian Street", "Z Taranaki Street"), then de-duplicated again. A source name ending in ", <place>" loses that suffix when the locality, the rest of the name or a nearby city or town already says it ("Snap Fitness Te Aro, Wellington" -> "Snap Fitness Te Aro").
- **Macrons**: words in `name` and `locality` are restored to the gazetteer's macronised spelling ("Taupo" -> "Taupō", "Whangarei" -> "Whangārei"). A word or word sequence changes only when it is exactly the gazetteer name with the marks removed, the gazetteer place is within 60 km, and no nearby gazetteer place spells it differently. Longer names win ("Taupo Bay" is matched as a whole). Brand prefixes and websites are never touched. Each build writes the changes to `.cache/macron_changes.txt` for review.
- **Name cleaning** (`names.py`, every source, before merging): the first Latin-script part of a `;` list; a sentence moves to the note and the place gets a generated name; bracketed or dashed self-contained rules set `selfContainedOnly` (and "NSC" / "non-self-contained" sets it false); instructions and location hints in brackets move to the note; acronym and label brackets go; code prefixes ("T3:"), "Freedom Camping Site - ", DOC category tails ("Campsite Scenic") and marketing tails after " | " or " : " go; an address tail moves to `address` when that is empty; a "closed" name drops the place. For freedom camps, words that repeat the type ("Freedom camping Evans Bay Marina", "Fox River Freedom Camping") go when what is left still names a place (two words or a feature word such as Reserve, Domain, Bay); a bare remainder ("Bendigo Freedom Camping Area") keeps the original. All capitals become title case (known acronyms such as NZMCA, POL, KOSCO stay), all lower case becomes sentence case. Macrons are kept. Changes are written to `.cache/name_changes.txt`.
- **Camp venues**: car parks (`amenity=parking`, `parking=*`, or the name), motels, hotels, pubs (`amenity=pub|bar`), clubs and showgrounds get `camp.venue` and are never typed holiday park (type becomes other). A venue that is not a car park charges, so an unknown fee becomes paid. Campervan rental depots are dropped. The app shows a venue as "Overnight parking", "Motel with van sites" and so on, and ranks any marginal venue (all but a free car park) 25 km behind proper camps.
- **Camp cost**: `costText` leads with the nightly price when one is known. An hourly parking charge alongside a stated overnight price reads "$30 per night, day parking $5 per hour". Units are kept ("$5 per hour"), "5$/night" and "45.00-$220.00" are tidied. Self-contained-only rules are also read from "CSV only", "SCV only" and similar.
- **Supermarket tiers** (`supermarket.tier`, `supermarket.category`): full range for the big chains (Woolworths, New World, PAK'nSAVE, FreshChoice, SuperValue, Countdown...), small format for Four Square, Metro stores (by name, branch or website) and general independents, specialty for clearance, bulk and refill, organic, Asian, Indian, international, fine food and fruit and vege stores (by brand, name, `cuisine`, `origin`, `organic=only`, `bulk_purchase`, or CJK script). Chain stores whose name is only the brand are named "<Brand> <branch>" from the `branch` tag, with "Metro" added for a small-format branch of a full-range chain. Liquor, takeaways and click and collect points are not supermarkets.
- **Locality plausibility**: a tagged `addr:suburb`/`addr:city` that the gazetteer knows but that is more than 30 km away (45 km for a city) is replaced by the nearest locality; changes go to `.cache/locality_changes.txt`.
- **Fuel**: `fuel.truckStop` for truck stops and card-only sites (name, description or brand says truck stop, cardfuel, card lock, truck refuel; or `hgv=only`). **Top-ups**: dump stations and water with `access=customers` are kept with the note "Customers only."; toilets and showers described as not for public use or only during events are dropped.
- **selfContainedOnly** is set only when a source says so: OSM `self_contained`, description or name text, or a council field. Otherwise it is omitted.
- **Fuel tier** comes from the brand. Discount: Gull, Waitomo, NPD, Allied, U-GO, PAK'nSAVE Fuel, McKeown, RD Petroleum, Southfuels, Nelson Petroleum, Tasman Fuels, Costco. Major: Z, BP, Mobil, Caltex, Shell. Everything else is standard. `fuel.diesel` is true for `fuel:diesel=yes` or `fuel:HGV_diesel=yes`, false for `fuel:diesel=no`, else omitted. Aviation, hydrogen-only and access=no/private sites are dropped.
- **Locality** is `addr:suburb`/`addr:city` when tagged, else the best nearby place from the gazetteer (bigger places reach further: city 20 km, town 12 km, village 7 km, suburb 3.5 km, hamlet 4 km). Remote unnamed top-ups are named "Public toilets near <town>" without claiming a locality. **Region** always comes from the gazetteer so spellings are consistent.
- **Towns**: city, town, village, suburb and hamlet nodes. Same-name nodes within 5 km collapse to the bigger one; hamlets within 1.5 km of a bigger place are dropped. Region comes from an Overpass area query over the 17 regional boundaries.

## discover.json

- **Kinds**: `walk` (DOC walks, plus the Great Walks DOC's walking layer lacks, from OSM routes), `viewpoint` (`tourism=viewpoint`), `waterfall`, `hotPool` (`natural=hot_spring`, `amenity=public_bath`, `leisure=hot_pools`, and pools or attractions named hot/thermal pools or springs), `beach` (named `natural=beach`), `swimming` (`leisure=swimming_area`, outdoor `sport=swimming`), `sight` (museums, galleries, zoos, aquariums, lighthouses, caves, glowworms, geysers, rock arches, volcanic features, botanic gardens, historic sites, `tourism=attraction`). `sight.category` gives the finer label ("Museum", "Lighthouse", "Hot spring").
- **Dropped**: anything unnamed (or named only "Lookout", "Waterfall" and the like) except hot springs; picnic sites (only 63 named ones in NZ OSM, almost none worth a stop, so there is no picnic kind); glaciers (seen from walks and viewpoints, but their fame flows to walks named after them); memorials, graves, plaques and wayside crosses without a Wikipedia article; tour operators and activity businesses tagged as attractions (charters, kayak hire, bungy, escape rooms...; matched by tags such as `office`, `shop`, `amenity` and by name words); mountain bike parks; places below their kind's minimum score.
- **Walk facts** come from DOC. `durationText` is DOC's own text tidied ("hours" to "hr", the 50-character truncation removed); `minMinutes`/`maxMinutes` or `minDays`/`maxDays` are parsed from it (every number takes the next unit, "1 hr 30 min" adds up). `type`: Great Walk by name, multi-day when the time is in days or nights, short walk up to 3 hours, else day walk. `route` comes from the time text, else from the DOC track segments of the same name. `dogs` is the strictest rule on any matching segment. `distanceMeters` is the length of DOC's track line. `difficulty` is the easiest grade, `maxDifficulty` the hardest when they differ.
- **Trailheads**: DOC's walk point is the middle of the track. For tracks over 2 km the place sits at the end of the track line nearest a toilet, camp or town instead, because that is where you park.
- **Notability** (0 to 100) is documented at the top of `discover.py`: a base by kind (and for sights by category), fame from Wikipedia (an article, from the OSM tag or an English Wikipedia page of the same name whose coordinates lie within 3 km or whose Wikidata item matches: 20; plus up to 30 from the number of language Wikipedias covering it, bot-written Cebuano, Waray, Swedish and Egyptian Arabic ones left out), small points for being tagged an attraction, tag richness and being on a DOC walk, and for walks a DOC photo, easy short walks and Great Walks. A walk named after a famous feature nearby ("Huka Falls Lookout Walk") takes that feature's fame. Bare Wikidata ids count for nothing: a bot made one for almost every LINZ gazetteer feature.
- **Duplicates**: same kind within 150 m with matching names (equal, or one contains the other), and any two non-walk places sharing a name or one side of a "Maori / English" name within 500 m; and any two non-walk places carrying the same Wikipedia article or Wikidata item within 2 km. The higher score wins and keeps the other's facts; across kinds, the more specific kind (beach, waterfall, hot pool) names the result. OSM routes fold into DOC walks of the same name.
- **Ids** follow places.json. An id already used in places.json gets a `-<kind>` suffix so both files can share one catalog. Locality falls back to the nearest town within 40 km, so a remote walk still says where it is; region falls back to the nearest gazetteer place within 150 km (the fiords).
- **Test fixture**: `Packages/SallyCore/Tests/SallyCoreTests/Fixtures/discover_trimmed.json` is discover.json cut to 15 km around Taupō and Milford Sound, 3 km around central Wellington, plus the Tongariro Alpine Crossing and the Milford Track, written in the same compact form. Recut it the same way after a schema change.
- **Hot pools are for bathing.** A hot spring tagged hotter than 50 C, "hot" and named as a single pool, or named for something to look at (crater, geyser, mud, steaming, thermal valley or park, wonderland) is a sight with category "Geothermal area". Public swimming pools and saunas tagged `public_bath` with no hot evidence, campgrounds, holiday parks, reserves and islands tagged as springs are dropped.
- **Not sights**: working buildings that are heritage listed (police stations, banks, courthouses, hotels, offices and similar) unless also tagged museum, gallery or attraction; infrastructure such as cairns and survey marks without Wikipedia; activity businesses (jet boats, haunted houses, prawn parks, ballooning and similar, matched by name and by `landuse=aquaculture` and the like); bare `tourism=attraction` entries that are junk (hut ruins, intakes, trail planets); fish ladders, weirs and spillways; waterfalls tagged under 3 m high without Wikipedia.
- **Categories** for sights with none are derived from tags, then name and description: Geyser, Geothermal area, Gondola, Wildlife, Notable tree, Garden, Church, Marae, Historic site, Natural feature, Observatory, Family attraction. `historic:civilization=maori` is "Māori heritage site".
- **Wikipedia title matches** reached through a redirect onto a broader article are rejected when a type word in the name (museum, station, gallery...) is missing from the title ("Reserve Bank Museum" no longer takes "Reserve Bank of New Zealand").
- **Famous floors** (`FAMOUS_FLOOR` in `discover.py`): a short allow-list of famous places the open signals underrate gets a minimum score: Tongariro Alpine Crossing 100, Hooker Valley Track 95, Hobbiton Movie Set 95, Waitomo Caves 92, Roys Peak Track, Cathedral Cove Track, Wai-o-Tapu and Zealandia 90, Pancake Rocks, Te Puia and Hanmer Springs Thermal Pools 88, Polynesian Spa and Queenstown Skyline Gondola 85, Blue Pools Track, Skyline Rotorua and Whakarewarewa 80, Puzzling World 75. Keep it short; add only places famous in their own right.
- **Walk merges**: "&" reads as "and" when matching names. A short walk (up to 20 minutes) within 400 m of a listed feature named in it folds into the feature ("Huka Falls Lookout Walk" into Huka Falls); walks with the same name once "track"/"walk" are removed merge within 500 m. DOC times with unlabelled " | " alternatives ("10 min | 2 hr") keep the longest.

## Land layer

`land.py` writes four files to `App/Resources/Land/` in about a minute and a half, standard library only, deterministic. The binary formats are fixed by the team contract and read back independently by `validate.py --land`.

**The grid** is Web Mercator at zoom 9 pixels: origin tile x 492, y 307, 5120 x 6912 samples in 256 x 256 tiles. `gx = ((lon + 180) / 360 * 512 - 492) * 256`, `gy = (mercatorY * 512 - 307) * 256`, y growing south. One grid unit is 305.748 x cos(lat) metres (about 230 m). Sample (i, j) covers [i, i + 1) x [j, j + 1), so it sits at the grid point (i + 0.5, j + 0.5). All files are little-endian; deflate means raw deflate (no zlib header).

- **`heights.bin`**: `SLH1`, UInt32 width, height, tileSize, Float32 metresPerUnit (0.25), UInt32 tileCount, then per tile UInt16 tx, ty, UInt32 byteCount and the deflated tile. A tile is 256 x 256 UInt16 heights, each stored as the zigzag difference from the sample to its left (first column: from the sample above; first sample: from 0), split into a plane of low bytes then a plane of high bytes. Tiles with no land are left out and mean sea level. The sea is 0 and each lake is one flat level.
- **`water.bin`**: `SLW1`, UInt32 width, height, tileSize, tileCount, then tiles as above with one byte per sample, no differencing: the signed distance to the nearest water edge, 128 on the edge, above 128 inside water, 16 steps per grid unit, clamped (so exact within about 7.9 units of the edge). Missing tiles are open sea (255).
- **`lines.bin`**: `SLL1`, UInt32 lineCount, then per line UInt8 kind (0 state highway, 1 main road, 2 river), UInt16 pointCount and that many Float32 pairs gx, gy.
- **`peaks.json`**: `{"version":1,"peaks":[{"name","lat","lon","ele"}]}`, most prominent first.

How it is made:

- **Water**: the OSM coastline ways join end to end into closed rings around land (all 10,534 ways close; a ring cut by the query box would be closed straight). Lakes are named `natural=water` ways and multipolygons (not river, canal, stream, pond or wastewater), with their inner rings, so islands such as Mokoia and Motutaiko stay land; a lake must cover at least 6 grid cells (about 0.3 km2), which keeps about 310. Rings are simplified to 0.02 grid units. Inside or outside is decided exactly at each sample centre by an even-odd scanline fill, and the distance is measured to the vector edges, so the coast is sharper than the grid. Lake edges out at sea and coast edges inside lakes are not water edges and are dropped.
- **Heights**: terrain.py's grid (each sample the mean of four zoom 10 pixels) is cleaned on land only, using the median and median absolute deviation of the land samples in a 5 x 5 window (7 x 7 on spits and tiny islands): a sample more than 350 m and 4 deviations above the median is a spike, so is one in low country more than the median itself and 8 deviations above it, anything above 3780 m, and a sample under 5 m (or under 25 m and well below) where the median is over 60 m is a hole. Each is replaced by the median, in up to six passes. Then everything outside the coastline is 0 and each lake is set to the median of its samples away from the shore (Taupō 356 m, Wakatipu 310 m). About 770 samples change; the known 4096 m spikes at Farewell Spit, Banks Peninsula, Great Barrier and Puysegur are gone. The source is smooth at the summits: of the 200 highest OSM peaks, 184 are within 150 m of the highest grid sample beside them and 198 within 250 m, the grid reading about 90 m low on the median (Aoraki 3622 m).
- **Lines**: kind 0 is any motorway or trunk or any road with an `SH n` ref; kind 1 is the other primary and secondary roads. Ways of one kind and ref join end to end through points where exactly two ends meet; one-way carriageways are dropped where they run within 0.7 grid units of one already kept, as are main roads running along a state highway. Roundabouts are left out. Rivers are named `waterway=river` ways joined by name; chains of one name that lie near each other count as one river, ranked by joined length, and the 300 longest are kept (down to about 30 km). Roads and rivers are simplified with Douglas-Peucker at 0.15 grid units; nothing is smoothed. Where a twin carriageway or a doubled main road is cut back, the piece that stays ends on the road it meets, and a piece under 1 grid unit is kept when it links two others, so junctions have no gaps.
- **Peaks**: named `natural=peak|volcano` nodes with an `ele`. An `ele` more than 250 m from the grid is replaced by the grid's height. Prominence is measured on the grid at half resolution against other named peaks (a union-find descent from the highest ground); an island's top has its own elevation as prominence. The 1,500 most prominent are kept (down to about 210 m), names as OSM has them, macrons included.

## Photos

The app's photos come from Google Places first, live, when the build has a key (see
`App/Model/GooglePlaces.swift`). The bundled photos built here are the fallback: without a key
or a signal, and for places Google does not know.

`photos.py` takes every place in discover.json with a notability of at least 40, most notable
first, and gathers candidates from four sources: the place's Wikidata image (P18), Commons files
whose structured data says they depict it (P180), files in its Commons category (P373 or its
Commons sitelink), and files taken within 2.5 km whose title or categories carry its name.

A first, cheap pass reads each candidate's size, type and categories. It must be a colour
photograph (a JPEG, not a map, a sign, a scan of an old print or an archive picture), at least
1000 px on its short side and no wider than 1.9 to 1. The six best by that pass have their
licence, photographer and date read; a photo must be CC0, public domain, CC BY or CC BY-SA, with
a named photographer, taken in 1990 or later. The best of those wins: Commons' own assessments
(featured, quality and valued images) first, then a source the place's editors chose, then
resolution, a landscape shape that crops well both to the detail screen's tall header and to a
list's wide band, a recent camera, and the place's name in the title. A photo already used for
another place loses points, so neighbours differ where they can. A close-up of a species (a
gull on the beach, a weevil on the track) is left out: its file sits in a species category and its
title names the species. `photo_picks.json` holds what a look at the contact sheet decided:
`{"picks": [{"id": "<place id>", "file": "<Commons file>"}], "rejects": ["<Commons file>"]}`. A
pick names the file for a place, or `null` for none; a rejected file is never used, and its place
takes its next best.

Photos are saved as HEIC at most 1920 px on their long side (the detail header is about 1320 by
1580 px on the largest iPhone), most notable place first, until 150 MB. `App/Resources/photos.json`
lists each with its pixel size, photographer, licence and page. `clean_author` strips Commons'
boilerplate from the credit and never the name. Responses and originals are cached under
`.cache/photos/`.

Wikimedia allows 10 requests a minute from a client whose user agent gives no contact, 200 with
one, so the script's user agent carries the repository's address. It sends one request at a time,
at most two a second, and waits as long as a 429's Retry-After asks. Bursts are still throttled
now and then, so a run from an empty cache takes a couple of hours.

## Known gaps

- **Diesel** is unknown (omitted) for about 54% of stations because OSM rarely tags `fuel:diesel`. The app should treat nil as "probably".
- **"Other" camps** (about 338) are OSM sites with no fee tag and nothing that classifies them. Fee is `unknown` for them and for most NZMCA parks.
- **Freedom camping rules change.** Council layers are snapshots (Gisborne's is from 2021) and OSM freedom sites are only as fresh as their last edit. Thames-Coromandel's entries in the Waikato colab layer use undocumented numeric codes and are skipped. Most councils publish no usable permitted-sites layer at all, so OSM is the main freedom camping source.
- **CityFitness hours** are read from the next 7 days shown on each club page. A run during a public holiday week (Christmas to early January, Easter, Matariki, long weekends) captures holiday staffed hours as if they were normal. Run `build.py --refresh` outside holiday weeks, and check `staffedHours` on a couple of clubs before shipping. The women-only club (`/club/women/bush-inn`) is skipped on purpose.
- **Holiday parks** carry no prices: OSM rarely has them.
- **Stay rules by day** ("not on Saturdays") and similar are left in the note; there is no field for them.
- **Unnamed freedom sites** keep generated names that start with the type ("Freedom camping, Kaiaua"), because the type is all the source says about them.
- **Chatham Islands** are outside the bounding box.
- **Land heights are smooth at the top**: the elevation source reads summits low by tens of metres (more on sharp peaks), and a few seams in the source (Great Barrier Island near 36.12 S) are filled with local medians, not real ground.
