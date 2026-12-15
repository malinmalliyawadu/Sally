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

## Decisions Malin made (do not relitigate)

- The app is called **Sally**.
- **Dashboard, not a map.** No map canvas anywhere on the phone or in CarPlay. Sally shows what
  is nearest and whether it is usable right now; directions always open in the Maps app.
- Native app plus a CarPlay companion.
- It must look impressive, "massive wow factor", with delightful motion.
- **No gradients.** He has rejected gradient designs as tacky on two earlier projects.
- Never use the em dash character in any copy, comment or commit. Use a plain hyphen.
- No demo data, sample-data switches or "import" affordances in the UI. Debug launch
  arguments are fine.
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
    Shower/  Sleep/  Food/  Diesel/     one tab each
    PlaceDetail/            detail screen, shared by all tabs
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
- Use the simulator UDID you were assigned and your own `-derivedDataPath`. Other agents are
  building at the same time.
- Set a location before judging a screen: `xcrun simctl location <UDID> set -41.2865,174.7762`
  (Wellington) or `-38.6857,176.0702` (Taupō), `-45.0312,168.6626` (Queenstown).
- Screenshot with `xcrun simctl io <UDID> screenshot <file>.png` and look at it. Take two:
  the first can lag one frame behind.
- Debug launch arguments (never surfaced in UI): `-sallyLocation <lat>,<lon>` pins the
  origin, `-sallyTab <now|shower|sleep|food|diesel>` opens a tab, `-sallyNow <ISO8601>`
  pins the clock, `-sallyAppearance <light|dark>` forces a scheme.

## Quality bar

Malin reads screenshots closely. Be picky to the pixel: alignment, optical balance, clipped
text, truncation, safe areas, both colour schemes, the largest Dynamic Type size. If
something looks off, fix it even if it is next to what you were doing. Zero warnings, zero
failing tests, no flaky tests. Every interactive element has an accessibility label and a
44 pt target.

## CarPlay

One CarPlay scene using the system templates (tab bar of lists; no map). Selecting a place
starts directions in Maps. The entitlement in `App/Sally.entitlements` is
`com.apple.developer.carplay-fueling`. It works in the simulator as is. On a real car it
needs Apple to grant the entitlement to the team (requested at
developer.apple.com/contact/carplay), which is Malin's step and has not happened yet.
