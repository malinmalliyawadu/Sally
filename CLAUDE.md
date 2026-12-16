# Sally

Sally is Malin's van. This is the app he uses while travelling New Zealand in her: a native
iPhone app with a CarPlay companion. She opens on **what today could be**: one idea for the day,
drawn as a travel poster from the real shape of the land. And she answers four questions from
wherever he is, in two seconds, then hands off to Maps.

1. **Shower** - nearest gym he is a member of (Snap Fitness, CityFitness) for a workout, a
   shower and a toilet.
2. **Sleep** - freedom camping spots, DOC campsites, NZMCA parks, holiday parks.
3. **Food** - supermarkets.
4. **Diesel** - stations that sell diesel, cheapest brands first.

Top-ups ride along: public toilets, public showers, dump stations, drinking water.

Two more jobs, asked for on 2026-12-15:

- **Ideas** - things worth pulling over for near where he is: walks, viewpoints, waterfalls,
  hot pools, beaches, sights, and the places on his own Google Maps lists. Recommendations,
  best first, not a dump of everything.
- **The trip** - Sally keeps the log herself: where he stayed each night, and the trail
  between. Stored only on the phone.

## Decisions Malin made (do not relitigate)

**The redesign, 2026-12-15.** He called the first design (road signs, a dashboard, four tabs)
"quite boring and too functional" and asked for "massive wow-factor" that "inspires and
excites me everyday about van life", from scratch, information architecture included, with
nothing to keep. From three mockups he chose "A poster a day" with "The living map" as its map.
These replace every earlier decision about screens, tabs and looks:

- **Opens on what today could be.** Not the land around him, not the log: an idea for the day.
- **There is a map now**: Sally's own 3D relief of New Zealand, drawn by us, offline. It is not
  MapKit and never shows Apple or Google tiles. Directions still always open in the Maps app.
  The one exception is CarPlay's Map tab (2026-12-16, "Yes, add it"): the fueling entitlement
  allows no map Sally draws, only the system's point-of-interest template, so the car shows
  Apple's map with Sally's pins on it. The phone never does.
- **The trip log is automatic.** Sally notes overnight stops by herself, which needs the Always
  location permission. No other background tracking, nothing leaves the phone.
- **Photos**: Google Places photos first, openly licensed Wikimedia Commons photos as the
  fallback (2026-12-16: "build google and use CC images as fallback"; he does not need every
  photo to work in flight mode). Commons photos are bundled for the best places, photographers
  credited; Google's are fetched live, held in memory only, credited "<author>, Google Maps"
  and linked to the photo on Google Maps, as Google's terms ask. Without a key or a signal,
  Commons only. See "Photos" under Data.
- **Lettering is Gabarito** (he picked it over Shrikhand and Sansita).
- **Sally is a white Mercedes Sprinter.** Draw her as one.

Still standing from before:

- The app is called **Sally**.
- **No gradients.** He has rejected gradient designs as tacky on two earlier projects. Every
  fill is flat: skies, land and panels are bands of flat ink, never a blend.
- **Controls are Liquid Glass** (2026-12-16, PR 7). He asked for "liquid glass for all the
  buttons", then for Today's needs strip and plan, and for bars that fade and blur under
  scrolling content instead of cutting it off with a solid band. Glass is for controls and
  chrome only: the art, cards, rows and status stay flat ink.
- **Number entry uses the system keypad** ("Just use the normal number keypad"). No custom
  keypads.
- **Search fields live in the navigation bar**: the system `.searchable` field, never a field
  drawn in a screen's content.
- **Search is detached from the other tabs**: the system tab bar with Search as its own
  separate button at the trailing end. Never a custom tab bar. No tab per category.
- **Route recommendations are shelved** ("forget about route for now"). No Route tab, road
  graph or routing. Roads on the map are drawing, not navigation.
