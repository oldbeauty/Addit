---
version: alpha
name: Addit — Clearcoat
description: >-
  A dark stage where the album art is the only colour, Liquid Glass for
  whatever floats over it, Y2K gloss and chrome light on objects, and type as
  precise and quiet as the best fintech apps. Dark only. Units are iOS points
  (1px here = 1pt).
colors:
  primary: "#FFFFFF"               # ink: names, statements, glyphs
  on-primary: "#000000"            # text on a light accent (legibleForeground)
  neutral: "#121212"               # the stage (Color.appBackground)
  surface: "#FFFFFF0F"             # 6% white: groups, chips, quiet tiles
  surface-raised: "#FFFFFF1A"      # 10% white: a surface on a surface
  hairline: "#FFFFFF1F"            # 12% white: cover edges (GlassRim's base line)
  divider: "#FFFFFF14"             # 8% white: between rows of a group
  on-surface-secondary: "#EBEBF599" # system secondaryLabel: metadata, continuations
  on-surface-tertiary: "#EBEBF54D"  # system tertiaryLabel: fine print
  scrim: "#00000066"               # 40% black behind a tray
  smoke: "#1212128C"               # 55% stage: the tint that makes a tray smoked glass
  accent: "#FFFFFF"                # the user's accent (ThemeService); white unless they pick one
  error: "#FF453A"
typography:
  hero-number:
    fontFamily: BDO Grotesk
    fontSize: 56px
    fontWeight: 600
    lineHeight: 1.0
    letterSpacing: -1.7px
    fontFeature: tnum
  display:
    fontFamily: BDO Grotesk
    fontSize: 32px
    fontWeight: 600
    lineHeight: 1.08
    letterSpacing: -0.8px
  title-lg:
    fontFamily: BDO Grotesk
    fontSize: 26px
    fontWeight: 600
    lineHeight: 1.1
    letterSpacing: -0.52px
  title:
    fontFamily: BDO Grotesk
    fontSize: 22px
    fontWeight: 600
    lineHeight: 1.15
    letterSpacing: -0.35px
  headline:
    fontFamily: Inter
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: -0.22px
  body:
    fontFamily: Inter
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: -0.22px
  callout:
    fontFamily: Inter
    fontSize: 16px
    fontWeight: 500
    lineHeight: 1.3
    letterSpacing: -0.18px
  subhead:
    fontFamily: Inter
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.3
    letterSpacing: -0.13px
  label:
    fontFamily: Inter
    fontSize: 15px
    fontWeight: 500
    lineHeight: 1.3
    letterSpacing: -0.13px
  eyebrow:
    fontFamily: Inter
    fontSize: 13px
    fontWeight: 500
    lineHeight: 1.3
    letterSpacing: -0.04px
  footnote:
    fontFamily: Inter
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.3
    letterSpacing: -0.04px
  caption:
    fontFamily: Inter
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.25
    letterSpacing: 0px
rounded:
  xs: 6px        # mini-player artwork
  sm: 12px       # covers, and tiles that stand in for them
  md: 14px       # a surface inside a tray (38 − 24 padding)
  lg: 20px       # a group on a sheet; the collapsed player
  xl: 38px       # trays; the expanded player
  full: 9999px   # buttons, chips, discs
spacing:
  xxs: 4px       # label inset from its cover
  xs: 8px        # floating glass from the screen's edge
  sm: 12px       # grid margin and gutter
  md: 16px       # text margin on the library; padding inside tiles and rows
  lg: 20px       # page margin on a sheet
  xl: 24px       # padding inside a tray; gap between blocks
  xxl: 32px      # before a footer
