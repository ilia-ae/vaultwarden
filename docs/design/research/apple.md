# Apple design language for the VaultApprover redesign (iOS 26/27, iPhone Duo)

Research date 2026-12-18. Method: HIG pages were read in full through Apple's DocC JSON endpoint
(`https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<slug>.json`, converted with
`../tools/docc2txt.py`; raw text kept in `research/raw/*.txt`). Developer docs the same way
(`/tutorials/data/documentation/<path>.json`). Tech-talk transcripts via the video pages.
Labels: **[HIG]** / **[DOC]** / **[TT]** = Apple source quoted or paraphrased; **[K]** = from my own knowledge of Apple apps/UIKit,
not re-verified today; **[I]** = my inference for this app. HIG change-log date in brackets after each source.

---

## 0. Most important facts (read this if nothing else)

1. **Liquid Glass is only for controls and navigation; it never goes in the content layer.** [HIG Materials, 2025-09-09]
   "Liquid Glass forms a distinct functional layer for controls and navigation elements — like tab bars and sidebars — that floats above the content layer." "Don't use Liquid Glass in the content layer." Content uses standard materials or opaque system backgrounds. "Use Liquid Glass effects sparingly … Limit these effects to the most important functional elements."
2. **iPhone Duo: controls go on the side.** On the outer display, and on the inner display in landscape, the system puts the status bar, Dynamic Island, toolbar and tab bar in a **vertical strip on one edge**. Only the **inner display in portrait** keeps horizontal bars. [HIG Duo, 2026-09-09] [DOC Adjusting bar behavior]
3. **The strip's edge is not fixed.** Closed portrait: on the camera side. Closed landscape: it follows the camera, left or right. Inner landscape: right edge. In Split View multitasking each app puts its controls on its **outer** edge, so an app on the left gets a **left** strip. RTL does **not** move it. [DOC Adjusting bar behavior] [HIG Duo] [TT 111466]
4. **Layout follows size classes, not poses.** "A compact width layout for the outer display and a regular width layout for the inner display give you the fundamentals for every pose. Don't reinvent your app when it resizes." "Avoid fixed widths and display-specific dependencies." [HIG Duo]
5. **Continuity.** "Keep functionality and the state of elements the same between displays. Maintain your app's information hierarchy, but show an additional level of hierarchy on the larger inner display." Mail is the model: list *or* message when closed, list *and* message side by side when open. [HIG Duo]
6. **The fold.** "Keep interactive elements out of the curve region as much as possible. Scrollable content doesn't need to avoid this region." [TT 111466] The fold region is **active only when partially folded**; when the device is flat it is inactive and has zero width. [DOC] [TT 111463] Split views go from asymmetric (flat: narrower leading pane) to an even 50/50 split when folded. "Favor small adjustments over rearrangement." [HIG Duo, Notes image alts]
7. **Tabletop (folded portrait):** "interactive elements move to the bottom half of the display … while keeping the device stable"; "The top region works well for content that benefits from visibility at a distance." The same controls and hierarchy as in every other pose: "You don't want to tie functionality to a specific pose." [TT 111466, 111463]
8. **Typography:** SF Pro; Dynamic Type text styles. Default body 17 pt, minimum 11 pt. Avoid Ultralight, Thin and Light weights. Support at least 200 % text size. [HIG Typography, 2025-12-16] [HIG Accessibility]
9. **Contrast:** at least 4.5:1 for text up to 17 pt; 3:1 for 18 pt and up, or bold; aim for 7:1 with custom colors, "especially in small text". [HIG Accessibility] [HIG Dark Mode]
10. **One prominent (tinted) button per view, at most two.** Put the tint on the button background, not the label. Show the preferred choice with **style, not size**. [HIG Buttons, 2025-12-16] [HIG Color]

---

## 1. Design principles (reintroduced in the HIG 2026-06-08)

Purpose, Agency, Responsibility, Familiarity, Flexibility, Simplicity, Craft, Delight. Lines that matter for a security approver:
- "Keep focused. Prioritize your app's most important features … focus on making those features truly great."
- Responsibility: "Earn their trust by prioritizing safety and privacy, and being transparent about what your product does and why."
- Familiarity: "Keep visuals and interactions consistent." "use system patterns to display alerts and offer choices."
- Flexibility: "Keep content and controls in consistent, predictable positions, and use natural animations to ease transitions." This is the Duo continuity rule in general form.
- Simplicity: "Simplicity isn't minimalism … every element earning its place."
- Delight: "Don't mistake delight for decoration."

Source: https://developer.apple.com/design/human-interface-guidelines/design-principles

## 2. Layout and adaptivity [HIG Layout, 2026-09-09]

