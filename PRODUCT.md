# Product

<!-- impeccable:product-schema 1 -->

This file holds product truth: who Sally is for, what she does and what must stay true.
`CLAUDE.md` holds the engineering brief, the data rules and the current design system. Where
the two overlap, `CLAUDE.md` has the detail.

## Platform

ios

## Users

One person: Malin, travelling New Zealand in his van, Sally. Confirmed 2026-12-15: the app is
just for him. There is no second audience, so his memberships, his van and his habits can be
assumed, and nothing needs to be explained to a stranger.

**The moment that decides.** He has pulled over for a minute, phone in hand, choosing where
to go next. When two designs compete, the one that serves this moment wins. There is room for
a bit more detail than a glance allows, but the answer still comes first.

Other real situations, which support that one:

- Driving, with Sally on the CarPlay screen: a glance and a tap, no typing.
- The end of the day, needing a place to sleep or a shower, possibly with no signal.
- Planning ahead, by looking from another town instead of where he is now.

## Product Purpose

Sally answers four questions from wherever he is, in about two seconds, then hands off to a
maps app for directions:

1. **Shower**: the nearest gym he is a member of, for a workout, a shower and a toilet.
2. **Sleep**: freedom camping spots, DOC campsites, NZMCA parks and holiday parks.
3. **Food**: supermarkets.
4. **Diesel**: stations that sell diesel, cheapest brands first.

Public toilets, public showers, dump stations and drinking water ride along as top-ups.

That is the useful half. The other half, asked for on 2026-12-15, is the reason to open her
every day: Sally should inspire and excite him about van life. So she opens on **what today
could be**, one idea for the day drawn as a travel poster from the real shape of the land, and
she keeps **the trip**: where he stayed each night and the trail between, noted automatically.

Success is that he opens Sally and wants to go somewhere; and that when he needs a shower, a
bed, food or diesel, the right place and whether it is usable right now are one tap away.

## Positioning

A general maps app finds places. Sally already knows which gyms he can get into, that he
needs diesel and not petrol, and that a free site is worth a longer drive than a paid one.
She ranks by that, says what is open now, and does it all with no signal, because the whole
New Zealand dataset is on the phone.

## Operating Context

- Used in and around the van, in daylight and at night, often outside mobile coverage.
- Two screens: the iPhone in portrait, and a CarPlay companion made of lists.
- Navigation always happens elsewhere. Directions open in Apple Maps, Google Maps or Waze,
  whichever he picked, and land on the route options rather than a place card wherever the
  maps app allows it.
- His own places live in Google Maps lists. They arrive through Google Takeout files,
  because Google offers no API for saved lists. Sharing a single place into Sally from the
  Google Maps share sheet is planned but not built.
- Diesel prices are checked in Gaspy, by hand. Sally links to it and keeps the prices and
  fill-ups he logs himself.

## Capabilities and Constraints

**Confirmed shape**

- Four tabs: Today, Map, Trip, Search. There is no tab per category. Search stands apart from
  the other three; it is where names, lists and his own places are looked up.
- Today opens on a poster, not a dashboard and not the log. Chosen 2026-12-15.
- The Map is Sally's own 3D relief of New Zealand, drawn offline. Never Apple or Google tiles.
  CarPlay has no map.
- The trip log is automatic. It needs the Always location permission, and it never leaves the
  phone.
- Sleep ranks free sites ahead of paid ones unless they are much further away. Confirmed
  2026-12-15. A setting switches to strictly nearest first.
- Saved holds both places he saved from the dataset and his own pins, nearest first with a
  distance cut-off. It has to stay fast with thousands of pins from around the world.
- Importing updates what is already there and never duplicates it. A pin that cannot be
  resolved is listed for him to fix or skip, never dropped silently.
- Route recommendations are shelved until he asks. No Route tab, road graph or routing.

**Technical limits**

- Native Swift and SwiftUI, iOS 26 and later, iPhone only. No backend, no analytics and no
  third-party Swift dependencies.
- Offline first. Distances, open-now status and sunset work in flight mode. Drive times and
  weather are enhancements with a quiet offline fallback.
- CarPlay uses Apple's system templates under the fueling entitlement, so its layout is
  Apple's. Lists may be cut to 12 rows while driving.
