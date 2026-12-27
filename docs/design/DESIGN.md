<!-- Status: APPROVED by the owner on 2026-12-21 ("делай, сохрани диздок и следуй ему"). This file is the
     design source of truth for the app. Mockups: boards/ (64 artboards) and the design canvas
     https://claude.ai/artifact/2nvjL9n84a4YuvX3gCCPrM . Addenda at the end (§13) take precedence. -->

# VaultApprover redesign — FINAL SPEC: "Cover & Signal"

Date 2026-12-18. **This file is the single source of truth for every board and for the Flutter build.** It supersedes
`concepts/native.md`, `concepts/signal.md`, `concepts/duo-first.md` and, where they differ, `BRIEF.md`.
Base concept: **duo-first** ("Cover & Spread": IA, strip lanes, ground/page surfaces, routing, Stand/Desk).
Grafts: **signal** (risk grammar: signal tiles, Verify signal band, pace strip, history "at the time / now"),
**native** (type-word field under the phrase, opaque status fills, Settings/PIN/Setup detail, dock state copy).
Units: pt = CSS px. Origin top-left of the window. Contrast: WCAG 2, checked by `tools/final_contrast.py`.

---

## 0. How builders use this file

1. Read §1–§7 once (≈ 15 min). Then build your boards from §9, using the components of §5 exactly.
2. Every number in §9 is a block's top–bottom (y) or left–right (x). Text blocks: the y range is the line box
   (font-size/line-height of §3.4). Sum heights before finishing; nothing may overflow the frame unless §9 says
   "cut by the bottom edge" (then draw a 24 pt fade to the background and cut the row).
3. FORMAT.md rules apply: one self-contained `.dc.html`, root fixed at the board size, inline styles, Inter +
   JetBrains Mono only, inline stroke SVG icons (§3.9), real `<button>`/`<input>`/`<label>`, no emoji, no images.
4. Dark boards use the Dark column of §3.1; boards named `*-light` use the Light column. Layout is identical.
5. If something is not specified, copy the nearest specified board; never invent new colours, sizes or copy.

---

## 1. The design in 12 lines

1. **One decision surface.** Approve exists only in the dock at the bottom of Verify. Rows, strip, tab bar,
   notifications, Live Activity, widgets and controls never carry it.
