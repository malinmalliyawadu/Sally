---
name: Sally
description: A van-life companion for New Zealand that opens on a travel poster of what today could be, drawn live from the land and the light.
colors:
  key-ink: "#143B4E"
  key-ink-raised: "#1F4D62"
  key-ink-rule: "#33606F"
  paper: "#FFF6E2"
  paper-dim: "#B9CDD0"
  ink-dim: "#4E6A75"
  paper-rule: "#E4D8BC"
  flame: "#C93D1B"
  sunlight: "#F7C873"
  bush: "#1E5A45"
  bush-on-ink: "#8FD3A6"
  clay: "#A8371F"
  ground: "#F6EAD0"
  ground-night: "#0C2634"
  panel: "#FFF9EB"
  panel-night: "#143B4E"
  panel-pressed: "#F3E6C8"
  panel-pressed-night: "#1F4D62"
  rule: "#E1D3B3"
  rule-night: "#2A5263"
  rule-strong: "#B9AB8A"
  rule-strong-night: "#4A7080"
  text-primary: "#143B4E"
  text-primary-night: "#FFF6E2"
  text-secondary: "#4A6470"
  text-secondary-night: "#B9CDD0"
  text-good: "#1E5A45"
  text-good-night: "#8FD3A6"
  text-bad: "#A8371F"
  text-bad-night: "#FF9C7D"
typography:
  poster-title:
    fontFamily: "Gabarito"
    fontSize: "116px"
    fontWeight: 900
    lineHeight: 0.9
    letterSpacing: "-0.02em"
  display:
    fontFamily: "Gabarito"
    fontSize: "60px"
    fontWeight: 900
    letterSpacing: "-1.2px"
    fontFeature: "tnum"
  title:
    fontFamily: "Gabarito"
    fontSize: "38px"
    fontWeight: 900
    letterSpacing: "-0.6px"
    fontFeature: "tnum"
  distance:
    fontFamily: "Gabarito"
    fontSize: "30px"
    fontWeight: 800
    letterSpacing: "-0.4px"
    fontFeature: "tnum"
  heading:
    fontFamily: "Gabarito"
    fontSize: "23px"
    fontWeight: 800
    fontFeature: "tnum"
  legend:
    fontFamily: "Gabarito"
    fontSize: "22px"
    fontWeight: 800
    fontFeature: "tnum"
  figure:
    fontFamily: "Gabarito"
    fontSize: "22px"
    fontWeight: 800
    fontFeature: "tnum"
  row-distance:
    fontFamily: "Gabarito"
    fontSize: "21px"
    fontWeight: 800
    fontFeature: "tnum"
  label:
    fontFamily: "Gabarito"
    fontSize: "16px"
    fontWeight: 700
    fontFeature: "tnum"
  body:
    fontFamily: "SF Pro Text, system-ui"
    fontSize: "17px"
    fontWeight: 400
  body-strong:
    fontFamily: "SF Pro Text, system-ui"
    fontSize: "17px"
    fontWeight: 600
  subheadline:
    fontFamily: "SF Pro Text, system-ui"
    fontSize: "15px"
    fontWeight: 400
  footnote:
    fontFamily: "SF Pro Text, system-ui"
    fontSize: "13px"
    fontWeight: 600
rounded:
  plate: "6px"
  thumb: "12px"
  tile: "14px"
  card: "16px"
  panel: "22px"
  capsule: "999px"
spacing:
  hair: "2px"
  xxs: "4px"
  xs: "8px"
  sm: "12px"
  md: "16px"
  screen: "20px"
  lg: "24px"
  xl: "32px"