- Visual hierarchy follows reading order. Put the most important item near the top and the leading side. For RTL, prefer system components that adapt.
- Group with negative space, container shapes or separators. Use progressive disclosure.
- **"Differentiate controls from content."** Use Liquid Glass for controls. "Instead of applying a solid or semi-opaque background color beneath controls, use a scroll edge effect." Extend full-screen background content under sidebars, toolbars and tab bars.
- **"Determine layout based on size classes, not device type or orientation."** "Keep functionality the same as size classes change." On larger widths you may switch a tab bar to a sidebar, or bring items out of an overflow menu.
- Dynamic Type: "horizontally adjacent views may need to stack vertically"; rows grow; avoid truncation at AX sizes.
- Test in **Device Hub** (Xcode 27.1+) at the largest and smallest layouts, including resizable iPhone Mirroring.
- Safe areas and layout guides: respect system margins and `readableContentGuide`. [K] iPhone layout margins are 16 pt on compact widths and 20 pt on wider ones. Readable width is about 672 pt at default text size and grows with Dynamic Type.
- iOS 27 / Xcode 27: iPhone apps become **freely resizable** (iPhone Mirroring, Duo). The old-design opt-out (`UIDesignRequiresCompatibility`) goes away once you rebuild. [Apple newsroom WWDC26; SOTU 102]

## 3. iPhone Duo (HIG "Designing for iPhone Duo", new 2026-09-09; DOC "Preparing your app…", "Adjusting bar behavior…"; Tech Talks 111461–111466)

### 3.1 Anatomy and poses
- Outer display (466×678 pt panel; the app gets about 375 pt of width, the rest is the vertical strip [plan, simulator observation]): the outer camera sits in a corner, "always visible, vertically aligned with controls on the side". The inner camera is under the display and appears only while it is active. The hinge runs down the center.
- Poses: closed; open flat (landscape 951×669 or portrait 669×951); book (partially folded, landscape); tabletop/laptop (partially folded, portrait, seated); tent (standing on its edges).
- "Although iPhone Duo is a new form factor … you're still designing for iPhone, and Designing for iOS patterns and best practices still apply."

### 3.2 Where the vertical strip is ([DOC Adjusting bar behavior], table verbatim)
| Pose | Vertical controls |
|---|---|
| Closed, portrait | on the same side as the camera |
| Closed, landscape, camera on the left | **left** ("follow the camera") |
| Closed, landscape, camera on the right; tent | right |
| Book (partially open, landscape) | right edge of the display |
| Open flat, landscape | right edge of the display |
| Open or folded, **portrait** | **none: bars stay horizontal** |

From top to bottom the strip holds: Dynamic Island, status bar, navigation and toolbar items, then tab bar items (bottom-aligned). "Toolbar buttons at the top … move to the top of this vertical space, while toolbar buttons on the bottom move to the bottom." The Dynamic Island "expands vertically as Live Activities arrive." [TT 111466]

### 3.3 Rules for vertical controls [HIG Duo § Vertical controls] [TT 111462]
- **Order:** "Reserve the top of the vertical axis for primary navigation controls, like Back or Close, followed by prominent actions, like Done." The rest keep their original groupings. The system adds a vertical gap between items from the top bar and the bottom bar.
- **Every item needs a symbol and a title.** "If your item has a title and doesn't have an icon, the system doesn't present it vertically." Text-only items and custom views stay in a horizontal bar. "Keep text-based buttons to a minimum." A segmented control or a text button "should stay put in the nav bar." [TT 111466]
- Vertical bars "allow flexible item height and have a fixed width", which suits symbol-only items. A custom view must "either fit the bar's fixed width or have a vertically adapted layout". Don't add spacing of your own.
- **Overflow:** items overflow **from bottom to top**. Give frequent and badged items high `visibilityPriority`. Back and Close never overflow. Use the system overflow menu and reserve "…" for it. Keyboard accessory bars stay with the keyboard.
- **Compression:** in a navigation-focused view the toolbar compresses first (the default). A task-oriented view can compress the tab bar to a single button instead (`prefersToolbarItems` / `prefersBarItems`).
- **Asymmetry:** "most content needs an offset so it isn't hidden behind the controls." Use horizontal safe-area insets. A full-width layout is allowed for visual, non-scrolling UI such as Calculator (five columns of four on the outer display), "as long as nothing conflicts with the Dynamic Island or the status bar." A mixed approach also works: a full-width background or header, with scrollable, inset content where all interactive elements live.
- **"Locate controls near the content they affect."** In a split view only the **detail** column's bar goes vertical. Bars of the list or sidebar column stay horizontal at the top of that pane. In Mail, the list's controls sit above the leading pane and the message's controls sit on the trailing edge. [HIG Duo] [DOC]
- **"Keep controls consistent across device poses"**, so people don't relearn where actions live. A control that changes state must not jump between the vertical and horizontal axes (`axisBehavior .horizontalOnly` / `.verticalPreferred`).
- **"In general, don't override the default bar placement."** Turning vertical bars off is acceptable only for "a full-width, single-page layout or a sheet whose only control is a Close button". Decide once per view.
- With Reduce Transparency on, vertical bars get a background. By default they have no scroll-edge effect. [TT 111462]
- **Custom bars (our Flutter case):** "The system toolbar and tab bar already account for the areas that the device reserves … so prefer them to a custom bar. If your UIKit app does build its own bar, position it with a bar layout region rather than calculating its position from safe area insets or reserved regions": use `bar(onEdge:)` → `layoutGuide(for:)`, read the `verticalBarEdge` trait, and observe `systemTraitsAffectingVerticalBarEdge`. [DOC Adjusting bar behavior] → [I] The native bridge should export the frame of that layout guide, not a hand-computed rail.