motion:
  morph:
    duration: 450ms
    timingFunction: "spring(response: 0.45, dampingFraction: 0.85)"
  snappy:
    duration: 220ms
    timingFunction: "snappy"
  slide:
    duration: 260ms
    timingFunction: "cubic-bezier(0.33, 1, 0.68, 1)"
  press:
    duration: 80ms
    timingFunction: "ease-out"
  shimmer:
    duration: 1800ms
    timingFunction: "linear"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-primary}"
    typography: "{typography.headline}"
    rounded: "{rounded.full}"
    height: 52px
  button-glass:
    backgroundColor: "liquid-glass(regular, interactive)"
    textColor: "{colors.primary}"
    typography: "{typography.headline}"
    rounded: "{rounded.full}"
    height: 52px
  button-quiet:
    textColor: "{colors.on-surface-secondary}"
    typography: "{typography.callout}"
    height: 44px
  tray:
    backgroundColor: "liquid-glass(regular, tint: {colors.smoke})"
    rounded: "{rounded.xl}"
    padding: 24px
  list-group:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.lg}"
  list-row:
    textColor: "{colors.primary}"
    typography: "{typography.callout}"
    padding: 16px
  chip:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.md}"
    padding: 14px
  segmented:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.full}"
    height: 44px
    padding: 4px
  segmented-thumb:
    backgroundColor: "liquid-glass(regular, interactive)"
    textColor: "{colors.primary}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    height: 36px
---

# Addit design language: Clearcoat

Read this before any UI work. The tokens above are the rule; the prose says
why. The code for all of it is `Addit/Utilities/Clearcoat.swift`; every value
there is a token here, so change both or neither.

## Overview

Addit is a glass instrument for your own music. The album art is the colour.
Glass floats over it. Light moves across objects the way it did on 2000s
chrome. The type is precise enough to sit beside a bank's.

**Direction (the user, 2026-12-12):** "mostly Y2K and liquid glass" at the high
level; for "font and spacing and lettering," forward-looking. The parts of the
app the user is proud of are the full player, the mini player and the library.
Everything else should look like it belongs with them.

### The canon: what the liked screens already do

- **Library** — content is the interface. A tight Cosmos grid: 12pt margins
  and gutters, square covers (183pt on a 402pt phone), continuous 12pt corners,
  a still 12% white hairline. Names are small and quiet: the title in Inter 15
  medium, the artist in Inter 12 secondary, 4pt in from the cover, fading
  rather than ending in "…", and coming and going as the grid scrolls. The
  chrome is a few glass discs that melt into one shape: the dock (44 / 56 / 44)
  and the picker capsule with its 3D Drive mark.
- **Mini player** — one 96pt glass card, 20pt corners, 8pt off the sides.
  One row: 44pt art with 6pt corners, two lines of text, the waveform as the
  scrubber in the accent, one glyph. Everything it needs and nothing else.
- **Full player** — the same glass card grown to the top. It's not a new
  screen. It springs (0.45 / 0.85) to 38pt corners over a 28% scrim. Big art
  sits with 24pt margins, under a centred Inter 20 semibold title. The
  transport is plain glyphs around a 60pt play. A toggle that's on is a white
  glyph on an accent disc. Text over glass gets a flat contrast panel *under*
  the glass, never darker glass.

### Principles

1. **The art is the colour.** Chrome is white, greys and glass. Colour comes
   from covers, album colours (the globe's core), brand marks, and the one
   accent the user picks. No hues of our own: no blue, no cyan, no gradient
   washes.
2. **Glass floats; content sits.** Liquid Glass is for what floats over
   content: the pill, the dock, the picker and trays.
   Content sits on the stage or on quiet surfaces. Never put glass on glass.
   Never put long text on clear glass.
3. **Grow, don't present.** A control becomes the thing it opens (pill →
   player, + → search). New UI rises from where the finger is, or from the
   bottom where the player lives, on the player's spring.
4. **Y2K lives in objects and light.** It shows up as gloss, chrome highlights
   that follow the phone's tilt (`GlassRim`), translucent candy plastic,
   raymarched 3D ornaments, and bubbly capsule geometry. Never in the type,
   and never as decoration for its own sake.
5. **Type is the precision.** Two faces, display tracking pulled tight,
   two-tone statements, tabular numbers that roll. Hierarchy comes from size,
   weight and grey, not colour, boxes or capitals.
6. **Numbers are the hero.** Set a count, time or progress the way a bank
   sets a balance: big, tabular, rolling when it changes.