2. **Ground and page.** Lists, inputs and settings sit on *ground* (black / #F2F2F7). What you read and decide sits on
   *page* (#1C1C1E / white). Unfolded, the colour change falls exactly on the fold: list | decision.
3. **Signal first, words always.** Every request carries a signal tile — grey shield (seen before), orange triangle
   (new IP), red octagon (denied here before), orange stack (several at once). Shape, colour and word each work alone.
4. **Verify reads top-down:** signal band (level, reason, timer) → pace strip if 2+ → question → account →
   five numbered words in recessed wells (largest type) → type-word field if risky → Device | Network → hint → Deny | Approve.
5. **No green before a decision.** "Seen before" is grey. Green appears only for outcomes ("Approved", "Round-trip OK").
6. **Friction follows risk.** Seen before: compare, Approve, Touch ID. New IP, denied before, or 2+ at once: one well is
   masked and you type that word from the other screen. Deny is always one tap.
7. **Three tabs:** Requests (tray) · PIN (key) · Settings (gear). History lives inside Requests. No large titles.
8. **Duo cover is the product (375×657 usable).** No horizontal bar. The strip has three lanes: top (Back, one page
   action), hardware (Touch ID cue beside the side button), tabs (bottom). Approve sits bottom-right next to the button.
9. **The right page wins.** Unfold: what the cover showed becomes the right page, same physical spot; the list slides
   in on the left. Fold: the right page becomes the cover. Nothing is auto-picked; the timer keeps running.
10. **Stand / Desk (inner portrait, tabletop):** page on top (band + phrase readable at arm's length), ground below
    (other requests, type-word field, Deny | Approve, keyboard).
11. **Every security rule is a visible state:** arming sweep, Touch ID cue, captured note, "No longer pending",
    "Expired" — in place, never auto-advancing, never closing by themselves.
12. **One look:** Dark (default) + Light + Increase Contrast. 8 text styles + 4 mono roles, 4-pt grid, one spring,
    glass only on controls (strip items, tab bar, nav circles, sheets, menus).

---

## 2. Hard rules (check every board against these)

| # | Rule |
|---|---|
| R1 | At most one `approve`-filled button per view. On Verify it is Approve; on Setup/Lock/Storage error it is the step's primary (Continue / Sign in / Verify / Unlock / Retry). |
| R2 | Approve is always on the trailing side of the dock (right in LTR, left in RTL), Deny leading. Never first focus, never Return-key default. |
| R3 | The phrase is the largest type on Verify (≥ 22, mono semibold). All five wells identical in size and weight; none highlighted. Phrase is always LTR. |
| R4 | Status = glyph + word (+ colour). Never colour alone, never a 1 px border alone, never a left stripe. |
| R5 | Blue (`tint`) only for: selection, active tab, links/text buttons, focus ring, Touch ID cue. `approve` fill only per R1. |
| R6 | Green only for outcomes ("Approved", "Round-trip OK", success glyphs) and the platform switch track. |
| R7 | Glass only on controls: strip item capsules, tab capsule / tab bar, nav glass circles (Back, More, Close, Wipe), sheets, menus, alerts, action sheets. Never on rows, Verify, wells, banners, plates. |
| R8 | Nothing tappable and no text inside the fold band: inner landscape x 455–495, inner portrait y 455–495 (Desk: y 443–507). Only backgrounds cross it. Nothing centred on the whole inner display. Dialogs open in one half. |
| R9 | No auto-advance, no auto-select of one of several, no view that closes on expiry. Only "Approved" on compact returns to Requests after 1.5 s (Back works earlier). |
| R10 | No secrets outside the app: Live Activity, Island, widgets, control show count + time only. |
| R11 | PIN values hidden by default ("•••• ••••"), revealed one at a time; PIN Shift result has **no Copy**. |
| R12 | On the Duo say "Touch ID", never "Face ID". The iPhone (402×874) is a Face ID phone: its Approve glyph is `faceid` and copy says "Face ID"; no side-button cue on the iPhone. |
| R13 | Switches only inside rows. No chips for enums, no On/Off pills. Pickers are pushed checkmark lists. Segmented controls only for 2–4 short options inside content. |
| R14 | Danger or tint text never sits on `control` fill in Light (4.29 / 4.43:1). Destructive inline buttons use `page` fill. Secondary text on washes uses `label`, not `label2`. |

---

## 3. Tokens

### 3.1 Colour (opaque hex; IC = Increase Contrast)

| Token | Dark | Light | IC dark | IC light | Use |
|---|---|---|---|---|---|
| `ground` | #000000 | #F2F2F7 | same | same | screen base, lists, left page, Stand bottom half, strip behind roots |
| `page` | #1C1C1E | #FFFFFF | same | same | Verify, details, right page, Stand top half, boxes on ground, sheets, plates |
| `control` | #2C2C2E | #E5E5EA | #3A3A3C | #D1D1D6 | neutral buttons (Deny, Cancel, Back to requests), fields on page, evidence cells, segmented track, glyph tiles (non-signal), DEMO pill |
| `controlPressed` | #3A3A3C | #D1D1D6 | #48484A | #C7C7CC | pressed neutral buttons and rows |
| `field` (on ground) | #1C1C1E | #FFFFFF | same | same | fields placed directly on ground (= page) |
| `well` | #000000 | #F2F2F7 | same | same | phrase wells (recessed into page) |
| `wellEdge` | #2C2C2E | #D1D1D6 | #636366 | #8E8E93 | 1 pt inner border of wells |
| `separator` | #38383A | #C6C6C8 | #545458 | #8E8E93 | hairlines (draw 1 px in mockups) |
| `label` | #FFFFFF | #000000 | same | same | primary text, phrase words |
| `label2` | #98989F | #636366 | #AEAEB2 | #3A3A3C | secondary text, placeholders, numerals; ≥ 4.77:1 on every surface |
| `label3` | #6E6E73 | #8E8E93 | #8E8E93 | #6C6C70 | disabled glyphs only (never readable text) |
| `tint` | #3D9DFF | #0066CC | #5CB8FF | #0040DD | selection, active tab, links, focus ring, Touch ID cue |
| `approve` | #0A68F0 | #0A68F0 | #0050D0 | #0050D0 | Approve fill + the one primary per Setup/Lock step; white label 4.94:1 (IC 6.87) |
| `approvePressed` | #0858CC | #0858CC | #0040B0 | #0040B0 | pressed |
| `approveTrack` | #182D4C | #C9DEFC | same | same | track under the arming sweep (label on it `label2` dark 4.82 / #3A3A3C light 8.29) |
| `success` | #30D158 | #007A2E | #4AD968 | #00661F | outcomes only |
| `caution` | #FF9F0A | #B25000 | #FFB340 | #8F3E00 | New IP, several at once, < 1:00, cert expiring, offline |
| `danger` | #FF6961 | #D70015 | #FF8A84 | #B0000F | denied before, Denied outcome, destructive text, errors |
| `cautionWash` | #3C2E1B | #F9F1EB | same | same | caution band, pace strip, caution banners/chips (caution text 6.39 / 4.66) |
| `dangerWash` | #3C2727 | #FCEDEF | same | same | danger band, danger banners/chips (danger text 4.93 / 4.74) |
| `successWash` | #1F3526 | #EBF4EE | same | same | outcome band "Approved", success chips (6.51 / 4.89) |
| `selectWash` | #212E3E | #E6F0FA | same | same | selected list row on inner display (tint title 4.90 / 4.83) |
| `timerFill` | #2C2C2E | #FFFFFF + 1 pt #D1D1D6 edge | same | same | countdown capsule (caution digits 6.78 / 5.20) |
| `switchOn` | #30D158 | #34C759 | — | — | switch track only (state also shown by thumb position) |
| `badge` | #FF453A | #FF3B30 | — | — | tab badge only, white 11 bold numeral (system grammar) |
| `scrim` | #000000 @ 48 % | #000000 @ 24 % | 60 % | 30 % | behind sheets / alerts / action sheets |
| `camera` | #050505 + 1 pt #3A3A3C ring | same (hardware) | — | — | Duo outer camera circle in the strip |

Light-theme rule: status-coloured text on a wash must be **semibold** (values sit near 4.6:1).

### 3.2 Signal tiles (the risk grammar)

A signal tile is a filled rounded square with an outline glyph (stroke 2) centred, glyph size = tile × 0.5.
Sizes: **28** (r 8) · **32** (r 9) · **36** (r 10) · **48** (r 12).

| Tile | Meaning | Glyph (§3.9) | Dark fill / glyph | Light fill / glyph |
|---|---|---|---|---|
| `neutral` | Seen before (L0), calm status, app facts | `shield.check` | #3A3A3C / #FFFFFF | #E5E5EA / #3A3A3C |
| `caution` | New IP (L1) | `triangle.exclamation` | #FF9F0A / #000000 | #B25000 / #FFFFFF |
| `pace` | Several at once | `rectangle.stack` | #FF9F0A / #000000 | #B25000 / #FFFFFF |
| `danger` | Denied here before (L2), account under attack | `octagon.x` | #FF6961 / #000000 | #D70015 / #FFFFFF |
| `approved` | outcome: approved | `circle.check` | #30D158 / #000000 | #007A2E / #FFFFFF |
| `denied` | outcome: denied | `circle.x` | #FF6961 / #000000 | #D70015 / #FFFFFF |
| `time` | expired / no longer pending | `hourglass` | #3A3A3C / #FFFFFF | #E5E5EA / #3A3A3C |

Grammar: shield / triangle / octagon / stack = **risk now**; circles = **past outcomes**; hourglass / clock = **time**;
device and data glyphs are always monochrome `label2` (never brand colours).

**Risk levels** (local history only, no geo lookup, no server change):

| Level | Trigger | Tile | Band | Band word (EN / RU) | Row chip | Extra friction |
|---|---|---|---|---|---|---|
| L0 | IP has ≥ 1 approval and 0 denials | neutral | page + hairline | Seen before / Знакомый IP | plain `label2` text "Seen before" | none |
| L1 | IP never seen (or only expired) | caution | cautionWash | New IP / Новый IP | caution chip "New IP" | type word N |
| L2 | IP has ≥ 1 deny | danger | dangerWash | Denied here before / С этого IP уже отклоняли | danger chip "Denied before" | type word N; warning haptic on open (OWNER) |
| Pace | ≥ 2 pending | pace (in strip/banner) | + pace strip | 1 of 3 at once — only one can be yours | — | type word N on every request |
| Account | ≥ 3 denies in 10 min | danger | (card on Requests) | Someone may be trying to get in | — | type word N for all requests while shown |

The band shows the IP level; pace is always drawn separately so both signals stay visible.

### 3.3 Glass recipe (mockups) and materials

- **Dark glass:** `background: rgba(58,58,60,0.58); border: 1px solid rgba(255,255,255,0.12);
  box-shadow: 0 8px 24px rgba(0,0,0,0.45), inset 0 1px 0 rgba(255,255,255,0.10); backdrop-filter: blur(20px) saturate(160%)`.
- **Light glass:** `background: rgba(255,255,255,0.72); border: 1px solid rgba(0,0,0,0.06);
  box-shadow: 0 8px 24px rgba(0,0,0,0.12), inset 0 1px 0 rgba(255,255,255,0.85); backdrop-filter: blur(20px) saturate(160%)`.
- **Selected lozenge inside glass:** dark `rgba(255,255,255,0.12)`, light `rgba(0,0,0,0.06)`, radius = item radius.
- **Scroll-edge effect** (phone, under the tab bar and the nav row when content scrolls under them): a 32 pt
  gradient from the background colour at 0 % to 90 % opacity. It is the only gradient allowed.
- Content has **no shadows**. Depth = ground → page → control/well. Reduce Transparency: glass = `page` fill + 1 pt `separator`.
- App: `liquid_glass_widgets` regular variant for glass; never `GlassQuality.premium` without `useOwnLayer`.

### 3.4 Type (app: SF Pro / SF Arabic / PingFang SC, mono JetBrains Mono · mockups: Inter / JetBrains Mono)

| Style | Size / line | Weight | Inter letter-spacing (mockup) | Used for |
|---|---|---|---|---|
| `title1` | 28 / 34 | 700 | −0.4px | Setup step titles, Welcome name, Lock name on inner |
| `title2` | 22 / 28 | 700 | −0.3px | Verify question, status-face titles, Lock title, Secure title |
| `title3` | 20 / 25 | 600 | −0.3px | cover page titles (History, PIN tools, Settings), pane titles, sheet titles, Stand top-bar title |
| `headline` | 17 / 22 | 600 | −0.2px | band level word, row titles, email, button labels |
| `body` | 17 / 22 | 400 | −0.2px | settings rows, field values, body copy |
| `subhead` | 15 / 20 | 400 (600 for banner text, evidence values, inline buttons) | −0.1px | account line, second lines, text buttons |
| `footnote` | 13 / 18 | 400 / 600 | 0 | band reason, hints, labels, footers, chips |
| `caps` | 13 / 18 | 600, uppercase | +0.5px | section headers (WAITING · 3, RESULT) — never with a colon |
| `caption2` | 11 / 13 | 500 | +0.1px | strip / tab labels, badge numerals (700), DEMO pill (600 caps) |
| `monoPhrase` | 22/28 · 24/30 · 28/34 · 30/36 | 600 | 0 | phrase words (auto-fit §5.5) |
| `monoNumeral` | 13 / 18 | 500 | 0 | well numbers 1–5, `label2` |
| `monoData` | 15 / 20 (13 / 18 in rows) | 500 | 0 | IP, URL, serials, version, typed word |
| `monoPin` | 34 / 41 (40/48 on the spread plate) | 600, tabular | +2px, groups of 4 split by 12 | PIN results |
| `monoTimer` | 15 / 20 | 600, tabular | 0 | countdown digits |

No Light/Thin weights. Body is 17. Chinese: line-height ×1.4 on body/subhead/footnote. Arabic, RU: same sizes.
Phrase, IPs, URLs, emails, serials, PIN digits and countdown digits are LTR isolates in every locale.

### 3.5 Spacing (4-pt grid)

Scale 4 · 8 · 12 · 16 · 20 · 24 · 32 · 40.
- Margins: **16** on iPhone and Duo cover; spread left page **20** (x 20–435); spread right page content **x 511–851**
  (16 from the fold band); Stand/Desk **24** (x 24–645); Stand decision column **x 68.5–600.5** (532).
- Gaps: 8 inside a group (wells, cells, header→box), 12 between Verify blocks, 16 between groups, 24 before a section
  header on long lists.
- Rows: settings 44 (64 with two lines) · request 72 · history 60 · option rows with subtitle 52–56. Hit targets ≥ 44.

### 3.6 Radii

8/9/10/12 signal tiles (by size) · **12** wells, fields, evidence cells, code boxes, selected-row wash (inset 4) ·
**16** boxes (inset groups), banners, plates · capsule (h/2) all buttons, chips, timer capsule, tab bar, strip
capsules, segmented · **20** action-sheet groups · **28** sheets (top corners), alerts · **0** pages, panes, bands, strips.

### 3.7 Elevation

0 content (ground, page, boxes, wells, rows, bands, banners, plates) — opaque, no shadow ·
glass controls (§3.3) · modal = glass/page sheet + `scrim`. One sheet or alert at a time.

### 3.8 Motion and haptics

One spring `appSpring` (response 0.40 s, damping 0.80).
| Event | Spec |
|---|---|
| push / pop | 350 ms spring; ground ↔ page colour rides along |
| row insert | 250 ms height-in + 1 s `selectWash` highlight fading out; nothing under the finger moves |
| signal settle | on opening an L1/L2 request the band wash goes 22 % → final and the tile scales 0.92 → 1, 400 ms, once |
| pane swap | 120 ms cross-fade of the right page / read zone |
| arming | 500 ms linear: `approve` sweeps leading → trailing over `approveTrack`; taps ignored (RTL mirrors) |
| unfold | left page slides 24 pt out of the seam + fades in, 400 ms; right page does not move |
| Stand ↔ Desk | fold margins and phrase 28 ↔ 30, 200 ms |
| lock reveal | de-blur 30 → 0 + veil fade, 700 ms |
| Touch ID cue | opacity 1 ↔ 0.4, 1.2 s loop |
| Reduce Motion | cross-fades 150 ms only; arming = static 40 % fill then full; cue static; no blur animation |

Haptics: success = Approved · warning = Denied, Deny all · error = approve/biometric failed · selection = tab,
picker, segmented · warning on opening an L2 request (OWNER) · none on arrival, fold, unfold.

### 3.9 Icons (SF Symbols in the app; these SVGs in mockups)

All mockup glyphs: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75"
stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">`; inside signal tiles use stroke-width 2.
Sizes: 13–14 chips · 16–17 rows/cells · 20 buttons · 22 strip / outcome rows · 24 tab bar · 28/44 status faces.

| Name (SF Symbol) | Path data |
|---|---|
| `chevron.backward` | `M15 5l-7 7 7 7` |
| `chevron.forward` | `M9 5l7 7-7 7` |
| `chevron.down` (title menu ⌄) | `M6 9l6 6 6-6` |
| `ellipsis` | three filled circles r 1.7 at (6,12) (12,12) (18,12) |
| `xmark` | `M6 6l12 12M18 6L6 18` |
| `checkmark` | `M5 12.5l4.5 4.5L19 7.5` |
| `shield.check` | `M12 3l7 3v5.5c0 4.4-3 8-7 9.5-4-1.5-7-5.1-7-9.5V6z` + `M8.8 12.2l2.2 2.2 4.2-4.4` |
| `triangle.exclamation` | `M12 4L2.8 19.5h18.4z` + `M12 10v4.5` + filled circle r 1 at (12,17) |
| `octagon.x` | `M8.3 3h7.4L21 8.3v7.4L15.7 21H8.3L3 15.7V8.3z` + `M9.5 9.5l5 5M14.5 9.5l-5 5` |
| `rectangle.stack` (pace) | `M4 9h16v11H4z` + `M6.5 6h11` + `M9 3h6` |
| `circle.check` | circle (12,12) r 9 + `M8 12.3l2.7 2.7L16 9.6` |
| `circle.x` | circle r 9 + `M9 9l6 6M15 9l-6 6` |
| `clock` | circle r 9 + `M12 7v5l3.5 2` |
| `hourglass` | `M7 3h10M7 21h10M8 3v2.5c0 2.5 4 4 4 6.5s-4 4-4 6.5V21M16 3v2.5c0 2.5-4 4-4 6.5s4 4 4 6.5V21` |
| `tray` (Requests tab) | `M3 13l2.5-7h13L21 13v6H3z` + `M3 13h5l1.5 2.5h5L16 13h5` |
| `key.horizontal` (PIN tab) | circle (7.5,12) r 3.5 + `M11 12h10M17 12v3M20 12v2.5` |
| `gearshape` (Settings tab) | circle r 3 + circle r 7 + `M12 2.5v2.5M12 19v2.5M2.5 12H5M19 12h2.5M5.3 5.3l1.8 1.8M16.9 16.9l1.8 1.8M5.3 18.7l1.8-1.8M16.9 7.1l1.8-1.8` |
| `laptopcomputer` | `M5 6h14v9H5z` + `M2.5 18h19` |
| `desktopcomputer` | `M3 4.5h18v11H3z` + `M9 20h6M12 15.5V20` |
| `iphone` | rect x 7 y 2.5 w 10 h 19 rx 2.5 + `M11 5h2` |
| `globe` | circle r 9 + `M3 12h18` + ellipse (12,12) rx 4 ry 9 |
| `network` (IP) | circles r 2 at (12,5) (5,19) (19,19) + `M12 7v5M5 17v-2.5h14V17` |
| `touchid` | `M12 4a7 7 0 0 1 7 7v1.5M5 11a7 7 0 0 1 3.5-6M12 8a3.5 3.5 0 0 1 3.5 3.5V14c0 2-.6 3.8-1.6 5.3M8.5 11.5A3.5 3.5 0 0 1 9.4 9M12 11.5V14c0 2.6-.9 4.9-2.4 6.5M8.5 14c0 1.7-.6 3.2-1.6 4.4M5 14.5c0 .9-.2 1.7-.5 2.5` |
| `faceid` | `M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M9 9.5v1M15 9.5v1M12 9.5v3.5h-1M9 15.5a4 4 0 0 0 6 0` |
| `lock` | rect x 5 y 10.5 w 14 h 10 rx 2.5 + `M8 10.5V8a4 4 0 0 1 8 0v2.5` |
| `eye` | `M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z` + circle r 3 |
| `eye.slash` | `eye` + `M4 4l16 16` |
| `rectangle.slash` (captured) | `M3.5 6h17v10.5h-17z` + `M8 20h8` + `M4 4l16 16` |
| `radiowaves` (Listening) | filled circle r 1.8 + `M8.5 8.5a5 5 0 0 0 0 7M15.5 8.5a5 5 0 0 1 0 7M5.6 5.6a9 9 0 0 0 0 12.8M18.4 5.6a9 9 0 0 1 0 12.8` |
| `wifi.slash` (Offline) | `M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.6 15.8a5 5 0 0 1 6.8 0` + filled circle r 1 at (12,19) + `M4 4l16 16` |
| `arrow.up.right` | `M8 16L16 8M9 8h7v7` |
| `eraser` (Wipe) | `M14.5 4.5l5 5-9 9H6l-2.5-2.5z` + `M9 9.5l5 5` + `M10.5 18.5h9` |
| `doc.on.doc` (Copy) | `M9 8h10v12H9z` + `M5 16V4h10` |
| `info.circle` | circle r 9 + `M12 11v5.5` + filled circle r 1 at (12,7.8) |
| `arrows.swap` (PIN Shift) | `M4 8h14M14.5 4.5L18 8l-3.5 3.5M20 16H6M9.5 12.5L6 16l3.5 3.5` |
| `list.number` (PIN 24) | `M10 6h10M10 12h10M10 18h10M5 4.5v3.5M4 14h2l-2 3h2` |
| `usbkey` (YubiKey) | rect x 3 y 8 w 12 h 8 rx 2 + `M15 10h5v4h-5` + circle (8,12) r 1.5 |
| `grid` (Legacy) | 9 filled circles r 1.2 at x,y ∈ {6,12,18} |
| `envelope` (Email 2FA) | `M3.5 6h17v12h-17z` + `M3.5 6.5l8.5 6 8.5-6` |
| `number.square` (authenticator) | rect x 4 y 4 w 16 h 16 rx 4 + `M9 9h6M9 12h6M9 15h4` |
| `lifepreserver` (recovery) | circle r 9 + circle r 4 + `M5.6 5.6l3.6 3.6M14.8 14.8l3.6 3.6M18.4 5.6l-3.6 3.6M9.2 14.8l-3.6 3.6` |
| `server` | rect x 4 y 4 w 16 h 7 rx 2 + rect x 4 y 13 w 16 h 7 rx 2 + filled circles r 1 at (8,7.5) (8,16.5) |
| `doc.badge` (certificate) | `M6 3h8l4 4v14H6z` + `M14 3v4h4` + circle (12,14) r 2.5 |
| `battery` | rect 0 0 22 11 rx 3 stroke label 40 % + inner fill rect 2 2 15 7 rx 1.5 label + nub 2×4 |

### 3.10 App mark

Squircle (radius = 0.225 × size), fill **#000000** with a 1 pt #2C2C2E edge in both themes; centred `shield.check`
glyph at 0.56 × size, stroke `approve` #0A68F0, stroke-width 2 (at 56). Sizes 28 · 40 · 48 · 56. Used on Lock,
Setup, About, the spread Setup pane. The final icon is a separate task.

---

## 4. Frames: device chrome and region map

| Frame | Board size | Safe content | Bars | Fold |
|---|---|---|---|---|
| **PH** iPhone | 402×874 | x 16–386, y 54–840 | status 0–54; nav row 54–98 (pushed pages); glass tab bar x 21–381 y 778–840 (roots) | — |
| **OUT** Duo cover | 466×678 | x 0–375 (content x 16–359), y 0–657 | strip x 375–466 (app column x 398.5–442.5) | — |
| **INL** Duo spread | 951×669 | y 0–649; left page x 0–475 (content 20–435); right page x 475–867 (content 511–851) | strip x 867–951 (app column 887–931) | x 475, band 455–495 |
| **INP** Duo Stand | 669×951 | x 24–645, y 92–931 | status 0–40; top bar 40–92 | y 475, band 455–495 |
| **DESK** tabletop | 669×951 | as INP | as INP | y 475, active band 443–507 |

### 4.1 PH chrome
- Status bar 0–54 on the screen's top surface: "9:41" Inter 17/22 600 `label` at x 34–80, y 16–38; Dynamic Island
  black capsule 124×36 at x 139–263, y 11–47 (#000 in both themes); battery (§3.9) 25×12 at x 350–375, y 21–33.
- Home indicator: 134×5 capsule `label` at x 134–268, y 861–866 (on every PH board).
- Nav row (pushed pages) 54–98: Back = glass circle 44 at x 16–60 with `chevron.backward` 17 `label`; title
  `headline` centred; trailing glass circles 44 ending at x 386.
- Tab bar (roots only: Requests, PIN tools, Settings): §5.21.

### 4.2 OUT chrome (Duo cover)
- Content area x 0–375 on the screen surface. **No horizontal bar.** Bottom 657–678 is inset: nothing drawn there.
- Strip x 375–466, same fill as the surface it serves (ground behind Requests/History/PIN tools/Settings/Setup;
  page behind Verify, History detail, Secure). No divider line between content and strip.
- System zone 0–104: camera circle ⌀52 at x 394.5–446.5, y 10–62 (`camera` token); "9:41" Inter 15/20 600 `label`
  centred at x 420.5, y 68–88; battery 24×11 centred, y 92–103.
- Top lane 112–240: up to two glass capsules 52×60 (r 26) at x 394.5–446.5, y 112–172 and 180–240; each holds
  symbol 22 (y +10…+32) over `caption2` label (y +38…+51), `label` colour. Order: Back/Close first, then one page action.
- Hardware lane 248–464: empty except the Touch ID cue (§5.24).
- Tab lane: one glass capsule 52×184 (r 26) at x 394.5–446.5, y 469–653; items 44×56 at x 398.5–442.5,
  y 473–529 (Requests), 533–589 (PIN), 593–649 (Settings). Shown on roots and list pushes (History, Settings
  sub-pages); hidden on task views (Verify, PIN tool pages, Setup, Lock, Secure your account).

### 4.3 INL chrome (Duo spread, landscape)
- Left page x 0–475 = `ground`; right page x 475–867 = `page`; strip x 867–951 = `page`.
- Fold guide: 1 px dashed vertical line at x 475, colour `label` at 15 % opacity, full height (review aid).
- Strip system zone: "9:41" 15/20 600 centred at x 909, y 14–34; battery y 40–51. Top lane capsules 52×60 at
  x 883–935, y 64–124 and 132–192 (only on task views, e.g. Setup Back). Tab capsule 52×184 at x 883–935, y 465–649,
  items at y 469 / 529 / 589. Tabs stay visible whenever a root list is on screen.
- Each page has its own header inside its content box; no bar spans the fold.

### 4.4 INP chrome (Duo Stand, portrait) and DESK
- y 0–475 = `page` (status + top bar + read zone); y 475–951 = `ground` (decide zone). Fold guide: 1 px dashed
  horizontal line at y 475, `label` 15 %. Settings and History-list boards use ground for the whole board (see §9).
- Status 0–40: "9:41" 15/20 600 at x 24, y 10–30; battery 24×11 at x 621–645, y 15–26.
- Top bar 40–92: title `title3` at x 24, y 54–79 (pushed: Back glass circle 40 at x 24–64, y 46–86, title at x 76);
  trailing glass tab capsule 340×44 (r 22) at x 305–645, y 44–88 (§5.22). Task views hide the tab capsule and may show
  a glass circle 40 action (Wipe) at x 605–645.
- DESK: same as INP; nothing but backgrounds in y 443–507; read zone content ends ≤ 440; decide zone starts ≥ 511.

### 4.5 Keyboard drawing (mockups)
- Fill: dark #1F1F21 with keys #4A4A4C; light #D1D3D9 with keys #FFFFFF (key shadow 0 1px 0 rgba(0,0,0,0.3)).
  Key radius 8, letters Inter 22/28 400 `label`, special keys (shift, delete, 123, return) dark #333335 / light #ABB0BC
  with 17 glyph or 15 label.
- Letters (OUT, x 0–375, top 418, height 260): rows of 31×42 keys with 6 gaps; row tops at 428, 481, 534, 587;
  row 1 q–p (10 keys, x 3…), row 2 a–l (9 keys, inset 18), row 3 shift 42 · z–m (7) · delete 42, row 4 "123" 80 ·
  space · "done" 80. PH: top 538, height 336, keys 34×44, row tops 548, 604, 660, 716; bottom 34 left empty.
- Number pad (PH top 583 / OUT top 418 / INP top 611): 3 columns × 4 rows, keys (W − 4×6)/3 × 46, gap 6; digit
  Inter 25/30 400 + letters `caption2` `label2` ("ABC" …); last row: blank · 0 · delete glyph.

---

## 5. Components (anatomy and measurements)

Every component exists once and is sized by its container (compact / spread page / Stand), never by device name.

### 5.1 Signal band (Verify head) — the signature
- Full-bleed across the Verify surface: OUT x 0–375; PH x 0–402 at y 98–162; INL x 475–867; INP x 0–669.
- Height **64** (level word + 1 reason line); **82** when the reason wraps to 2 lines; **56** in INP/DESK;
  **44** compact (OUT/PH while typing: tile 28 + level word only).
- Tile (§3.2) 36 at x = content left, vertically centred (OUT y 14–50); INP tile 32.
- Text block from tile + 12: level word `headline` (band-relative y 12–34) in the level colour (L0: `label`);
  reason `footnote` 13/18 (y 34–52) in `label` on washes, `label2` on the neutral band.
- Timer capsule (§5.4) trailing, right edge = content right, vertically centred.
- Fill: L0 `page` with a 1 px `separator` line at the bottom; L1 `cautionWash`; L2 `dangerWash`; outcome Approved
  `successWash`; Denied `dangerWash`; Expired / No longer pending `page` + hairline with the `time` tile.
- Copy (EN): L0 "Seen before" / "Approved here 6 times" · L1 "New IP" / "First sign-in from this IP" ·
  L2 "Denied here before" / "You denied it today at 09:40" · Approved "Approved" / "The other device is signing in."
  · Denied "Denied" / "Chrome · macOS was not signed in." · Vanished "No longer pending" / "Answered on another device,
  withdrawn or expired." (2 lines → 82) · Expired "Expired" / "Timed out at 9:46. Start again on the other device."
- Outcome / vanished / expired bands have no timer capsule.
- VoiceOver: one element read first, e.g. "Caution. New IP. First sign-in from this IP. 4 minutes 32 seconds left."
- RTL: tile on the right, timer on the left; the ring sweep is not mirrored.

### 5.2 Pace strip (inside Verify when ≥ 2 pending)
- Directly under the band, full-bleed, **36** tall (INP/DESK 32), `cautionWash`; a 1 px `separator` line between band and strip.
- `rectangle.stack` glyph 16 `caution` at content left (vertically centred); text from +24: `footnote` 600 `label`
  "1 of 3 at once — only one can be yours" (RU "1 из 3 одновременно — ваш только один"). No actions.

### 5.3 Pace banner and other banners (on ground, where the list is)
- Box r 16, padding 12, min height 56 (one line) / **64** (two lines). Tile 28 at left +12, vertically centred; text
  from +52, `subhead` 600 `label`, ≤ 2 lines; optional trailing inline button 36 (§5.18) with 12 right padding.
- Kinds: **pace** `cautionWash` + pace tile, "3 requests at once — only one can be yours" + inline "Deny all"
  (`page` fill, `danger` text); **account** `dangerWash` + danger tile, "Someone may be trying to get in" + footnote
  `label` "3 requests denied in 10 minutes." + trailing text "Secure ›" (`label`); **info** `page` box + neutral tile 28
  with `info.circle`, e.g. "Signed out by the server. Sign in again."; **caution (PIN 24)** `cautionWash` + caution tile.

### 5.4 Timer capsule
- 84×32 capsule, `timerFill`; ring 18 (stroke 2.5, track `separator`, progress `label2`, arc = time left / 5:00,
  clockwise from 12 o'clock) at left 10; digits `monoTimer` `label` at left 34. Under 1:00 ring and digits `caution`.
- Compact band (typing): 76×28, ring 16. In rows: no capsule, just ring 16 + `monoTimer` digits.

### 5.5 Phrase wells (hero)
- Well: `well` fill, 1 px inner `wellEdge` border, r 12. Inside: 12 padding · numeral `monoNumeral` `label2`
  (12 wide) · 6 gap · word `monoPhrase` 600 `label`, left-aligned, never truncated.
- Auto-fit: size = largest of {22, 24, 28, 30} with `0.6 × size × 9 + 42 ≤ wellWidth` (Desk: + 37, padding 10).
- Grids: compact **2+2+1** (gap 8; well 5 stays column width, sixth cell empty); INP/DESK **3+2** (column gap 9,
  row gap 8); AX sizes 1 column.
  | Frame | Well | Size | Height |
  |---|---|---|---|
  | OUT, INL page | 167.5 / 166 wide | 22 | 48 |
  | PH | 181 | 24 | 52 |
  | INP | 201 | 28 | 56 |
  | DESK | 201 | 30 | 60 |
  | compact typing mode | same width | 22 | 40 |
- **Masked well** (type-word step): no fill (shows `page`), 1.5 px dashed `label2` border, numeral, then "?" in
  `monoPhrase` `label2`, then 8 gap and "other screen" `footnote` `label2`.
- **Small read-only wells** (History detail): 36 tall, `monoData` 15/20 600, grid 3+2, gap 8.
- Label above the wells (8 above): `footnote` 600 `label2`, sentence case: "Compare all 5 words with the other screen";
  type-word mode: "Compare 4 words · type word 3 below" (N per request). RU "Сверьте все 5 слов с другим экраном".

### 5.6 Type-word field (risk step)
- Directly under the wells, 12 gap. 48 tall, r 12, `control` fill (on page). Placeholder `body` `label2`
  "Type word 3 from the other screen"; typed text `monoData` 17/22 500 `label`. Focus: 2 px `tint` inner ring.
- Match (case-insensitive, trimmed): trailing `circle.check` 20 `success` at right −12; Approve arms (sweep) and unlocks.
- Mismatch (after Done or 9 characters): `footnote` `danger` line 6 below with `octagon.x` 14:
  "Doesn't match word 3. Check the other screen."
- N is random 1–5, chosen once per request, kept across fold, rotate, relaunch.

### 5.7 Evidence cells (Device | Network)
- Two cells side by side, (W − 8)/2 × **56**, `control` fill, r 12, padding 12 horizontal / 8 vertical.
- Label `footnote` `label2` ("Device" / "Network") y +8…+26; value y +28…+48: device `subhead` 600 `label`
  ("Chrome · macOS"), IP `monoData` 15 `label` ("203.0.113.42"). The trust word is not repeated (the band carries it).
- INP/DESK: three cells 201×**36**, r 10, glyph 16 `label2` + value on one line: `laptopcomputer` "Chrome · macOS" ·
  `network` "203.0.113.42" · `clock` "No approvals yet" / "6 approvals" / "1 denied".
- RTL: the cells swap sides (Device on the right).

### 5.8 Decision dock
- Hint `footnote` `label2` centred, 18 tall; 8 gap; two 50-tall capsules, equal width, 12 gap. Pinned to the bottom of
  the Verify surface; the body scrolls above it.
- Deny: `control` fill, `headline` `label` "Deny". Approve: `approve` fill, white `headline`, glyph 20 + 8 + "Approve"
  (`touchid` on Duo, `faceid` on PH). Label "Approve with Touch ID" only when the dock is ≥ 480 wide (INP/DESK).
- Positions: OUT hint 573–591, buttons 599–649 (Deny 16–181.5, Approve 193.5–359) · PH hint 756–774, buttons
  782–832 (Deny 16–195, Approve 207–386) · INL hint 565–583, buttons 591–641 (Deny 511–675, Approve 687–851) ·
  INP/DESK hint 835–853, buttons 861–911 (Deny 68.5–328.5, Approve 340.5–600.5).

| State | Approve slot | Deny | Hint |
|---|---|---|---|
| ready | `approve`, glyph + "Approve" | live | "Approve only if you started this sign-in" |
| arming (500 ms after any layout/selection/list/fold/rotation/theme/keyboard change) | `approveTrack` with `approve` sweeping from the leading edge (draw 60 % filled), label white 70 % | live | unchanged |
| locked (type-word pending) | `control` fill, `label2` "Approve", no glyph | live | "Type word 3 to unlock Approve" |
| Touch ID pending (Duo) | `approve`, `touchid` + "Touch ID…" | live | "Use Touch ID on the side button" + cue §5.24 |
| approving | `approve`, spinner 20 + "Approving…" | disabled (40 %) | unchanged |
| failed | `approve`, "Try again" | live | `danger`: "Couldn't approve. Check the connection." |
| biometric failed | `approve`, "Approve" | live | `danger`: "Touch ID didn't match. Try again." |
| locked out | `control`, `label2` "Approve" | live | `danger`, 2 lines: "Touch ID is locked. Unlock your phone with its passcode, then try again." |
| captured / mirrored | note block (not a button): `control` capsule, `rectangle.slash` 17 `label2` + `subhead` 600 `label2` "Off while shared" | live | 2 lines `label2`: "Approve is off while the screen is shared or recorded. Deny still works." (hint rises 18) |
| approved / denied / vanished / expired | dock replaced by one neutral 50 "Back to requests" (compact only; panes show nothing) | — | Approved: "Returning to requests…" |
| AX text | stacked: Deny 50 on top, Approve 50 below, 12 gap | | wraps |

Focus order: band → question → account → wells 1–5 → field → Device → Network → Deny → Approve. Initial focus = band.

### 5.9 Verify layouts (the same blocks, per frame)
See §9 for full boards. Block order never changes: band → pace → question (`title2` "Is this you signing in?") →
account (`subhead` `label2` "alex@example.com · vault.example.com") → label → wells → field → cells → hint → dock.
Gaps: band/pace → question 12 (16 without pace); question → account 2; account → label 16; label → wells 8;
wells → field 8; field/wells → cells 12.

**Compare-and-type mode** (field focused, keyboard up): band shrinks to 44, pace stays, question/account/cells
collapse, wells shrink to 40, the hint hides and the dock rides 50 pt above the keyboard (OUT: field 258–306, dock 318–368, keyboard 418–678; PH: compact band 98–142, pace 142–178, label 190–208, wells 216–352, field 360–408, dock 420–470, keyboard 538–874).
Leaving the field restores the full layout. Keyboard show/hide re-arms Approve.

### 5.10 Request row (box on ground; ruled on page)
- 72 tall. Tile 36 (signal level) at x +12, vertically centred. Text from x +60.
- Line 1 (y +13…+35): `headline` "Chrome · macOS"; trailing: ring 16 + 6 + `monoTimer` "4:32", then 8 + chevron 13
  `label2` at right −12. Under 1:00 ring + digits `caution`.
- Line 2 (y +38…+56): IP `monoData` 13 `label2` + 8 + chip (§5.12).
- 1 px `separator` from x +60 to the right edge between rows. No buttons, no swipe actions.
- Selected (inner): `selectWash` rect inset 4, r 12; title in `tint`. New arrival: 1 s `selectWash` highlight.
- Stand "Also waiting" variant: 60 tall, tile 28, line 1 device + trailing timer, line 2 IP + chip.

### 5.11 History row
- 60 tall. Outcome glyph 22 at x +12 (`circle.check` `success` / `circle.x` `danger` / `clock` `label2`); text x +46.
- Line 1 (y +10…+32): `headline` device; trailing time `subhead` `label2` ("09:40", "18:21", "Dec 14") + chevron.
- Line 2 (y +34…+52): outcome word `footnote` 600 in its colour ("Approved" / "Denied" / "Expired" in `label2`) +
  " · " + IP `monoData` 13 `label2` (+ " · 3 s" when the answer time is known).

### 5.12 Chips
- 22 tall capsule, 8 horizontal padding, glyph 12 + 4 + `footnote` 600. Caution "New IP" (`cautionWash`, `caution`,
  triangle); danger "Denied before" (`dangerWash`, `danger`, octagon); neutral "Seen before" = plain `footnote` 400
  `label2`, no fill, no glyph. Success chip "Round-trip OK" (`successWash`, `success`, circle.check).
  RU short forms: «Знакомый» · «Новый IP» · «Отклоняли».

### 5.13 Status header (Requests root)
- Line 1 (22 tall): email `headline` `label` (middle-truncated) [+ DEMO pill: `caption2` 600 caps `label2` on `control`,
  20 tall, 8 padding, 8 after the email]; trailing text button "Check now" `subhead` `tint` (44 hit).
- Line 2 (18 tall, 4 below): `radiowaves` 14 `label2` + 6 + `footnote` `label2` "Listening · vault.example.com · 12 s ago".
- Offline: `wifi.slash` `caution` + `footnote` `caution` "Offline · last checked 2 min ago"; "Check now" → "Try again".
- Checking: a 14 spinner replaces the glyph, "Checking…".

### 5.14 Section header and footer
- Header `caps` `label2`, 18 tall, 8 above its box, x = box left + 16 (e.g. "WAITING · 3", "ANSWERED · TODAY").
- Footer `footnote` `label2`, 8 below the box, x = box left + 16, ≤ 2 lines.

### 5.15 Box (inset group) and ruled rows
- Box: `page` fill on ground, r 16, rows separated by 1 px `separator` inset to the row text start.
- On page (right page, Stand top half, sheets): **ruled rows** — no fill, separators across the content width.
- Rule: "box on ground, rule on page".

### 5.16 Settings rows (no glyph tiles, except the spread category list)
| Row | Height | Anatomy |
|---|---|---|
| Account card | 72 (64 on OUT) | avatar 44 (36) circle `control`, initial "A" `title3`; email `headline`; `subhead` `label2` "vault.example.com · Certificate valid"; chevron |
| Value | 44 | `body` label · trailing `body` `label2` value · chevron 13 `label2` |
| Switch | 44 (64 if the label wraps) | `body` label · switch 51×31 (track `switchOn` / `control`, white thumb 27 with shadow) |
| Option | 44 | `body` · trailing `checkmark` 17 `tint` on the chosen row |
| Navigation | 44 | `body` · chevron (or `arrow.up.right` for external links) |
| Info | 44 | `body` · `monoData` 15 `label2` value, no chevron |
| Destructive | 44 | centred `body` `danger`, own box |
| Category (spread only) | 44 | glyph tile 28 (`control`, r 7, glyph 17 `label`) · 12 · `body`; selected = `selectWash` + `tint` label |
| Weakened security (signal graft) | — | a `triangle.exclamation` 14 `caution` before the value/switch + footer "Approvals need only a tap while this is off." |

### 5.17 Fields, code boxes, segmented control
- Field 48, r 12: `field` (page colour) on ground, `control` on page; `body` text; placeholder `label2`; label as a
  section header above (`caps`). Secure fields: dots "••••" + trailing `eye` 20 in a 44 hit area; never prefilled.
  Error: 1 px `danger` border + `footnote` `danger` line 6 below with `octagon.x` 14.
- Long secure field (seed): min 96 tall, dots in groups "•••••  •••••  •••••  •••••" `monoData` `label2`, 3 lines.
- Code boxes: 6 × 48×56, gap 8, extra 8 between the groups of 3 (total 336); `monoPin` 28; focused box 2 px `tint` ring.
- Segmented: 32 tall, track `control` r 16 (capsule), thumb `page` capsule inset 2 with 0 1px 3px rgba(0,0,0,0.25),
  `footnote` 600 labels (`label` selected, `label2` others).

### 5.18 Buttons
| Kind | Size | Look |
|---|---|---|
| Approve / Primary | 50 capsule (Primary ≤ 340 wide on panes ≥ 400) | `approve` fill, white `headline` (+ glyph 20) |
| Neutral | 50 capsule | `control` fill, `headline` `label` |
| Inline | 36 capsule, padding 14 | `control` fill (`page` inside banners), `subhead` 600 `label` (or `danger`) + optional glyph 17 |
| Text | 44 hit | `tint` `subhead`/`headline`; destructive text `danger` |
| Glass circle | 44 (40 in INP top bar) | glass §3.3, glyph 17–20 `label` |
Pressed: scale 0.97 + `controlPressed` / `approvePressed`.

### 5.19 Sheets, action sheets, alerts, menus
- **Medium sheet:** `page` fill, top corners r 28, full width of its half/area; grabber 36×5 `label2` 40 % at top +6;
  content padding 20; title `title3`; body `footnote`/`subhead` `label2`; buttons stacked 50, gap 12, ≤ 340 wide.
  Swipe down = the safe choice. Scrim behind.
- **Action sheet:** x 8…W−8 (PH) / 8…367 (OUT) / inside its half on inner. Group 1: `page` dark #2C2C2E · light #FFFFFF,
  r 20: title `footnote` 600 `label2` centred + message `footnote` `label2` (padding 14/16), then 56-tall rows
  (`body` 17; destructive `danger` 600). Cancel group separate, 8 below, 56 tall, `headline` `label`.
- **Alert:** 300 wide, `page` fill r 28, padding 20, title `headline` left, message `subhead` `label2` left, two
  capsule buttons 48 side by side (Cancel `control`; destructive with `danger` text on `page` fill + 1 px `separator`).
  **No default** for anything about security. Never OK/Yes/No.
- **Menus** (title ⌄, ⋯): glass, rows 44, checkmark on the current item.

### 5.20 Strip item (OUT, INL)
Glass capsule 52×60 (top lane) or the 52×184 tab capsule; item = symbol 22 over `caption2`. Selected tab: filled
look (stroke + 20 % fill) symbol, `tint` label, selected lozenge 44×56 r 16. Badge: min 18×18 circle `badge`, white
`caption2` 700 numeral, at the symbol's top-trailing corner (+10, −4). Labels: "Back", "More", "Wipe", "Close",
"Language", "Requests", "PIN", "Settings".

### 5.21 iPhone tab bar
Glass capsule x 21–381, y 778–840, r 31. Three items 116×54 (x 25–141, 143–259, 261–377, y 782–836): symbol 24
(y 788–812) over `caption2` (y 816–829). Selected: lozenge 116×54 r 27, filled symbol, `tint` label. Badge as §5.20.
A scroll-edge effect (§3.3) under it from y 746.

### 5.22 Stand top-bar tabs
Glass capsule 340×44 at x 305–645, y 44–88, r 22: items 108×36 (pad 4, gap 2) at x 309–417, 419–527, 529–637;
symbol 17 + 6 + `footnote` 600 label, centred. Selected: lozenge r 18 + `tint` label. Badge on the symbol.

### 5.23 Status face (empty / choose / listening / errors)
Tile 48 (r 12) · 12 · `title2` · 4 · `subhead` `label2` (≤ 2 lines) · optional `footnote` line · optional button.
Leading-aligned at the region's content left, top in the upper third. Never centred on the inner display.

### 5.24 Touch ID cue (Duo only)
- Capsule 6×64 r 3, `tint`, pulsing; beside it in the app column: `touchid` 22 `tint` + `caption2` "Touch ID" `tint`.
- OUT: capsule x 460–466, y 300–364 [U: measure on device]; glyph x 409.5–431.5 y 304–326; label y 332–345.
- INL: capsule x 945–951, y 140–204 [U]; glyph y 144–166, label y 172–185 in the column x 887–931.
- INP/DESK: capsule 64×6 at x 40–104, y 0–6 (top edge, left part) [U]; "Touch ID" `caption2` `tint` at x 40, y 10–23.
- Shown only while Touch ID is pending (Approve, Lock unlock, turning the setting off). Unknown pose: hint text only.

### 5.25 Lock veil
Data-free skeleton of the screen below (`control` bars r 6: 12/16 tall text bars, 36 squares, in Requests geometry),
CSS `filter: blur(12px)`, then a full overlay of the surface colour at 88 % (dark rgba(0,0,0,0.88), light
rgba(242,242,247,0.88)). On it: mark, title, count, button (§9 boards).

### 5.26 PIN result plate
- Box (`page` on ground) r 16, padding 16, height 127; on the spread it *is* the right page (ruled, no box).
- Row 1 (y +16…+34): `caps` "RESULT" (or "PIN · 8 DIGITS", "OUTPUT") + trailing chip ("Round-trip OK" success /
  "Hidden" plain `label2`).
- Row 2 (y +42…+83): digits `monoPin` 34 ("4819 0273" or "•••• ••••" in `label2`) + trailing inline button 36
  "Show" (`eye`) / "Hide" (`eye.slash`); PIN 24 / YubiKey add "Copy" (`doc.on.doc`). **No Copy on PIN Shift.**
- Row 3 (y +91…+109): `footnote` `label2` meta ("Encode · 8 digits · no copy on purpose", "Copied · clears in 60 s").
- Empty: row 2 reads "Enter a base PIN and a vector" `body` `label2`.

---

## 6. Copy deck (EN · RU; AR only for `out-verify-ar`, ZH via translators)

| Key | EN | RU |
|---|---|---|
| tabs | Requests · PIN · Settings | Запросы · PIN · Настройки |
| watch line | Listening · vault.example.com · 12 s ago | На связи · vault.example.com · 12 с назад |
| check now / try again | Check now / Try again | Проверить / Повторить |
| offline | Offline · last checked 2 min ago | Нет связи · проверено 2 мин назад |
| waiting / answered headers | WAITING · 3 / ANSWERED · TODAY / YESTERDAY / DEC 14 | ЖДУТ · 3 / ОТВЕЧЕНО · СЕГОДНЯ / ВЧЕРА / 14 ДЕК |
| all history | All history | Вся история |
| empty title / body | No sign-in requests / Start “Log in with device” on the other device. It appears here. | Запросов на вход нет / Начните «Вход с устройства» на другом устройстве — запрос появится здесь. |
| weekly line (OWNER) | Last 7 days · 2 approved · 1 denied · 1 expired | За 7 дней · одобрено 2 · отклонено 1 · истёк 1 |
| pace banner | 3 requests at once — only one can be yours | 3 запроса одновременно — ваш только один |
| pace strip | 1 of 3 at once — only one can be yours | 1 из 3 одновременно — ваш только один |
| deny all | Deny all | Отклонить все |
| question | Is this you signing in? | Это вы входите? |
| phrase label | Compare all 5 words with the other screen | Сверьте все 5 слов с другим экраном |
| phrase label (type-word) | Compare 4 words · type word 3 below | Сверьте 4 слова · 3-е введите ниже |
| field placeholder | Type word 3 from the other screen | Введите 3-е слово с другого экрана |
| mismatch | Doesn't match word 3. Check the other screen. | Не совпадает с 3-м словом. Сверьтесь с другим экраном. |
| cells | Device · Network | Устройство · Сеть |
| levels | Seen before · New IP · Denied here before | Знакомый IP · Новый IP · С этого IP уже отклоняли |
| reasons | Approved here 6 times · First sign-in from this IP · You denied it today at 09:40 | Одобряли отсюда 6 раз · Первый вход с этого IP · Вы отклонили его сегодня в 09:40 |
| hint | Approve only if you started this sign-in | Одобряйте, только если вход начали вы |
| locked hint | Type word 3 to unlock Approve | Введите 3-е слово, чтобы одобрить |
| buttons | Deny · Approve (VO: Approve with Touch ID) | Отклонить · Одобрить (VO: Одобрить с Touch ID) |
| Touch ID | Touch ID… / Use Touch ID on the side button | Touch ID… / Приложите палец к боковой кнопке |
| captured | Approve is off while the screen is shared or recorded. Deny still works. · slot: Off while shared | Пока экран транслируется или записывается, одобрить нельзя. Отклонить можно. · Недоступно при трансляции |
| approved | Approved · The other device is signing in. · Returning to requests… | Одобрено · Другое устройство входит. · Возврат к запросам… |
| vanished | No longer pending · Answered on another device, withdrawn or expired. | Запрос уже неактуален · Ответили на другом устройстве, отозвали или истекло время. |
| expired | Expired · Timed out at 9:46. Start again on the other device. | Время истекло · Истекло в 9:46. Начните вход заново. |
| back to requests | Back to requests | К запросам |
| deny follow-up | Did someone else try to sign in? · You denied Chrome · macOS from 203.0.113.42. · Yes, it wasn't me · No, it was me · Swiping down counts as “it was me”. | Кто-то другой пытался войти? · Вы отклонили Chrome · macOS с 203.0.113.42. · Да, это был не я · Нет, это был я · Смахивание вниз = «это был я». |
| secure | Secure your account · Someone may know your master password. Do these now: · Change master password · Review devices · Deauthorize sessions · Each opens your web vault in Safari. · Done | Защитите аккаунт · Возможно, кто-то знает ваш мастер-пароль. Сделайте сейчас: · Сменить мастер-пароль · Проверить устройства · Завершить все сеансы · Откроется веб-хранилище в Safari. · Готово |
| deny all sheet | Deny all 3 requests? · Use this if you didn't start any of them. · Deny all 3 · Cancel | Отклонить все 3 запроса? · Если вы не начинали ни один из них. · Отклонить все 3 · Отмена |
| lock | Vault Approver is locked · 3 requests waiting · Unlock with Touch ID / Face ID · Rest your finger on the side button | Vault Approver заблокирован · Ждут 3 запроса · Разблокировать с Touch ID / Face ID · Приложите палец к боковой кнопке |
| PIN intro | Works offline. Values stay hidden and are wiped when you leave. | Работает офлайн. Значения скрыты и стираются, когда вы уходите. |
| settings security | Touch ID for every approval · Auto-lock · Lock when phone is closed · Wipe PIN tools when closed | Touch ID для каждого одобрения · Автоблокировка · Блокировать при закрытии · Стирать PIN при закрытии |
| logout sheet | Log out of vault.example.com? · You'll need your master password to sign in again. · Log out · Cancel | Выйти из vault.example.com? · Для входа снова понадобится мастер-пароль. · Выйти · Отмена |

**Arabic (`out-verify-ar`, to be checked by a translator):** band "عنوان IP جديد" / "أول تسجيل دخول من هذا العنوان" ·
pace "1 من 3 في الوقت نفسه — واحد فقط قد يكون لك" · question "هل أنت من يسجّل الدخول؟" · label
"قارن 4 كلمات · اكتب الكلمة 3 أدناه" · field "اكتب الكلمة 3 من الشاشة الأخرى" · cells "الجهاز" / "الشبكة" · hint
"اكتب الكلمة 3 لتفعيل الموافقة" · Deny "رفض" · Approve "موافقة" · strip Back "رجوع". Device names, IPs, email,
host, phrase and timer stay Latin/LTR isolates.

Voice rules: help text ≤ 2 lines; anything longer goes into a disclosure. Verbs on buttons. Never OK/Yes/No.
Never script names, YAML or internal tools.

---

## 7. Demo data (canonical; one fix and one addition marked)

- Account `alex@example.com` on `vault.example.com` (self-hosted). Clock **9:41**. Version **1.2.0 (42)**.
- Waiting (newest first):
  - **A** Chrome · macOS · `laptopcomputer` · 203.0.113.42 · **L1 New IP** · `lantern · tundra · unwrapped · quartz · meadow` · **4:32** · masked word **3** (unwrapped).
  - **B** Safari · macOS · `laptopcomputer` · 192.0.2.50 · **L0 Seen before** (6 approvals) · `saffron · raven · willow · anchor · pebble` · **3:05** · masked word **2** (raven) when 2+ pending.
  - **C** Firefox · Windows · `desktopcomputer` · 198.51.100.18 · **L2 Denied here before** · `marble · ember · violet · candle · harbor` · **0:48** · masked word **4** (candle).
- Answered:
  - Today **09:40** Denied · Edge · Windows · 198.51.100.18 · 4 s · signal at the time **New IP** · phrase **[+data]** `copper · lagoon · thistle · orbit · velvet`.
  - Today **09:02** Approved · Safari · macOS · 192.0.2.50 · 3 s **[fix: the brief said 10:02, which is after the 9:41 clock]**.
  - Yesterday 18:21 Approved · iPhone · Bitwarden app · 192.0.2.15 · 2 s.
  - Dec 14 Expired · Chrome · Linux · 203.0.113.9.
- Weekly line: "Last 7 days · 2 approved · 1 denied · 1 expired".
- PIN Shift: base `••••`, vector `•••• ••••`, revealed result **4819 0273**, "Round-trip OK", Encode, 8 digits, 2 saved vectors.
- PIN 24: seed 24 words (hidden), nickname `github`, output hidden.
- YubiKey: serials `31415926`, `27182818`; revealed example value OpenPGP User PIN `482913`.
- Client certificate: `client.p12`, issued by Example CA, **expires in 9 days** (Dec 27, 2026).
- Lock count: "3 requests waiting".

---

## 8. Behaviour (routing, continuity, states)

### 8.1 Opening the app (cold start, resume, Live Activity / widget / control deep link → fresh Touch ID)
| Pending | Cover / iPhone | Spread | Stand |
|---|---|---|---|
| 0 | Requests root (status face) | Requests \| "Listening" face on the right page | status face / answered below |
| 1 | Verify(it); Back → Requests | Requests (it selected) \| Verify | Verify read / decide |
| 2+ | Requests with the pace banner; nothing selected | Requests \| "Choose a request on the left" | pace + "Choose a request below" / rows |

### 8.2 Fold / unfold / rotate ("the right page wins")
| From → to | Result | Motion |
|---|---|---|
| Cover Verify(X) → unfold | Requests (X selected) \| Verify(X); timer continues; typed word kept | left page slides 24 pt out of the seam, 400 ms; right page still; Approve re-arms |
| Cover list → unfold | 0: Listening · 1: its Verify · 2+: "Choose a request" | right page cross-fades from empty page colour |
| Spread → fold | right page becomes the cover; Back → left page | instant; re-arm |
| Spread ↔ Stand | right page → top half, left page → bottom half; selection, scroll, timer kept | system rotation; re-arm |
| Stand ↔ Desk | fold margins ±20 → ±32, phrase 28 → 30 | 200 ms; re-arm |
| Fold with "Lock when phone is closed" | instant veil, Touch ID on reopen | — |
| Fold while Touch ID pending | system cancels; Approve back to ready; hint "Touch ID was cancelled." | re-arm |
| X vanishes mid-transition | "No longer pending" in place; no dock; no auto-advance | 120 ms |
| PIN / Setup / Settings | values, drafts, scroll, keyboard focus kept (PIN wiped instead if "Wipe PIN tools when closed") | — |
State (selection, scroll controllers, FocusNodes, text controllers, word index N, countdown anchors) lives above the
layout switch; Verify subtree and PIN plate keep a `GlobalKey`. Fold and strip frames come from the native bridge
(`bar(onEdge:)`, fold region), never hand-computed.

### 8.3 Flows (unchanged from BRIEF §3.3 unless noted)
- **Arrival:** row inserted at the top of WAITING with highlight; if scrolled, a glass capsule "1 new ↑" (36) at the
  top of the list; badge updates; if a Verify is open and pending becomes ≥ 2, the pace strip and the field appear and
  Approve disarms. No haptic, no navigation.
- **Approve:** tap (armed, not captured) → Touch ID… (cue) → Approving… → Approved band + success haptic → compact returns
  after 1.5 s; inner stays until the user picks. Failure → hint line, Retry.
- **Deny:** one tap, warning haptic, Denied band; medium sheet "Did someone else try to sign in?" → Yes → Secure your
  account (sheet grows to large) / No or swipe → close. 3 denies in 10 min → account banner on Requests (OWNER).
- **Deny all:** action sheet → warning haptic → the follow-up sheet once for all.
- **History:** Requests → All history → filter → detail → "This wasn't me…" → Secure. Clear history (⋯) → action sheet
  "Clear history?" / "This also resets what the app knows about each IP." (OWNER).
- **PIN:** tool list → tool (title ⌄ switches tool; with inputs → "Switch to PIN 24? Values in PIN Shift will be
  wiped." Wipe and switch / Cancel). Wiped on leave, background, 120 s idle, fold (setting) → info banner next visit.
  Captured / inactive → privacy cover ("Hidden while Vault Approver isn't in front"). Screenshot → danger banner
  "Screenshot taken. It may show PIN values." + Wipe now.
- **Setup:** Welcome → Server (+ certificate) → Account → [Two-step: method → code] → Touch ID → Requests. "STEP n OF 4"
  (Server, Account, Two-step, Touch ID). Plain http → alert "Connection isn't encrypted" (Cancel · Use anyway, red, no default).
- **Settings sub-pages:** Account & server, Auto-lock picker (Immediately · 15 s · 1 min ✓ · 5 min · 15 min · Never ▲),
  Check for requests (5 s · 15 s ✓ · 30 s · 1 min), Theme (Dark — default ✓ · Light · System), Language (System ✓ ·
  English · Русский · العربية · 中文), Settings sync, About. Turning off Touch ID per approval → alert "Approve without
  Touch ID?" / "Anyone holding your unlocked phone could approve sign-ins." (Cancel · Turn off) → Touch ID.
- **Shell:** launch = skeleton of the first screen (no logo splash, no centred spinner); storage error = status face with
  danger tile `lock` "Can't read secure storage" + Retry (primary) + "Log out…" (danger text).

---

## 9. Boards (64) — exact layouts

Conventions: board `name` = file `name.dc.html` in `project/` (B01 is `Main.dc.html`). `x a–b` / `y a–b` in pt. "Verify-A/OUT" etc. refer to §9.0. Every board shows the frame chrome of §4.
Dark unless the name ends in `-light`. Copy is literal unless in ‹angle quotes› (= see §6).

### 9.0 Shared Verify geometries

**V-OUT (cover, content x 16–359, band x 0–375; strip page colour, top lane: Back; tabs hidden)**
| Block | A (L1, pace, word 3) | B single (L0) | C (L2, pace, word 4) |
|---|---|---|---|
| band | 0–64 cautionWash, tile caution 36 at x 16 y 14–50, "New IP" `caution` / "First sign-in from this IP", timer 4:32 at x 275–359 y 16–48 | 0–64 page + hairline at 64, tile neutral, "Seen before" `label` / "Approved here 6 times" `label2`, timer 3:05 | 0–64 dangerWash, tile danger, "Denied here before" `danger` / "You denied it today at 09:40", timer 0:48 caution |
| pace | 64–100 "1 of 3 at once — only one can be yours" | — | 64–100 |
| question | 112–140 | 80–108 | 112–140 |
| account | 142–162 | 110–130 | 142–162 |
| label | 178–196 "Compare 4 words · type word 3 below" | 146–164 "Compare all 5 words with the other screen" | 178–196 "Compare 4 words · type word 4 below" |
| wells 167.5×48 (cols x 16–183.5, 191.5–359) | rows 204–252, 260–308, 316–364; well 3 masked | rows 172–220, 228–276, 284–332 | rows 204–252, 260–308, 316–364; well 4 masked |
| field | 372–420 "Type word 3 from the other screen" | — | 372–420 "Type word 4 from the other screen" |
| cells 167.5×56 | 432–488 Device "Chrome · macOS" · Network "203.0.113.42" | 344–400 "Safari · macOS" · "192.0.2.50" | 432–488 "Firefox · Windows" · "198.51.100.18" |
| hint | 573–591 "Type word 3 to unlock Approve" | 573–591 "Approve only if you started this sign-in" | 573–591 "Type word 4 to unlock Approve" |
| dock | 599–649, Approve **locked** | 599–649, Approve **ready** (`touchid` + Approve) | 599–649, Approve locked |

**V-PH (iPhone; nav row 54–98 with Back circle; band x 0–402)** — same blocks shifted: band 98–162, pace 162–198.
A: question 210–238, account 240–260, label 276–294, wells 181×52 rows 302–354 / 362–414 / 422–474 (cols x 16–197,
205–386), field 486–534, cells 181×56 at 546–602, hint 756–774, dock 782–832 (Deny 16–195, Approve 207–386).
B single: question 178–206, account 208–228, label 244–262, wells 270–322 / 330–382 / 390–442, cells 454–510,
hint/dock as A. Nav title: with 2+ pending `footnote` 600 `label2` "Request 1 of 3" centred; single: none. Approve glyph `faceid`.

**V-INL (spread right page, content x 511–851, band x 475–867)** — A: band 0–64 (tile x 511–547 y 14–50; timer
x 767–851), pace 64–100, question 112–140, account 142–162, label 178–196, wells 166×48 (cols 511–677, 685–851) rows
204–252 / 260–308 / 316–364, field 372–420, cells 166×56 at 432–488, hint 565–583, dock 591–641 (Deny 511–675,
Approve 687–851). Tabs stay in the strip (root list on screen).

**V-INP (Stand; content x 24–645)** — read zone on page: band 92–148 (56; tile 32 x 24–56 y 104–136; word x 68
y 98–120; reason y 120–138; timer x 561–645 y 104–136), pace 148–180, question 190–218, account 220–240, label 250–268,
wells 201×56 (cols 24–225, 234–435, 444–645) rows 276–332 / 340–396, cells 201×36 at 404–440. Decide zone on ground:
field 511–559 (x 68.5–600.5), `caps` "ALSO WAITING · 2" 583–601 (x 40), box 609–729 (x 24–645, two 60 rows), hint
835–853, dock 861–911 ("Approve with Touch ID" when ready).

---

### 9.1 Group `phone-core` — page "iPhone"

**B01 `Main.dc.html` — Verify A (402×874, dark).** The hero sign-off board.
- Surface `page` everywhere (status bar, nav row, body). Nav row: Back circle x 16–60; title "Request 1 of 3".
- V-PH A exactly: caution band with timer 4:32; pace strip; question; account; label "Compare 4 words · type word 3
  below"; wells lantern · tundra · [3 ?  other screen] · quartz · meadow; field (empty, placeholder); cells Chrome ·
  macOS | 203.0.113.42; 154 pt of calm space 602–756; hint "Type word 3 to unlock Approve"; Deny | Approve (locked).
- Home indicator. No tab bar.

**B02 `ph-requests-waiting` — Requests, 3 waiting (402×874).**
- `ground`. Status header (§5.13) x 16–386: email 62–84 + "Check now" trailing; watch line 88–106.
- Pace banner 122–186 (x 16–386): pace tile, "3 requests at once — only one can be yours" (2 lines), inline "Deny all".
- `caps` "WAITING · 3" 202–220. Box 228–444: rows A (caution tile, "Chrome · macOS", 4:32, "203.0.113.42" + chip New IP),
  B (neutral tile, "Safari · macOS", 3:05, "192.0.2.50" + "Seen before"), C (danger tile, "Firefox · Windows", 0:48
  caution, "198.51.100.18" + chip Denied before).
- `caps` "ANSWERED · TODAY" 460–478. Box 486–650: history rows Edge · Windows 09:40 (Denied · 198.51.100.18 · 4 s),
  Safari · macOS 09:02 (Approved · 192.0.2.50 · 3 s), then "All history" `body` `tint` row 44 with chevron.
- Scroll-edge effect 746–778; tab bar 778–840: Requests selected, badge "3". Home indicator.

**B03 `ph-requests-clear` — All clear (402×874).**
- `ground`. Status header 62–106. Status face at x 16: neutral tile 48 (`shield.check`) 146–194; `title2` "No sign-in
  requests" 206–234; `subhead` `label2` 2 lines 238–278 ‹empty body›; `footnote` `label2` weekly line 286–304.
- `caps` "ANSWERED · TODAY" 336–354; box 362–526 (Edge 09:40 Denied, Safari 09:02 Approved, All history).
- Tab bar, Requests selected, no badge.

**B04 `ph-verify-known` — Verify B, the only request, ready (402×874).** "Home with one request": F2 opens straight here.
- `page`. Nav row: Back only (no title). V-PH B: neutral band "Seen before" / "Approved here 6 times", timer 3:05;
  question 178–206; account; label "Compare all 5 words with the other screen"; wells saffron · raven · willow ·
  anchor · pebble; cells Safari · macOS | 192.0.2.50; hint "Approve only if you started this sign-in"; Deny | Approve
  **ready** (`faceid` glyph + "Approve").

**B05 `ph-verify-approved` — Verify B approved (402×874).**
- As B04 but: band = `successWash`, tile `approved` (circle.check), "Approved" `success` / "The other device is signing
  in." `label`, no timer. Question, account, label, wells and cells drawn in `label2` (record). Hint 756–774 "Returning
  to requests…"; one neutral 50 button "Back to requests" 782–832 (x 16–386).

**B06 `ph-verify-vanished` — Verify C, no longer pending (402×874).**
- Nav row: Back, title "Request 1 of 3" removed. Band 98–180 (82): `time` tile 36 (hourglass), "No longer pending"
  `label` / "Answered on another device, withdrawn or expired." (2 lines `label2`), hairline at 180, no timer.
- Snapshot at 60 % opacity: question 196–224, account 226–246, label 262–280 "Compare all 5 words with the other
  screen", wells marble · ember · violet · candle · harbor rows 288–340 / 348–400 / 408–460, cells 472–528
  (Firefox · Windows | 198.51.100.18). No field, no Deny, no Approve.
- One neutral 50 "Back to requests" 782–832.

**B07 `ph-deny-followup` — Deny follow-up sheet over Verify A (402×874).**
- Behind: V-PH A with band = `dangerWash`, `denied` tile, "Denied" `danger` / "Chrome · macOS was not signed in.";
  pace strip removed; dock hidden. Scrim (48 %) over everything 0–874.
- Medium sheet y 470–874 (`page`, top r 28): grabber 476–481; `title3` "Did someone else try to sign in?" 500–525
  (x 20); `footnote` `label2` "You denied Chrome · macOS from 203.0.113.42." 533–551; neutral 50 "Yes, it wasn't me"
  575–625 (x 20–382, `shield.check` 20 before the text); neutral 50 "No, it was me" 637–687; `footnote` `label2`
  "Swiping down counts as “it was me”." 703–721. Home indicator over the sheet.

**B08 `ph-lock` — Locked (402×874).**
- Veil (§5.25) over a skeleton of Requests (header bars at 62–106, banner block 122–186, three row shapes 228–444).
- Mark 56 at x 16, y 150–206; `title2` "Vault Approver is locked" 222–250; `subhead` `label2` with `tray` 15: "3 requests
  waiting" 254–274.
- Primary 50 "Unlock with Face ID" (`faceid` glyph) 782–832, x 16–386. No cue on the iPhone. Home indicator.

### 9.2 Group `phone-more` — page "iPhone"

**B09 `ph-history` — History list (402×874).**
- `ground`. Nav row: Back circle; title "History"; trailing glass circle `ellipsis` (menu: Clear history…). Tab bar hidden.
- Segmented 106–138 (x 16–386): **All** · Approved · Denied · Expired.
- `caps` "TODAY" 162–180; box 188–308: Edge · Windows 09:40 (Denied · 198.51.100.18 · 4 s), Safari · macOS 09:02
  (Approved · 192.0.2.50 · 3 s).
- `caps` "YESTERDAY" 332–350; box 358–418: iPhone · Bitwarden app 18:21 (Approved · 192.0.2.15 · 2 s).
- `caps` "DEC 14" 442–460; box 468–528: Chrome · Linux, trailing "Dec 14" (`clock` glyph, Expired · 203.0.113.9).
- Footer 536–554 "Kept on this phone only."

**B10 `ph-secure-account` — Secure your account (sheet at large detent) (402×874).**
- Scrim over a dimmed Verify A (Denied band visible 98–162). Sheet `page` y 64–874, top r 28; grabber 70–75.
- Header 82–126: Close glass circle 44 (`xmark`) x 16–60; nothing else in the header.
- Danger tile 48 (`octagon.x`) x 20, 142–190; `title2` "Secure your account" 202–230; `subhead` `label2` 2 lines
  234–274 "Someone may know your master password. Do these now:".
- Ruled rows (on page) 290–458, three 56 rows: glyph `lock` 20 + "Change master password" `headline` + `footnote`
  `label2` "vault.example.com" + trailing `arrow.up.right` `label2`; `laptopcomputer` "Review devices"; `circle.x` "Deauthorize sessions".
- Footer 466–484 "Each opens your web vault in Safari." Neutral 50 "Done" 782–832 (x 20–382).

**B11 `ph-pin-tools` — PIN tool list (402×874).**
- `ground`. Nav row with inline title "PIN tools" (no Back; tab root).
- `footnote` `label2` 106–142 (2 lines) "Works offline. Values stay hidden and are wiped when you leave."
- Box 158–414, four 64 rows: glyph tile 36 (`control`, r 10, glyph 20 `label`) · `headline` · `subhead` `label2` ·
  chevron: `arrows.swap` "PIN Shift" / "A new PIN from a base PIN and a vector"; `list.number` "PIN 24" / "A PIN from a
  seed phrase and a nickname"; `usbkey` "YubiKey" / "PINs and PUKs for each key"; `grid` "Legacy mask" / "Recover
  values made with the old mask".
- Tab bar: PIN selected.

**B12 `ph-pin-shift` — PIN Shift, result revealed (402×874).**
- `ground`. Nav row: Back; title "PIN Shift" + `chevron.down` 13 (title menu); trailing glass circle `eraser` (Wipe).
- Plate 106–233 (x 16–386): "RESULT" + chip "Round-trip OK"; "4819 0273" `monoPin` + inline "Hide" (`eye.slash`);
  `footnote` `label2` "Encode · 8 digits · no copy on purpose". **No Copy.**
- `caps` "1 · BASE PIN" 257–275; secure field 283–331 ("••••" + eye).
- `caps` "2 · SHIFT VECTOR" 355–373; secure field 381–429 ("•••• ••••" + eye); box 437–481 "Saved vectors" value "2" ›.
- `caps` "3 · OPTIONS" 505–523; box 531–671: row 52 "Direction" + segmented 168×32 **Encode** · Decode; value row 44
  "Length" "8 digits" ›; switch row 44 "Show base PIN and vector" (off).
- `caps` "LEARN" 695–713; box 721–… rows "Per-digit breakdown" ›, "How to compute this on paper" ›, cut by the bottom
  edge at 840 with a 24 fade. Home indicator.

**B13 `ph-pin24` — PIN 24, output hidden (402×874).**
- Nav row: Back; "PIN 24 ⌄"; Wipe circle.
- Caution banner 106–162 (one line + action): caution tile 28, "Recovery only. A seed typed into a phone can leak."
  (`subhead` 600, 2 lines → banner 106–170) + trailing text "Why" (`label`).
- Plate 186–313: "PIN · 8 DIGITS" + plain "Hidden"; "•••• ••••" `label2` + inline "Show" and inline "Copy"; `footnote`
  "Copy clears the clipboard after 60 s."
- `caps` "1 · SEED PHRASE" 337–355 + trailing `footnote` 600 `success` "24 words ✓"; long secure field 363–459
  (3 lines of dot groups + eye); field 467–515 "Passphrase (25th word)" placeholder `label2`.
- `caps` "2 · SERVICE" 539–557 + trailing text button "From backup" (`tint`); field 565–613 "github".
- `caps` "3 · MODE" 637–655; box 663–803: segmented row 52 "Output" **PIN** · Password; value 44 "Length" "8" ›;
  switch 44 "Show the full derived password" (off). Cut at 840 (Wipe everything row below the fold).

**B14 `ph-yubikey` — YubiKey (402×874).**
- Nav row: Back; "YubiKey ⌄"; Wipe circle.
- Context box 106–170: glyph tile 36 `usbkey` · "2 keys · Ledger seed" `headline` · `monoData` 15 `label2`
  "31415926 · 27182818".
- `caps` "1 · SOURCE" 194–212; segmented 220–252 (x 16–386) **Ledger seed** · Master key · Random; footer 260–278
  "Uses the seed from PIN 24 for each serial."
- `caps` "2 · APPLETS" 302–320; box 328–504: "PIV (PIN, PUK)" value "Always"; "OpenPGP" switch on; "FIDO2" switch on;
  "OATH" switch off.
- `caps` "3 · VALUES · 31415926" 528–546; box 548–724 (4 × 44): "PIV PIN" `monoData` "••••••••" + eye; "PIV PUK"
  "••••••••" + eye; "OpenPGP User PIN" revealed `monoData` `label` "482913" + `eye.slash`; "FIDO2 PIN" "••••••" + eye.
- Box 748–792: "Copy all as CSV…" `tint`. Cut at 840.

**B15 `ph-pin-legacy` — Legacy mask (402×874).**
- Nav row: Back; "Legacy mask ⌄"; Wipe circle.
- Info banner 106–162: neutral tile 28 `info.circle`, "Kept only to recover values made with it."
- Plate 178–305: "OUTPUT" + "Hidden"; `monoData` 22/28 600 `label2` "•••••••••••••••••••• " (20 dots) + inline "Show";
  `footnote` "20 characters".
- `caps` "1 · MASK" 329–347; secure field 355–403 "••••••••"; footer 411–429 "8 digits".
- `caps` "2 · INPUT" 453–471; secure field 479–527 "••••••••••••••••••••".
- `caps` "LEARN" 551–569; box 577–621 "Strength and limits" ›. Box 645–689 "Wipe everything" `danger` centred.

**B16 `ph-settings` — Settings root (402×874).**
- `ground`. Nav row: inline title "Settings" (tab root, no Back).
- Account card box 106–178 (72): avatar 44 "A", "alex@example.com", "vault.example.com · Certificate valid", chevron.
- `caps` "SECURITY" 202–220; box 228–316: switch "Face ID for every approval" (on); value "Auto-lock" "1 min" ›.
  Footer 324–342 "Asked right before each approval." (The Duo-only rows do not appear on the iPhone.)
- `caps` "REQUESTS" 366–384; box 392–480: value "Check for requests" "Every 15 s" ›; switch "Live Activity" (on).
  Footer 488–506 "Shows only the count and time left."
- `caps` "APPEARANCE" 530–548; box 556–644: "Theme" "Dark" ›; "Language" "System" ›.
- `caps` "SYNC" 668–686; box 694–738: "Settings sync" "Off" ›. `caps` "PIN TOOLS" 762–780 (fades under the tab bar).
- Tab bar: Settings selected.

### 9.3 Group `phone-setup` — page "iPhone"

All Setup steps: `ground`; tab bar hidden; nav row 54–98 with Back circle (Welcome: none) and a trailing glass circle
`globe` (language menu) on Welcome only; `caps` "STEP n OF 4" 114–132; `title1` 140–174; `subhead` `label2` 178–198;
one primary 50 at 782–832 (x 16–386) or riding 12 above the keyboard.

**B17 `ph-setup-welcome` — Welcome (402×874).**
- Mark 56 x 16, 130–186; `title1` "Vault Approver" 202–236; `body` `label2` 2 lines 244–288 "Approve “Log in with
  device” requests for your Bitwarden or Vaultwarden account."
- Three fact rows (no box) 312–468, 52 each: tile 28 + `body`: neutral `shield.check` "Requests stay between your
  devices and your server"; neutral `faceid` "Every approval needs Face ID"; caution `triangle.exclamation` "Risky
  requests ask for one more word".
- `footnote` `label2` "1.2.0 (42)" centred 742–760; primary "Continue" 782–832.

**B18 `ph-setup-server` — Server, self-hosted chosen (402×874).**
- "STEP 1 OF 4"; `title1` "Choose your server"; `subhead` "Where your Bitwarden account lives."
- Box 214–370 (three 52 option rows: `headline` + `footnote` `label2`, trailing `checkmark` `tint` on the chosen):
  "bitwarden.com" / "Bitwarden cloud · United States"; "bitwarden.eu" / "Bitwarden cloud · European Union";
  "Self-hosted" / "Vaultwarden or your own server" ✓.
- `caps` "SERVER URL" 394–412; field 420–468 `monoData` "https://vault.example.com". Line 476–494: `shield.check` 14
  `label2` + `footnote` `label2` "Encrypted connection (HTTPS)".
- `caps` "CLIENT CERTIFICATE · OPTIONAL" 518–536; box 544–600 (56 row): `doc.badge` 20 + "client.p12" `body` +
  caution chip "Expires in 9 days" on line 2, chevron.
- Footer 608–626 "Only if your server asks for one (mTLS)." Primary "Continue" 782–832.

**B19 `ph-setup-cert` — Client certificate page (402×874).**
- Nav row: Back; title "Client certificate". `caps` "STATUS" 114–132.
- Box 140–332: status row 60: caution tile 28 + "Expires in 9 days" `headline` `caution` + `footnote` `label2` "Valid
  until Dec 27, 2026"; info rows 44: "Issued to" "alex@example.com"; "Issued by" "Example CA"; "File" `monoData` "client.p12".
- Box 356–444: "Replace certificate…" `tint`; "Remove certificate" `danger`.
- Footer 452–488 "Sent to your server only when it asks. Stored in this phone's keychain."

**B20 `ph-setup-account` — Account, typing the password (402×874).**
- "STEP 2 OF 4"; `title1` "Sign in"; `subhead` "to vault.example.com".
- `caps` "EMAIL" 214–232; field 240–288 "alex@example.com". `caps` "MASTER PASSWORD" 304–322; secure field 330–378
  focused (2 px tint ring, "••••••••••" + caret, eye).
- Primary "Sign in" 476–526 riding above the keyboard; letter keyboard 538–874 (§4.5). No home indicator drawn over the keyboard.

**B21 `ph-setup-2fa-method` — Two-step method (402×874).**
- "STEP 3 OF 4"; `title1` "Two-step login"; `subhead` "Choose how to confirm it's you."
- Box 214–438 (four 56 rows, tile 36 `control` + `headline` + `footnote` `label2` + chevron): `number.square`
  "Authenticator app" / "6-digit code"; `envelope` "Email" / "Code to a•••@example.com"; `usbkey` "YubiKey OTP" /
  "Touch your key"; `lifepreserver` "Recovery code" / "Turns off two-step login".
- Footer 446–464 "Passkeys can't be used here. Choose another method." No primary button (rows navigate).

**B22 `ph-setup-2fa-code` — Code entry (402×874).**
- "STEP 3 OF 4"; `title1` "Enter the code"; `subhead` "From your authenticator app."
- Code boxes 222–278 (x 16–352): "4" "8" "1" filled, box 4 focused (tint ring, caret), 5–6 empty (`field` fill).
- Box 294–338: switch "Remember this device" (on).
- Primary "Verify" 521–571; number pad 583–874.

**B23 `ph-logout-sheet` — Log out action sheet over Settings (402×874).**
- Behind: B16 under the scrim. Action sheet: group x 8–394, y 640–768: title `footnote` 600 `label2` "Log out of
  vault.example.com?" + message "You'll need your master password to sign in again." (640–712), row 712–768 "Log out"
  `danger` 600. Cancel group 776–832 "Cancel" `headline` `label`. Home indicator.

**B24 `ph-deny-all-sheet` — Deny all action sheet over Requests (402×874).**
- Behind: B02 under the scrim. Group x 8–394, y 640–768: "Deny all 3 requests?" + "Use this if you didn't start any
  of them." then row "Deny all 3" `danger` 600. Cancel 776–832.

### 9.4 Group `outer` — page "Duo folded" (466×678; §4.2 chrome)

**B25 `out-requests-waiting` — Requests, 3 waiting.**
- `ground` incl. strip. Status header x 16–359: email 12–34 + "Check now" trailing; watch line 38–56.
- Pace banner 72–136 (x 16–359, 2 lines, inline "Deny all"). `caps` "WAITING · 3" 152–170. Box 178–394: rows A, B, C
  (as B02). `caps` "ANSWERED · TODAY" 410–428. Box 436–600: Edge 09:40 Denied, Safari 09:02 Approved, "All history".
- Strip: top lane empty; tab capsule 469–653, Requests selected with badge "3".

**B26 `out-verify-new` — Verify A (cover sign-off board).**
- `page` incl. strip. V-OUT column A. Strip top lane: Back (`chevron.backward`, "Back") 112–172. Tabs hidden.
- Approve (locked) sits at x 193.5–359, y 599–649: bottom-right, next to the strip and the side button.

**B27 `out-verify-typing` — Verify A, compare-and-type mode.**
- Compact band 0–44 cautionWash: tile 28 x 16 y 8–36, "New IP" `headline` `caution` x 56, timer 76×28 x 283–359 y 8–36.
- Pace 44–80. Label 88–106 "Compare 4 words · type word 3 below". Wells 40 tall rows 114–154, 162–202, 210–250 (22 pt).
- Field 258–306 focused: tint ring, `monoData` 17 "unwrapp" + caret; no check yet.
- Dock 318–368 (no hint), Approve locked. Letter keyboard 418–678 across x 0–375 (§4.5). Strip: Back.

**B28 `out-verify-touchid` — Verify B (single), Touch ID pending.**
- V-OUT column B. Approve: `approve`, `touchid` + "Touch ID…". Hint "Use Touch ID on the side button".
- Cue (§5.24): capsule x 460–466 y 300–364 `tint`; `touchid` 22 + "Touch ID" in the app column at 304–345.
  Strip: Back 112–172.

**B29 `out-verify-approved` — Verify B approved.**
- Band `successWash`, `approved` tile, "Approved" `success` / "The other device is signing in." `label`, no timer.
- Body as V-OUT B in `label2`. Hint 573–591 "Returning to requests…"; neutral 50 "Back to requests" 599–649 (x 16–359).

**B30 `out-verify-captured` — Verify B while the screen is shared.**
- V-OUT B, band unchanged (timer 3:05). Hint 2 lines 555–591 "Approve is off while the screen is shared or recorded.
  Deny still works." Dock 599–649: Deny live; Approve slot = note block (`control`, `rectangle.slash` 17 `label2` +
  "Off while shared" `subhead` 600 `label2`), not a button.

**B31 `out-verify-vanished` — Verify C, no longer pending.**
- Band 0–82: `time` tile, "No longer pending" / 2-line reason, hairline, no timer.
- Snapshot at 60 %: question 98–126, account 128–148, label 164–182 "Compare all 5 words with the other screen",
  wells 190–238 / 246–294 / 302–350 (marble · ember · violet · candle · harbor), cells 362–418.
- Neutral 50 "Back to requests" 599–649. No Deny, no Approve. Strip: Back.

**B32 `out-lock` — Locked (cover).**
- `ground` + veil (§5.25) over a Requests skeleton. Mark 56 x 16, 96–152; `title2` "Vault Approver is locked"
  168–196; `subhead` `label2` with `tray` 15 "3 requests waiting" 200–220.
- `footnote` `label2` centred "Rest your finger on the side button" 573–591; primary "Unlock with Touch ID" (`touchid`)
  599–649 x 16–359. Cue in the hardware lane (§5.24). Strip: system zone only (no Back, no tabs).

### 9.5 Group `outer-more` — page "Duo folded"

**B33 `out-requests-clear` — All clear.**
- Status header 12–56. Status face x 16: neutral tile 48 88–136; `title2` "No sign-in requests" 148–176; `subhead`
  `label2` 2 lines 180–220; weekly line 228–246. `caps` "ANSWERED · TODAY" 278–296; box 304–468 (2 history rows + All history).
- Strip: tab capsule, Requests selected, no badge.

**B34 `out-verify-danger` — Verify C (L2, 1 of 3, 0:48).**
- V-OUT column C: danger band "Denied here before" / "You denied it today at 09:40", timer capsule caution "0:48";
  pace strip; wells marble · ember · violet · [4 ?] · harbor; field "Type word 4 from the other screen"; cells
  Firefox · Windows | 198.51.100.18; hint "Type word 4 to unlock Approve"; Approve locked. Strip: Back.

**B35 `out-history` — History list.**
- `ground`. `title3` "History" 12–37. Segmented 49–81. `caps` "TODAY" 97–115; box 123–243 (Edge 09:40, Safari 09:02).
  `caps` "YESTERDAY" 259–277; box 285–345. `caps` "DEC 14" 361–379; box 387–447. Footer 455–473 "Kept on this phone only."
- Strip: Back 112–172, More (`ellipsis`, "More") 180–240; tab capsule visible (list push), Requests selected, badge "3".

**B36 `out-pin-shift` — PIN Shift, revealed (cover sign-off board).**
- `ground`. `title3` "PIN Shift" + `chevron.down` 12–37 (44 hit). Plate 48–175 (x 16–359) as B12.
- `caps` "1 · BASE PIN" 191–209; field 217–265. `caps` "2 · SHIFT VECTOR" 281–299; field 307–355; box 363–407
  "Saved vectors" "2" ›. `caps` "3 · OPTIONS" 423–441; box 449–589 (Direction segmented 52, Length 44, Show switch 44).
  `caps` "LEARN" 605–623, box from 631 cut at 657.
- Strip: Back 112–172, Wipe (`eraser`, "Wipe") 180–240; tabs hidden (tool page).

**B37 `out-settings` — Settings root.**
- `ground`. `title3` "Settings" 12–37. Account box 49–113 (64: avatar 36, email, "vault.example.com · Certificate
  valid", chevron). `caps` "SECURITY" 137–155; box 163–339: switch "Touch ID for every approval" (on); "Auto-lock"
  "1 min" ›; switch "Lock when phone is closed" (off); switch "Wipe PIN tools when closed" (off). Footer 347–365 "Asked
  right before each approval." `caps` "REQUESTS" 389–407; box 415–503: "Check for requests" "15 s" ›; switch "Live
  Activity" (on). Footer 511–529 "Shows only the count and time left." `caps` "APPEARANCE" 553–571; box 579–… cut at 657.
- Strip: tab capsule, Settings selected, badge "3" on Requests.

**B38 `out-setup-server` — Setup step 1 on the cover.**
- `ground`. `caps` "STEP 1 OF 4" 12–30; `title1` "Choose your server" 38–72; `subhead` `label2` 76–96 "Where your
  Bitwarden account lives." Box 112–268 (3 × 52 options, Self-hosted ✓). `caps` "SERVER URL" 284–302; field 310–358
  "https://vault.example.com"; line 366–384 "Encrypted connection (HTTPS)". `caps` "CLIENT CERTIFICATE · OPTIONAL"
  400–418; box 426–482 (client.p12 + caution chip "Expires in 9 days" ›). Primary "Continue" 599–649.
- Strip: Back 112–172 (to Welcome); tabs hidden.

**B39 `out-deny-followup` — Deny follow-up sheet on the cover.**
- Behind: V-OUT A with the Denied band, under the scrim. Sheet x 0–375, y 290–678 (`page`, top r 28): grabber
  296–301; `title3` "Did someone else try to sign in?" 316–341 (x 20); `footnote` `label2` 2 lines 349–385 "You denied
  Chrome · macOS from 203.0.113.42."; neutral 50 "Yes, it wasn't me" 409–459 (x 20–355); "No, it was me" 471–521;
  footnote 537–555 "Swiping down counts as “it was me”."
- Strip (not covered by the sheet, dimmed by the scrim except its items): top lane Close (`xmark`, "Close") 112–172.

**B40 `out-verify-ar` — Verify A in Arabic (RTL).**
- V-OUT A mirrored: band tile at x 323–359, text right-aligned ending x 311, timer capsule at x 16–100 (ring not
  mirrored); pace glyph at right; question, account and label right-aligned (§6 Arabic); wells stay LTR (1 at top-left,
  masked 3); field placeholder right-aligned; cells swapped (الجهاز right, الشبكة left; values LTR); hint centred;
  dock mirrored: **Deny "رفض" at x 193.5–359, Approve "موافقة" (locked) at x 16–181.5**.
- Strip stays on the right; Back item `chevron.forward` + "رجوع". `<html lang="ar" dir="rtl">` on the content root.

### 9.6 Group `inner-land` — page "Duo unfolded" (951×669; §4.3 chrome)

Left page header (all Requests boards): `title3` "Requests" x 20, 16–41; `subhead` `label2` 45–65 "alex@example.com ·
vault.example.com"; watch line 69–87 (`radiowaves` + "Listening · checked 12 s ago") with "Check now" `tint` trailing
at x 435 (67–89).

**B41 `inL-list-verify` — Requests | Verify A (the spread sign-off board).**
- Left (ground): header; pace banner 103–167 (x 20–435, inline "Deny all"); `caps` "WAITING · 3" 183–201; box 209–425:
  A **selected** (`selectWash` inset 4, title `tint`), B, C; `caps` "ANSWERED · TODAY" 441–459; box 467–631 (Edge
  09:40, Safari 09:02, All history).
- Right (page): V-INL A (caution band from x 475, pace, wells with 3 masked, field, cells, locked dock).
- Strip (page): tab capsule 465–649, Requests selected, badge "3". Fold guide at x 475.

**B42 `inL-choose` — 3 waiting, none selected.**
- Left: as B41 with no selected row.
- Right (page): status face at x 511: pace tile 48 96–144; `title2` "Choose a request on the left" 156–184; `subhead`
  `label2` 2 lines 188–228 "3 waiting · only one can be yours. Compare each with the device you're signing in on."
  No band, no dock, no buttons. Strip tabs, badge "3".

**B43 `inL-history-detail` — History | detail of Today 09:40 Denied.**
- Left (ground): Back glass circle 44 x 20–64, y 8–52; `title3` "History" x 76, 16–41; `ellipsis` glass circle
  x 391–435. Segmented 64–96. `caps` "TODAY" 112–130; box 138–258: Edge · Windows 09:40 **selected**, Safari 09:02.
  `caps` "YESTERDAY" 274–292; box 300–360. `caps` "DEC 14" 376–394; box 402–462. Footer 470–488 "Kept on this phone only."
- Right (page): outcome band 0–64 `dangerWash`, `denied` tile, "Denied" `danger` / "Today at 09:40 · answered in 4 s".
  `caps` "AT THE TIME" 80–98; ruled row 102–146: caution tile 28 + "New IP · first sign-in from this IP".
  `caps` "PHRASE" 162–180; small wells 3+2 (108×36, cols 511–619, 627–735, 743–851) 188–224 / 232–268: copper ·
  lagoon · thistle / orbit · velvet. Cells 284–340: Device "Edge · Windows" | Network "198.51.100.18".
  `caps` "FROM THIS IP NOW" 356–374; ruled rows: 382–426 danger tile 28 + "Denied here before · 1 denied · 0 approved";
  426–470 row "1 request waiting from this IP" `tint` + chevron (opens Verify C).
  `footnote` `label2` 486–504 "alex@example.com · vault.example.com". Neutral 50 "This wasn't me…" 591–641 (x 511–851).
- Strip: tabs, Requests selected, badge "3".

**B44 `inL-pin-shift` — PIN Shift: inputs | result.**
- Left (ground): `title3` "PIN Shift" + `chevron.down` 16–41; Wipe glass circle 44 x 391–435 y 7–51; `footnote` `label2`
  49–85 (2 lines) ‹PIN intro›. `caps` "1 · BASE PIN" 101–119; field 127–175. `caps` "2 · SHIFT VECTOR" 191–209;
  field 217–265; box 273–317 "Saved vectors" "2" ›. `caps` "3 · OPTIONS" 341–359; box 367–507 (Direction segmented,
  Length "8 digits" ›, "Show base PIN and vector" switch off).
- Right (page, ruled): `caps` "RESULT" 24–42 + chip "Round-trip OK" trailing at 851; `monoPin` 40/48 "4819 0273" 50–98 +
  inline "Hide" trailing; `footnote` `label2` 106–124 "Encode · 8 digits · no copy on purpose". `caps` "LEARN" 156–174;
  ruled rows 182–314: "Per-digit breakdown" ›, "How to compute this on paper" ›, "Threat model and limits" ›.
- Strip: tab capsule, PIN selected (tool list lives in the left header menu on the spread).

**B45 `inL-settings` — Settings: categories | Security.**
- Left (ground): `title3` "Settings" 16–41; account box 57–121 (64); categories box 137–401: Security (**selected**),
  Requests, Appearance, Sync, PIN tools, About — rows 44 with tiles 28: Security `lock`, Requests `tray`,
  Appearance `eye`, Sync `server`, PIN tools `key.horizontal`, About `info.circle`; box 417–461 "Log out" `danger` centred.
- Right (page, ruled): `title3` "Security" x 511, 16–41; ruled rows 57–233: switch "Touch ID for every approval" (on);
  "Auto-lock" "1 min" ›; switch "Lock when phone is closed" (off); switch "Wipe PIN tools when phone is closed" (off).
  Footer 241–259 "Touch ID is asked right before each approval."
- Strip: tab capsule, Settings selected, badge "3".

**B46 `inL-setup` — Setup: steps | Account form with an error.**
- Left (ground): mark 40 x 20, 24–64; `title2` "Vault Approver" 76–104; `subhead` `label2` 2 lines 110–150 "Approve
  Bitwarden sign-ins from your phone."; step rows 44 (not buttons) 182–358: `circle.check` `success` "Server" + trailing
  `footnote` `label2` "vault.example.com"; filled dot `tint` "Account" (`selectWash`, `tint` label); hollow dot `label2`
  "Two-step"; hollow dot "Touch ID". `footnote` `label2` "1.2.0 (42)" 609–627.
- Right (page): `caps` "STEP 2 OF 4" 24–42; `title1` "Sign in" 50–84; `subhead` `label2` "to vault.example.com" 88–108;
  `caps` "EMAIL" 132–150; field 158–206 (`control`) "alex@example.com"; `caps` "MASTER PASSWORD" 222–240; secure
  field 248–296 with 1 px `danger` border; `footnote` `danger` + `octagon.x` 14 302–320 "Wrong email or master password."
  Primary "Sign in" 200 wide, trailing x 651–851, y 591–641.
- Strip: top lane Back 64–124; tabs hidden.

**B47 `inL-lock` — Locked (spread).**
- Veil over a data-free skeleton of the split (left list bars, right page bars).
- Left: mark 56 x 20, 96–152; `title2` "Vault Approver is locked" 168–196; `subhead` `label2` `tray` "3 requests waiting" 200–220.
- Right: `footnote` `label2` "Rest your finger on the side button" 565–583 (x 511–851, leading); primary "Unlock with
  Touch ID" 591–641 (x 511–851). Cue: capsule x 945–951 y 140–204 + glyph/label in the strip column (§5.24).
- Strip: system zone only.

**B48 `inL-deny-followup` — Deny follow-up anchored to the right page.**
- Behind (scrim over the whole window): left page with WAITING · 2 (B, C) and ANSWERED · TODAY starting with a new row
  "Chrome · macOS" 9:41 Denied; right page = V-INL A with the Denied band.
- Sheet x 475–867, y 280–669 (`page`, top r 28): grabber 286–291; `title3` "Did someone else try to sign in?" 304–329
  (x 511); `footnote` `label2` 2 lines 337–373; neutral 50 "Yes, it wasn't me" 397–447 (x 511–851); "No, it was me"
  459–509; footnote 525–543. Nothing crosses x 455–495.

### 9.7 Group `inner-port` — pages "Duo unfolded", "System", "Glance"

**B49 `inP-read-decide` — Stand: Verify A on top, decide below (669×951).**
- Top bar: `title3` "Requests"; tab capsule (Requests selected, badge "3").
- Read zone (page): V-INP band caution "New IP" / "First sign-in from this IP", timer 4:32; pace strip "1 of 3 at once
  — only one can be yours"; question; account; label "Compare 4 words · type word 3 below"; wells 28 pt 3+2 (lantern ·
  tundra · [3 ?] / quartz · meadow); cells: `laptopcomputer` "Chrome · macOS" · `network` "203.0.113.42" · `clock`
  "No approvals yet".
- Fold guide y 475. Decide zone (ground): field 511–559 "Type word 3 from the other screen"; `caps` "ALSO WAITING · 2"
  583–601; box 609–729: B (neutral tile 28, "Safari · macOS", 3:05, "192.0.2.50" + "Seen before"), C (danger tile,
  "Firefox · Windows", 0:48 caution, chip Denied before); hint 835–853 "Type word 3 to unlock Approve"; dock 861–911:
  Deny | Approve with Touch ID (locked: `control`, `label2` "Approve with Touch ID").

**B50 `tab-desk` — Desk (tabletop): Verify B among 3, phrase at 30 pt (669×951).**
- As B49 with B selected: neutral band "Seen before" / "Approved here 6 times", timer 3:05; pace strip 148–180;
  question 188–216; account 218–238; label 246–264 "Compare 4 words · type word 2 below"; wells 30 pt, 60 tall,
  rows 270–330 / 338–398 (saffron · [2 ?] · willow / anchor · pebble); cells 404–440 (Safari · macOS · 192.0.2.50 ·
  "6 approvals"). Fold band 443–507 kept empty (draw two 1 px dashed guides at 443 and 507 plus the fold at 475).
- Decide zone: field 523–571 "Type word 2 from the other screen"; `caps` "ALSO WAITING · 2" 595–613; box 621–741 (A, C);
  hint 835–853; dock 861–911.

**B51 `inP-clear` — Stand, all clear (669×951).**
- Top bar "Requests" + tabs (no badge). Read zone (page): status face x 24: neutral tile 48 120–168; `title2` "No
  sign-in requests" 180–208; `subhead` `label2` 212–232 "Start “Log in with device” on the other device. It appears
  here."; watch line 244–262 with "Check now" `tint`; weekly line 266–284.
- Decide zone (ground): `caps` "ANSWERED · TODAY" 511–529; box 537–657 (Edge 09:40, Safari 09:02) x 24–645;
  `caps` "YESTERDAY" 681–699; box 707–767 (iPhone · Bitwarden app 18:21); box 791–835 "All history" `tint` ›.

**B52 `inP-history` — Stand: History detail on top, list below (669×951).**
- Top bar: Back circle 40 + `title3` "History" x 76; `ellipsis` glass circle 40 at x 257–297 (y 46–86); tab capsule
  stays (list push), Requests selected, badge "3".
- Read zone (page): outcome band 92–148 (56) `dangerWash`, `denied` tile 32, "Denied" / "Today at 09:40 · answered in
  4 s". `caps` "PHRASE" 164–182; small wells 3+2 (201×36) 190–226 / 234–270 (copper · lagoon · thistle / orbit · velvet).
  Cells 201×36 at 286–322: "Edge · Windows" · "198.51.100.18" · caution glyph "New IP at the time". Neutral inline
  button 44 tall "This wasn't me…" 338–382 (x 24, auto width). Read zone ends 382.
- Decide zone (ground): segmented 511–543 (x 24–645); `caps` "TODAY" 559–577; box 585–705 (Edge 09:40 **selected**,
  Safari 09:02); `caps` "YESTERDAY" 721–739; box 747–807; `caps` "DEC 14" 823–841; box 849–909.

**B53 `inP-pin-keyboard` — Stand: PIN Shift while typing the vector (669×951).**
- Top bar: Back circle 40; `title3` "PIN Shift" + `chevron.down` x 76; Wipe glass circle 40 at x 605–645; tabs hidden.
- Top half (page): plate as ruled block 104–231: "RESULT" + "Hidden"; "•••• ••••" `label2` + inline "Show";
  `footnote` "Updates as you type". `caps` "1 · BASE PIN" 255–273; field 281–329 "••••"; `caps` "2 · SHIFT VECTOR"
  345–363; field 371–419 focused (tint ring) "•••• ••" + caret + eye.
- Bottom half (ground): box 515–559 "Saved vectors" "2" ›; number pad 611–951 (§4.5, keys (669−24)/3 × 46).

**B54 `sys-duo-map` — How the Duo is used (1280×800, dark, page "System").**
- `ground` board. Title `title2` "Cover & Signal on iPhone Duo" at 40, 32–60; `subhead` `label2` 64–84 "One decision
  box that never moves: cover → spread → stand".
- Three schematic frames at 50 % scale, tops at y 120: cover 233×339 at x 40; spread 475.5×334.5 at x 333;
  stand 334.5×475.5 at x 868. Each drawn with real token colours: ground/page halves, strip column with its three
  lanes labelled (`caption2`: "Back", "Touch ID", "Tabs"), band (caution wash block), five wells (black rounded
  blocks), dock (grey + blue capsules), fold as a dashed line. Arrows between frames (1.5 px `label2` + `footnote`
  labels): "Unfold — list slides in, Verify stays" and "Rotate — page on top, decide below".
- Captions under each frame (`footnote` `label2`, ≤ 3 lines): cover "Approve bottom-right, next to the Touch ID side
  button. No top bar."; spread "Left: list on ground. Right: Verify on page — the same 340 pt box as the cover.";
  stand "Band and phrase face you; field and Deny | Approve on the desk half."
- Bottom band y 620–760: five rule chips in boxes (`page`, r 16): "Nothing in ±20 pt of the fold" · "Dialogs open in
  one half" · "Approve re-arms after every fold" · "Nothing is picked for you" · "The strip stays on the hardware edge in RTL".

**B55 `ex-live-activity` — Lock Screen Live Activity and Island (402×874, page "Glance").**
- Background #0B0B0D (system wallpaper stand-in, no image). Status bar with Island **compact** 250×37 at x 76–326,
  y 11–48: `tray` 16 white + "3" `headline` white leading; ring 16 (`label2` track, white progress) trailing.
- Date `headline` rgba(255,255,255,0.8) centred 92–114 "Friday, December 18"; time Inter 80/88 700 white centred 116–204 "9:41".
- Live Activity 300–384 (x 14–388, `page` #1C1C1E opaque, r 24): neutral tile 36 `tray`; "3 sign-in requests"
  `headline`; "Check in the app · 4:32" `subhead` `label2`; trailing ring 40 with `monoTimer` 13 "4:32". No blue, no
  phrase, no device, no IP, no buttons.
- `caps` `label2` labels above each specimen: "ISLAND · EXPANDED" 404–422 then black r 44 block 430–590 (x 14–388):
  tile `tray`, "3 sign-in requests", "4:32 left", neutral inline "Open" capsule; "ISLAND · MINIMAL · DUO STRIP"
  606–624 then a 37 circle (ring + numeral "3") at x 14 and a 28 circle at x 70 (Duo strip variant), y 632–669;
  "ENDED" 685–703 then a Live Activity 711–795 with `time` tile, "Sign-in request expired" `headline` `label2`.
  Footer `footnote` `label2` 811–847 "Count and time only. Opens the app behind Touch ID." (2 lines).

**B56 `ex-widgets-control` — Widgets and Control (402×874, page "Glance").**
- Background #0B0B0D. `caps` labels in rgba(255,255,255,0.6).
- "HOME SCREEN · SMALL" 70–88; two widgets 170×170 r 22 at y 96–266: dark (`page` #1C1C1E) x 16 and light (#FFFFFF)
  x 216; each: tile 28 `tray` at (16,16); "Sign-in requests" `subhead` 600 at y +104; "Open to check" `footnote`
  `label2` at y +128. No count.
- "LOCK SCREEN · CIRCULAR" 290–308; two 72 circles at y 316–388 (rgba(255,255,255,0.15) fill, `tray` 28 white) x 16, x 104.
- "CONTROL CENTER" 412–430; round control 72 (rgba(255,255,255,0.18), `tray` 28 white) x 16 y 438–510 with
  `caption2` "Sign-in requests" under it 516–529; a 2×1 control 156×72 r 36 x 104 y 438–510: `tray` + "Sign-in
  requests" `subhead` 600 white + "Opens behind Touch ID" `footnote` rgba(255,255,255,0.6).
- Footer 560–596 `footnote` rgba(255,255,255,0.6): "All of these open vaultapprover://pending after Touch ID. 1 waiting
  → its Verify; 2+ → Requests."

### 9.8 Group `system-light` — pages "System", "Light"

**B57 `sys-tokens` — Tokens (1280×960).**
- Left half x 0–640 = dark panel (`ground` #000), right half x 640–1280 = light panel (#F2F2F7). Each panel: `title3`
  "Dark" / "Light" at x 32, 24–49; `footnote` `label2` "Default" / "Equal citizen" next to it.
- Swatch rows (each swatch 88×56 r 12 with a 1 px `separator` edge, then name `footnote` 600 and hex `monoData` 13
  `label2` under it; 6 per row, gap 12, x from 32):
  row 1 y 72 "SURFACES": ground · page · control · well · separator · scrim;
  row 2 y 196 "TEXT & TINT": label · label2 · label3 · tint · approve · approveTrack;
  row 3 y 320 "STATUS": success · caution · danger · successWash · cautionWash · dangerWash;
  row 4 y 444 "SIGNAL TILES": neutral · caution · pace · danger · approved · time (as real 48 tiles with glyphs, §3.2).
- Dark panel bottom y 580–940 "TYPE": one line per style, text in its own style + spec in `monoData` 13 `label2`:
  title1 "Choose your server" · title2 "Is this you signing in?" · title3 "History" · headline "Chrome · macOS" ·
  body "Touch ID for every approval" · subhead "alex@example.com · vault.example.com" · footnote "Approve only if you
  started this sign-in" · caps "WAITING · 3" · caption2 "Requests" · monoPhrase 22 "lantern" · monoPin "4819 0273".
- Light panel bottom y 580–940: "SPACING" bars 4/8/12/16/20/24/32/40 (tint 20 % fill, labels); "RADII" specimens
  12 · 16 · capsule · 28 (outlined shapes); "GLASS" one light glass capsule 220×56 with "Back" item; contrast note
  `footnote` `label2` "Every text pair ≥ 4.5:1 · label2 4.77–5.99 · tint 4.83–5.57 · white on Approve 4.94".

**B58 `sys-verify-parts` — Verify parts and dock states (1280×960, dark).**
- `ground` board; three columns of 343-wide specimens on `page` cards (r 16, padding 16): x 40, 469, 898.
- Column 1 "SIGNAL BAND": bands at full 343 width with captions (`caps` `label2`): L0 Seen before (3:05) · L1 New IP
  (4:32) · L2 Denied here before (0:48 caution) · pace strip · outcome Approved · outcome Denied · No longer pending.
- Column 2 "PHRASE & EVIDENCE": wells 2+2+1 @22 (lantern…), the masked well, small wells 3+2, field states (empty
  placeholder; focused with "unwrapp"; matched "unwrapped" + green check; mismatch with danger line), cells Device | Network.
- Column 3 "DOCK STATES" (each: caption, hint line, Deny | Approve at 343): ready · arming (60 % sweep) · locked
  (type word) · Touch ID… · Approving… (spinner) · captured note · failed ("Try again" + danger hint) · approved
  ("Back to requests").

**B59 `sys-controls` — Lists, controls, navigation (1280×960, dark).**
- Column 1 (x 40–420): request rows A/B/C in a box (A selected with `selectWash`); history rows (Approved, Denied,
  Expired) in a box; chips (New IP, Denied before, Seen before, Round-trip OK); banners (pace with Deny all, account
  danger with Secure ›, info).
- Column 2 (x 460–840): buttons (Approve, Primary "Continue", Neutral "Deny", Inline "Show", Text "Check now",
  destructive text "Log out", glass circles Back / More / Close / Wipe); segmented (All · Approved · Denied · Expired);
  settings rows (value, switch on/off, option ✓, destructive); field + secure field + code boxes; status face sample.
- Column 3 (x 880–1240): cover strip at real size cropped (91×560: camera, 9:41, Back capsule, cue, tab capsule with
  badge "3"); iPhone tab bar at real size (360×62); Stand top-bar tab capsule (340×44); action sheet (Log out); alert
  ("Approve without Touch ID?" · Cancel · Turn off).

**B60 `ph-verify-new-light` — Main in Light (402×874).** Exactly B01 with Light tokens (page #FFFFFF, wells #F2F2F7
with #D1D1D6 edge, cautionWash #F9F1EB, caution text #B25000 semibold, tiles light variants, Approve locked = #E5E5EA
+ #636366). Home indicator black.

**B61 `ph-requests-waiting-light` — B02 in Light.** ground #F2F2F7, boxes white, pace banner #F9F1EB, Deny all on a
white capsule with #D70015 text, light glass tab bar.

**B62 `out-verify-new-light` — B26 in Light.** Strip white (page); camera stays black; Back capsule light glass.

**B63 `out-requests-waiting-light` — B25 in Light.** Strip #F2F2F7 (ground); light glass tab capsule, badge #FF3B30.

**B64 `inL-list-verify-light` — B41 in Light.** Left #F2F2F7 with white boxes, selected row #E6F0FA with #0066CC title;
right page white; the fold seam is the ground/page edge.

---

## 10. Acceptance checklist (every board)

1. Real content from §7; no lorem, no empty frames, no placeholder boxes. The board fills its frame as specified.
2. Heights summed: nothing overflows the frame unless §9 says "cut" (then a 24 pt fade + cut row).
3. Frame chrome per §4 (PH status bar + home indicator; OUT strip system zone; INL strip + fold guide; INP status + fold guide).
4. At most one `approve` fill. Approve only in the Verify dock. Approve trailing (RTL: leading).
5. Every status = glyph + word. Signal tiles match the level (A caution, B neutral, C danger).
6. Phrase wells equal, mono, numbered, LTR; masked well dashed; phrase largest text on Verify.
7. Nothing interactive or textual in the fold band; nothing centred on the whole inner display.
8. Glass only on controls (§2 R7). No shadows on content. No gradients except the scroll-edge fade.
9. Touch targets ≥ 44; icon-only buttons have `aria-label`; text ≥ 4.5:1 (use §3.1 pairs only).
10. File lean (8–14k chars), `support.js` script tag intact, every element closed, no emoji, no images.
11. Duo copy says Touch ID; iPhone copy says Face ID.
12. Light boards: identical geometry to their dark twin.

---

## 11. Departures from the brief (Δ) and owner decisions

**Departures** (all small, each reversible):
1. **Signal band above the question** (from Signal): a one-line risk summary + timer is the first thing read; the
   evidence (Device | Network) stays after the phrase. The brief's relative order of question → phrase → context →
   decision is unchanged.
2. **Concurrency** is a pace strip under the band (Verify) and a banner with Deny all (lists), not a body banner.
3. **Type-word field directly under the wells** (from Native): it belongs to the comparison and fits the keyboard window.
4. **Requests tab glyph = tray**; the shield is reserved for the "Seen before" signal and the app mark.
5. **Evidence cells** replace the grouped context list; the trust word lives in the band, not next to the IP.
6. **Selected row = `selectWash`** (blue-tinted) instead of `surface2`, so selection is visible inside white/dark boxes.
7. **Status fills are opaque hexes** (washes), so contrast holds on any surface.
8. **Settings rows without glyph tiles** (tiles only in the spread category list); "Touch ID for every approval"
   replaces the longer label so it fits 343 pt.
9. **Phrase label in sentence case** (caps did not fit 343 pt).
10. **Demo data:** answered "10:02" → "09:02" (the clock is 9:41); History phrase for the 09:40 entry added.
11. **Lock and empty states leading-aligned** on every compact size (same status-face rule as the inner display).

**Owner decisions needed:**
1. One design (Dark default + Light + Increase Contrast); remove the Style setting. Recommended.
2. IA: Requests · PIN · Settings; History inside Requests; no large titles.
3. Signal band on top of Verify (risk first) and the signal-tile column in lists.
4. Type-word step for New IP, Denied before and 2+ at once.
5. Deny follow-up + Secure card, Deny all, repeated-denial banner (3 in 10 min).
6. Lock screen shows "3 requests waiting" (or nothing).
7. Spread split on the fold in flat and book poses; in Arabic Verify stays in the right half (check against Mail on the device).
8. Weekly line on the empty Requests screen.
9. Warning haptic when a "Denied here before" request opens.
10. Clearing history also resets IP trust (every IP becomes "New").
11. Desk mode keep-awake (default off).
12. 1.5 s auto-return after Approved on compact (alternative: stay until Back).

**To measure on the physical Duo [U]:** side-button height for the cue (cover, spread, Stand); keyboard tops (cover
418 assumed; spread ≈ 369; Stand lower half); strip widths and tab-capsule y from `bar(onEdge:)`; fold division width
when half-open; Island growth and strip overflow; RTL pane order in system apps.

---

## 12. Why this synthesis (judging summary)

| Concept | Decision clarity | Apple-native | Duo use | Distinction | Consistency | Flutter | Taken |
|---|---|---|---|---|---|---|---|
| native "Inset" | 8 | 9 | 7.5 | 5 | 9 | 9 | type-word under wells, opaque fills, Settings/PIN/Setup detail, dock copy |
| signal | 9 | 7 | 7.5 | 9 | 8 | 8 | signal tiles, band, pace strip, glyph grammar, "at the time / now" |
| duo-first "Cover & Spread" | 8 | 8 | 9.5 | 7 | 8.5 | 7.5 | base: IA, strip lanes, ground/page seam, routing, Stand/Desk, compare-and-type |

---

## 13. Addenda after sign-off (2026-12-21) — these take precedence

**A1. Owner decisions.** All twelve items of §11 "Owner decisions needed" are accepted as recommended:
one design (Dark default + Light + Increase Contrast, Style setting removed); Requests · PIN · Settings with History
inside Requests; signal band on top of Verify and signal tiles in lists; type-word step for New IP, Denied before and
2+ at once; Deny follow-up + Secure card + Deny all + repeated-denial banner (3 denies in 10 min); lock screen shows
"3 requests waiting"; spread split on the fold, Verify on the right page (Arabic too, until checked against Mail on the
device); weekly line on the empty Requests screen; warning haptic when a "Denied here before" request opens;
clearing history also resets IP trust; Desk keep-awake setting, default off; 1.5 s auto-return after Approved on compact.

**A2. Cover PIN with the keyboard open** (owner feedback 2026-12-14: "на сложенном все 3 должны влезать, желательно
с открытой клавиатурой"). On the Duo cover, PIN Shift keeps the result plate, base PIN and vector visible while the
number pad is open: plate 48–175, base 217–265, vector 307–355, number pad from 418 (§4.5). PIN 24 and Legacy keep
their focused field and the result visible above the keyboard. Verify this in the app on the cover.

**A3. Hit areas.** Controls drawn smaller than 44 pt (segmented 32, switch 51×31, Stand top-bar items 108×36, the
40 pt glass circles in the Stand top bar) get hit areas of at least 44×44 in the app.

**A4. Badge.** The tab badge keeps the system look (white 11 pt bold numeral on #FF453A / #FF3B30, about 3.4:1, the
same as iOS's own badge). The count is also in the tab's accessibility label ("Requests, 3 waiting").

**A5. Mockup audit 2026-12-21.** All 64 boards rendered and checked (overflow, overlap, contrast, targets). One fix:
`out-verify-ar` was shifted by the document-level `dir="rtl"`; RTL now sits on `<main>` only. Scroll cuts in
`out-pin-shift`, `ph-pin-shift`, `ph-pin24`, `ph-yubikey`, `out-settings` are intentional (§0.2).

**A6. Owner decisions after the build (2026-12-22).**
- *Medium sheet height* ("сам выбери лучшее решение"): the iOS medium detent — at least half the height a sheet may
  take (below the top safe area), taller when the content needs it, scrolling past the large limit. Buttons fill
  the content width below 400 (B07 x 20–382, B39 x 20–355, B48's right page) and stop at 340 from 400 on (§5.18).
- *Desk keep-awake* ("сделай такую настройку"): a working switch in Settings › Security (Duo only, default off,
  local only). While on, the screen stays on in the Desk frame only, unlocked and in the foreground (iOS
  `isIdleTimerDisabled`, Android `FLAG_KEEP_SCREEN_ON`, privacy channel `setKeepAwake`); lock, background and
  leaving Desk release it.
- *Cover strip top lane at 164* ("ну ок"): kept as built.
- *Back from a PIN tool holding YubiKey random values* asks first ("Erase the random values?" · Erase / Cancel, no
  default), like switching tool, Clear and Wipe (§8.3); Cancel stays on the tool.
- *Launch colour* is the Dark `ground` #000000 on iOS and Android (was #0A0A0F), so nothing flashes at start.

**A7. Fixes from the store captures of 1.2.0 (43) (2026-12-22).**
- *Lock without a fold* (iPad, wide windows; no hinge, no measured fold): B08's column — mark, title, count, then the
  button 32 below — centred in the window, at most 340 wide. B47's two pages stay for the Duo spread.
- *Biometric name* comes from the sensor iOS reports (`LAContext.biometryType`), also before anything is enrolled:
  Face ID on Face ID iPhones and iPads, Touch ID on the Duo; the enrolled list and the hinge are only fallbacks.
- *Segmented labels never break inside a word*: they wrap between words; a word wider than its segment is scaled
  down whole. PIN Shift puts the 168 control under "Direction" when its labels do not fit on one line (Russian).
- *Store-screenshot demo build* (`DEMO_MODE` set, `DEMO_BANNER=off`, Android allow-screenshots): no "screenshots of
  this screen are allowed" banner on the PIN tools; `DEMO_BANNER` now counts only in demo builds, like every DEMO_*.

**A8. Strip: symbols only** (owner, 2026-12-22: "надписи на панели справа точно лишние на дуо … посмотрел все
приложения, нигде нет надписей"). The Duo strip (cover and spread; the iPad's app column follows) shows no text, like
the system's own apps: top-lane items are glass circles 52 with the symbol 22 centred; the tab capsule is 52×148 with
three 44×44 items (selected: lozenge r 16, filled `tint` symbol, badge as before); the Touch ID cue in the strip
column is the `touchid` symbol only. Every item keeps its name for VoiceOver ("Back", "Requests, 3 waiting", "Touch
ID"). The iPhone tab bar and the Stand top-bar tabs keep their labels. Supersedes the labels of §5.20 and §5.24 (OUT,
INL).

**A9. Posture audit (2026-12-23)**, by the owner's decision to use the free iPhone Duo starter kit as a posture
checklist. The ids are the audit's. Extends §5.9, §5.24, R8 / A1 #7, §4.2, §3.5, §8.1, B45. OUT and PH portrait
(§5.9, B27) are unchanged.
- *§5.9 typing, landscape compact* (G3): the dock follows the field while it fits. Otherwise it stays 8 above the
  keyboard and the body scrolls under the compact band from its end, so the field stays right above the dock (OUT
  678×466, top 266: field 148–196, dock 208–258). At AX sizes the band and pace strip scroll with the body too.
- *§5.9 pace strip while typing*: shown only while the keyboard's top is at y ≥ 400 (`DsSize.typingPaceRoom`): OUT
  and PH portrait and Stand/Desk keep it, OUT and PH landscape drop it.
- *INL / iPad with the keyboard* (O1): the right page ends at the keyboard. The body scrolls and the dock sits 8 above
  the keyboard (top 369: 311–361). This is not compare-and-type.
- *§5.9 typing on Stand / Desk* (O3): band 44, pace stays, question, account and cells collapse, wells 40. The field
  sits on the page under the wells, ending ≥ 16 above the fold band. "Also waiting" and the hint hide. Deny | Approve
  sit 12 above the keyboard, below the band (top 611: 549–599). If the dock cannot fit there (keyboard top <
  fold.bottom + 16 + dock + 12, about 573.5 Stand / 585.5 Desk; AX at 611 too), it moves to the foot of the read zone,
  16 above the band. It is never in the band and never under the keyboard. Lowering the keyboard restores V-INP.
- *Guard and field* (§3.8): Approve re-arms on any change of keyboard height, because the dock rides on the keyboard.
  The field is moved, not rebuilt, when compare-and-type starts, so the keyboard stays up.
- *PIN Shift's vector form on Stand / Desk* (O4) opens in the top half, clear of the keyboard.
- *§5.24 cue poses* (G6): the strip cue shows only on OUT portrait (hinge closed, bar right) and INL (bar right).
  Cover landscape, a bar on the left (other orientation, RTL) and a cover-sized window on the open phone get the hint
  text only. Stand/Desk is unchanged.
- *R8 / A1 #7, the flat division* (G9): UIKit's inactive zero-width division line is widened to the 40 pt band
  (x / y 455.5–495.5). Sheets, alerts and menus therefore open in one half in flat Spread and Stand too.
- *Overlay anchors* (O5, O6): on Stand/Desk an overlay without an anchor opens in the bottom half (Desk ceiling at the
  band, y 507.5). History detail's "This wasn't me…" and the PIN Back confirm do too. On INL an overlay opens on the
  page of its trigger in any text direction: turn-off alerts and Account's Log out on the right page, the categories'
  Log out and Clear history on the left, the lock's Log out on the right. The PIN Back confirm opens on the left page.
- *§4.2 low-camera strip* (G4, N13): a camera in the lower half of the bar's column (cover landscape, camera edge
  down) ends the strip 8 above it. The tab capsule sits 4 above that end (camera at 394.5: capsule 234.5–382.5).
  The top then comes from the status estimate only (lanes from 112). The top lane never passes the strip's end − 112
  (`DsSize.stripTopLane`).
- *§3.5 right page* (G11): the right page's content starts 16 from the band's right edge, not 36 from the fold line.
  It is identical at 40 pt (x 511.5); a 100 pt division gives 541.5. Fills such as the signal band still start at the
  fold line.
- *§8.1 INL one waiting* (N6): with one request waiting and none chosen, the right page shows a caution tile 48 and
  "Choose a request on the left" with no body. It no longer shows "Listening". Nothing opens by itself (RD-49).
- *B45 Account selection* (N8): while Account & server fills the right page, the account card is marked like a
  selected category (`selectWash`, `tint` email, VoiceOver "selected"). Compact frames have no selected state.

*Measure on the device* (DUO-04 probe; the probe now shows the rail's bottom too):
- Flat inner display: the division entry (width 0, inactive?) (G9).
- Half-open book and tabletop: division frame plus margins. Above 72 pt it confirms G11.
- Cover landscape, both ways: verticalBarEdge, side inset, occlusion frames, and where time and battery are drawn
  (top of the bar or next to the camera) (G4, G5, G18).
- Keyboard height (viewInsets) on cover landscape, inner landscape and inner portrait/tabletop, letters and number
  pad. DESIGN assumes tops ≈ 266 / 369 / 611 (G3, O1, O3, O4).
- Inner landscape: where the bar's status ends, and the `bar(onEdge:)` guide once reported (G17).
- Stand/Desk with Touch ID pending: the "Touch ID" caption against the clock and camera (O8).
- Cover landscape with another app's Live Activity on History: Back and More against the tab capsule (G5).
- Inner landscape with FaceTime or camera picture-in-picture: an active occlusion inside the right page (G14).
- Cover portrait: insets right 91 and bottom 21 (N18). Apple's iOS 27 kit: bar width, item size and pitch, tab
  bar (N16).
- Owner decision: approve the §5.9 typing layouts above for landscape compact and Stand/Desk (G3, O3).

**A10. Level pages and motion (owner, 2026-12-23: "лево и право форма тексты не на одном уровне", "мне не нравится как
реквест выглядит", "очень мало анимаций").** Build 1.2.0 (45).
- *INL, nothing waits* (§9.6): the two pages no longer say the same thing. The left page's face is "No sign-in requests"
  plus the weekly line, with no "Start … on the other device" body. The right page is "Listening for requests" with three
  numbered steps (disc 24, `subhead` `label`, 12 apart, widest line 392) and the listening pulse.
- *INL faces read level*: every right-page status face (Listening, "Choose a request on the left", one waiting) starts on
  the line of the left page's first block under its header (`RequestsList.onBodyTop`). With nothing waiting, the two faces'
  tiles and titles are level (tested to 0.5 pt, board `inL-clear`). The fixed 96 stays only as the first frame's guess.
  History's face keeps 96.
- *Motion library*: `flutter_animate` 4.5.2 (BSD-3, pure Dart, no native code, no network). It drives the pops, the
  steps' fade-up and the Listening glyph. Everything else is plain Flutter in `lib/ui/kit/motion.dart`, with its tokens in
  `DsMotion` (§3.8 additions below).
- *Decorative motion* (all of it obeys `Motion.on`: off under Reduce Motion, in widget tests and in store-screenshot
  builds, where every view is shown at rest):
  - Entrance: blocks fade up 10 pt, 240 ms, 30 ms apart, slots capped at 8, 480 ms in all. It plays once when a view
    appears: Requests, and Verify, where the slots are question, account, label, wells 1–5, field and cells. It must end
    before the 500 ms arming sweep, and a test pins this. The band and the dock never move. Page swaps are opacity only,
    with no scale, so Deny and Approve stay under the finger (tested on PH, OUT, INL).
  - Page swap (compact pages, INL right page, Stand read zone): fade through, 260 ms. The old page is gone by 30 %, the new
    one fades in after it. This replaces the 120 ms cross-fade, which stays for Reduce Motion.
  - Listening pulse: two rings (1.5 pt, `label2`, alpha 0.32 fading out) leave the 48 tile, 24 pt out, 2.8 s, half a period
    apart. They run three times when the face appears, then rest. There are none while offline, and no still ring under
    Reduce Motion. The "Listening" glyph in the headers breathes 1 ↔ 0.4, 1.4 s, four times, then rests whole. No loop runs
    forever: the app often stays open on Requests, and Desk keeps the screen on.
  - Tabs: one lozenge per bar slides to the new tab, 320 ms with a slight overshoot (§5.20–§5.22 geometry unchanged). The
    new symbol pops 0.82 → 1 (360 ms), and a changed badge count pops.
  - Outcome: on an open Verify, Approved or Denied floods its wash in, the tile pops and its glyph is drawn on (520 ms).
  - Type-word: once the word is typed right, the masked well cross-fades into the plain well with that word (220 ms). No
    highlight and no green, so R3 holds and the field's check stays the only success mark.
- *Static changes*: the locked or locked-out Approve carries the padlock (`lock`, `label2`), so a grey Approve never reads
  as a second Deny. There is still no biometric glyph until it is live (§5.8). The compact Device | Network cells lead
  their labels with the device glyph and `network` (14, `label2`).
- Compact screens: pixel hashes are unchanged. Only the paint-order signature changed (the entrance wrappers and the one
  sliding lozenge), and `test/layout/compact_baseline.json` was re-recorded for that alone.
- *iPad / wide windows* (from the iPad 13″ store captures of 1.2.0 (44)): the pages and the PIN area start under the
  top status bar (`pad.top`), so "Requests" / "Settings" no longer run under the clock. The Duo's inner display has
  top 0, so nothing moves there.

**A11. Requests status, the request redesigned, more motion (owner, 2026-12-23, on 1.2.0 (45): "Requests как-то
странно выглядит и кнопка Check now", "может положить это под No sign-in requests — тогда справа будут свои описания и
слева тоже", "мне не нравится как реквест выглядит", "очень мало анимаций", "скачай хорошие бесплатные библиотеки").**
Build 1.2.0 (46). Supersedes the A10 lines it contradicts.
- *"Check now" / "Try again"* is a capsule everywhere: `selectWash` fill, 32 tall in a 44 pt hit, `subheadStrong`
  `tint` label after a clockwise arrow (`arrowClockwise`, 15) that turns while a check runs. iPhone and cover header:
  the capsule sits at the end of the email line, centred on it; the watch line runs under both, the header's whole width.
- *INL, nothing waits*: the left page's header is the title alone. Under "No sign-in requests" come the account
  (`email · host`, `subhead` `label2`), the watch line (6 below), the weekly line, then the "Check now" capsule (16
  below). The listening pulse is on this face's tile. The right page is "How it works" (`laptopcomputer` tile, no pulse)
  with the three steps. Both faces stay level (A10 rule, board `inL-clear`). With requests waiting, the left header is
  the title, then the account line and the watch line, with the capsule at their end.
- *Verify*:
  - The signal band and the pace strip are one rounded card (radius 20) inside the page's margins: they no longer bleed
    to the page edges and stop short of the strip. Inset 14. The levels without a wash fill the card with `ground`, with
    no hairline. The card is 8 below the top (compact, Stand). On the spread it sits on the line of the left page's title
    (16).
  - Order: question, account, Device | Network ("who is asking", 12 below the account), then the label and the words.
    The cells moved up from under the field.
  - The words are one plate (`well`, radius 20, `wellEdge`, inset 14). They sit in balanced, centred lines: the fewest
    lines that fit, the words shared out in order, longer lines first (5 → 3 + 2 on Stand / Desk, usually 2 + 2 + 1 on
    compact). Each word is its number (`monoNumeral`, `label2`) and the word (`monoPhrase` at the frame size), on one
    baseline, 14 apart. There are no boxes around single words. All words still look the same (R3).
  - The masked word is a dashed `tint` capsule with its number, a `tint` "?" and "other screen". Its width never depends
    on the word. Typed right, it flips into the plain word (rotateX, 220 ms).
  - Accessibility sizes keep one well per line (the §5.5 wells).
- *Motion*:
  - Library: Google's `animations` 3.0.0 (Flutter team, BSD-3, pure Dart) joins `flutter_animate`.
  - Compact push / pop (a request, History, a settings page): shared-axis slide, 30 pt with a fade through, 300 ms. It
    goes forward going deeper and backward going back, mirrored in RTL. A tab switch or the next request fades through,
    opacity only. The slide ends before the 500 ms arming sweep, so Approve never moves once it can be tapped (tested).
    The spread's right page stays opacity-only.
  - Words grow in from 0.86 with the entrance fade-up, in slots 4–8.
  - A wrong word shakes the field sideways (6 pt, 420 ms) with a warning haptic. The right word gives a success haptic,
    and its check pops.
  - The countdown digits roll.
  - The listening pulse: after its three cycles, one ring beats every 8 s while the app listens. A timer drives it, so
    no frames are drawn in between, and it stops when offline.
  - The first load shows two placeholder rows with a sweeping highlight.
  - Nothing invites an approval: no shimmer on Approve, no celebration.
- *Store-capture fixes (1.2.0 (47))*, found while checking the 46 store screenshots:
  - iPad, PIN tab: under the top status bar, the right page is `page` up to the top edge, as on the other tabs (it
    started at `pad.top`, with `ground` above it).
  - Duo cover: a list that runs past the bottom inset fades out in a 24 pt soft edge (`ScrollEdge`) instead of ending in
    a cut row. There is none over Verify or a History entry, whose controls sit at the foot.
  - Store builds only: `DEMO_TAB=verify` (+ `DEMO_VERIFY=typed`) opens the request screen with no taps, and the DEMO pill
    is hidden.
  - RTL locales: emails (`MiddleEllipsisText`) are their own LTR paragraph, not an LTR isolate inside an RTL one. At its
    own width, the isolate cut the last character ("alex@example.co" in Arabic, in the Requests header and in Settings).
  - iPhone and Android phone: under the floating tab bar, the 32 pt fade above the bar ends in a `scrollEdge` backdrop
    down to the bottom edge, so no row peeks out beside or below the bar. Both are stretched to the full width. Centred
    in their column they were 0 wide and never drew, the old fade included: fixed after 47, so it ships in the next
    version.
