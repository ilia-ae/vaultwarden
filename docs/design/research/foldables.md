# Foldables and dual-pane phones: references and layout recipes for VaultApprover

Research for the full redesign (2026-12-18). Scope: how foldable and dual-screen platforms want apps to
behave, what good apps do, and concrete layout recipes for this app on iPhone Duo (outer, inner landscape,
inner portrait, tabletop), the plain iPhone and Android foldables, plus fold and unfold continuity.

Confidence labels (same as `~/.claude/plans/iphone-duo.md`):
**[C]** confirmed from an official page read for this note, or from the repo/dossier;
**[R]** reported by press, third-party write-ups or search summaries;
**[I]** my inference or arithmetic;
**[U]** unknown, must be measured on the physical Duo.

---

## 0. The short version

1. **The outer display is the main product, not a fallback.** A Duo reviewer spends "roughly 85%" of the time
   on it [R iPhoneInCanada], and closing the phone does not lock it, it only moves to the outer display
   [R Daring Fireball]. Design the 375×678 outer screen first.
2. **One Verify view, the same size everywhere.** The trailing half of the unfolded landscape screen is about
   371×669 pt, and the outer screen gives the app about 375×678 pt [I, section 2]. The trailing half is also
   the half the outer display sits behind [R duoapps on the HIG talk]. So the Verify view keeps its size and
   physical place when the phone opens; unfolding only adds the request list on the left.
3. **Never centre anything on the whole inner screen.** Apple says to start the audit with layouts centred on
   the full screen, because their middle is where the fold appears [R, talk summaries]. Lock, empty states,
   loading, errors and dialogs always go into one half.
4. **Inner portrait and tabletop: read on top, decide or type below.** Samsung's rule is "viewing on top,
   control on the bottom" [C One UI], Android tests that controls move to the horizontal half [C Play
   quality], and iOS 27 puts the keyboard on the lower half in the laptop pose [R MacRumors]. The phrase goes
   above the fold; Approve, Deny and the keyboard go below it.
5. **Navigation follows the hardware edge.** On the outer display and inner landscape the nav sits in a
   vertical rail on the right, where the system bar and the Touch ID button are. Inner portrait keeps a
   horizontal bar at the top, leaving the bottom half free for decisions. Phones use a bottom tab bar;
   Android uses the Material 3 bar or rail.
6. **Approve and Deny never go into the rail or a list row.** They stay in a decision dock inside the Verify
   view, next to the phrase they confirm. HIG: "locate controls near the content they affect" [C]. Text
   buttons stay horizontal [C].
7. **Continuity is about state, not layout.** Selection, scroll, timer, PIN fields and keyboard focus all
   survive fold and unfold. Only the arrangement changes, by small moves. The 500 ms decision guard covers
   every layout change.

---

## 1. What the platforms and references say

### 1.1 Apple: "Designing for iPhone Duo" (HIG, 2026-09-09) and Tech Talks 111462/111463/111466

Read directly from `developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo.md` [C]:

- **Two size classes, not six poses.** "A compact width layout for the outer display and a regular width
  layout for the inner display give you the fundamentals for every pose. Don't reinvent your app when it
  resizes."
- **One more level of hierarchy on the inner display.** In Mail, the outer display shows the list *or* an
  email; the inner display shows both side by side.
- **Same functionality in every pose.** Controls may overflow or move, but nothing becomes unreachable.
- **Vertical controls.** On the outer display, toolbars, tab bars and navigation move to the side. "On the
  inner display, controls remain on the side in landscape." **Inner portrait is the exception and keeps
  horizontal bars.** Vertical bars stay on the hardware edge, including in right-to-left languages.
- **Order on the vertical axis:** Back/Close first, then prominent actions such as Done. Items overflow from
  the bottom up. Give every item both a title and a symbol, and keep text-only buttons to a minimum, because
  text labels stay in a horizontal bar.
- **"Locate controls near the content they affect."** In Mail on the inner display, list controls sit above
  the leading pane; message controls sit on the trailing edge.
- **Full width is fine for non-scrolling, immersive screens** as long as nothing conflicts with the Dynamic
  Island or the status bar (Calculator). A full-width background can sit behind inset content.
- **Reserved regions:** the outer camera (always present; it grows with Live Activities), the inner camera
  (only while active), and the fold (only when partially folded). "Avoid extreme layout changes as people fold
  the device... favor small adjustments over rearrangement." For grids, use an even number of columns.
- **Notes:** with the device flat, the leading pane is narrower; partly folded, the panes become equal on
  either side of the fold.
- **Arrangement views** (iOS 27.1): a *split* arrangement divides along the long axis (side by side when wide,
  stacked when tall). An *overlay* arrangement stacks when flat and goes side by side when folded. Keep
  navigation outside arrangements.
- **Split View multitasking:** each app puts its controls on its outer edge, so the left app has them on the
  left.

From the Tech Talk summaries [R: duoapps.com, sarunw.com, blakecrosley.com, Medium]:

- **Book pose:** alerts move to the trailing side, "closer to where it will reappear when the device closes".
  So the **outer display is behind the trailing (right) half.**
- **Tabletop:** the top area is for viewing and the bottom for touching. Media controls move down and alerts
  move up. A table-specific layout is optional; if you build one, keep the same controls and hierarchy.
- **Displacement:** move only what must move, and not far. Elements that work together move together.
  Continuously scrolling content may cross the fold.
- **Hinge angle is for effects, not layout.** Layout comes from reserved regions.
- **Split versus overlay:** use split for main and detail, where neither may be hidden (player and
  transcript). Use overlay for foreground and background, where partly covering is acceptable.
- System containers get vertical bars automatically; custom bars do not. A Flutter app has to draw its own
  rail.

### 1.2 Android and Material 3