7. **Say it plainly, and say where the data goes.** Trust is a design
   material (see Voice).
8. **Motion explains.** Things track the finger exactly, springs settle them,
   numbers roll, and work in progress shimmers. Nothing blinks or ticks.

### Scope

- **Dark only.** `Info.plist` forces Dark, and so does `ThemeService.forcesDark`.
- **iPhone first.**
- **The first run was built to this first** (2026-12-12): the empty library,
  Find Music in Drive, the heads-up before Google and the Drive card. The rest
  of the app moves over a screen at a time, and only when that screen is the
  task. Don't restyle a screen in passing.

## Colors

- **Stage** `#121212`, everywhere content sits (`.appBackground()`).
- **Ink** has three levels: primary white; `.secondary` (the system's
  secondary label, which the library's names already use) for metadata and the
  grey half of a statement; `.tertiary` for fine print. Use the hierarchical
  styles rather than hand-mixed greys, so text keeps its level over glass.
- **Surfaces** are white at 6% (`surface`) and 10% (`surfaceRaised`), with no
  shadow under them. They group; they don't box.
- **Accent** is the user's (default white). Use it only for the primary
  button, a selection, a toggle that's on, and the waveform. Never for body
  text or links. Text on an accent fill takes `legibleForeground`; a white
  glyph on an accent fill sits on `legibleUnderWhiteLabel`.
- **Brand marks** (Google's, Microsoft's) keep their own colours. Nothing else
  we draw borrows them: the consent row's ticked box is white, not Google's
  blue.
- **Never:** blue or cyan UI, purple-to-blue gradients (the AI-template look),
  glow on text, or colour used to mean "important". Use weight and size for
  that.

## Typography

**Two faces.** BDO Grotesk DemiBold is for statements and hero numbers. Its
dense, slightly condensed forms give the big moments a voice. Inter is for
everything you read, and it's the face the library and the player already
speak. Inter alone is the most common UI face of the decade: fine for reading,
anonymous for identity. Pairing a display grotesk over Inter is the fintech
pattern; Revolut reportedly sets Aeonik over Inter. Both faces are bundled,
both have tabular figures, and both scale with Dynamic Type (`relativeTo:`).

| Role (`TypeRole`) | Face | Size | Tracking | Use |
|---|---|---|---|---|
| `heroNumber` | BDO 600 | 56 | −1.7 | the count a screen is about |
| `display` | BDO 600 | 32 | −0.8 | a screen's statement |
| `titleLarge` | BDO 600 | 26 | −0.52 | a sheet's statement |
| `title` | BDO 600 | 22 | −0.35 | a tray's statement |
| `headline` | Inter 600 | 17 | −0.22 | buttons, a step's or tile's name |
| `body` | Inter 400 | 17 | −0.22 | reading |
| `callout` | Inter 500 | 16 | −0.18 | a name in a list; quiet buttons |
| `subhead` | Inter 400 | 15 | −0.13 | the explanation under a statement |
| `label` | Inter 500 | 15 | −0.13 | a group's name (the library's album titles) |
| `eyebrow` | Inter 500 | 13 | −0.04 | the line over a hero number |
| `footnote` | Inter 400 | 13 | −0.04 | details, fine print |
| `caption` | Inter 400 | 12 | 0 | the smallest metadata |

- **Tracking tightens with size.** SF does this by itself; bundled faces
  don't, so `typeRole(_:)` sets font and tracking together. Inter's follow
  Inter's own dynamic metrics; BDO runs −1.5% to −3%. Never set a font without
  its tracking.
- **Two-tone statements.** A short sentence in white says what is; a grey
  sentence after it, at the same size, says what to do about it:
  "No songs yet. Folders with songs in them show up here."
  Use `Text(lead:rest:)`. Inline emphasis inside grey text is a word in white,
  not bold.
- **Numbers** are tabular (`.monospacedDigit()`) and roll
  (`.contentTransition(.numericText(value:))`) under an animation.
