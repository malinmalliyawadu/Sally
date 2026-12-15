# Sally

Sally is Malin's van. This is the app he uses while travelling New Zealand in her: a native
iPhone app with a CarPlay companion that answers four questions from wherever he is, in two
seconds, and then hands off to Maps.

1. **Shower** - nearest gym he is a member of (Snap Fitness, CityFitness) for a workout, a
   shower and a toilet.
2. **Sleep** - freedom camping spots, DOC campsites, NZMCA parks, holiday parks.
3. **Food** - supermarkets.
4. **Diesel** - stations that sell diesel, cheapest brands first.

Top-ups ride along: public toilets, public showers, dump stations, drinking water.

One more job, asked for on 2026-12-15:

- **Discover** - things worth pulling over for near where he is: walks, viewpoints,
  waterfalls, hot pools, beaches, sights, and the places on his own Google Maps lists.
  Recommendations, best first, not a dump of everything.

## Decisions Malin made (do not relitigate)

- The app is called **Sally**.
- **Dashboard, not a map.** No map canvas anywhere on the phone or in CarPlay. Sally shows what
  is nearest and whether it is usable right now; directions always open in the Maps app.
- **Four tabs: Now, Discover, Saved, Search.** His words, 2026-12-15: "i don't think the
  tabs for each category is right - if i want to find stuff we should have it under a
  search tab", and "i also want to use it to discover things nearby". No tab per category.
  Search is where finding happens: with an empty field it is a browse grid of the eight
  essentials and top-ups, each opening its ranked list; typing searches names across the
  dataset, his saved pins and towns, offline.