### 3.4 Dynamic layouts, the fold, arrangements
- Reserved regions: the outer camera (always present), the inner camera (only while active), and the folding region (only when partially folded). Kinds: **division** (the fold) and **occlusion** (a camera). By default only active regions are returned; `.includeInactive` returns the fold even when the device is flat, so you can choose an even number of columns. [DOC] [TT 111463]
- System alerts, context menus, sheets, popovers and toolbar buttons "move to account for the fold". Split views "adapt their columns' width and margins to match the symmetry of the inner display". Notes flat: "The leading pane … is narrower than the trailing pane." Notes folded: "the same width". [HIG Duo image alts]
- Displacement patterns [TT 111463]: move elements only as far as needed ("Moving an element far away from its source weakens their visual relationship"). Scrolling lists, feeds and documents don't move. Book pose: "alerts move to the trailing side" (where they will be after closing). Tabletop: the top region is for content seen at a distance, the bottom region for interactive controls. With several valid regions, "prioritize keeping things contextual". A grid keeps its outer margins and widens the spacing around the hinge.
- Grids: "prefer an even number of columns so content divides cleanly."
- ArrangementView / UIArrangementViewController (iOS 27.1): a **split** places primary and secondary side by side when the area is wider than tall, and stacked when taller than wide. An **overlay** places them on top of each other and moves them to the two sides of the fold when partially folded. Keep navigation outside the arrangement. Don't put it inside a list or scroll view. "Use split for a main-detail relationship where neither … is ever obscured." [HIG] [TT 111463]
- Split View multitasking on the inner display is a 50/50 split built on the home gesture. Each app has its controls on its outer edge. PiP pinned at the top shrinks the app vertically; when partially folded, PiP fills half the screen. [TT 111466] [DOC]
- Hinge API: status (closed / partiallyOpen / fullyOpen) plus angle. "Hinge data … is ideal for driving interactions or effects. For layout, use the arrangement and region APIs." [TT 111464]
- Sheets: on the outer display a sheet's toolbar is vertical by default. On the inner display sheets are centered, with horizontal bars. A sheet placed on the trailing side gets a vertical bar; one placed on the leading side does not. When partially folded, "sheets slide over to avoid resting in the fold". [DOC] [TT 111462, 111466]
- Inner display: don't ship "just a stretched out iPhone app". Use split views, or a stacked layout that becomes two columns (Music). A tab bar → sidebar "works best for information-dense apps" (Health), not every app. [TT 111466]
- Build with Xcode 27.1+. Apps built with 26 or earlier don't extend under the status bar and camera. [DOC]

## 4. Typography [HIG Typography, 2025-12-16]

- System font: SF Pro, with SF Arabic for Arabic. [K] Chinese falls back to PingFang SC. SF Mono is the monospaced face. Use variable optical sizes; don't embed system fonts. Use as few typefaces as possible.
- **iOS Dynamic Type at the default "Large" size** (style, weight, size/leading pt): Large Title Regular 34/41 · Title 1 28/34 · Title 2 22/28 · Title 3 20/25 · Headline **Semibold** 17/22 · Body 17/22 · Callout 16/21 · Subhead 15/20 · Footnote 13/18 · Caption 1 12/16 · Caption 2 11/13. Emphasized weights: Bold for titles, Semibold for the rest. At xxxLarge body is 23; at AX5 body is 53 and Large Title 60.
- Minimum 11 pt. Prefer Regular, Medium, Semibold or Bold. "Avoid Ultralight, Thin, and Light font weights."
- Tracking (SF Pro): 11 pt +0.06 · 12 pt 0 · 13 −0.08 · 15 −0.23 · 17 −0.43 · 20 −0.45 · 22 −0.26 · 24 +0.07. (The system applies tracking automatically; a Flutter app has to set it per size.)
- "Prioritize important content when responding to text-size changes … people don't expect the tab titles to increase in size." "Keep primary elements toward the top of a view even when the font size is very large." At AX sizes, "consider using a stacked layout" and fewer columns.
- WWDC25 new design: typography is "now bolder and left-aligned to improve readability in key moments like alerts and onboarding." [TT WWDC25-356]
- iOS nav bars: a large title that collapses on scroll; view titles under 15 characters; "Don't title windows with your app name." [HIG Toolbars]