- Native app plus a CarPlay companion.
- Never use the em dash character in any copy, comment or commit. Use a plain hyphen.
- No demo data or sample-data switches in the UI. Debug launch arguments are fine.
- **Google Maps saved places come in by import**: Malin exports his lists with Google Takeout
  and Sally imports the files. See "Saved places" below.
- **Sleep ranks free first.** Free sites outrank paid holiday parks unless they are much
  further away; a setting switches to strictly nearest. Confirmed 2026-12-15. The order is the
  same on every screen and at every hour. A camp's posted hours are its office's: they never
  mark it closed, only a closed season does.
- **Maps hand-off goes straight to the routes** ("Skip the card", 2026-12-15). Selecting a
  place lands on Maps' route options with Go, never on a place card that needs another tap.
  Keep Sally's name on the destination where that is possible without the card.
- **The van's power sits beside Directions** (2026-12-16). He asked to see "how much solar
  im getting to know whetehr i need to topup either via shore power or plugging in my river
  at the gym", then "we need this on carplay to". A glass pill beside Today's Directions shows
  the solar watts, the River, or the top-up that is due (in sunlight), and opens the Power
  screen; on CarPlay's Today, Power is the first row, on screen without scrolling ("power
  needs to be 1 tap away from the today screen - dont want to have to scroll"). Its Power
  list shows the batteries and the sun as bars. See "Power" under Data.
- Prefer quality, simplicity, robustness and long-term maintainability over build cost.

## The shape of the app

| Tab | What it is |
|---|---|
| **Today** | A pager of full-screen posters, one idea each: where to go, what to do there, where to sleep after. Late in the day the first poster is tonight's camp. Under the art, the four needs (shower, sleep, food, diesel) with their nearest distance, one tap from their list. Beside Directions, the power pill, which opens Power: the sun now and to come, whether to top up, the nearest gym and powered site, both batteries. |
| **Map** | The 3D land. Pan, spin, tilt, pinch. A row of lenses (Sleep, See, Shower, Food, Diesel, Yours, then top-ups) decides what stands on it; cards along the bottom flick through them and the camera flies. After dark the land goes to night inks and camps glow like lamps. |
| **Trip** | The wall: a poster for every stay, newest first, with the nights and the trail over the whole country. |
| **Search** (detached) | Names, towns and his own places, offline. Empty, it browses the eight needs, his saved places and the import. |

A place opens the same detail everywhere: its photo or its own poster at the top, then whether
it is usable right now, then the facts, with one Directions button. Settings opens from Today.

## Stack (fixed)

- Swift 6 language mode, SwiftUI, iOS 26.0 minimum, Xcode 27.3. iPhone only.
- XcodeGen: `project.yml` is the source of truth, `Sally.xcodeproj` is git-ignored. Sources
  are picked up by folder, so adding a file never needs a project edit. Run `xcodegen` after
  adding or removing files.
- `Packages/SallyCore`: Foundation-only Swift package holding models, the place catalog,
  opening-hours parsing, sun and moon, day ideas, trip nights and formatting. No UIKit,
  SwiftUI, MapKit or CoreLocation in it. Tested with `swift test`.