- **Window size classes** [R, M3 summaries]:
  - width: compact <600 dp, medium 600–839, expanded 840–1199, large 1200–1599, XL ≥1600;
  - height: compact <480, medium 480–899, expanded ≥900;
  - margins 16 dp when compact, 24 dp from medium up, 24 dp spacer between panes.
- **Navigation** [R, m3.material.io navigation rail and bar guidelines, seen via search]: bar when compact, rail from
  medium up, never both at once. The navigation drawer is replaced by the expanded rail.
- **Canonical layouts** [C developer.android.com common layouts; R M3 panes]:
  - **List-detail:** on compact screens only the list or the detail is visible. On wider screens the list has
    a fixed width and the detail is flexible.
  - **Supporting pane:** a primary area plus a secondary one, stacked when space is short.
  - **Feed.**
  - Fixed pane widths are 360 dp or 412 dp, or a split with the spacer centred.
- **Postures** [C Android "Postures and orientation"; "Learn about foldables"]:
  - Tabletop (half open, horizontal fold) and book (half open, vertical fold). "Split content into two areas
    when the device is half opened: top and bottom in tabletop, left and right in book. Position dialog boxes
    and pop-up menus so they don't overlay the fold."
  - **Cover screens:** edge to edge, keep UI clear of camera cutouts, keep use cases and UI focused. "A
    navigation rail might be more ergonomic on a cover screen."
  - **Continuity:** "the app must preserve and restore its state seamlessly". The unfolded screen shows the
    same content plus complementary content (product → product + specs).
- **Play adaptive quality guidelines** [C]:
  - Tier 2: buttons, text fields and bottom sheets don't stretch full width on large screens; touch targets
    ≥ 48 dp; rails replace bars on large screens.
  - Tier 1 foldables test: "verify that UI elements transition to the optimal location (for example, media
    controllers move to the horizontal screen area in tabletop posture)".

### 1.3 Samsung One UI (Flex Mode, cover screen, continuity)

From the One UI design guide "Foldable Exclusive – Flex Mode" [C, fetched]:

- **"Viewing on top, Control on the bottom."** Keep touchable elements away from the crease. Show a visual
  transition when entering or leaving Flex mode. Not every screen needs a Flex layout; a settings list, for
  example, does not.
- **Continuity rules for cover ↔ main screen:**
  - resume where the user left off;
  - fill the screen with no letterboxing;
  - **keep the scroll position**;
  - **keep text entry and the keyboard active**;
  - provide an optimised layout for each screen.
- Flex Mode covers roughly 75–115° [R Samsung support]. For apps without their own Flex layout, One UI adds a
  system panel with a touchpad on the lower half [R].
- Cover screens vary:
  - Galaxy Z Fold7 cover: 21:9, a tall and narrow phone [R];
  - Galaxy Z Fold8 cover: 10:16, wider, close to the Duo's outer display [R Android Central / Engadget];
  - Flip covers (Flex Window) run full apps only through a Labs switch; Samsung Wallet is the showcase
    cover-screen app [R Samsung support].

### 1.4 Microsoft Surface Duo (dual-screen patterns) and its usability lessons

From Microsoft Learn, "Introduction to dual-screen devices" [C, fetched]:

- **Five patterns:**
  - *extended canvas* (maps, drawing);
  - *list-detail* (mail, contacts);
  - *two page* (reading);
  - *dual view* (the same data shown two ways, such as a list and a map, from one source of truth);
  - *companion pane* (canvas on one screen; tools, palette or controls on the other). "Due to the ergonomics,
    it is likely better suited for tools to be on the right or bottom."
- **Principles:**
  - "It isn't all about spanning": don't bury basic functionality in the spanned state;
  - the user is always in control, so no automatic spanning;
  - make spanning predictable;
  - **dialogs with actions move to one screen instead of stretching across both**;
  - align grids to the seam with an even number of columns;
  - move centred UI to the centre of one half.
- **Unspanning** [C, Surface Duo blog "list-detail navigation"]: when the app goes back to one screen, show
  the selected detail with the back stack set to return to the list. This is exactly fold continuity for a
  list and its detail.
- **NN/g on Surface Duo** [C, fetched]:
  - Outlook "unexpectedly and unannouncedly" switches between one-window and two-window modes, and users
    were confused when the app "suddenly decides" to use one screen;
  - the spine makes content across both screens unusable in landscape.
  - Lesson: mode changes need visible cues and must never move content across the seam.

### 1.5 Field reports from real iPhone Duo owners

- **Usage split:** "roughly 85% of my usage time" on the outer display; the closed phone is heavy for long
  scrolling [R iPhoneInCanada].
- **Closing does not lock;** the phone "just switches to the outer display", so people leave it open and
  unlocked in a pocket [R Daring Fireball]. This supports offering **"Lock when folded"** as a setting.
- **Touch ID positions:**
  - The sensor is in the **side button on the right edge**, below the volume buttons and above Camera Control
    [R Ghostek, citing Apple].
  - Held open vertically, "the Touch ID button is on the top on the *left* side" [R Gruber].
  - Reviewers register several fingers to cope [R]. "Rest Finger to Open" exists [R].
- **The outer display's sideways chrome breaks habits:** the back chevron on the right feels wrong to Gruber,
  and Messages shows little history.
- **A Live Activity (from any app) grows the Island and compresses the toolbar,** so one app's two buttons
  collapse into a "···" menu [R Gruber]. The rail needs an overflow priority (DUO-68).
- **The hinge holds at 15–145°,** so tabletop is a real, stable pose; people prop the phone at about 90° to
  watch video [R iPhoneInCanada].