components:
  go-button:
    backgroundColor: "{colors.flame}"
    textColor: "{colors.paper}"
    typography: "{typography.legend}"
    rounded: "{rounded.capsule}"
    height: "56px"
  go-button-compact:
    backgroundColor: "{colors.flame}"
    textColor: "{colors.paper}"
    rounded: "{rounded.capsule}"
    size: "44px"
  go-button-row:
    backgroundColor: "{colors.key-ink-rule}"
    textColor: "{colors.paper}"
    rounded: "{rounded.capsule}"
    size: "44px"
  panel-ink:
    backgroundColor: "{colors.key-ink}"
    textColor: "{colors.paper}"
    rounded: "{rounded.panel}"
    padding: "16px"
  panel-paper:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.key-ink}"
    rounded: "{rounded.panel}"
    padding: "16px"
  needs-strip:
    textColor: "{colors.text-primary}"
    typography: "{typography.label}"
    rounded: "{rounded.capsule}"
  idea-plan:
    textColor: "{colors.text-primary}"
    rounded: "{rounded.panel}"
    padding: "16px"
  round-button:
    textColor: "{colors.text-primary}"
    rounded: "{rounded.capsule}"
    size: "46px"
  round-button-on:
    backgroundColor: "{colors.sunlight}"
    textColor: "{colors.key-ink}"
    rounded: "{rounded.capsule}"
    size: "46px"
  lens-chip:
    backgroundColor: "{colors.key-ink}"
    textColor: "{colors.paper}"
    typography: "{typography.label}"
    rounded: "{rounded.capsule}"
    padding: "0 15px"
    height: "44px"
  lens-chip-selected:
    backgroundColor: "{colors.sunlight}"
    textColor: "{colors.key-ink}"
    typography: "{typography.label}"
    rounded: "{rounded.capsule}"
    padding: "0 15px"
    height: "44px"
  ink-button:
    backgroundColor: "{colors.text-primary}"
    textColor: "{colors.ground}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.capsule}"
    padding: "12px 24px"
    height: "52px"
  ink-button-disabled:
    backgroundColor: "{colors.rule-strong}"
    textColor: "{colors.ground}"
    rounded: "{rounded.capsule}"
  chip:
    textColor: "{colors.text-primary}"
    typography: "{typography.subheadline}"
    rounded: "{rounded.capsule}"
    padding: "0 14px"
    height: "36px"
  chip-selected:
    backgroundColor: "{colors.text-primary}"
    textColor: "{colors.ground}"
    typography: "{typography.subheadline}"
    rounded: "{rounded.capsule}"
    padding: "0 14px"
    height: "36px"
  card:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.card}"
  action-tile:
    textColor: "{colors.text-primary}"
    typography: "{typography.footnote}"
    rounded: "{rounded.tile}"
    height: "68px"
  status-plate-closed:
    backgroundColor: "{colors.clay}"
    textColor: "{colors.paper}"
    typography: "{typography.footnote}"
    rounded: "{rounded.plate}"
    padding: "3px 7px"
  status-plate-caution:
    backgroundColor: "{colors.sunlight}"
    textColor: "{colors.key-ink}"
    typography: "{typography.footnote}"
    rounded: "{rounded.plate}"
    padding: "3px 7px"
---

# Design System: Sally

## Overview

**Creative North Star: "The Poster a Day"**

Sally's world is the New Zealand travel poster of the 1930s: flat lithographic inks, banded skies, cut-paper hills in a lit tone and a shaded tone, one sun, one big name across the top. The difference is that Sally's posters are drawn live, on the phone, from the true shape of the land (a bundled height grid ray-marched by one Metal shader) and from the real sun and moon for where he is and what time it is. The art is the boldness. It runs edge to edge, under the status bar, and the interface sits on it as Liquid Glass, which lets the art show through and never fights it.