## 5. Color [HIG Color, 2025-12-16; Dark Mode; Accessibility]

- Use semantic dynamic colors by purpose: label, secondaryLabel, tertiaryLabel, quaternaryLabel, placeholderText, separator, opaqueSeparator, link. Backgrounds come in two sets, system and grouped, each primary/secondary/tertiary. Use grouped backgrounds for inset grouped lists. "Avoid redefining the semantic meanings."
- **Every custom color needs light, dark and an increased-contrast variant of each.** Even an app with only one appearance needs both light and dark colors so Liquid Glass can adapt.
- Dark Mode on iOS has **base** (dimmer) and **elevated** (brighter) backgrounds. Sheets and popovers use elevated automatically. "Prefer the system background colors."
- Key system colors, iOS 26+ (light / dark / IC-light / IC-dark), from the HIG Color spec table:
  - Blue `#0088FF / #0091FF / #1E6EF4 / #5CB8FF`
  - Green `#34C759 / #30D158 / #008932 / #4AD968`
  - Red `#FF383C / #FF4245 / #E9152D / #FF6165`
  - Orange `#FF8D28 / #FF9230 / #C55300 / #FFA056`
  - Yellow `#FFCC00 / #FFD600 / #A16A00 / #FEDF43`
  - Indigo `#6155F5 / #6D7CFF`
  - Gray `#8E8E93 / #8E8E93 / #6C6C70 / #AEAEB2`
  - Gray2 `#AEAEB2 / #636366`
  - Gray3 `#C7C7CC / #48484A`
  - Gray4 `#D1D1D6 / #3A3A3C`
  - Gray5 `#E5E5EA / #2C2C2E`
  - Gray6 `#F2F2F7 / #1C1C1E`
  - Note: the iOS 26 blue is **#0088FF**, not the old #007AFF.
- [K] Backgrounds (UIKit): systemBackground is #FFFFFF in light; in dark it is #000000 (base) or #1C1C1E (elevated). secondarySystemBackground is #F2F2F7 in light; #1C1C1E (base) or #2C2C2E (elevated) in dark. tertiarySystemBackground is #FFFFFF in light; #2C2C2E or #3A3A3C in dark. Grouped backgrounds: #F2F2F7/#FFFFFF/#F2F2F7 in light, #000000/#1C1C1E/#2C2C2E in dark. secondaryLabel is rgba(60,60,67,.6) in light and rgba(235,235,245,.6) in dark. Verify these in Xcode. The HIG warns that values "may fluctuate from release to release".
- Contrast measured on the values above (WCAG): white on #0088FF is **3.52:1**; white on #0091FF is 3.23; white on IC #1E6EF4 is 4.57; #0091FF on black is 6.49 and on #1C1C1E 5.26; #34C759 on white is **2.22** (fails as text); #008932 on white is 4.54; #8E8E93 on white is 3.26, on black 6.44. → A white label on a blue filled button passes only under the 3:1 rule for "18 pt / bold". Make the button label Semibold/Bold at 17 pt or larger, and switch to the IC blue under Increase Contrast. Green status text in light mode must use a darker green, or a symbol plus text.
- **Liquid Glass color:** "Apply color sparingly." "To emphasize primary actions, apply color to the background rather than to symbols or text." "Refrain from adding color to the background of multiple controls." Bars stay monochrome by default.
- "Avoid relying solely on color" for status: add a text label or a glyph shape.

## 6. Materials and Liquid Glass [HIG Materials, 2025-09-09; WWDC25-356; WWDC26]