- No App Store release is planned, so App Store review is not a current constraint on what
  CarPlay shows. If that changes, Apple may ask for CarPlay to focus on fuel.

**Honesty limits**

- There is no free, authorised, fresh diesel price feed in New Zealand. Sally ranks by how a
  brand usually prices, shows prices he logged with their age, and never shows a number that
  could pass for a live price.
- Freedom camping rules are bylaws, and they change. Sally says what the data says and where
  it came from, tells him to check the signs on site, and never states that camping is
  permitted.
- A pin with an approximate position says so ("about 3 km") and never navigates to the
  approximate point.

**Terminology**

- *Essentials* are Shower, Sleep, Food and Diesel. *Top-ups* are toilets, showers, dump
  stations and water.
- A *place* comes from the bundled dataset. A *pin* is one of his own.
- *Self-contained* means certified self-contained, which some camps require. *Members only*
  refers to NZMCA parks.

## Brand Commitments

- The name is **Sally**, after the van.
- Copy is plain, short and in sentence case, in NZ English, with kilometres and 12-hour
  times. It says what happens: "Directions", "Save", "Log price". Empty and offline states
  give direction and do not apologise.
- Never use the em dash character. Use a plain hyphen.
- It must look impressive, with "massive wow factor" and delightful motion.
- No gradients. He has rejected them on two earlier projects.
- The look is the New Zealand travel poster: flat inks, real land, big Gabarito lettering, and
  Sally herself as a white Mercedes Sprinter. He chose it on 2026-12-15 over the road-sign
  design it replaced, which he found "boring and too functional". It is written down in
  `CLAUDE.md` and built in `App/DesignSystem` and `App/Land`. New work extends it.
- Controls are Liquid Glass (2026-12-16): every button, Today's plan and needs strip, and bars
  that fade and blur under scrolling content. The art and the content stay flat ink.

## Evidence on Hand

Real data, bundled in `App/Resources` and generated 2026-12-15:

- `places.json`: 9,965 places. 1,364 camps, 1,449 fuel stations, 904 supermarkets, 131 gyms
  (71 CityFitness, 60 Snap Fitness), 4,210 toilets, 1,438 water points, 282 public showers
  and 187 dump stations.
- `discover.json`: 4,134 things to see. Walks, sights, viewpoints, beaches, waterfalls, hot
  pools and swimming spots.
- `towns.json`: 2,710 towns and localities.
- `Land/`: the height of the whole country, its coast, lakes, rivers, main roads and peaks.
- `Photos/` and `photos.json`: 179 openly licensed Wikimedia Commons photos covering 186 places,
  each with its photographer, licence and source page.

Sources are OpenStreetMap contributors (ODbL), the Department of Conservation (CC BY 4.0),
councils (CC BY 4.0), the Snap Fitness and CityFitness club listings, the AWS Open Data Terrain
Tiles, and the photographers on Wikimedia Commons. Attribution is owed and shown in Settings.

Not on hand, and not to be invented: live fuel prices, guaranteed camping permission, user
reviews or ratings, and testimonials. The interface carries no demo or sample data. His
Google exports are personal, so none of their values go into this public repo, its fixtures
or its tests.

## Product Principles

1. **Inspire first, answer in one tap.** Today leads with somewhere to go. The four needs, with
   the nearest usable place and its distance, are always one tap from it.
2. **Usable beats near.** Open now, a gym he can get into, a camp the van qualifies for and a
   cheaper fill all matter as much as distance.
3. **No signal is normal.** Anything that only works online is a bonus, never the answer.
4. **Say what is known, and how well.** Show age, source and uncertainty in plain words
   instead of a confident guess.
5. **Hand off cleanly.** Sally decides where, the maps app decides how to get there, and
   nothing extra sits between them.

## Accessibility & Inclusion

- Every interactive element has an accessibility label and a target of at least 44 pt.
- Status is always an icon plus words, never colour alone.
- Reduce Motion is respected: crossfades only.
- Light and dark are both fully designed.
- Judge screens at the default text size. Malin asked on 2026-12-15 not to spend time on
  other sizes: keep what already works, do not polish it.