Two kinds of screen share one set of inks. **Art screens** (Today's posters, the Map, the Trip wall, the top of a place) carry the land, a Gabarito name fitted to the width, and glass controls over it. **Quiet screens** (lists, detail bodies, Search, Settings, Diesel, Import) are printed stock: `ground` paper by day and deep ink by night, with `panel` cards edged by a hairline `rule`. The print never blends or glows. The one thing that floats is the glass of the controls, which is how a finger knows what it can press. Depth is the order of the printing, sky behind land behind panel, with the glass laid on top.

Everything is drawn in code. The land, the plants, the white Sprinter, the app icon and every pictogram are code or SF Symbols. The only raster content is openly licensed Wikimedia Commons photos, always shown with their credit.

**Key Characteristics:**
- Flat ink in the art and the content: skies, land, water, cards and panels are bands of solid colour, never a blend.
- Liquid Glass for controls and chrome only: every button, Today's plan and needs strip, and bars that fade and blur under scrolling content. Glass is tinted by what it does, or clear.
- One deep blue-green (`key-ink`) and one warm paper (`paper`) key every poster and every panel.
- `flame` is the one action colour, on one control per screen.
- Gabarito at 800 and 900 for names and figures; SF Pro for everything else.
- The light is real: sun height picks the ink set, sun bearing picks which faces are lit.
- Calm motion, with one orchestrated moment: the light coming up on the first poster of the day.

## Colors

A printer's palette: two keying inks, one action ink, one light, one good and one bad, plus a scheme-aware set of surface tokens for screens that are not art. All values are opaque sRGB.

### Primary
- **Key Ink, deep blue-green** (`key-ink`): what every poster is keyed to. Titles on light skies, the default `Panel` on art, and the tint of the lens chips at rest. `key-ink-raised` is the pressed or raised area on it; `key-ink-rule` is a rule on it and the quiet fill of the row-style Go disc.
- **Flame, poster vermilion** (`flame`): the action. The Directions button, the compact Go disc on the one card in front, and the selected place on the map. `paper` on flame is 4.7:1.

### Secondary
- **Sunlight, warm lamp yellow** (`sunlight`): light. The sun and lamps in the art, the tint of the selected lens chip and of a switched-on round button, pictogram glyphs on ink panels, camps after dark on the map, and the caution plates (closes soon, members only, self-contained only, check payment) with `key-ink` words.

### Tertiary
- **Bush, deep native green** (`bush`): open, free, good to go. As text it resolves through `text-good`.
- **Clay, fired red** (`clay`): closed or not allowed. Only as a plate with an icon and words (`paper` on clay), or as `text-bad` text beside an icon.

### Neutral
- **Paper, unprinted stock** (`paper`): text on ink, `Panel(.paper)` on dark art, the border round every poster on the Trip wall. `paper-dim` is secondary text on `key-ink` (7:1); `ink-dim` is secondary text on `paper` (5:1); `paper-rule` is a rule on paper.
- **Ground** (`ground` / `ground-night`): the background of every quiet screen. The bars have no band of their own: content fades and blurs under them.
- **Panel** (`panel` / `panel-night`): cards and rows on `ground`. `panel-pressed` is a row under a finger.
- **Rule** (`rule` / `rule-night`): hairline card edges and dividers. `rule-strong` is a mark that must show but is not text, and the disabled ink button.
- **Text** (`text-primary`, `text-secondary`, `text-good`, `text-bad`, each with a `-night` value): the scheme-aware text set. By day they are ink on paper stock; by night, paper on deep ink.

### Scene inks
Sky bands, sun and moon discs, cloud, water, snow, mist, lit and shaded land, plants, hills, roads and the poster title colour live in `LandLight` (`LandInks` for posters, `LandMapInks` for the map), as five moods (dawn, day, golden, dusk, night) with three or four sky variants each and four land regions (north, temperate, tawny, west). They are recorded in the sidecar, not here, because they belong to the land and nothing else.

### Named Rules
**The Flat Ink Rule.** Every fill in the art and the content is one solid colour. No gradients and no drop shadows. The only blur is the system's: the glass of a control and the soft scroll edge under a bar, never content itself. A sky is four bands with a wobbled edge, not a blend.

**The One Flame Rule.** Flame marks the action and nothing else, and only one control on a screen is filled with it. In a list, the per-row Go disc drops to `key-ink-rule` so a column of flame never shouts.

**The Words With Clay Rule.** Clay never appears alone. Closed is a clay plate with an icon and words, and every status anywhere is an icon plus words, never colour alone.

**The Scene Inks Stay Home Rule.** Sky, land, water and snow inks are used only by the land renderer. Interface never borrows them; interface on art takes `key-ink`, `paper`, `sunlight` and `flame`, plus the light's own `titleInk` and `secondaryInk` for text set straight on a sky.

## Typography

**Display Font:** Gabarito (bundled variable font, OFL), set on its `wght` axis with tabular numerals
**Body Font:** SF Pro (system), through the system text styles with Dynamic Type

**Character:** Gabarito is a soft, heavy geometric face that reads like the one big word on a travel poster; SF Pro carries everything that is reading rather than looking.

### Hierarchy
- **Poster title** (900, fitted, up to 116, line height 0.9, tracking -0.02 of size): the place name on a poster. Set as large as the width allows on one or two lines; a second line is only taken when it makes the name at least 12% bigger. Its colour is the light's `titleInk` (deep ink on day and golden skies, paper on dawn, dusk and night).
- **Display** (900, 60, tracking -1.2): one hero figure per screen, such as a logged diesel price or nights in Sally.
- **Title** (900, 38, tracking -0.6): screen titles ("Search", "Sleep") and the bar title.
- **Distance** (800, 30, tracking -0.4) with a 700, 16 unit: big figures on panels and cards.
- **Heading** (800, 23): section titles, empty state titles, status banners.
- **Legend** (800, 22): a place name on a card or panel, and the word "Directions".
- **Figure** (800, 22): short figures in strips.
- **Row distance** (800, 21) with a 700, 14 unit: distances right-aligned in list rows.
- **Label** (700, 16): words on lens chips, the needs strip, and inline bar titles.
- **Body, subheadline, footnote** (SF Pro 17 regular and semibold, 15 regular, 13 semibold): row names, second lines, plates, guidance.

Gabarito sizes scale with Dynamic Type through `UIFontMetrics`. Art surfaces stop growing at the xxxLarge text size as one piece (`artTypeLimit`), so a name never gets outgrown by its own captions; lists and details keep the full range.

### Named Rules
**The Two Faces Rule.** Gabarito only for titles, names that head a screen or card, and figures. Everything else is SF Pro. Never a third face, never monospace.

**The Sentence Case Rule.** Sentence case throughout. No all-caps labels, no letter-spaced small labels, no small label above a heading.

**The Fitted Name Rule.** A poster name fills the width it is given, up to two lines, and sits in the sky above the land's title zone.

## Layout

Phone only. Art screens run full bleed under the status bar; the status bar's ink is set per screen from the art behind it (`statusBarInk`), not left to the system. Quiet screens use a 20 pt screen margin and a 4 pt spacing grid (2, 4, 8, 12, 16, 20, 24, 32). Cards pad 16; sections sit 24 below the previous block; major blocks 32 apart.

Today stacks top to bottom: the fitted name and one line of drive time in the sky; the land across the middle; then the plan (what to do, where to sleep) on a clear glass panel that slides with its poster when swiping, the full-width Directions button beside a round settings button, and the needs strip with four distances on a glass capsule; then the tab bar. The Map is the land with a scrolling lens bar across the top and a horizontal pager of place cards along the bottom. The Trip wall is a two-column masonry of posters, each inside a 6 pt paper border.

Navigation is the system tab bar (Today, Map, Trip) with Search as its detached button at the trailing end. Bar titles are Gabarito, set by `barTitle`. Scrolling screens use the system soft scroll edge (`softScrollEdges`): content fades and blurs as it passes under the bars, and where a screen opens on art there is no edge at all until the art has scrolled away (`scrollEdgeEffectHidden`). A screen's primary action pins to the bottom in a `BottomBar`, set with `safeAreaBar` so the same soft edge shows under it; the bar has no fill of its own. Search fields are the system's, in the navigation bar (Search and Your places), with the placeholder inked `text-secondary` so it reads on the glass.

Every interactive element has at least a 44 pt target.

## Elevation & Depth

Sally is printed, not lit from above. There are no drop shadows in the interface and none on the art. Depth comes from the order of printing (sky, then land in lit and shaded tones, then plants and the van) and, on quiet screens, from tone: `panel` on `ground`, separated by a one-pixel `rule`. On top of the print sits one material, Liquid Glass: the system's tab bar, navigation bar and search field, every button, and Today's plan and needs strip. Glass carries its own light and edge; nothing else is translucent.

### Named Rules
**The Printed Flat Rule.** Content is printed: a card on a quiet screen is `panel` with a hairline `rule`, a `Panel` on art is one opaque ink, and neither has blur or shadow. If content needs to stand forward, it changes ink, not elevation.

**The Glass Rule.** Glass is for what a finger uses, and for the system's chrome. A button is glass in its own shape (`glassFace`), tinted with the ink that says what it does or left clear; words on clear glass are `.primary` and `.secondary`, so they read over whatever is behind. Never tint glass with `paper` or a pale ink: it goes yellow, worst at night. Rows and cards that open something are content, not buttons, and stay flat.

## Shapes

Soft, continuous corners throughout (`style: .continuous`). Panels on art, solid or glass, are 22; cards and status banners on quiet surfaces are 16; action tiles and photo tiles about 14; status plates and tag plates 6. Buttons, chips, lens chips and the Go disc are capsules or circles. Nested shapes keep their corners concentric. The poster on the Trip wall is the one square-cornered frame: a 6 pt paper border round the art, like a print pinned to a wall.

## Components

### Buttons
Every button is Liquid Glass: `glassFace(tint, in: shape)` lays interactive glass in the button's shape, and `.buttonStyle(.glassPress)` adds a light haptic.

- **Go button** (`GoButton`): the flame action. Filled is a full-width 56 pt capsule of flame glass, "Directions" in Gabarito legend with a turn arrow in paper. Compact is a 44 pt flame glass disc with the arrow, for the one card in front. Row is the same disc tinted `key-ink-rule`, for lists. It fires a success haptic and always opens the routes in Maps.
- **Ink button** (`InkButton`): the main action on a quiet screen that is not going somewhere ("Choose files", "Import 1,160 places"). A 52 pt capsule of glass tinted `text-primary`, with `ground` words; tinted `rule-strong` when disabled.
- **Quiet text button** and **secondary button**: clear glass capsules with ink words, under or beside the main action. Never flame.
- **Action tile** (`ActionTileFace`): a 68 pt clear glass tile of icon over words on a place (Save, Call, Share); glass tinted `text-primary` with `ground` words when on.
- **Round button** (`RoundButton`): a 46 pt clear glass disc on art (settings, compass, locate), its glyph in `.primary`; tinted `sunlight` with an ink glyph when on.
- **Undo bar** (`UndoBar`): a capsule of glass tinted `text-primary` that says what just happened, with Undo.
- **Press:** the glass itself swells and lights under the finger, so a glass button does not scale; it gives a light haptic (`GlassPressStyle`). Rows and cards that open something scale to 0.97 with a light haptic (`PressableStyle`). Under Reduce Motion both dim instead.

### Chips
- **Lens chip** (`LensBar`): a 44 pt glass capsule on the map with a glyph and a Gabarito label, in one `GlassEffectContainer`. Tinted `key-ink` with paper words at rest, `sunlight` with ink words when chosen; the chosen one scrolls itself into view.
- **Filter chip** (`Chip`): a 36 pt clear glass capsule on quiet screens with ink words; selected is glass tinted `text-primary` with `ground` words. An optional quiet count follows the words.

### Cards / Containers
- **Panel** (`Panel`): a solid `key-ink` or `paper` block on art, 22 corners, 16 padding, no edge, for things that are read rather than pressed (Tonight on the map, the trip invitation).
- **Plan** (`IdeaPlan`): today's idea under the poster's land, what to do and where to sleep, on a 22-cornered panel of clear glass; rows split by a quiet hairline. It belongs to its page, so it slides with its poster.
- **Needs strip** (`NeedsStrip`): a clear glass capsule of four equal columns (shower, sleep, food, diesel), a glyph over the nearest distance in Gabarito label, both in `.primary`; each column opens its list.
- **Card** (`Card`): `panel` fill, 16 corners, one `rule` hairline, no shadow. Rows inside are split by an inset `CardDivider` lined up with the row text.
- **Place card** (map): a panel-cornered card with the place's photo, or a small poster of its own land with its pictogram, on the left, its name in legend, distance and drive time, and the compact Go disc.

### Rows and tiles
- **Place row** (`PlaceRow`, `SavedItemRow`): tile, name in SF semibold, a quiet second line with a status plate, row distance right-aligned, optional row Go. Highlights to `panel-pressed` on touch.
- **Service tile** (`ServiceTile`, `PlaceTile`): a solid ink spot with a paper SF Symbol, like a spot colour on a printed map; a place with a bundled photo shows the photo instead.

### Status
- **Status plate** (`StatusPlate`): icon plus words. Open is bush text, unknown is quiet text, closes soon and the cautions are sunlight plates with ink words, closed is a clay plate with paper words. Changes crossfade.
- **Status banner** (`StatusBanner`): the same meanings set large at the top of a place, readable from the driver's seat.

### Navigation
- **Tab bar:** the system tab bar, Today, Map and Trip, with Search detached at the trailing end. Never a custom tab bar, never a tab per category.
- **Bar title:** Gabarito title, large at the leading edge on top-level screens, label size inline elsewhere.
- **Search field:** the system's `.searchable` field in the navigation bar, always showing, never drawn in a screen's content.
- **Number entry:** the system decimal pad on a plain field (the diesel price). No custom keypads.

### The poster (signature)
`LandPoster` composes the Metal-drawn land with the sky bands, the sun or moon disc, plants, the road and the white Sprinter (`SprinterMark`), then `PosterTitle` sets the name in the light's title ink. Swiping between ideas moves sky, land and plants at different rates against the title. Turning the phone moves the eye a little into the poster: each pixel of land moves by its real distance (a depth layer painted with the poster), so near ridges slide over far ones, the sky and sun barely move, and the plants, road and Sally move most. It settles back to the painted view about 2 s after the phone is still. The first poster of the day starts in its earlier light and climbs to now over 1.2 s, once a day. On the map, after dark the land switches to night inks and camps become sunlight lamps.

### Empty states
`EmptyState`: a quiet pictogram, a Gabarito heading, one line that says what to do, and at most one ink button. It gives direction; it does not apologise.

## Do's and Don'ts

### Do:
- **Do** fill every surface of the art and the content with one flat ink from the tokens; let sky, land and water come only from `LandLight`.
- **Do** make every button glass with `glassFace` and `.glassPress`: tinted by what it does, or clear.
- **Do** let bars fade with the soft scroll edge, and hide the top edge while a screen is still on its art.
- **Do** keep exactly one flame control on a screen: the Directions button, or the compact Go on the card in front.
- **Do** pair every status colour with an icon and words; clay only ever as a plate or text beside an icon.
- **Do** set text on a sky in the light's `titleInk` or `secondaryInk`, so it reads against its own light.
- **Do** use Gabarito only for names, titles and figures, with tabular numerals, and SF Pro for the rest, in sentence case.
- **Do** use the system tab bar with Search as the detached trailing button.
- **Do** honour Reduce Motion: no light-up, no parallax or tilt, no camera flight, crossfades in place of movement, dimming in place of the press.
- **Do** say only what the data says: hours only as the data gives them and a quiet unknown when it has none, camp fees as the source gives them, "Check the signs on site" on every freedom or unknown-fee camp, diesel prices only as Malin logged them, with their age.

### Don't:
- **Don't** use a gradient or a drop shadow anywhere in the interface or the art, or blur content; the system's glass and soft scroll edge are the only blur.
- **Don't** make content glass: cards, rows, status and the art stay flat.
- **Don't** tint glass with `paper` or another pale ink; leave it clear.
- **Don't** put a solid band behind a bar, draw a search field in a screen's content, or build a custom keypad.
- **Don't** use flame for anything that is not the action, or put two flame controls on one screen.
- **Don't** use scene inks (sky, land, water, snow) in interface chrome.
- **Don't** set all-caps labels, letter-spaced small labels or a small label above a heading.
- **Don't** build a custom tab bar or a tab per category.
- **Don't** show Apple or Google map tiles; the map is Sally's own land.
- **Don't** show a number that looks like a live diesel price, or state that camping is permitted.
- **Don't** use the em dash character in any copy.