- **Laptop pose** [R MacRumors via search; R UTM PR #7911]:
  - iOS 27 puts video controls, and the keyboard for text editors, on the lower half;
  - held partly folded in the hands, the keyboard splits for the thumbs;
  - a partly folded Duo reports the fold as an active horizontal *division* reserved region;
  - on the outer display the system strip hosts a 44 pt wide toolbar column below the camera.
- **Bad examples:** apps not rebuilt for the 27.1 SDK show a black strip on the outer display and "an iPhone
  Mini floating in a sea of black" inside [R Gruber, MacObserver]. Gruber expects **banks** to lag until the
  next model [R]. A security or finance app done well on Duo would stand out.

### 1.6 Who does it well (references to study, not copy)

| App / platform | Pattern | What to take |
|---|---|---|
| Apple Mail (Duo) [C HIG] | list-detail; one level more on inner | list *or* detail outside; both inside; list controls above the leading pane |
| Apple Notes (Duo) [C HIG] | split that equalises at the fold | small width change instead of rearranging |
| Calculator (Duo) [C HIG] | full-width non-scrolling | 5×4 grid on outer instead of 4×5: change the grid, not the app |
| Netflix (Duo) [R Apple Post, Gruber] | outer → inner continuity | browse on outer, continue on inner |
| Prime Video (Duo) [R] | tabletop: video top, X-Ray details below | read zone on top, interactive details below |
| Screens 5.10.6 "Laptop Mode" (Duo) [R] | tabletop: remote screen top, keyboard + trackpad bottom | the bottom half is the hands' half |
| "Reps" (indie, Duo) [R blakecrosley] | book: grid → two columns; table: Log button moves to the bottom half, rest timer stays top | the timer goes up, the action goes down |
| Things 3, Fantastical, Slack, Zoom (Duo) [R] | sidebar / list-detail inside | more hierarchy, same app |
| YouTube, Camera on Pixel Fold [R Google blog] | tabletop: content top, controls bottom | canonical Flex behaviour |
| Google Keep, Weather, LINE on Pixel Fold [C 9to5Google] | two-pane after unfolding, state kept | Google's three criteria: two-pane, continuity, responsive |
| Outlook / Gmail on Surface Duo [R Windows Central, C MS blog] | list left, message right; unspan → detail with back to list | fold continuity rule |
| AmBank, Maybank on Galaxy Z Fold (Samsung MY partners) [R] | dual-pane banking (no public details) | finance two-pane exists but is rare |
| Apple Pay / App Store "Confirm with Side Button" [R Benjamin Mayo] | on-screen indicator **at the physical button's location**, animated as a press | Touch ID cue for Duo (section 5.10) |
| Apple Account sign-in approval [C support.apple.com/102606] | map of approximate location; **Allow / Don't Allow**; code shown only after Allow | context first, then the decision |
| Google prompt [R] | device + location + time; "No, it's not me" / "Yes"; number match; biometrics after Yes | biometrics *after* the deliberate tap |
| Microsoft Authenticator number matching [R CIS, identity-man] | app name + location + type the number; against "MFA fatigue" | strongest anti-fatigue control; see idea in 5.11 |

**Security and finance apps singled out for foldable UX are rare.** Searches found no 1Password,
Bitwarden, bank or authenticator app praised for Duo or Fold layouts. This is a gap the app can own, not a
pattern to copy.

---

## 2. Geometry this app has to fit (points)

| Pose | Window | Content area for the app | Fold | System strip / bars | Touch ID (side button) | Size class | App tier (`lib/layout/adaptive.dart`) |
|---|---|---|---|---|---|---|---|
| Duo outer, portrait (closed) | 466×678 [I] | **≈375×678**; no top inset; bottom ≈21 [C sim 2026-12-12] | none | vertical strip ≈91 on the right: camera, time and battery on top; app toolbar column 44 wide inside it [R UTM] | right edge, below the volume buttons [R] | compact / regular [C] | compact |
| Duo outer, landscape | 678×466 | ≈587×466 [I] | none | vertical strip; 382 pt usable below the camera [R UTM] | [U] | compact / compact [C] | compact (`h < 560`) |
| Duo inner, landscape (flat / book) | 951×669 | leading ≈455×669, trailing **≈371×669** [I: 951 − 84 − 475.5 − 20] | vertical at x≈475.5 [I]; a division region only when partly folded, ≈40 pt [R], zero when flat [R talk] | side bar ≈84 on the right [R] | right edge, upper part [I] | regular / regular [C] | split side by side |
| Duo inner, portrait (flat) | 669×951 | top ≈669×(475 − 40 status − bar) ≈ 380 tall; bottom ≈669×435 [I] | horizontal at y≈475.5 [I] | horizontal bars (HIG) [C] | top edge, left part (cameras at the top) [R Gruber] | regular / regular | split stacked |
| Duo tabletop / laptop pose | 669×951, half open | same as inner portrait | horizontal division, active [R UTM] | horizontal bars | top edge, left part | regular / regular | split stacked (same layout) |
| iPhone 18 class | 402×874 | 402×(874 − 54 − 34) | none | top status, home indicator | Face ID | compact / regular | compact |
| Duo half-width Split View | ≈475×669 [R] | minus the bar on the app's outer edge | none for the app | bar on the outer edge, left or right | — | compact | compact |
| Galaxy Fold cover (Fold7 21:9 / Fold8 10:16) | ≈344–416 dp wide [R/I] | full | none | status top, nav bottom | fingerprint in power key | compact | compact |
| Galaxy / Pixel Fold inner | ≈700–900 dp, about 1:1 or 4:3 [R] | at the hinge from `displayFeatures` | from `FoldingFeature` [C] | status top | — | medium / expanded | split along the hinge |

**Key findings [I]:**

- **The trailing pane of the inner landscape (≈371×669) is almost the same box as the outer display
  (≈375×678).** It is also the physical half the outer display sits behind. The Verify view designed for the
  outer display drops into the trailing pane unchanged.
- **Outer and inner share an aspect ratio of about 1:1.4** [R MacRumors]. The outer display is not narrow; it
  is short. Vertical space is the outer display's scarcest resource.

---

## 3. What the current design does wrong, measured against these references

From `scratchpad/redesign2/sheets/*.png` and `audit_png/phone402_*`:

1. **Three stacked navigation layers before any content:** large title "Login requests" with refresh and
   settings, then Vault/PIN tabs, then the Pending/History segmented control, then a server line. That is
   about 230 pt of chrome on a 874 pt phone, and about a third of the 678 pt outer screen. HIG and M3 say
   the opposite: nav goes into one bar or rail, and the vertical space belongs to content.
2. **An Approve button in every list card.** With 3 pending, the screen shows 3 blue Approve targets that
   shift as the list updates. List-detail exists so that the decision is made in one place, on one item.
   Bitwarden's own Android app uses list → detail too (sibling research in `dl-bw/`).
3. **The phrase is not the hero.** About 15 pt mono chips wrap 4 + 1, and the label "Fingerprint phrase:" is
   smaller than the device name. Every reference security prompt puts the thing to compare first and largest.
4. **Context before the decision is scattered:** device, IP, trust status and countdown are spread over
   four corners of the card. The decision dock does not say which account is being approved.
5. **Inside the Duo:** controls through the fold, symmetric centring, and a floating verify card in a half
   pane, which the owner already rejected: "the right half itself is the verify pane".
6. **A floating "+" (demo) FAB covers list content and sits where the thumb looks for Approve.**
7. **History cards repeat every field at full weight.** They are low density, and on wide screens there is
   no list-detail at all.

---

## 4. Principles for VaultApprover on foldables (derived)

- **P1 Outer-first.** Every task can be finished on the outer display: approve, deny, history, PIN tools,
  settings, setup. The inner display adds hierarchy (list beside detail, inputs beside result, sections beside
  detail). It never adds features. [C HIG, MS "it isn't all about spanning"]
- **P2 One decision surface.** Approve exists only in the Verify view's decision dock. Lists, rails,
  notifications, Live Activities and widgets never carry it. [I; dossier stage 7]
- **P3 Read zone and decide zone.** In every layout:
  - phrase, device, IP, trust and timer come first, top or leading;
  - the dock comes last, bottom or trailing, in the thumb zone.
  - Tabletop makes it physical: top half upright, bottom half on the table. [C Samsung, Android, Apple talk]
- **P4 The fold is a seam, never a place.**
  - Nothing tappable or textual within ±20 pt of the fold.
  - Pane splits land on the fold, and stay there between flat and partly folded (no width jump), so a Duo
    uses an even 50/50 split.
  - No element is centred on the whole inner screen.
  - Dialogs live in one half: trailing in book, top in tabletop. [C HIG, Android, MS]
- **P5 Hardware edge.** On Duo the rail sits on the edge where the system strip and the Touch ID button are,
  and stays there in RTL. Content (panes, button order) follows reading direction. [C HIG]
- **P6 Small moves only.** Fold, unfold and posture changes keep the order of elements. They change their
  size and adjacency, never their sequence. Mode changes get a visible transition (One UI) and the 500 ms
  guard. [C HIG, Samsung; NN/g]
- **P7 State is above layout.** Selection, scroll offsets, focus, PIN inputs, form drafts and the countdown
  live in providers; each layout is a pure function of (size, fold geometry, posture). [C Android
  continuity, Samsung]
- **P8 Glanceable outside the app, actionable only inside.** The Island, Live Activity, lock screen and
  widgets show count and time only (no secrets) and open the app behind fresh Touch ID. [C dossier stage 7]

---

## 5. Recipes

Diagram legend: `▌` is the system strip or bar, `┆` the fold, `[Deny] [■ Approve ■]` the decision dock,
`⓪` the countdown ring, `R` the rail.

### 5.1 Information architecture and navigation (all sizes)

**Destinations (3):**

1. **Requests**, with a badge showing the pending count. Waiting requests come first, then "Answered" history
   in sections (Today / Earlier). This replaces the Pending/History segmented control: one list, two sections.
2. **PIN**: tools Shift / PIN 24 / YubiKey / Legacy, picked from a compact tool switcher inside the page.
3. **Settings.**

**Container by size:**

| Size | Navigation container | Notes |
|---|---|---|
| Phone compact (402×874), Android compact | bottom tab bar (iOS 26 floating) / M3 navigation bar | Verify is pushed full-screen and **hides the tab bar**, so Approve never sits next to a tab |
| Duo outer (portrait and landscape) | **right rail** in the system strip column, 44 pt wide, icon + label, badge on Requests | top to bottom: Back (only inside Verify or a sub-page), then Requests, PIN, Settings; overflow "···" from the bottom up when the Island grows |
| Duo inner landscape | the **same right rail** | list controls (section filter, search later) sit at the top of the leading pane; Verify has no toolbar of its own |
| Duo inner portrait / tabletop | **horizontal bar at the top**: title + tabs Requests / PIN / Settings | keeps the bottom half free for the dock or keyboard; HIG keeps horizontal bars here [C]; whether iOS puts phone-idiom tab bars at the top in regular width is [U], so draw our own |
| Android medium / expanded, iPad | M3 navigation rail on the leading edge / iPad sidebar-style top tabs | platform convention wins over the Duo hardware-edge rule |

The previous large title "Login requests" goes away. The screen title is the destination name, small. The
server and account line moves into the Requests list header (one line, secondary).

### 5.2 R1: Duo outer display, portrait (the main screen)

**Requests, 0 pending (glanceable "all clear"):**

```
┌───────────────────────────────┬▌──────┐
│ Requests                      │▌ cam  │
│                               │▌ 9:41 │
│   (shield glyph, quiet)       │▌──────│
│   No sign-in requests         │▌ [≡]  │ Requests
│   Listening · vault.ex.com    │▌ Req. │
│   checked 3 s ago             │▌ [#]  │ PIN
│ ───────────────────────────── │▌ PIN  │
│ Answered today                │▌ [⚙]  │ Settings
│ ✓ Safari · macOS     10:02    │▌ Set. │
│ ✗ Chrome · Windows   09:40    │▌      │
└───────────────────────────────┴▌──────┘
  ≈375 pt                         ≈91 pt strip
```

- The status block is anchored to the upper third, not centred on the screen.
- Pull to refresh replaces the refresh button.

**Requests, N ≥ 2 pending:** a compact queue of rows: device glyph, device and browser, IP with a trust chip
(known / new / denied), and a countdown ring. **No buttons in rows.** Tapping a row opens Verify. A new
request is inserted with a highlight, and nothing under the finger moves; the existing "no auto-switch"
rule stays.

**Requests, exactly 1 pending:** when the app opens (cold start, resume, or the Live Activity link after
Touch ID), go **straight to its Verify view**, with Back leading to the list. This is the "intent" path. If
a request arrives while the user is already looking at the list, it only appears as a highlighted row.

**Verify (the hero component, about 375×678):**

```
┌───────────────────────────────┬▌──────┐
│ ‹ 1 of 3                 ⓪4:32│▌ [‹]  │ Back (top of rail, HIG)
│ ◻ MacBook Pro · Chrome        │▌ Back │
│   85.12.x.x   ● New IP        │▌ [≡]3 │
│   into  d***@example.com      │▌ [#]  │
│                               │▌ [⚙]  │
│ COMPARE WITH THE OTHER SCREEN │▌      │
│ ┌──────────┐ ┌──────────┐     │▌      │
│ │1 lantern │ │2 tundra  │     │▌      │
│ ├──────────┤ ├──────────┤     │▌      │
│ │3 harbor  │ │4 quartz  │     │▌      │
│ ├──────────┤ └──────────┘     │▌      │
│ │5 cloud   │   22–26 pt mono  │▌      │
│ └──────────┘                  │▌      │
│ Not you? Deny it.             │▌      │
│ [  Deny  ]   [■ Approve ■]    │▌      │  dock: 56 tall, 16 above the inset
└───────────────────────────────┴▌──────┘
```

- **Vertical budget [I]:** header 52 + device block 92 + phrase (label 20 + three rows of 52 + gaps) about
  190 + hint 24 + dock 56 + paddings and inset about 80 ≈ 494 of 678. The spare ≈180 pt goes to a trust
  explanation for new or denied IPs ("This IP has never signed in to this account"). It does not go to
  bigger chrome.
- **Phrase:**
  - numbered tiles, opaque, mono, 22–26 pt, two columns;
  - the font is `clamp(20, (paneWidth − 48)/2/9/0.6, 30)` [I] for words up to 9 characters;
  - wraps per `textScaler` and stays two columns up to 1.5×, one column above that.
- **Dock:**
  - Deny on the leading side (secondary), Approve on the trailing side (primary, the only blue element),
    equal widths, 12 pt gap;
  - Approve sits **bottom-right, next to the rail and the Touch ID side button**;
  - focus order: device → phrase → Deny → Approve (Approve is never the first focus).
- **Guard made visible [I]:** for 500 ms after any layout, selection or request change, Approve shows an
  "arming" fill animation and does not accept taps. The guard becomes something the user can see, not an
  unexplained dead tap.
- **Screen captured or mirrored:** the Approve slot turns into an inline note ("Unavailable while the screen is
  shared"); Deny keeps working.
- **Request vanished:** the dock is replaced by "No longer pending · answered on another device or expired",
  with a single "Back to requests".

**Lock (outer):**

- A data-free skeleton under the veil, as today.
- The unlock block sits in the lower half of the content area (thumb). A **Touch ID cue points at the right
  edge**, at the side button's height (section 5.10).
- Nothing is centred under the strip.

**PIN (outer):**

- Tool switcher as a compact scrolling chip row (not two stacked tab layers).
- **The result card is pinned at the top** once there is a result (hidden by default; tap to reveal).
- Inputs come below, so the active field sits right above the keyboard. With the keyboard up (≈260 pt), the
  result and the active field both stay visible in ≈400 pt.

**Settings (outer):** a pushed grouped list, not a short sheet. Sections: Account, Security, Appearance, Live
Activity & widgets, Sync, About. Logout sits at the bottom with a confirmation.

**Setup (outer):** a stepper, Server → Account → Two-step. One step per screen. The primary button is pinned
above the keyboard; the brand mark is small at the top.

### 5.3 R2: Duo outer display, landscape (rare, compact height)

- A single column, at most 560 pt wide, centred in the content area. The rail stays in the vertical strip.
- Verify: the header, device block and phrase scroll; **the dock sticks to the bottom**. At 466 pt tall,
  the phrase uses a 3 + 2 layout at 22 pt mono to save rows.
- No two-pane layout. This is compact/compact (HIG), and `h < 560` keeps it compact.

### 5.4 R3: Duo inner, landscape (flat and book): list-detail split at the fold

```
┌───────────────────────────────┬┆┬──────────────────────────────┬▌──────┐
│ Requests · vault.ex.com       │┆│ MacBook Pro · Chrome     ⓪4:32│▌ 9:41 │
│ WAITING 3                     │┆│ 85.12.x.x  ● New IP           │▌──────│
│ ▸ MacBook · Chrome    ⓪4:32 ● │┆│ into d***@example.com         │▌ [≡]3 │
│   iPad · Safari       ⓪1:10   │┆│ COMPARE WITH THE OTHER SCREEN │▌ [#]  │
│   Linux · Firefox     ⓪0:48   │┆│ [1 lantern] [2 tundra]        │▌ [⚙]  │
│ ANSWERED TODAY                │┆│ [3 harbor ] [4 quartz]        │▌      │
│ ✓ Pixel · Chrome      10:02   │┆│ [5 cloud  ]                   │▌      │
│ ✗ Windows · Edge      09:40   │┆│ Not you? Deny it.             │▌      │
│                               │┆│ [  Deny  ]   [■ Approve ■]    │▌      │
└───────────────────────────────┴┆┴──────────────────────────────┴▌──────┘
   leading ≈455 (list)          ±20   trailing ≈371 = the outer Verify    84
```

- **Split exactly at the fold, 50/50, the same flat and partly folded.** There is no Notes-style width
  change, because 50/50 already equals the folded state. The gutter is 40 pt (±20).
- **The trailing pane *is* Verify.** No card, no extra margins; the background is a slightly lighter opaque
  surface than the list. The component is the same as R1 at nearly the same size.
- **List-pane controls** sit at the top of the leading pane: the section header with the server and account,
  and the selection. The rail stays on the right, as on the outer display (HIG continuity).
- **Selection:**
  - the selected row shows a quiet inset highlight, not blue;
  - picking another row swaps the trailing pane with a 120 ms cross-fade and re-arms the 500 ms guard;
  - "no auto-switch": when the selected request disappears, the trailing pane shows "No longer pending" and
    waits for the user.
- **Trailing pane when nothing is selected:**
  - N = 0: a "listening" status, placed in the trailing half and not centred on the screen;
  - N = 1: that request is selected (deterministic, nothing to confuse);
  - N ≥ 2: "Choose a request on the left", with the count. Never pick one of several automatically.
- **History rows** open a read-only detail in the trailing pane: an Approved/Denied stamp, the phrase as it
  was, device, IP, time, response time. No dock (dual-view / list-detail). [C MS, HIG Mail]
- **PIN, companion pane:**
  - leading pane: tool switcher and inputs;
  - trailing pane: the result, large mono digits, hidden by default, with Copy, Clear and hide-on-background;
  - the keyboard spans the bottom, so inputs scroll above it and the result stays in view on the right.
    [C MS companion pane: "tools on the right or bottom"]
- **Settings:**
  - two panes: section list on the leading side, section detail on the trailing side (iPad Settings pattern);
  - if a request arrives while Settings is open, the Requests badge on the rail updates and nothing jumps.
- **Setup:**
  - leading pane: brand, what the app does, a 3-step overview with the current step marked;
  - trailing pane: the current step's form; fields at most 400 pt wide, buttons not full screen width
    [C Play Tier 2].
- **Lock:** the brand on the leading half; the unlock block and Touch ID cue on the trailing half, next to
  the right-edge button.
- **Dialogs** (logout, PIN switch, 2FA picker) are anchored to the trailing half and never cross the fold
  [C HIG book pose, MS].

### 5.5 R4: Duo inner, portrait (flat): read on top, decide below

```
┌──────────────────────────────────────────┐
│ status                                   │
│ Requests  PIN  Settings          ⓪ 4:32  │  horizontal top bar (HIG)
│ MacBook Pro · Chrome   85.12.x ● New IP  │
│ into d***@example.com                    │  READ ZONE (top half)
│ COMPARE WITH THE OTHER SCREEN            │
│ [1 lantern] [2 tundra ] [3 harbor ]      │  3 + 2 tiles, 28–32 pt mono
│ [4 quartz ] [5 cloud  ]                  │
├┄┄┄┄┄┄┄┄┄┄┄┄┄┄ fold y≈475 ±20 ┄┄┄┄┄┄┄┄┄┄┄┄┄┤
│ Also waiting: iPad · Safari ⓪1:10   ›    │  DECIDE ZONE (bottom half)
│ Linux · Firefox ⓪0:48               ›    │
│ Answered today ›                         │
│                                          │
│ Not you? Deny it.                        │
│ [     Deny     ]   [■   Approve   ■]     │  dock at the bottom, ≥48 pt from the fold
└──────────────────────────────────────────┘
```

- **The same element order as R1** (header → device → phrase → … → dock), stretched with the fold in the
  middle. Nothing is resequenced.
- **The dock sits at the bottom edge:** it is the nearest edge to the hands in tabletop and the thumb zone in a
  two-hand portrait grip. It is at most 560 wide, centred in the bottom half, with buttons ≤ 260 each
  [C Play: no full-width buttons].
- **The queue sits between the fold and the dock.** Tapping it swaps the top half, re-arms the guard, and
  never scrolls the dock.
- **No pending:** the top half shows the status ("No sign-in requests · Listening"); the bottom half shows
  Answered today.
- **PIN:**
  - top half: result + the active inputs;
  - bottom half: the tool switcher and remaining fields while not typing, the **system keyboard while typing**,
    as in iOS laptop-pose behaviour [R MacRumors].
- **Settings:** a single column, at most 600 wide, centred horizontally, top-aligned. Scrolling content may
  cross the fold [C HIG]. Samsung says settings lists need no Flex layout [C].
- **Setup:** form fields in the top half; primary button and keyboard in the bottom half.
- **Lock:** brand and status on top; unlock button and Touch ID cue at the bottom. The cue points to the
  **top-left** edge, where the button is when the phone is held open vertically [R Gruber; U, verify].

### 5.6 R5: Tabletop / laptop pose ("Desk mode")

The use case: the user signs in on a laptop at a desk. The Duo stands half open next to it like a tiny
laptop. The upright half faces the user with the phrase; the flat half on the desk carries the buttons.

- **The layout is R4 unchanged.** Only displacement happens: when the fold division becomes active, the
  margins on both sides of the fold grow to clear the reserved region. No reflow, no new elements. This
  follows HIG "small adjustments" and Apple's talk: a table layout is optional and keeps the same controls.
- **Allowed extra in tabletop [I]:**
  - the phrase may grow one step (32 → 36 pt), because the viewer sits about an arm's length away;
  - the countdown moves next to the phrase in the upright half, as the "rest timer stays at the top" in Reps.
- **Dialogs in tabletop go to the top half** [C HIG talk: "alerts move up"]. Their buttons are still
  reachable on the upright half. The system biometric sheet places itself.
- **Optional [I, owner decision]:** while in tabletop with the app in the foreground and unlocked, keep the
  screen awake (Desk mode) so the phrase doesn't dim mid-comparison. This shows no extra data, but it trades
  battery and shoulder-surfing risk, so default off.
- Detection: iOS uses the native bridge's division region (horizontal, active) and `UIHinge.status`, not the
  angle [C dossier]. Android uses `FoldingFeature.state == HALF_OPENED && orientation == HORIZONTAL` [C].

### 5.7 R6: Plain iPhone 402×874 and Android compact phones

- Same IA as R1, but with a **bottom tab bar** instead of a rail.
- Verify is pushed and hides the tab bar. The dock sticks to the bottom above the home indicator.
- The extra height (about 790 vs 678) goes to bigger phrase tiles and the trust explanation, not to a large
  title.
- On narrow Android covers (≥320 dp), the phrase falls back to one column below 340 dp width.

### 5.8 R7: Android foldables, tablets and iPad (shared Flutter code)

- **Split decision, in order:**
  1. a hinge from `MediaQuery.displayFeatures`, or the Duo bridge on iOS, which is the **only source on iOS**
     [C dossier: displayFeatures is empty on iOS] → split exactly along the hinge;
  2. otherwise, if `min(w, h) ≥ 560`: wider than tall → side by side; taller than wide → stacked. This is
     the ArrangementView split-axis rule [C HIG].
- **Pane widths without a hinge:**
  - side by side: list pane fixed at 360, or 412 from 1200 wide, with the trailing pane flexible
    [R M3 panes]; Verify content at most 560, centred inside the trailing pane;
  - stacked: 50/50.
- Book posture (HALF_OPENED, vertical hinge) = R3. Tabletop (HALF_OPENED, horizontal) = R5.
- Android nav: M3 bar when compact, rail on the **leading** edge from medium up. The Duo "hardware edge"
  rule applies to iOS Duo only.
- Galaxy Flip Flex Window: no app UI (Labs only). At most a count-only widget [I].

### 5.9 Transitions and continuity

| From → To | Result | Motion |
|---|---|---|
| Outer Verify(X) → unfold → inner landscape | list \| Verify(X). The Verify pane keeps size and physical half; X stays selected; the timer keeps running | list slides in from the fold, 24 pt over 350–450 ms on `appSpring`; Verify stays still; Approve re-arms for 500 ms. Reduce Motion: 150 ms cross-fade |
| Outer list (no selection) → unfold | list \| (N = 1 ? Verify(only) : "Choose a request") | same |
| Inner list \| Verify(X) → fold → outer | Verify(X) with Back → list (Surface Duo unspan rule) | instant, because the display changes anyway |
| Inner portrait Read/Decide(X) ↔ tabletop | no change apart from fold-margin displacement | margins animate 200 ms |
| Inner landscape flat ↔ book | no change (already 50/50) | none |
| Inner landscape ↔ inner portrait (rotation) | list \| Verify(X) ↔ Read/Decide(X); selection, scroll and timer kept | system rotation; guard re-armed |
| Any fold with "Lock when folded" on | `sessionProvider.lock()`, veil, Touch ID on reopen (DUO-57) | instant veil |
| X answered elsewhere or expired during a transition | "No longer pending", no dock, no auto-advance | — |
| PIN tool, any fold or unfold | values and **keyboard focus kept** [C Samsung], unless "Wipe PIN when folded" (DUO-56) | result card keeps its identity (top in compact, trailing in split) |
| Settings / Setup, any fold or unfold | scroll position, field focus and drafts kept | — |

**Implementation rule [I]:** selection, scroll controllers, `FocusNode`s and form controllers sit above the
layout switch. The layout widget only rearranges keyed children (`GlobalKey` for the Verify subtree), so
Flutter re-parents them instead of rebuilding.

### 5.10 Touch ID cue (Duo has no Face ID)

**Reference:** Apple Pay's "Confirm with Side Button", an indicator drawn at the physical button's position
and animated as a press [R Benjamin Mayo]. Touch ID-in-button iPads show a "Pay with Touch ID" text [R].

**Behaviour:** after a tap on Approve, while the "Touch ID for every Approve" setting is on (default on),
Approve turns into "Touch ID…". A slim pulsing pointer appears **on the screen edge nearest the side
button**:

| Pose | Pointer |
|---|---|
| Closed (outer) | right edge, at the button's height [U, measure] |
| Inner landscape | right edge, upper part [I] |
| Inner portrait (cameras up) | top edge, left part [R Gruber] |
| Unknown pose | text only: "Use Touch ID on the side button" |

The system biometric sheet still appears. The cue only orients the user. Deny never needs Touch ID.

The same cue is used on the Lock screen.

### 5.11 Security invariants checked in every recipe

- Approve is never the default or first focus, never in a rail, list row, notification, Live Activity or
  widget. It is the trailing button of the dock only.
- A 500 ms guard after any layout, posture, selection or request change, shown visually as "arming".
- Approve is unavailable while the screen is captured or mirrored, with the reason shown inline. Deny works.
- A request that vanished shows "No longer pending" without buttons. No auto-advance to the next request.
- No secrets on the lock screen, Island, Live Activity or widgets (count and time only). External entry
  always needs fresh Touch ID.
- PIN values hidden by default and wiped on background, or optionally on fold.
- **Idea [I, owner decision; not from foldable guidance]:** a phrase-matching step in the spirit of number
  matching, for example "tap the 3rd word you see on the other screen" out of 3 choices before Approve. CIS
  rates number matching as the strongest anti-fatigue control. It costs one extra tap.

---

## 6. Anti-patterns to avoid

- A phone layout stretched across the inner display; a floating centred card in a half pane; anything
  centred on the whole inner screen.
- Controls, text or dialog buttons within ±20 pt of the fold; a dialog stretched across both halves.
- Pane widths that jump between flat and partly folded; new elements appearing only in a posture; silent
  mode switches with no transition (NN/g Outlook).
- Features that exist only when unfolded.
- Approve inside list rows, in the rail, or as an icon-only control. Several Approve targets on one screen.
- Stacked navigation (title + tabs + segmented). On the outer display chrome must stay under about 60 pt of
  the 678.
- Full-width buttons and fields on 600 pt+ panes.
- Auto-selecting one of several pending requests after unfold or arrival.
- Hinge angle driving layout (Apple: angle is for effects only).

## 7. To measure on the physical Duo (feeds DUO-04, DUO-10, DUO-65)

1. Side-button Y position relative to the outer and inner displays in each pose (for the 5.10 pointer).
   Does LocalAuthentication draw its own side-button hint on Duo?
2. Safe-area insets per pose: is the outer strip 91 in portrait and landscape? Is the inner landscape bar 84,
   and on which side after rotating 180°?
3. The width of the fold division region when partly folded, and whether the bridge reports it.
4. Whether a phone-idiom tab bar goes to the top in inner portrait (regular width), for consistency with
   system apps.
5. RTL (Arabic): does Mail put the list on the right and the detail on the left on the inner display? This
   decides whether Verify stays in the physically right half under RTL. My recommendation: follow the system.
6. The keyboard in laptop pose for Flutter text fields: lower half only, or split?
7. Lifecycle events on fold and unfold (inactive/hidden), and whether the veil flickers (DUO-10).
8. Island growth from Live Activities: rail overflow order (Requests > PIN > Settings).

---

## 8. Sources

Apple / iPhone Duo
- HIG, Designing for iPhone Duo: https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo
- Tech Talks: Design for iPhone Duo https://developer.apple.com/videos/play/tech-talks/111466/ ; Strike a pose https://developer.apple.com/videos/play/tech-talks/111463/ ; Raise the bar https://developer.apple.com/videos/play/tech-talks/111462/
- Talk summaries: https://www.duoapps.com/patterns/the-fold/ ; https://sarunw.com/posts/iphone-duo-tech-talks/ ; https://blakecrosley.com/blog/designing-for-iphone-duo ; https://tylerhammond.co.uk/writing/designing-apps-for-iphone-duo ; https://processtopixels.substack.com/p/six-layouts-one-app-what-does-iphone
- Field reports: https://daringfireball.net/2026/10/the_iphone_duo ; https://www.iphoneincanada.ca/2026/11/05/iphone-duo-review/ ; https://www.tapsmart.com/tips-and-tricks/iphone-duo-sideways-interface/ ; https://ghostek.com/blogs/articles/does-iphone-duo-have-face-id ; https://www.macrumors.com/2026/10/26/iphone-duo-is-apples-tiniest-laptop/ ; https://github.com/utmapp/UTM/pull/7911 ; https://www.macobserver.com/news/iphone-duo-older-apps-layout/
- App round-ups: https://www.theapplepost.com/2026/11/10/74111/these-apps-make-the-most-of-iphone-duos-folding-display/ ; https://www.engadget.com/2334619/iphone-duo-cool-apps-to-try/
- Side-button confirmation: https://bzamayo.com/confirm-with-side-button
- Apple Account sign-in approval: https://support.apple.com/en-us/102606

Android / Material / Google
- Common (canonical) layouts: https://developer.android.com/design/ui/mobile/guides/layout-and-content/common-layouts
- Postures and orientation (cover, tabletop, hinge): https://developer.android.com/design/ui/mobile/guides/layout-and-content/postures-and-orientation
- Learn about foldables (continuity, postures): https://developer.android.com/develop/ui/compose/layouts/adaptive/foldables/learn-about-foldables
- Adaptive app quality, Tier 2 and Foldables: https://developer.android.com/docs/quality-guidelines/adaptive-app-quality ; https://developer.android.com/docs/quality-guidelines/adaptive-app-quality/experiences/foldables
- M3 navigation rail: https://m3.material.io/components/navigation-rail/guidelines ; panes: https://m3.material.io/foundations/layout/scaffold/panes
- Pixel Fold app criteria: https://9to5google.com/2023/06/27/pixel-fold-foldable-apps/ ; https://blog.google/products-and-platforms/devices/pixel/google-pixel-fold/

Samsung
- One UI Flex Mode and cover continuity: https://developer.samsung.com/one-ui/foldable-and-largescreen/foldable-excl-flex.html
- Adapt your app for Flex Mode: https://developer.samsung.com/sdp/blog/en/2021/01/11/adapt-your-app-for-galaxy-flex-mode
- Fold8 display ratios: https://www.androidcentral.com/phones/samsung-galaxy/galaxy-z-fold-8-display-faq-everything-you-need-to-know-about-aspect-ratios
- Bank partners on Fold8 (MY): https://1side0.net/2026/08/eight-popular-apps-ready-to-unfold-with-the-samsung-galaxy-z-fold8/

Microsoft Surface Duo / usability
- Dual-screen introduction and patterns: https://learn.microsoft.com/en-us/dual-screen/introduction
- List-detail navigation on unspan: https://devblogs.microsoft.com/surface-duo/dual-screen-list-detail-navigation/
- NN/g, Multitasking on Surface Duo: https://www.nngroup.com/articles/surface-duo/

Sign-in approval patterns
- Microsoft number matching and context: https://identity-man.eu/2021/11/30/improving-the-microsoft-authenticator-app-notifications-with-number-matching-and-additional-context/
- Google prompt: https://phonearena.com/news/google-adds-extra-security-to-account-login-with-enhanced-2fa-prompt_id167200