- **Names never end in "…".** They fade (`fadingTruncation()`).
- **Sentence case** for everything we set: titles, buttons, group names.
  No all-caps micro-labels. A statement that's a sentence ends in a period; a
  standalone title doesn't.
- **Left-aligned** by default (Apple's own advice for onboarding moments).
  Centre a line only under a centred object, like the player's title.
- At most three sizes on a screen, plus one hero.

## Layout

- **4pt grid.** Margins: 12 for the grid, 16 for text in the library (the
  labels sit 4pt in from the covers), 20 on a sheet, 8 for floating glass from
  the screen's edge.
- **Rhythm:** 4–8 between a statement and its explanation, 24–28 between
  blocks, 32 before a footer.
- **The grid is the library's geometry everywhere it appears.** Anything that
  stands in for albums (the empty library's waiting grid) uses
  `LibraryView.gridGutter`, `gridColumnCount` and square 12pt-corner cells.
- **The bottom band is the dock's and the pill's.** Content needs runway under
  it, and anything pinned to the bottom clears it (`NowPlayingPill.overlayHeight`).
- **One primary action per screen**, full width, at the bottom where the thumb
  is. A sheet's goes in a `safeAreaBar`, so the list goes soft under it (the
  system's scroll edge effect) instead of meeting an edge.

## Elevation & Depth

There are four planes and no drop shadows:

1. **Stage:** flat `#121212`.
2. **Surfaces:** 6% and 10% white fills.
3. **Glass:** Liquid Glass (`.glassEffect`) for what floats. It brings its own
   depth and edge light, so it gets no added shadow and no added stroke.
4. **Modal:** a 40% scrim with a tray of smoked glass over it.

Text on glass is made legible underneath it: the player's contrast panels, or
a tray's `smoke` tint. Never by darkening the text's surroundings on top.
Glass over a flat stage reads as frosted grey, which is fine for controls; give
it content to refract where you can.

## Shapes

- **Continuous corners, always** (`style: .continuous`).
- **Concentric:** an inner radius is the outer one minus the padding between
  them. A tray is 38 and its padding 24, so a chip inside is 14.
- **Radii:** 6 for the mini player's art; 12 for covers and tiles; 14 inside a
  tray; 20 for a group on a sheet and the collapsed pill; 38 for trays and the
  expanded player.
- **Capsules** for buttons and chips; **circles** for discs and picks.
- **Ornaments** (raymarched glass objects, `skill://glass-ornaments`) take the
  place of glyphs at hero moments: `StorageSourceLogo`, `FolderRecordIcon`,
  `RecordIcon`, the playing-track globe. SF Symbols stay for controls.

## Motion & Micro-interaction

- **`morph`** — `spring(response: 0.45, dampingFraction: 0.85)`, the pill's
  own spring. Use it for anything that grows, rises or settles: trays, hero
  numbers.
- **`snappy`** (0.22 s) for state that isn't movement: a selection, a label
  swapping.
- **One control turning into another** (`.glyphSwap`): the old glyph shrinks
  and blurs away as the new one grows out of the same point, as a symbol's
  Replace effect does. Whatever the two share, a ring, is drawn outside them
  and holds still. Edit mode's controls take their view-mode places this way:
  shuffle and ⋯, play and ⊕, a track's number and its trash. Under Reduce
  Motion, a cross-fade.
- **`slide`** — 0.26 s, `cubic-bezier(0.33, 1, 0.68, 1)`. Pushes are flat
  lateral pans (`FlatSlideNavigation`); don't shorten them for "snappiness".
  In SwiftUI it's `Clearcoat.slide`, for anything that crosses the screen like
  a push.
- **Press:** interactive glass answers by itself. A filled button sinks to
  0.97 in 80 ms and comes back in 180 ms. Covers use `ImprintButtonStyle`.
- **Rolling numbers** for every count that changes while you watch.
- **Waiting with nothing to show yet** is the app's one spinner
  (`LoadingIndicator`, the morphing infinity), centred, with a line saying
  what's being gathered and a count that rolls. Never show a failure while
  the work is still going.
- **Shimmer** (`.shimmering(_:)`) for a label whose work is in progress once
  there's something on screen: a 1.8 s band of light across its letters. It
  replaced the old stepped "tick".
- **Picks** fill from the centre with a little give
  (`spring(response: 0.3, dampingFraction: 0.62)`).
- **Switching a segment is a push.** Both pages cross the whole screen
  together on `slide`, edge to edge rather than inside the margins: the left
  segment's page lives off to the left, the right segment's off to the right.
  The glass thumb moves on the same curve, so the two arrive together.
- **Haptics:** `.selection` when something is picked; `.success` when work
  lands.
- Anything on its own clock asks for 60 Hz (`.sixtyHertz`).
- **Reduce Motion:** no shimmer, and trays fade instead of rising.
- **Never:** blinking, ticking pixels, or bounce for its own sake.

## Voice & Content Strategy

- **Plain, short, warm.** "No albums yet." not "Your library is currently
  empty."
- **What is, then what to do** (two-tone). Name the step the way the place it
  happens names it: Google's screens by Google's words, "Advanced",
  "Go to Addit".
- **Say where data goes:** "Read on this phone, straight from Google Drive.
  Addit has no servers."
- Numerals, not words, for counts.
- No exclamation marks, no emoji, no "Oops".
- "Not now" over "Cancel" for a way out of something that hasn't happened
  yet.
- Sentence case (see Typography).

## Components

All of these are in `Clearcoat.swift` unless named otherwise.

- **Primary button** — `Clearcoat.PrimaryButton(accent:)`. A full-width 52pt
  accent capsule with a top-lit rim and a soft gloss over its top half (the
  "clear coat"): invisible on a white accent, candy on a colour. Label in
  `headline`, `legibleForeground`. One per screen.
- **Glass button** — `Clearcoat.GlassButton()`. The same size in clear
  interactive glass, for the other way forward.
- **Quiet button** — `Clearcoat.QuietButton(alignment:)`. Grey words that
  brighten under the finger, for a way out or a way around.
- **Tray** — `.clearcoatTray(isPresented:clearance:onScrimTap:)`. Smoked glass
  that rises from the bottom over a scrim, with the expanded player's 38pt
  corner and 8/4pt insets. Content is left-aligned: an object, a statement,
  the specifics, then the primary button with the quiet one under it.
  `clearance` lifts it over the mini player when presented from inside the
  library. Used by the Google heads-up and the Drive card.
- **Waiting grid** — `LibraryEmptyState`. The library's grid as bare covers'
  edges in `hairline`, cleared in an ellipse around a `titleLarge` line and a
  grey `subhead` under it, and fading out before the dock. No buttons: the
  first step is +, and the words say so. (It replaced glass action tiles the
  user wasn't a fan of, 2026-12-16.)
- **List group and row** — `FindMusicView`. Rows on a `surface` group with a
  20pt corner and `divider`s from the name's edge. Each row: a pick, the name
  in `callout`, the amount on the right in `footnote` tabular (as an amount
  sits in a bank's list), and details under it.
- **Hero count** — `FindMusicView.counter`. An `eyebrow` line (what's counted;
  shimmering while counting), the `heroNumber`, its unit in grey `title` on
  the same baseline, then a `subhead` line.
- **Chip** — `DriveConsentRow`. A `surface` panel inside a tray, 14pt corner.
- **Segmented selector** — `Clearcoat.Segmented(selection:segments:animation:)`.
  A 44pt `surface` capsule holding the segments, with the chosen one on a
  glass thumb that flows to the next (`glassEffectID`, the dock's morph). Names
  are in `label`. The chosen name is white, on top of the glass; the others are
  grey. Each count follows its name, tabular and rolling.
  Anything that acts on the list (Select all) acts on the side shown. Only a
  tap buzzes; a switch the app makes for you doesn't. Find Music's Yours /
  Shared selector uses it.
- **Two-tone text** — `Text(lead:rest:)`.

## Do's and Don'ts

**Do**

- Start from the canon: would this sit beside the player and the library?
- Let art and brand marks be the only colour.
- Put glass on what floats, and give it something to refract.
- Set every font through `typeRole(_:)`.
- Make the number the hero when there is one.
- Animate changes to show what changed: roll, morph, shimmer.
- Measure a reference app when the user names one (Cosmos was rebuilt from a
  screenshot).

**Don't**

- Use pixel or bitmap type, readouts, ice-cyan, or glow. One exception, at
  the user's ask (2026-12-13): the first run's "Find my albums" glows, and
  its wave carries the page into the list (`FindMusicIntro`), both in the
  covers' colours. Don't spread it.
- Centre an icon over a title over a button: the template every app ships.
- Use a card with a drop shadow, a gradient background, or an all-caps label.
- Use colour to mean "important".
- Put text straight on clear glass.
- Put glass on a background layer inside a `GlassEffectContainer`. The
  container draws its glass over everything that isn't a glass view's own
  content, so the text ends up under it. Apply `.glassEffect` to the view
  whose content sits on it.
- Bring back the card-deck intro. Teach where the thing happens.
- Restyle a screen that isn't the task.

## Retired (2026-12-12)

The **Phosphor** display layer is retired: pixel/bitmap type (Departure Mono,
`Font.readout`), the ice-cyan `Phosphor.lit`/`dim`/`ghost`, `phosphorGlow`,
display wells, stepped "tick" motion for data, and the edge-lit `glassPane`.
The **TE chassis** (debossed craters, socketed `TactileButtonStyle`, engraved
labels) isn't extended to new work. Both are still drawn in `FolderWatchView`,
`ChatSongMentions`, `TrackSplitView`, `FieldAnalysisOverlay` (the launch
overlay), `ContentView`, the album page's crater and buttons, and the player's
pixel EQ. They move over when their screen does; don't strip them piecemeal.
`Phosphor.swift` keeps the shared pieces that are still current: the type
knob, `GlassRim`, and `ImprintButtonStyle`.

## Sources

The research behind this, December 2026:

- Apple, [Get to know the new design system (WWDC25)](https://developer.apple.com/videos/play/wwdc2025/356/):
  concentric shapes, capsules, bolder left-aligned type at key moments like
  onboarding.
- Apple Newsroom, [Liquid Glass](https://www.apple.com/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design/);
  NN/g, [Liquid Glass critique](https://nngroup.com/articles/liquid-glass) (glass legibility).
- TechRadar on [Liquid Glass and the Y2K hit](https://www.techradar.com/phones/iphone/apples-new-liquid-glass-design-puts-the-spotlight-on-skeuomorphism-for-the-first-time-since-ios-6-and-im-all-for-it);
  [daisyUI's Y2K trend notes](https://trends.daisyui.com/trend/y2k/); the
  [Frutiger Aero revival](https://medium.com/elevenpm/frutiger-aero-the-trend-of-2024-1be502c0b367).
- Fintech:
  - [Lazarev, best fintech apps](https://www.lazarev.agency/articles/best-fintech-apps):
    Mercury's editorial type and disciplined colour; Revolut's dark-first
    numerals.
  - [Eleken, modern fintech design](https://eleken.co/blog-posts/modern-fintech-design-guide).
  - Revolut's type, reverse-engineered: [shadcn.io](https://www.shadcn.io/design/revolut).
  - Robinhood's [identity](https://robinhood.com/us/en/newsroom/a-visual-identity-that-better-reflects-our-vision/).
- Family wallet's [simplicity, fluidity, delight](https://news.lavx.hu/article/redefining-crypto-ux-how-family-wallet-masters-simplicity-fluidity-and-delight):
  motion that orients, and trays.
- [2026 UI trend roundups](https://trends.daisyui.com/ui-design-trends-2026/)
  and [Muzli on 2026 mobile patterns](https://muz.li/blog/whats-changing-in-mobile-app-design-ui-patterns-that-matter-in-2026/).
- This file follows Google Labs' [DESIGN.md format](https://github.com/google-labs-code/design.md).