- Two Liquid Glass variants. **Regular** blurs and adjusts luminosity and is used by most system components, including text-heavy ones (alerts, sidebars, popovers). **Clear** is highly translucent and only for controls over visually rich media; add a 35 % dark dimming layer if the content behind is bright.
- Standard materials (ultraThin, thin, regular, thick) are for structure **inside the content layer**. Put vibrant label, fill and separator colors on them. Don't use quaternary labels on thin or ultraThin.
- Slider and toggle thumbs take on glass only while they are being dragged, as a transient effect.
- **Shapes:** fixed, capsule, or **concentric** ("calculate their radius by subtracting padding from the parent's"). On a phone, "near screen edges: use a capsule with extra margin". Inner corners must not look "pinched or flared". Standard bar buttons are concentric with the bar.
- Bars: "Remove custom backgrounds and borders … hierarchy should be expressed through layout and grouping." Group by function, at most 3 groups. Never put a symbol and a text item in one group. Keep the primary action (Done) separate and tinted.
- **Scroll edge effect** (a soft blur, not a dark overlay) replaces hard dividers under floating bars. Use one per view; in a split view each pane may have its own. Use it only where floating UI exists. [HIG Scroll views, 2026-06-08]
- Modal content gets glass plus a dimming layer. When a sheet is dragged up, the glass "recedes, becoming more opaque and gently growing in size". Action sheets "spring from the action itself".
- iOS 27: glass diffuses content behind it more, with a darker edge and brighter specular highlights. A user slider runs from "ultra clear" to "fully tinted". Liquid Glass is mandatory once you build with Xcode 27. [newsroom WWDC26, SOTU]

## 7. Components

**Tab bars** [HIG, 2026-06-08]
- For navigation between top-level sections, never for actions. Always visible, except under a modal.
- Each tab has a symbol (prefer filled) plus a one-word label. Don't hide or disable a tab; explain an empty state instead.
- A badge (red oval) is only for critical information.
- On iOS the tab bar floats on glass at the bottom and can minimize on scroll. On iPad it sits at the top and can become a sidebar.
- On Duo it is bottom-aligned in the vertical strip.
- Avoid a "More" overflow tab.

**Sidebars / split views** [HIG]
- Sidebar on the leading side. No more than 2 levels.
- Split views only in a **regular** environment ("Prefer using a split view in a regular — not a compact — environment").
- "Persistently highlight the current selection in each pane that leads to the detail view."

**Toolbars / navigation bars** [HIG, 2025-12-16]
- Standard Back and Close symbols, with no "Back"/"Close" text.
- **One** `.prominent` action, on the trailing side.
- Prefer borderless SF Symbols. Use text only where no symbol works (Edit).
- Large title on iOS. Title under 15 characters.
- Groups: leading (navigation, title), center, trailing (important actions and the primary action).

**Sheets** [HIG, 2026-03-24]
- For a scoped task. Cancel/Close on the leading side, Done on the trailing side. Never show Back, Cancel and Done together. Done always needs an alternative way out.
- Detents: medium and large. Show a grabber on a resizable sheet. Support swipe-to-dismiss, with a confirmation if there are unsaved changes.
- **One sheet at a time.** Use a full-screen modal for complex or multi-step flows.
- iPad: form or page sheet.

**Lists** [HIG]
- Rows for text. Inset grouped style for settings-type content.
- A disclosure chevron for drill-in. An info button only for row details.
- A navigation list keeps the selected row highlighted. An options list briefly highlights the row, then shows a checkmark.
- A middle ellipsis keeps both the start and the end of a long string.

**Buttons** [HIG, 2025-12-16]
- Hit area 44×44 pt or larger (absolute minimum 28).
- Spacing: about 12 pt around bezeled controls, about 24 pt around borderless ones. [HIG Accessibility]
- 1–2 prominent buttons per view at most. Use **style, not size**: options of equal size form "a coherent set of choices".
- Roles: primary, cancel, destructive. A destructive action never gets the primary role.
- "Always include a press state."
- On iOS an activity indicator can appear inside the button with an alternative label ("Approving…").