- SwiftData for what Malin creates (saved places, notes, diesel price logs, fill-ups, the trip).
- Metal for the land (`App/Land`): one fragment shader ray-marches the bundled height grid for
  both the posters and the map. Draw on demand, never a free-running loop: battery matters.
  Posters are painted off the main thread, one at a time, posters on screen first
  (`LandSnapshot`'s queue); Today paints its other pages, and each page's light for the next
  hour, ahead in the background (`TodayView.paintAhead`), so a swipe or the light moving on
  finds a finished poster. Painted posters are kept in memory up to about 240 MB and on disk
  (Caches/Land) up to about 500 MB, least recently used first out. The composer's viewpoint
  search runs across all cores and must stay deterministic: same place and light, same view.
- CoreLocation for position, and visit monitoring for the trip log. MapKit only for
  `MKDirections` ETAs, name lookups, opening Maps and the map items behind CarPlay's pins. No
  `Map` views.
- Open-Meteo for tonight's weather and the solar forecast (free, no key).
- CoreBluetooth to hear the Victron solar controller's Instant Readout, and the EcoFlow IoT
  Open API for the River 2 Pro (`App/Model/Power`). See "Power" under Data.
- Google Places API (New) for place photos only (`App/Model/GooglePlaces.swift`,
  `PlacePictures.swift`). The key is in `Config/Secrets.xcconfig`, git-ignored; see
  `Config/Secrets.example.xcconfig`. Finding a place and listing its photos use the free
  ids-only SKUs; each photo shown is one paid download (1,000 a month free). Place ids are
  kept on the phone; photos never are.
- No third-party Swift dependencies. No backend. No analytics.
- Bundle id `nz.malin.sally`, team `WDB2HN7DW7`.

## Offline first

Van life means no signal. The whole New Zealand dataset ships inside the app as
`App/Resources/places.json` and `towns.json` and is held in memory. Everything on
screen must work in flight mode: posters, map, distances, open-now status, sunset. Network is only an
enhancement (drive-time ETAs, weather) and every networked value has a quiet offline
fallback, never a spinner that blocks or an error screen.

## Data

Built by `Tools/pipeline` (Python 3, stdlib plus `requests` if needed) into
`App/Resources/`. Schema is `Packages/SallyCore/Sources/SallyCore/Models.swift`.

| What | Source | Notes |
|---|---|---|
| Snap Fitness clubs (60) | club list embedded in snapfitness.com/nz/gyms | official coords, all 24/7 |
| CityFitness clubs (~67) | cityfitness.co.nz/sitemap.xml then each /club/ page | coords in the page's map script, hours tabs |
| Camps | OpenStreetMap `tourism=camp_site|caravan_site`, DOC Campsites open data (ArcGIS FeatureServer), council freedom camping layers on data.govt.nz | merge and de-duplicate; vehicle-accessible only |
| NZMCA parks | OSM entries named or operated NZMCA | members only |
| Supermarkets, fuel, toilets, showers, dump stations, water | OpenStreetMap | |
| Towns | OpenStreetMap `place=*` | for "Near Taupō" and planning ahead |
| Sights (`discover.json`) | DOC tracks open data, OpenStreetMap | walks, viewpoints, waterfalls, hot pools, beaches, sights, with a notability score |
| Land (`Land/`) | AWS Open Data Terrain Tiles for height; OpenStreetMap for coast, lakes, rivers, roads and peaks | one height grid for the country, a water mask and line work; see `Tools/pipeline/README.md` |
| Photos (`photos.json`, `Photos/`) | Wikimedia Commons | CC0, public domain, CC BY and CC BY-SA only, each with author, licence and page |

Attribution is owed and shown in Settings: OpenStreetMap contributors (ODbL), Department of
Conservation (CC BY 4.0), councils (CC BY 4.0), the Terrain Tiles sources (Mapzen; LINZ, SRTM
and others), and every photographer. A photo also shows its credit where it is shown.

**Diesel prices.** There is no free, authorised, fresh per-station price feed in NZ. Gaspy
has no public API and its private one needs a login and is off limits: do not call it.
PetrolSpy's NZ prices are months stale. So Sally does three honest things: ranks by brand
tier (discount brands such as Gull, Waitomo, NPD, Allied, U-GO and PAK'nSAVE Fuel first),
remembers prices Malin logs himself with their age, and offers a one-tap "Check Gaspy"
handoff. Never show a number that looks like a live price when it is not one.

**Freedom camping is a legal matter.** Rules come from council bylaws and change. Every
freedom or unknown-fee camp shows a short "Check the signs on site" line. Never state that
camping is permitted; say what the data says and where it came from.

**Power.** Malin's van has a Victron SmartSolar MPPT (2 x 100 W panels), an EcoFlow 12 V
100 Ah LiFePO4 house battery and an EcoFlow River 2 Pro (Malin, 2026-12-16).
- The controller is heard, never connected to: its Bluetooth Instant Readout, AES-CTR with
  the key from VictronConnect's Product info (`VictronReadout` in SallyCore, tested against
  Victron's published vector). It gives PV watts, the day's yield, battery volts and the
  charge state. Scanning runs in short bursts and only while Sally is open on the phone or
  in the car (`VanPower.activate`), more eagerly while a Power screen shows.
- The house battery has no data link of its own (EcoFlow's FAQ), so Sally judges it from the
  controller: float or storage is full, absorption nearly full, bulk with current charging,
  otherwise LiFePO4 bands from the resting voltage. A Victron SmartShunt would give a real
  percentage, and its record (0x02) is already decoded.
- The River comes from the EcoFlow IoT Open API with Malin's developer keys (HMAC-SHA256
  signed). Its figures are shown only when the device list says it is online, so cloud
  values from hours ago never pass for live. Do not use EcoFlow's private app API or its
  Bluetooth protocol.
- The forecast is Open-Meteo's hourly shortwave radiation, turned into watt hours for the
  panels with a yield share learned from the controller in bulk (`SolarArray`).
- Readings older than 6 hours are ignored, and every figure shows how long ago it was heard.
  Keys live in the Keychain; readings, the forecast and the panels in UserDefaults.

## Saved places

Two things share one "Saved" collection, shown as the Yours lens on the map, as a list in
Search, as fuel for Today's ideas ("On your Want to go list"), and in CarPlay:

1. Places from the bundled dataset that Malin saves from a detail screen.
2. His own pins, which are not in the dataset: imported from Google Maps, or shared into
   Sally one at a time from the Google Maps share sheet.

Google has no API for a person's saved lists, so the route is Google Takeout. Formats
below were checked against Malin's real exports on 2026-12-15:
- "Saved" product: `Saved/<List>.csv`, one per list ("Want to go", "Favorite places",
  unnamed lists as "Default list", "Default list(1)"), columns Title, Note, URL, Tags,
  Comment. Almost every URL ends in a feature id `0x<hexA>:0x<hexB>`. `hexA` is an S2 cell
  id, which decodes **offline** to an approximate position: measured at around 100 m off
  for most places and 2 to 3 km off for some. That is enough to rank what is nearby, not
  enough to navigate to. A few rows are dropped pins (`/maps/search/<lat>,<lng>`, exact)
  or have no title.
- "Maps (your places)" product: `Saved Places.json`, GeoJSON of starred places. About half
  have a name, address and coordinates; the rest have `[0, 0]` and only a URL, whose
  `ftid` decodes the same way.
- "Maps" product: `My labeled places/Labeled places.json` (home, work). Everything else
  in these exports (reviews, commute, followed places) is not a saved place and is ignored.

So import needs no signal and every pin is usable straight away. A pin whose position is
approximate shows its distance as "about 3 km", and its Go opens the original Google Maps
link (or a name search in the chosen maps app), never the approximate point. When there is
signal Sally refines pins in the background by searching for the name near the approximate
point (MapKit local search, throttled, resumable) and upgrades them to exact; the same pass
names pins that have no title and resolves the rare pin with no position at all. Anything
unresolved is listed for Malin to fix or skip, never dropped silently.

His real lists are big and worldwide (about 1,100 in Want to go, roughly 320 of them in New
Zealand), so Saved is always shown nearest first with a distance cut-off, never as one flat
list, and the UI must stay fast with thousands of pins.

Import takes the Takeout zip, a folder, or the individual files from the Files picker.
Re-importing updates rather than duplicates (key on the feature id, then the URL, then
name plus proximity). The lists a pin came from are kept and shown. Parsing lives in
SallyCore and is unit tested. His exports are personal data: never copy any of their
values into the repo, fixtures or tests.

## Design system: the poster

Sally's world is the New Zealand travel poster: the flat-ink landscapes the Railways and the
Tourist Department printed in the 1930s to get people out to see the country. Same job, same
country. Except hers are drawn live, from the true shape of the land and the light right now.

**The art is the boldness.** It fills the screen, edge to edge, under the status bar. Interface
sits on it as Liquid Glass and never fights it: the glass shows the art through it. No cards
floating on grey, no dashboards.

### Glass

Liquid Glass is the one material in Sally, and it is only for things a finger uses and for the
system's own chrome. Content is never glass.

- **Every button is glass**, through one helper: `glassFace(_:in:)` (interactive glass in the
  button's shape) with `.buttonStyle(.glassPress)` (a light haptic; the glass answers the press,
  so no scale). The tint says what it does: `flame` for Directions, `textPrimary` or `keyInk`
  for a screen's main action and a chosen chip, `sunlight` for the chosen lens or a switched-on
  round button. Quiet buttons, chips at rest and round buttons are clear glass, like the
  system's search button.
- **Today's plan and needs strip are clear glass** over the poster. Words on clear glass are
  `.primary` and `.secondary`, so they read over whatever art is behind.
- **Bars fade, never band.** Scrolling screens use the system soft scroll edge
  (`.softScrollEdges()`): content blurs and fades under the bars while it scrolls, and over art
  at rest there is no edge at all (`scrollEdgeEffectHidden`). Bottom bars pin with
  `.safeAreaBar` so the edge shows under them too. No solid bar backgrounds.
- **Search** is the system field in the navigation bar, its placeholder inked by
  `SearchPlaceholderInk` so it reads on the glass.
- Do not tint glass with `paper` or a pale ink: it goes yellow, worst at night. Use clear glass.
- Rows and cards that open something stay flat and use `.pressable` (scale 0.97).
- **The app icon is Liquid Glass too** (2026-12-16): an Icon Composer document,
  `App/Resources/AppIcon.icon`, holding the poster as four glass layers (sun, mountain, hills,
  the van) on a flat sky, with a night version for dark mode (navy sky, moon, the van's windows
  lit). Edit its SVGs in `Assets/` or open it in Icon Composer; never go back to a flat PNG.
  Keep translucency low on the land, or the sky bleeds through it as a gradient. Preview with
  `ictool` (inside Icon Composer.app) `--export-image --rendition Default|Dark|TintedDark`.

### Ink (all flat; no gradients, no drop shadows on art)

| Token | Hex | Job |
|---|---|---|
| `keyInk` | `#143B4E` | the deep blue-green every poster is keyed to: titles on light art, panels on dark |
| `paper` | `#FFF6E2` | unprinted stock: text on ink, panels on art, poster borders |
| `flame` | `#C93D1B` | the one action colour: Directions, and the selected thing on the map |
| `sunlight` | `#F7C873` | light: sunset, lamps, the current idea, highlights on ink |
| `bush` | `#1E5A45` | open, free, good to go |
| `clay` | `#A8371F` | closed, not allowed, and only ever with an icon and words |

Screens that are not art (lists, detail body, settings) use `ground`, `panel`, `rule`,
`textPrimary` and `textSecondary`, which resolve per scheme: paper stock and ink by day, deep
ink and paper by night. Scene inks (sky, land, water, snow) belong to `LandLight` and to nothing else.

A poster's light is real: sun height picks the ink set (dawn, day, golden, dusk, night) and sun
bearing decides which faces are lit. Text on a poster takes its colour from the light too, as
`LandLight.titleInk`, so a title always reads against its own sky.

### Type

- **Gabarito** (bundled, OFL) at 800 and 900 for poster titles, screen titles, place names and
  figures. Poster titles are huge: they fill the width, up to 2 lines, fitted to the name.
- **SF Pro** (system) for everything else, with Dynamic Type.
- Sentence case throughout. No all-caps labels, no letter-spaced eyebrows, no small label above
  a heading, no monospace data labels.

### Components (live in `App/DesignSystem`)

`LandPoster` (the art, from `App/Land`), `PosterTitle` (a name fitted to the width), `GoButton`
(flame, the only one on a screen), `NeedsStrip` and `RoundButton` (clear glass, on art),
`LensBar`, `Panel` (solid ink, on art), `glassFace` and `glassPress` (every button), `BottomBar`, `.statusBarInk(on:)` (which way the clock reads over art), `SprinterMark` (the van),
`PlaceTile` (photo or pictogram), `PlaceRow`, `StatusPlate` (icon plus words), `Card`, `SectionHeader`, `Chip`, `EmptyState`, `InkButton`. `PhotoImage` and
`PhotoCredit` show the bundled photos. Build screens from these.

### Motion

Posters are alive but calm. The signature: **the light comes up**. On first open the poster
starts in its pre-dawn inks and the sun climbs to now, about 1.2 s, once a day. Swiping between
ideas moves art and title at different rates. Turning the phone moves the eye a little into the
poster (requested 2026-12-16): every pixel of land moves by its real distance, painted with each
poster as a depth layer, so near ridges slide across far ones while the sky and sun hardly move;
the eye drifts back to the middle about 2 s after the phone is still, and the gyro runs only
while a poster is on screen and never in Low Power Mode (`LandDepth`, `PosterTilt`,
`parallax_fs`). On the map the camera flies between places.
Everything else is feedback: glass buttons swell under the finger with a light haptic, rows and
cards press to 0.97, numerals roll, springs for
anything a finger starts, 150 to 300 ms, exits faster than entrances, everything interruptible.
With Reduce Motion: no light-up, no parallax or tilt, no flying, crossfades only, and a pressed button
dims instead of moving.

### Copy

Plain, short, sentence case. Say what happens: "Directions", "Save", "Log price". Empty and
offline states give direction, they do not apologise. An idea may be warm ("A day on the mountain") but
never invents a fact: every claim comes from the data. Distances in km, 12-hour times,
NZ English.

## Layout of the repo

```
project.yml
App/
  SallyApp.swift            app entry, scenes, the tab bar
  Land/                     the Metal renderer: height grid, light, poster composer, map view
  Model/                    AppModel, LocationProvider, UserStore (SwiftData), services
    Trip/                   visit monitoring, stays, the trail
  DesignSystem/             tokens, type, components, motion
  Features/
    Today/                  the poster pager, the needs strip
    Map/                    the 3D map tab: lenses, markers, cards
    Trip/                   the wall of posters, the trail, a stay
    Search/                 name search, browse, category lists, saved places
    PlaceDetail/            detail screen, shared by everything
    Diesel/                 price log and fill-ups
    Import/                 Google Maps import
    Settings/               memberships, preferences, trip log, about and attribution
  CarPlay/                  CarPlay scene delegate and templates
  Resources/                places.json, towns.json, discover.json, Land/, Photos/, fonts, assets
Packages/SallyCore/         models and engine, swift test
Tools/pipeline/             builds the dataset
```

Each feature folder has one owner at a time. Do not edit another team's folder; if you need
something from it, say so in your final report.

## Build, run, verify

```bash
xcodegen                                    # regenerate Sally.xcodeproj
xcodebuild -project Sally.xcodeproj -scheme Sally -configuration Debug \
  -destination 'platform=iOS Simulator,id=<UDID>' -derivedDataPath <your own path> \
  CODE_SIGN_IDENTITY="-" build
cd Packages/SallyCore && swift test
```

- Sign with `CODE_SIGN_IDENTITY="-"`. Never `CODE_SIGNING_ALLOWED=NO`: it drops entitlements
  and CarPlay disappears.
- This Mac has room for ONE booted simulator (iPhone 18 Pro Max,
  `C8AD7042-5274-4884-B406-810E5CF7E0F9`), shared by every agent. Never boot another one.
  Use `Tools/dev/sim.sh`, which gives each agent its own bundle id and DerivedData and takes
  a short lock while it has the screen:
  `Tools/dev/sim.sh build <name>` then
  `Tools/dev/sim.sh shot <name> <out.png> -sallyLocation -38.6857,176.0702 -sallyTab map`.
  For taps, `Tools/dev/sim.sh lock <name>`, drive the simulator, `unlock <name>`, and hold
  the lock for under two minutes. Prefer launch arguments to taps.
- Several agents edit this checkout at once, each in its own folders. If a build fails in a
  file you do not own, that is someone mid-edit: wait a minute and retry, do not fix it.
- Set a location before judging a screen: `xcrun simctl location <UDID> set -41.2865,174.7762`
  (Wellington) or `-38.6857,176.0702` (Taupō), `-45.0312,168.6626` (Queenstown).
- Screenshot with `xcrun simctl io <UDID> screenshot <file>.png` and look at it. Take two:
  the first can lag one frame behind.
- Debug launch arguments (never surfaced in UI): `-sallyLocation <lat>,<lon>` pins the
  origin, `-sallyTab <today|map|trip|search>` opens a tab, `-sallyCategory
  <shower|sleep|food|diesel|toilet|showers|water|dump>` opens that category list,
  `-sallyQuery <text>` opens Search with a query, `-sallyPlace <place id>` opens that
  place's detail, `-sallyScreen <settings|towns>` opens that screen, `-sallyNow <ISO8601>`
  pins the clock, `-sallyAppearance <light|dark>` forces a scheme. For the new screens:
  `-sallyIdea <n>` and `-sallyLightUp` on Today, `-sallyPosterStats` to print how long each poster takes,
  `-sallyTilt <x>,<y>` to hold the posters'
  tilt (the simulator has no gyro), `-sallyLens <lens>`, `-sallySpan <km>`,
  `-sallyPitch <deg>` and `-sallyMapSelect <n>` on the map, `-sallySeedTrip`, `-sallyStay <n>`
  and `-sallyClearTrip` on Trip, `-sallyPower <sunny|river|plugin|none>` to stand in for the
  van's power and `-sallyScreen power|powerSetup` to open its screens.
  `App/Model/LaunchOptions.swift` documents every one.
- The status bar clock in a capture is only true from `simctl` or `sim.sh`; the simulator
  panel's own screenshots can show it in the wrong colour.

## Quality bar

Malin reads screenshots closely. Be picky to the pixel: alignment, optical balance, clipped
text, truncation, safe areas, both colour schemes. Judge at the default text size: Malin
said on 2026-12-15 not to spend time on other text sizes (keep what works, do not polish it). If
something looks off, fix it even if it is next to what you were doing. Zero warnings, zero
failing tests, no flaky tests. Every interactive element has an accessibility label and a
44 pt target.

## CarPlay

One CarPlay scene using the system templates: a tab bar. Today (the four answers, then
today's ideas and Tonight, led by one Power row once power is set up, which opens a list
with a bar for each battery and the sun, then the gym and a powered site to drive to), Map (the point-of-interest template: Today on Apple's map, up to 12
pins: the best of each need, tonight's camp on its lamp, the day's ideas, then the next best of
each need; moved away from the van, the needs rank from the middle of the map and things to
see there stand in for the ideas), Saved (nearest first, within 50 km) and Find (the
categories, each drilling into its ranked list). No typing in
the car. Selecting a place starts directions in Maps on the car screen
(`CPTemplateApplicationScene.open`), with the place's details waiting behind Maps. The
fueling category allows list, grid, tab bar, information, point of interest, alert and
action sheet templates, at most 3 templates deep including the root, and lists may be cut
to 12 rows while driving. Code is in `App/CarPlay`: pure builders (`CarPlayContent`,
`CarPlayDetails`, `CarPlayMapContent`) under a thin template layer, tested by `SallyTests`
(`xcodebuild test -scheme Sally -only-testing:SallyTests`, take the simulator lock first).

The entitlement in `App/Sally.entitlements` is `com.apple.developer.carplay-fueling`.

**Apple approved the CarPlay Fueling entitlement for `nz.malin.sally` on 2026-12-15**, and
Malin enabled the capability on the App ID. Device builds now sign with it under automatic
signing (`-allowProvisioningUpdates`) and the one entitlements file,
`App/Sally.entitlements`. A CarPlay-entitled build is installed on his iPhone 17
(its UDID is kept out of this public repo; get it from `xcrun devicectl list devices`):

```bash
xcodebuild -project Sally.xcodeproj -scheme Sally -configuration Debug \
  -destination 'id=<iPhone UDID>' -derivedDataPath <path> \
  -allowProvisioningUpdates build
xcrun devicectl device install app --device <iPhone UDID> <path>/Build/Products/Debug-iphoneos/Sally.app
```

From Xcode 27 the CarPlay Simulator lives in
Device Hub (Device > CarPlay Simulator, with the phone selected) and only works with a
real iPhone **on a USB cable** (Apple's CarPlay Developer Guide, 2026-10-13); over Wi-Fi
the menu item is disabled, and the iOS simulator can no longer show a CarPlay screen. 

Seen running on 2026-12-16 on Malin's iPhone, after the redesign: Today (the four answers,
the day's ideas, Tonight), Saved with his imported pins, Find down to things to see, a pushed
Sleep list, light and dark, and selecting a place opens Maps on the car screen straight on its
route options, named with Sally's place name, with the details waiting behind. A row's second
line is cut at about 45 characters on the standard screen, so what matters most must fit: camps
always keep "check the signs on site". Things to see in the car are only places a road goes to.
That hand-off is a named `MKMapItem`
opened in driving mode from the CarPlay scene (`Directions.open(_:from:)`), falling back
to `maps://?daddr=`; a `maps.apple.com/place` link was tried and rejected because it shows
a place card first.

Getting there: plug the phone in by USB, select it in Device Hub, open "View Screen" once
(the CarPlay menu item stays disabled until then), choose Device > CarPlay Simulator, and
click the CarPlay icon on the simulated car screen. If every session times out, restart
the iPhone: on the first try the phone authenticated and then never connected back, and a
restart fixed it. The simulator's log is
`/usr/bin/log show --last 5m --predicate 'process == "DeviceHub" AND subsystem BEGINSWITH
"com.apple.CarPlaySimulator"'` (zsh has its own `log` builtin, so use the full path).
Location permission can only be granted on the phone, and "Allow Once" lapses, after
which the car shows "Open Sally on your iPhone" until it is allowed again. The simulator
window only takes clicks while the Mac is on a normal desktop Space, not a full-screen
app, and its frames can lag a second or two behind: screenshot again before concluding.

Do not poke the simulator's private CarPlay switches again: an agent tried, got a
black screen, and left the shared simulator's external display reconfigured.

Seen on the CarPlay Simulator on 2026-12-16, about the point-of-interest template:
- A point-of-interest template that is a tab's root shows no bar buttons (both sides were
  tried), which is why the car's map has no lens switch. Chosen by Malin: "Today on a map".
- Its delegate is called on CarPlay's connection queue, not the main thread, despite the SDK's
  main-actor annotation: the isolation check trapped. `CarPlayMapRenderer` takes the region
  there and hops to the main actor.
- The map region is reported when a drag lifts and after each pan-button step and recentre,
  not when a fling stops gliding.
- The panel cuts a pin's lines at about 28 characters, so a camp puts its cost beside the
  distance and gives "Check the signs on site" its own line.
- Pins are drawn as the phone's map markers (ink in a paper ring), which keeps them visible on
  Apple's dark map.

Risk: Apple's fueling rules say the app cannot be just a list of stations and must be
primarily designed for its category. Sally also lists camps, gyms and supermarkets, so
Apple may ask for the CarPlay side to focus on fuel. The tab list is centralised in
`CarPlayTab.swift` so that would be a small change.

Widgets and Live Activities appear in CarPlay (iOS 26 and later) without any CarPlay
entitlement. Sally has no widget yet.