- **Search is detached from the other tabs** ("the search button should be disconnected
  from the other tabs"): the iOS 26 tab bar with Search as its own separate button at the
  trailing end, via `Tab(role: .search)`. Never a custom tab bar.
- **Route recommendations are shelved** ("forget about route for now"). He raised the idea
  and then parked it. Do not build a Route tab, a road graph or routing until he asks.
- Native app plus a CarPlay companion.
- It must look impressive, "massive wow factor", with delightful motion.
- **No gradients.** He has rejected gradient designs as tacky on two earlier projects.
- Never use the em dash character in any copy, comment or commit. Use a plain hyphen.
- No demo data or sample-data switches in the UI. Debug launch arguments are fine.
- **Google Maps saved places come in by import** (asked for 2026-12-15): Malin exports his
  lists with Google Takeout and Sally imports the files. This is the one import screen in
  the app. See "Saved places" below.
- **Sleep ranks free first.** Free sites outrank paid holiday parks unless they are much
  further away; a setting switches to strictly nearest. This default was my call, offered
  to Malin and not yet confirmed either way.
- **Maps hand-off goes straight to the routes** ("Skip the card", 2026-12-15). Selecting a
  place lands on Maps' route options with Go, never on a place card that needs another tap.
  Keep Sally's name on the destination where that is possible without the card.
- Prefer quality, simplicity, robustness and long-term maintainability over build cost.

## Stack (fixed)

- Swift 6 language mode, SwiftUI, iOS 26.0 minimum, Xcode 27.2. iPhone only.
- XcodeGen: `project.yml` is the source of truth, `Sally.xcodeproj` is git-ignored. Sources
  are picked up by folder, so adding a file never needs a project edit. Run `xcodegen` after
  adding or removing files.
- `Packages/SallyCore`: Foundation-only Swift package holding models, the place catalog,
  opening-hours parsing, sun times and formatting. No UIKit, SwiftUI, MapKit or CoreLocation
  in it. Tested with `swift test`.
- SwiftData for what Malin creates (saved places, notes, diesel price logs, fill-ups).
- CoreLocation for position. MapKit only for `MKDirections` ETAs and for opening Maps. No
  `Map` views.
- Open-Meteo for tonight's weather (free, no key).
- No third-party Swift dependencies. No backend. No analytics.
- Bundle id `nz.malin.sally`, team `WDB2HN7DW7`.

## Offline first

Van life means no signal. The whole New Zealand dataset ships inside the app as
`App/Resources/places.json` and `towns.json` and is held in memory. Everything on the
dashboard must work in flight mode: distances, open-now status, sunset. Network is only an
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

Attribution is owed and shown in Settings: OpenStreetMap contributors (ODbL), Department of
Conservation (CC BY 4.0), councils (CC BY 4.0).

**Diesel prices.** There is no free, authorised, fresh per-station price feed in NZ. Gaspy
has no public API and its private one needs a login and is off limits: do not call it.
PetrolSpy's NZ prices are months stale. So Sally does three honest things: ranks by brand
tier (discount brands such as Gull, Waitomo, NPD, Allied, U-GO and PAK'nSAVE Fuel first),
remembers prices Malin logs himself with their age, and offers a one-tap "Check Gaspy"
handoff. Never show a number that looks like a live price when it is not one.

**Freedom camping is a legal matter.** Rules come from council bylaws and change. Every
freedom or unknown-fee camp shows a short "Check the signs on site" line. Never state that
camping is permitted; say what the data says and where it came from.

## Saved places

Two things share one "Saved" collection, shown as a section on Now (nearest first, with
distance and Go), as a full list screen, and in CarPlay:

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

## Design system: road signs

Sally's interface is built from the vocabulary of New Zealand road signage, because the
content is the same thing a distance sign carries: a place name and how far it is.

Spend the boldness in one place: **the sign board**. Everything around it is quiet.

### Colour (sign sheeting, all flat, no gradients, no translucency on signs)

| Token | Hex | Meaning, as on the road |
|---|---|---|
| `signGreen` | `#0A6A45` | direction and distance: where to go |
| `signBlue` | `#0F5FA8` | motorist services: what is there |
| `signBrown` | `#6F4A2A` | scenic and DOC |
| `signYellow` | `#F7C600` | caution: closing soon, members only, self-contained only |
| `signRed` | `#C8102E` | closed, not allowed |
| `signWhite` | `#F6F7F4` | sign legend and keylines |
| `signBlack` | `#14171A` | legend on yellow |

Surfaces, dark (default feel, night driving): `asphalt` `#1B1D1F` background, `asphaltRaised`
`#25282B` cards, `roadEdge` `#3A3E42` hairlines, text `#F2F3F0`, secondary `#A6ABAF`.
Surfaces, light: `concrete` `#E8E9E5` background, cards `#FFFFFF`, hairlines `#CFD2CD`, text
`#14171A`, secondary `#596066`. Both modes are designed, following the system setting.

Colour carries meaning, so it is never decoration. Green is only ever "go here, this far".
Blue is only ever a service pictogram tile. Yellow and red are only ever status. Category is
told by pictogram, not by colour.

### Type

- **Overpass** (bundled, OFL, a Highway Gothic descendant, the family NZ signs use) for sign
  legends: place names on sign boards, distances, screen titles. Weights 600 to 800.
  Numerals are the hero: distances are set large and tabular.
- **SF Pro** (system) for everything else, with Dynamic Type.
- Sentence case and mixed case throughout, as on real signs. No all-caps labels, no
  letter-spaced eyebrows, no monospace data labels.

### Components (live in `App/DesignSystem`)

- `SignBoard`: the green board. Flat green, a white keyline inset from the edge with its own
  corner radius, white Overpass legend, rows of pictogram tile + destination + distance.
- `ServiceTile`: blue square with white keyline and white SF Symbol pictogram, as on service
  signs. Sizes sm/md/lg.
- `DistanceLegend`: numeral plus small unit, tabular, with `.contentTransition(.numericText())`.
- `StatusPlate`: open / closes soon / closed / members only. Always icon plus words, never
  colour alone.
- `PlaceRow`: the standard list row.
- `GoButton`: opens directions. The only filled green control on a screen.
- `RoadLine`: dashed centre-line motif used for dividers and the daylight bar.

Cards are flat `asphaltRaised` with a hairline. No drop shadows on dark. No glass or blur on
content; the system tab bar and sheets keep their native iOS 26 material.

### Motion

Motion answers an action or shows a change. One orchestrated moment only: when the dashboard
first appears the sign board settles in (rows staggered 40 ms) and a single headlight sweep
crosses the sign, like high beams catching it at night. Everything else is feedback: press
scale 0.97 with a light haptic, numerals roll as distance changes, status plates crossfade,
rows zoom into the detail screen. Springs for anything the finger starts, 150 to 300 ms,
exits faster than entrances, everything interruptible. With Reduce Motion on: no sweep, no
stagger, crossfades only.

### Copy

Plain, short, sentence case. Say what happens: "Directions", "Save", "Log price". Empty and
offline states give direction, they do not apologise. Distances in km, 12-hour times,
NZ English.

## Layout of the repo

```
project.yml
App/
  SallyApp.swift            app entry, scenes
  Model/                    AppModel, LocationProvider, UserStore (SwiftData), services
  DesignSystem/             tokens, fonts, components, motion
  Features/
    Now/                    the dashboard tab
    Discover/               the Discover tab: what is worth seeing nearby, best first
    Saved/                  the Saved tab: saved places and his own pins, nearest first
    Search/                 the Search tab: browse grid, name search, category lists
    PlaceDetail/            detail screen, shared by everything
    Settings/               memberships, preferences, saved places, about and attribution
  CarPlay/                  CarPlay scene delegate and templates
  Resources/                places.json, towns.json, fonts, asset catalog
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
  `Tools/dev/sim.sh shot <name> <out.png> -sallyLocation -38.6857,176.0702 -sallyTab search`.
  For taps, `Tools/dev/sim.sh lock <name>`, drive the simulator, `unlock <name>`, and hold
  the lock for under two minutes. Prefer launch arguments to taps.
- Several agents edit this checkout at once, each in its own folders. If a build fails in a
  file you do not own, that is someone mid-edit: wait a minute and retry, do not fix it.
- Set a location before judging a screen: `xcrun simctl location <UDID> set -41.2865,174.7762`
  (Wellington) or `-38.6857,176.0702` (Taupō), `-45.0312,168.6626` (Queenstown).
- Screenshot with `xcrun simctl io <UDID> screenshot <file>.png` and look at it. Take two:
  the first can lag one frame behind.
- Debug launch arguments (never surfaced in UI): `-sallyLocation <lat>,<lon>` pins the
  origin, `-sallyTab <now|discover|saved|search>` opens a tab, `-sallyCategory
  <shower|sleep|food|diesel|toilet|showers|water|dump>` opens that category list,
  `-sallyQuery <text>` opens Search with a query, `-sallyPlace <place id>` opens that
  place's detail, `-sallyScreen <settings|towns>` opens that screen, `-sallyNow <ISO8601>`
  pins the clock, `-sallyAppearance <light|dark>` forces a scheme.

## Quality bar

Malin reads screenshots closely. Be picky to the pixel: alignment, optical balance, clipped
text, truncation, safe areas, both colour schemes. Judge at the default text size: Malin
said on 2026-12-15 not to spend time on other text sizes (keep what works, do not polish it). If
something looks off, fix it even if it is next to what you were doing. Zero warnings, zero
failing tests, no flaky tests. Every interactive element has an accessibility label and a
44 pt target.

## CarPlay

One CarPlay scene using the system templates (no map): a tab bar of lists that mirrors the
phone. Now (the four answers and Tonight), Saved (nearest first, within 50 km), Find (the
categories, each drilling into its ranked list), and Discover once it exists. No typing in
the car. Selecting a place starts directions in Maps on the car screen
(`CPTemplateApplicationScene.open`), with the place's details waiting behind Maps. The
fueling category allows list, grid, tab bar, information, point of interest, alert and
action sheet templates, at most 3 templates deep including the root, and lists may be cut
to 12 rows while driving. Code is in `App/CarPlay`: pure builders (`CarPlayContent`,
`CarPlayDetails`) under a thin template layer, tested by `SallyTests`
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

Seen running on 2026-12-15 on Malin's iPhone: tab bar Now / Discover / Saved / Find, the
four answers and Tonight, Saved with his imported pins, a pushed category list, and
selecting a place opens Maps on the car screen straight on its route options, named with
Sally's place name, with the details waiting behind. That hand-off is a named `MKMapItem`
opened in driving mode from the CarPlay scene (`Directions.open(_:from:)`), falling back
to `maps://?daddr=`; a `maps.apple.com/place` link was tried and rejected because it shows
a place card first. Screenshots are in the
session scratchpad under `carplay-live/`.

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

Risk: Apple's fueling rules say the app cannot be just a list of stations and must be
primarily designed for its category. Sally also lists camps, gyms and supermarkets, so
Apple may ask for the CarPlay side to focus on fuel. The tab list is centralised in
`CarPlayTab.swift` so that would be a small change.

Widgets and Live Activities appear in CarPlay (iOS 26 and later) without any CarPlay
entitlement. Sally has no widget yet.