**Alerts** [HIG]
- Title, optional message, up to 3 buttons. One- or two-word verb button titles. No "OK" except in purely informational alerts. Always say "Cancel" for cancel.
- Default button trailing in a row, top in a stack. Cancel leading or bottom.
- **"If you want to encourage people to read an alert and not just automatically press Return to dismiss it, avoid making any button the default button."**
- No alert at launch. No alert that is only informative: show the state inline (Mail's "server unavailable" indicator).

**Action sheets** [HIG]
- For choices tied to an action the user started.
- Destructive choices on top, in red. Cancel at the bottom. No scrolling.

**Segmented controls** [HIG]
- For "closely related subviews". Short noun labels, either all text or all images. A small number of segments.
- On Duo they stay in the horizontal bar.

**Toggles** [HIG]
- "Use the switch toggle style only in a list row." Outside lists, use a button that behaves like a toggle.
- Change the default switch color only if needed.

**Text fields / data entry** [HIG]
- Secure fields for private data. Set the right keyboard type. "Never prepopulate a password field."
- Show a Clear button. Validate dynamically. Allow paste.

**Progress** [HIG]
- Use determinate progress when the duration is known, and keep it moving.
- Show it in a consistent place. Don't switch between the circular and bar styles.

**Live Activities** [HIG, 2026-10-13]
- "Avoid displaying sensitive information … display an innocuous summary."
- 14 pt Lock Screen margins.
- **Limited width:** compact and minimal views must fit a **28 pt circle** (Dynamic Island in landscape, Duo strip [I]). Use a short abbreviation or graphic, or a leading view only.
- End the activity immediately when the task ends.

**Controls** (Control Center / Lock Screen / Action button) [HIG]
- A symbol, a title, and optionally a value.
- "Hide sensitive information when the device is locked." "Require authentication for actions that affect security."

**Notifications** [HIG]
- No sensitive content. At most 4 actions. Prefer nondestructive actions.
- No custom badge look-alikes.
- Use generic text when previews are hidden.

## 8. Privacy and security UI

- **Name the method:** "title it using a phrase like 'Sign In with Face ID' instead of a generic phrase." "Don't reference Face ID on a device that doesn't offer it" (check `LABiometryType`). → On Duo the copy is "Approve with Touch ID". [HIG Managing accounts]
- "Avoid offering an app-specific setting for opting in to biometric authentication." Avoid the word "passcode" for app authentication. [HIG Managing accounts]
- Use biometrics to protect apps that stay logged in. Store secrets in the Keychain. Don't invent auth schemes. [HIG Privacy]
- Permission requests come in context. A pre-alert screen has one button that opens the system alert, never "Allow" look-alikes. [HIG Privacy]
- **Apple's own "approve a sign-in" flow (closest reference)** [support.apple.com/102660, /102606]:
  - Trusted devices get "Apple Account Sign-In Requested": a small **map of the approximate location**, derived from IP. The text says location "is based on the new device's IP address and might reflect the network". Buttons: **Allow** / **Don't Allow**.
  - Allow → a second step shows a 6-digit **verification code** that the user types on the new device.
  - The decision comes first, with context (where, which device); the secret comes only after Allow; the flow is one modal and short.
  - Apple's copy tells users to choose Don't Allow if they didn't start the sign-in, even when the location looks familiar.
- **Apple Pay payment sheet** (an authorization pattern) [HIG Apple Pay]:
  - A half-height sheet summarizes exactly what is being authorized (merchant, amount, card).
  - "Only present and request essential information."
  - Authorization sits at the bottom of the sheet ("Pay with Touch ID" / "Confirm with Side Button").
  - The sheet itself shows progress and the result. "Defer to the payment sheet for progress information"; don't add extra spinners.
- **Passwords app** [K; support.apple.com/120758, iphd18e98624]:
  - Opens locked. The content is replaced by a lock placeholder until Face ID / Touch ID passes.
  - iPhone home: a 2-column grid of category tiles (All, Passkeys, Codes, Wi-Fi, Security, Deleted) with counts, then a Shared Groups list. Search at the top.
  - Detail: an inset grouped list. The password is masked until tapped.
  - Codes: each row shows the code in large digits plus a small **circular countdown**. Tap to copy.
  - iPad / Mac: sidebar of categories, then the list, then the detail.

## 9. Accessibility [HIG Accessibility, 2025-06-09]

- Text scaling up to **200 %** or more. Contrast table as in §0.9. If the default design can't meet it, provide a higher-contrast scheme under Increase Contrast. Check both appearances.
- Controls 44×44 pt (minimum 28). Spacing of 12 / 24 pt.
- Offer an on-screen alternative to every gesture (for example a button for swipe actions).
- **Reduce Motion:** tighten springs; replace x/y/z transitions with fades; **"Avoid animating into and out of blurs"**. → The current de-blur unlock reveal needs a plain cross-fade under Reduce Motion.
- "Minimize use of time-boxed interface elements … Prefer dismissing views with an explicit action." → The 5-minute server window cannot be removed. The UI must never auto-dismiss mid-read: show "expired / no longer pending" in place.
- VoiceOver labels. Voice Control names that match the visible text. Don't convey status by color alone.

## 10. Right-to-left [HIG Right to left]

- Mirror layout and controls that show order or progress. Never reverse the digits inside a number. Keep the direction of anything that points to a real direction or screen area.
- Don't mirror logos, photos, or icons of real-world objects. Mirror icons that show text direction or forward/back motion.
- Align each paragraph by its own language. Keep one alignment within a list.
- **Duo vertical strip stays on the hardware edge in RTL; "the content adapts around it."** [TT 111462]
- [I] Fingerprint words, IPs, PINs and the hex/URL server field should be LTR isolates inside Arabic UI. A circular countdown is a clock metaphor: don't mirror its sweep. A linear progress bar does mirror.

## 11. Motion and haptics [HIG Motion 2025-09-09, Playing haptics, Feedback]

- Motion only with a purpose. Keep it brief and precise. Avoid motion on frequent interactions. People must be able to interrupt it; never make them wait for an animation.
- Motion must be optional and never the only signal: pair it with haptics.
- Haptics: use the system patterns for their documented meaning. **Notification** haptics (success / warning / error) for outcomes such as Approved or Denied; **impact** for physical metaphors; **selection** while a value changes. Don't overuse them.
- "When it makes sense, confirm that a significant action or task has completed." "Show people when a command can't be carried out and help them understand why." [HIG Feedback]

## 12. Settings, appearance, launch

- "Minimize the number of settings." "Respect people's systemwide settings and avoid including redundant versions of them": accessibility, authentication methods, and (by implication) per-app language, which iOS already offers in Settings › App › Language. [HIG Settings]
- **Dark Mode:** "Avoid offering an app-specific appearance setting." It is rare to justify dark-only, for example immersive media apps. [HIG Dark Mode] → It conflicts with the owner's choices (see §14).
- Launch screen nearly identical to the first screen, with no text and no branding splash. Restore the previous state. [HIG Launching]
- Onboarding should be fast and optional. Postpone nonessential setup. Ask for permissions in context. [HIG Onboarding]
- Show placeholder or cached data and a non-intrusive status label instead of startup alerts. [HIG Alerts, Loading]

## 13. Apple apps as structural references (described in words)

- **Mail**
  - iPhone and Duo outer display: one level at a time, either the list or the message. The list has a large title, a search field, rows with sender, subject, time and an unread dot, and swipe actions.
  - Duo inner and iPad: list in the leading pane, message in the trailing pane. List controls sit at the **top of the list pane**; message actions sit in the **vertical strip on the trailing edge**.
  - The selected row stays highlighted.
  - Compose is the highest-priority bar item; it overflows last. [HIG Duo; TT]
- **Notes:** split view with a narrower list when flat; it becomes an even 50/50 when folded. The panes resize; nothing jumps. [HIG Duo]
- **Calculator (Duo outer):** a full-width non-scrolling layout with bars turned off. The keypad is rotated to 5 columns × 4 rows to suit the short, wide display. [HIG Duo]
- **Music / Health:** Music uses a vertically stacked layout that becomes two columns on the inner display. Health turns the tab bar into a sidebar, because it is information-dense. [TT 111466]
- **Settings** [K]
  - iPhone: large title, search, an account card at the top, inset grouped sections. Each row has a colored rounded-square symbol tile, a label, an optional value and a chevron.
  - iPad: sidebar list plus detail.
  - Destructive items (Sign Out) are red text in their own group at the bottom.
- **Passwords:** see §8. Locked placeholder, category tiles, list, then detail; masked values; countdown ring for codes.
- **Wallet / Apple Pay** [K + HIG Apple Pay]
  - A card stack is the hero content.
  - Authorization is a bottom half-sheet showing only the essentials, with the biometric confirmation at the bottom. Success is a checkmark animation plus a haptic, then auto-close. A failure stays on screen with an explanation.
- **Find My** [K]
  - A full-bleed map is the content. A floating bottom sheet with detents holds the list of People, Devices and Items, with tabs (glass tab bar).
  - Selecting an item recenters the map and pushes the detail into the same sheet.
  - On iPad the sheet becomes a floating leading panel.
- **Apple Account 2FA prompt:** see §8. Context first (map, device), a binary choice with no default, then the secret.

## 14. Implications for VaultApprover [I], and conflicts with owner decisions

**Implications**
- The fingerprint phrase, the device and the IP are **content**: opaque surfaces with system backgrounds. Glass goes only on the bar or strip, sheets and floating controls.
- Two-level hierarchy: Requests list → Request detail (Verify).
  - Compact (iPhone, Duo outer): one level at a time.
  - Regular (Duo inner landscape, iPad): list and detail side by side. Asymmetric when flat (list roughly 40 %); 50/50 with a gutter around the fold when partially folded.
  - Duo inner portrait: list on top and the decision on the bottom, or the request on top with the actions in the bottom half (tabletop rule).
- The top-level sections (Requests, History, PIN tools, Settings) become **tab-bar items with symbol plus label**. On Duo they sit at the bottom of the vertical strip; on iPhone in the floating bottom tab bar. The text-only "Vault / PIN" tabs would not survive vertical presentation.
- Pending/History filtering, if it stays a segmented control, belongs at the top of the list pane, never in the strip.
- Approve and Deny are **content decisions attached to the request**, not toolbar items. Keep them inside the detail pane, in the bottom area of the pane in portrait/tabletop, never in the fold band.
  - Same size, side by side: Deny on the leading side, Approve on the trailing side (mirrored in RTL).
  - Approve may carry the tint, but it is **never the default button**; with a 500 ms guard and a required compare step this matches the HIG advice to have no default button when you want people to read.
  - Approve label "Approve with Touch ID" (biometry-aware).
- Lock screen: a data-free placeholder (as in Passwords) plus one "Unlock with Touch ID" button. The blur reveal becomes a fade under Reduce Motion.
- Countdown: a determinate ring or bar in a fixed place, with a text time. On expiry the request shows "No longer pending" in place, without buttons.
- Live Activity and Dynamic Island: a count only. In limited width (28 pt circle) a numeral or glyph.
- Settings: inset grouped list. Switches only in rows. Log out as a red row in its own group with a confirmation action sheet.
- Setup: a full-screen modal flow (multi-step), Back on the leading side, one prominent Continue. Secure fields, never prefilled. Name the biometric method.
- Every custom bar or rail must use the system bar layout guide (`bar(onEdge:)`) and `verticalBarEdge` from the native bridge; it can be left or right.

**Conflicts with standing owner decisions (owner to confirm; the HIG is advice, not App Review law)**
1. **In-app appearance setting with dark as the default** vs HIG Dark Mode "Avoid offering an app-specific appearance setting". The owner explicitly wants dark by default plus light and dark. Option: keep the setting with "System" offered first; or keep dark as the default as a documented deviation.
2. **"Touch ID on every Approve" toggle** vs "avoid offering an app-specific setting for opting in to biometric authentication". It is arguably a step-up confirmation per action, not a login opt-in. Keep it, but frame it as "Confirm approvals with Touch ID".
3. **In-app language picker** vs "Respect people's systemwide settings". iOS has per-app language in Settings. Keep it if the owner wants it, low in Settings.
4. **Custom Flutter bars** vs "prefer system bars / don't override default placement". Unavoidable in Flutter; mitigate by matching the system order, edge, widths and labels exactly (§3.3).

## Sources

HIG (read in full via JSON, 2026-12-18):
- designing-for-iphone-duo (2026-09-09)
- layout (2026-09-09)
- design-principles (2026-06-08)
- typography (2025-12-16)
- color (2025-12-16)
- dark-mode
- materials (2025-09-09)
- tab-bars (2026-06-08)
- sidebars (2026-06-08)
- split-views
- toolbars (2025-12-16)
- sheets (2026-03-24)
- lists-and-tables
- buttons (2025-12-16)
- alerts
- action-sheets
- segmented-controls
- scroll-views (2026-06-08)
- toggles
- text-fields
- entering-data
- progress-indicators
- live-activities (2026-10-13)
- controls
- notifications
- privacy
- managing-accounts
- apple-pay
- accessibility (2025-06-09)
- right-to-left
- motion
- playing-haptics
- feedback
- settings
- launching
- loading
- onboarding
- modality

All under https://developer.apple.com/design/human-interface-guidelines/<slug>

Developer documentation:
- https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo
- https://developer.apple.com/documentation/technologyoverviews/adjusting-bar-behavior-on-iphone-duo
- https://developer.apple.com/documentation/swiftui/arrangementview
- https://developer.apple.com/documentation/uikit/uiarrangementviewcontroller
- https://developer.apple.com/documentation/uikit/uiview/reservedregion
- https://developer.apple.com/documentation/swiftui/reservedregion
- https://developer.apple.com/documentation/uikit/uiverticalbarcompressionbehavior

Tech talks and videos:
- Design for iPhone Duo https://developer.apple.com/videos/play/tech-talks/111466
- Raise the bar with iPhone Duo https://developer.apple.com/videos/play/tech-talks/111462
- Strike a pose with adaptive layouts https://developer.apple.com/videos/play/tech-talks/111463
- Leverage multiple displays and scenes https://developer.apple.com/videos/play/tech-talks/111464
- Get to know the new design system (WWDC25) https://developer.apple.com/videos/play/wwdc2025/356/
- WWDC26 Platforms State of the Union https://developer.apple.com/videos/play/wwdc2026/102/

Apple support and newsroom:
- Two-factor authentication https://support.apple.com/102660
- Get a verification code https://support.apple.com/en-us/102606
- Passwords app https://support.apple.com/en-us/120758
- Use passwords on iPhone https://support.apple.com/guide/iphone/iphd18e98624/ios
- Design kits 27 https://developer.apple.com/news/?id=e2lxw9l1
- Liquid Glass intro https://www.apple.com/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design/

Earlier dossier: `~/.claude/plans/iphone-duo.md` §1–4 (device numbers, Flutter state, earlier schemes A–E; superseded where they conflict with §3 above, notably "divider always on the fold").
