# VaultApprover redesign 2: design brief

Date: 2026-12-18. Branch under review: `feature/iphone-duo` @ 39e0589 (build 1.2.0 (42), three styles).
Inputs: `research/auth-apps.md`, `research/apple.md`, `research/foldables.md`, `research/audit.md` (+ renders in
`audit_png/`, `sheets/`, `sheets2/`), plans `~/.claude/plans/iphone-duo.md` and `iphone-duo-styles.md`, project memory.
Source tags used below: [A] audit, [AA] auth-apps, [AP] apple, [F] foldables, [O] owner decision on record,
[N] new in this brief (needs owner sign-off where marked **OWNER**).

**Why the owner saw empty mockups.** The design canvas (slug `0e82b872-…`) holds one hand-made 1440×1024 board
(`Artboard-hfs4.dc.html`, 950 bytes) and nothing else. No screen was ever written to it. Section 9 of this brief is the
complete artboard list, with demo data and acceptance checks, so the next step produces full screens rather than frames.

---

## 1. Core user jobs, ranked

| # | Job (in the user's words) | Where it happens | Success looks like |
|---|---|---|---|
| J1 | "A sign-in request arrived. Is it mine? Decide safely." | Verify | Legit path: open → compare 5 words → Approve → Touch ID in **≈5–8 s**, one decision surface, no hunting. The phrase is the first thing the eye lands on after the question. |
| J2 | "Something I didn't start, or several requests at once. Stop it and protect the account." | Verify, Requests, Deny follow-up | Risky context is impossible to miss (new IP, IP denied before, 2+ requests at once). Deny is always one tap; "Deny all" exists; after Deny the app offers "Secure your account" once. |
| J3 | "Am I covered? Is anything waiting?" (glance) | Requests home, Live Activity, Island, widget | Calm status line with account, server and last check ("Listening · checked 12 s ago"); the pending count is visible everywhere without revealing secrets. |
| J4 | "What did I approve or deny, and from where?" | History (inside Requests) | A security log grouped by day, every row opens a read-only detail; "This wasn't me" on any entry. |
| J5 | "Derive a PIN offline (PIN Shift, PIN 24, YubiKey, legacy)." | PIN | Rare, expert, privacy-first: values hidden until revealed one at a time, wiped on leave; the result stays visible above the keyboard. |
| J6 | "Set up once; recover if the session ends." | Setup, Lock, error states | One step per screen, one Continue; the 2FA and mTLS paths are explicit; errors are inline and say what to do. |
| J7 | "Tune security and preferences." | Settings | A standard grouped list; every value visible on its row; Log out is a red row with confirmation. |

J1 and J2 are the product. Every layout decision is judged first by how it serves J1/J2 on the **Duo outer display**
(≈375×678, about 85 % of Duo use [F]), then on the iPhone, then on the inner display.

---

## 2. Design principles

1. **One decision surface.** Approve exists in exactly one place: the dock at the bottom of the Verify view. Never in
   list rows, the strip/rail, tab bars, notifications, the Live Activity, widgets or controls. One request on screen
   at a time, and Approve is never the default or first focus. [A P0, AA, F]
2. **The phrase is the hero.** Five numbered, monospaced, equal-weight word tiles, the largest type on the Verify
   screen (no title or button may be bigger). The tile font is never smaller than the question's 22 pt.
   The copy says "Compare **all 5** words". No word is highlighted, faded, or sized differently from the rest. [AA §2.2]
3. **Fixed reading order everywhere.** Question → account → phrase → context (device, IP + trust) → time left →
   decision. Fold, unfold, rotation and RTL change the *arrangement* (size, adjacency, which half), never the *sequence*. [AA, F P6]
4. **Friction grows with risk, never on the calm path.** A known IP is compare-and-approve. A new IP, an IP denied
   before, or 2+ pending requests escalate in visible steps: neutral → caution (orange) → danger (red). They add the
   "type word N" step (proposed, §3.4). Deny never asks for anything. [AA §2.3, §4.1]
5. **Quiet content, minimal chrome.** At most one navigation layer above content, with ≤ 60 pt of chrome on the Duo outer display.
   Glass only on controls (tab bar, strip items, sheets, floating buttons). Content sits on opaque system
   backgrounds. **Blue appears only on Approve and on selection or active navigation.** Status always pairs an icon with a word. [AP §0, A P2]
6. **Outer first; the inner display adds one level of hierarchy.** Every task is complete at 375×678. The inner
   display puts list and detail side by side (or read-on-top/decide-below) and never adds features. Nothing is
   centred on the whole inner screen. Nothing tappable sits within ±20 pt of the fold. [AP §3, F P1/P4]
7. **Calm when nothing happens, honest when something does.** The empty state is a status, not an illustration. Location is never
   presented as fact (no map). Trust comes from local history ("Seen before · 6 approvals"). Time limits show in one
   fixed place as text and never close a view by themselves. [AA §4.6, AP §9]

---

## 3. Information architecture (new)

### 3.1 Navigation model

```
Root (3 destinations, symbol + one-word label)
├── Requests  (badge = pending count)          ← home; replaces "Vault" + Pending/History segmented + big title
│     ├── status header: account · server · "Listening · checked 12 s ago"
│     ├── [banner] 2+ at once / repeated denials          (conditional)
│     ├── WAITING · n   rows (device, IP + trust, time left) — no buttons in rows
│     ├── ANSWERED  Today / Yesterday / Earlier — last 5 rows, then "All history ›"
│     ├── → Verify (detail; pushed on compact, right pane on inner)
│     │       └── Deny → follow-up sheet → Secure-your-account card
│     └── → History (full log, filters) → History detail (read-only) → "This wasn't me"
├── PIN  (no badge)
│     ├── tool list: PIN Shift · PIN 24 · YubiKey · Legacy mask (if enabled)
│     └── → tool page (title is a menu to switch tools)
└── Settings  (grouped list; sub-pages for pickers, Account, Sync, About)

Outside the root: Setup (full-screen flow), Lock (full-screen placeholder), alerts/sheets (one at a time)
```

**Why three tabs and not "Requests + sheets"**:
- The Duo strip needs symbol+title tab items at its bottom (HIG order). They fill the thumb zone the audit found empty.
- A Requests badge stays visible while the user is in PIN or Settings ([AA] #11: pending count always visible).
- PIN tools are multi-step, keyboard-heavy flows with their own dialogs. They cannot live in a sheet, because the HIG
  allows one sheet at a time and puts complex flows full screen.
- Settings on the inner display needs a two-pane layout, which a centred sheet cannot give.

PIN is demoted in three ways, not hidden:
- it sits second, with no badge;
- its page is a calm tool list, not a segmented sub-navigation;
- it is never on screen at the same time as Verify.

**Removed:**
- the large title "Login requests";
- the text tabs "Vault | PIN" ("Vault" is the wrong word in the Bitwarden world);
- the segmented control "Pending | History";
- the server line that repeated the count;
- the Refresh icon (pull-to-refresh, plus a "Check now" text button in the status line as the on-screen alternative);
- the Style picker;
- the demo "+" FAB (moved to a row in the Requests "…" menu, demo only).

**Kept as code ids** (Maestro contracts, [A §4]):
- `tab_vault` → the Requests tab;
- `tab_pin` → the PIN tab;
- `tab_history` → the "All history" row and the History screen;
- `btn_open_settings` → the Settings tab;
- `btn_approve`, `btn_deny`, `request_row_N`, `settings_panel`, `pin_tool_*` and `setting_*` move to the equivalent new controls.

### 3.2 Old → new map

| Old | New |
|---|---|
| Big title + Vault/PIN text tabs + Pending/History segment + server line (≈272 pt on phone) | Status header (content, ≈76 pt) + tab bar/strip |
| Request card with its own Approve/Deny | Row (no buttons) → Verify |
| Verify pane only on inner display | Verify everywhere (one component, same order) |
| History segment, flat 4-line cards, dead-end | "Answered" section in Requests + History screen + detail |
| Settings: 92 % sheet on phone / floating panel on inner, chip walls | Settings tab: grouped list, values on rows, pickers as sub-pages; two panes on inner |
| PIN segmented (Shift/24/YubiKey/Legacy) + numbered cards with long help | Tool list → tool page with pinned result, steps as grouped sections, help in disclosures |
| SnackBars for results and errors | In-place states in Verify / inline errors under the control |
| Material AlertDialogs | iOS-style alerts and action sheets (Cupertino), one at a time |
| Lock: "Locked" + grey pill | Lock placeholder: app mark, "Vault Approver is locked", "Unlock with Touch ID" in thumb zone, side-button cue |
| Setup: one long page with chips | Full-screen steps: Server → (Certificate) → Account → Two-step → Touch ID |

### 3.3 Key flows

- **F1 Request arrives, app in foreground on Requests.**
  - A new row slides in with a 1 s highlight.
  - Nothing under the finger moves: the row is inserted above with the scroll offset kept, or it appears as "1 new" if the list is scrolled.
  - The app never navigates on its own.
- **F2 App opened with exactly 1 pending.** This covers cold start, resume, and the Live Activity/widget/control deep link.
  The app opens straight to Verify(that request), and Back leads to Requests. With 2+ pending it opens Requests with
  the concurrency banner.
- **F3 Approve.**
  1. Tap Approve. It works only after the 500 ms guard and while the screen is not captured.
  2. With "Confirm approvals with Touch ID" on: the label becomes "Touch ID…" and a side-button cue appears. Then the system prompt.
  3. "Approving…" (spinner inside the button).
  4. Success state in place, with a success haptic.
  5. Compact: return to Requests after 1.5 s; the user can leave earlier with Back. Inner display: the result stays in the right pane until the user picks something.
  6. Failure: an inline message under the dock with Retry. No SnackBar.
- **F4 Deny.**
  1. One tap, no biometrics, warning haptic.
  2. A medium-detent sheet asks "Did someone else try to sign in?":
     - "Yes, it wasn't me" → the **Secure your account** card: Change master password · Review devices · Deauthorize
       sessions, each opening the server's web vault; then Done;
     - "No, it was me" → closes.
  3. Swiping the sheet down = "No".
  4. After 3 denies in 10 min, Requests shows a persistent "Someone may be trying to get in" card. [AA §4.3] **OWNER** (new behaviour)
- **F5 Several at once.**
  - The banner "2 requests at once — only one can be yours" shows on Requests and in each Verify header ("1 of 2").
  - The type-word step is required (§3.4).
  - "Deny all" sits in the banner and asks for confirmation in an action sheet. **OWNER** (new behaviour)
- **F6 Vanished or expired while open.**
  - The dock is replaced in place: "No longer pending · answered on another device, withdrawn or expired".
  - A single "Back to requests" button; nothing auto-advances.
- **F7 History.**
  - Requests → "All history" → filtered list → detail.
  - "This wasn't me" in the detail → the same Secure card.
  - Clear history is in the "…" menu of History and needs a destructive confirmation.
- **F8 PIN.**
  - PIN tab → tool list → tool.
  - The result card is pinned at the top, hidden ("•••• ••••") until "Reveal".
  - The tool is wiped on: leaving the tab, going to the background, 120 s idle, and fold (setting).
  - Switching tool with inputs asks to confirm the wipe.
- **F9 Setup.** Welcome → Server → [Self-hosted: URL + optional client certificate] → Account → [Two-step: method → code]
  → Touch ID → Requests. Back on the leading side and one tinted Continue on every step.
- **F10 Lock.**
  - App start, timeout, or fold (setting) → Lock placeholder.
  - "Unlock with Touch ID" → the content is revealed: a de-blur, or a 150 ms fade under Reduce Motion.

### 3.4 The Verify view (the hero component, one implementation for every size)

Order, top to bottom (leading to trailing in a pane):

1. **Header row:**
   - leading: "1 of 3" (only when 2+ pending);
   - trailing: the countdown, a 20 pt ring plus mono digits "4:32". It turns orange under 1:00. At 0 it shows "Expired" and the dock is replaced.
   - The countdown sits in this one fixed place on every size.
2. **Question:** "Is this you signing in?" Title 2 (22/28), bold.
3. **Account line:** `alex@example.com · vault.example.com`. Subhead 15, secondary.
4. **Concurrency banner** (conditional, orange, glyph + one line).
5. **Phrase block:**
   - label "Compare all 5 words with the other screen" (Footnote 13, semibold, secondary);
   - five tiles numbered 1–5, mono semibold, opaque surface-2;
   - the font auto-fits to the widest word ≤ 9 characters: tile width ≥ 9 × 0.6 × size + 48;
   - grid: 2 columns on compact (22 pt at 375 wide, 24 pt at ≥ 400); 3+2 in inner portrait and tabletop (28–32 pt);
     1 column at Dynamic Type ≥ AX1;
   - the phrase is LTR in every locale (it mirrors the other screen).
6. **Context group** (an inset grouped section, 2 rows):
   - Device: glyph + "Chrome · macOS". The glyph is neutral; browsers get no brand colours.
   - IP: mono "203.0.113.42" + trust chip.
   - Trust chip:
     - neutral "Seen before · 6 approvals" (checkmark-shield glyph, secondary colour; green is reserved for outcomes);
     - caution "New IP · never seen" (triangle glyph, orange);
     - danger "Denied here before" (octagon-x glyph, red).
   - Caution and danger add a one-line explanation under the group: "This IP has never signed in to this account."
7. **Type-word step** (proposed, risk only, **OWNER**):
   - a field "Type word 3 from the other screen" (N is random);
   - tile 3 on *this* screen is masked "3 · ?" so the word must be read from the other device;
   - Approve stays disabled until the word matches (case-insensitive);
   - no decoy picker [AA §2.2]. This needs no server change.
8. **Dock** (pinned to the bottom of the view or pane):
   - hint "Approve only if you started this sign-in" (Footnote, centred);
   - then **[Deny] [Approve]**: equal size, 50 pt tall, 12 pt gap. Deny is on the leading side (secondary style, neutral fill), Approve on the trailing side (the only tinted button). Mirrored in RTL.
   - Approve label:
     - compact: a fingerprint glyph + "Approve" (VoiceOver: "Approve with Touch ID");
     - dock width ≥ 480: "Approve with Touch ID".
   - Arming: for 500 ms after any layout, selection, list, fold or rotation change, Approve shows a fill that sweeps from the leading edge and ignores taps.
   - Captured or mirrored: the Approve slot becomes an inline note, "Approve is off while the screen is shared or recorded". Deny stays live.

Focus order: question → account → phrase (each word read as "word 1, lantern") → device → IP + trust → time left
→ Deny → Approve. The initial VoiceOver focus is the question.

States to draw:
- known;
- new IP (with type-word);
- denied-before;
- concurrent "1 of 2";
- arming;
- Touch ID in progress;
- approving;
- approved;
- deny follow-up;
- captured;
- under 1:00;
- expired;
- no longer pending;
- approve failed / biometric failed / locked out;
- Dynamic Type AX (stacked dock: Deny on top, Approve below).

---

## 4. Screen and state inventory (everything to design)

Priority: **P0** = first sign-off set; **P1** = complete before coding; **P2** = complete before release.

### 4.1 App shell
| ID | Screen / state | Notes | Pri |
|---|---|---|---|
| SH-1 | Launch / loading | Looks like the first screen's skeleton (no centred spinner, nothing centred on the fold) | P2 |
| SH-2 | Storage error | "Can't read secure storage", Retry (tinted), Log out (destructive, confirm) | P2 |
| SH-3 | Session ended / signed out by server | Inline banner on Setup Welcome, not a SnackBar | P1 |
| SH-4 | Demo mode | "DEMO" pill in the Requests status header; "Add demo request" in the "…" menu; hidden in store-screenshot builds | P1 |
| SH-5 | Offline / server unreachable | Status line turns "Offline · last checked 2 min ago" + "Try again"; data kept, stale rows labelled | P1 |

### 4.2 Lock
| ID | State | Pri |
|---|---|---|
| LK-1 | Locked: data-free placeholder, app mark, "Vault Approver is locked", "Unlock with Touch ID" (thumb zone) + side-button cue; optional count "2 requests waiting" (same data as the Live Activity) **OWNER** | P0 |
| LK-2 | Touch ID didn't match → "Try again" | P1 |
| LK-3 | Touch ID unavailable / locked out → explanation + where to fix | P1 |
| LK-4 | Unlock key missing → explanation + Log out | P1 |
| LK-5 | Reveal motion (de-blur; fade under Reduce Motion) | spec |

### 4.3 Setup (full-screen flow)
| ID | Screen / state | Pri |
|---|---|---|
| SU-1 | Welcome: mark, one sentence, Continue; globe menu for language; version footer (5 taps → demo) | P1 |
| SU-2 | Server: radio rows bitwarden.com (US) / bitwarden.eu / Self-hosted (+ URL field) | P1 |
| SU-3 | Self-hosted + client certificate: none / issued by · valid until / expires soon / expired; Import .p12/.pfx | P1 |
| SU-4 | Certificate password sheet | P1 |
| SU-5 | Plain-http alert ("Connection isn't encrypted" — Cancel / Use anyway, no default) | P2 |
| SU-6 | Account: email, master password (secure, eye), "Sign in" + signing-in state | P1 |
| SU-7 | Sign-in errors inline (wrong password, unreachable, certificate rejected) | P2 |
| SU-8 | Two-step method list: Authenticator app / Email / YubiKey OTP / Recovery code; passkey not supported → footnote, not a disabled row | P1 |
| SU-9 | Code entry (6 boxes or OTP field), "Remember this device" switch row, Verify; variants: email, YubiKey OTP (one long field), recovery code, new-device OTP | P1 |
| SU-10 | Touch ID required: setup refuses without biometrics → explanation + Open Settings | P2 |

### 4.4 Requests (home)
| ID | State | Pri |
|---|---|---|
| RQ-1 | All clear: status header + "No sign-in requests" block (upper third) + Answered today | P0 |
| RQ-2 | One waiting (in-list view, e.g. after Back) | P1 |
| RQ-3 | Several waiting + concurrency banner + Deny all | P0 |
| RQ-4 | Deny all confirmation (action sheet) | P1 |
| RQ-5 | Repeated-denial card ("Someone may be trying to get in" → Secure your account) | P1 |
| RQ-6 | Offline (SH-5) and first-load skeleton | P1 |
| RQ-7 | New row arrival highlight (motion spec) | spec |

### 4.5 Verify
All states of §3.4. **P0:** known, new-IP + type-word, concurrent "1 of 2", deny follow-up, captured, no longer pending.
**P1:** arming, Touch ID cue, approving, approved, expired, under 1:00, denied-before, approve failed, AX text.

### 4.6 Deny follow-up and account safety
| ID | Screen | Pri |
|---|---|---|
| DF-1 | Sheet "Did someone else try to sign in?" | P0 |
| DF-2 | Secure your account card (3 web-vault links + Done) | P1 |

### 4.7 History
| ID | Screen / state | Pri |
|---|---|---|
| HI-1 | History list: filters All · Approved · Denied (· Expired if logged **OWNER/code**), groups Today / Yesterday / Earlier | P1 |
| HI-2 | History detail (read-only): outcome + time + "answered in 3 s", phrase as it was (small tiles), device, IP + trust + counts, account; "This wasn't me" | P0 (inner) / P1 |
| HI-3 | Empty and filtered-empty | P2 |
| HI-4 | Clear history (action sheet, destructive) | P2 |

### 4.8 PIN
| ID | Screen / state | Pri |
|---|---|---|
| PN-0 | Tool list (4 rows with one-line descriptions; "Works offline. Values stay hidden and are wiped when you leave.") | P1 |
| PN-1 | PIN Shift: empty; filled with result hidden; result revealed + "Round-trip OK"; options (direction, length 4/6/8/custom); saved vectors list; Save vector sheet; delete confirm; disclosures (breakdown, on paper, threat model) | P0 (revealed) / P1 |
| PN-2 | PIN 24: short warning banner (≤ 2 lines + "Why"); seed (masked), passphrase; nickname + import from backup (list sheet, replace confirm); mode (charset, length, special characters sheet); output hidden / revealed; copy → "Clears in 60 s"; show full derived password; Wipe everything confirm | P1 |
| PN-3 | YubiKey: device-context header (serials); source Ledger seed / master key / random; serials; applets; values hidden/revealed; CSV copy confirm; replace/erase random confirms; Notes & limits disclosure | P1 |
| PN-4 | Legacy mask (behind "Show legacy tools") | P2 |
| PN-5 | Privacy cover (inactive / captured) | P1 |
| PN-6 | Screenshot detected → warning + Wipe | P2 |
| PN-7 | Idle-wiped / wiped-on-background notice | P2 |
| PN-8 | Switch tool with inputs → confirm wipe | P2 |
| PN-9 | Clipboard: "Copied · clears in 60 s" / cleared | P2 |
| PN-10 | Test-build "screenshots allowed" marker: one small line in PN-0 only | P2 |

### 4.9 Settings
| ID | Screen | Pri |
|---|---|---|
| ST-1 | Root grouped list (sections below) | P0 |
| ST-2 | Account & server detail (type, URL, logged in as, client certificate status / expiry) | P1 |
| ST-3 | Auto-lock picker (Immediately · 15 s · 1 min · 5 min · 15 min · Never; checkmark list) | P1 |
| ST-4 | Check-for-requests interval picker (5 s · 15 s · 30 s · 1 min) | P2 |
| ST-5 | Theme picker (Dark — default · Light · System) | P1 |
| ST-6 | Language picker (System · English · Русский · العربية · 中文) | P2 |
| ST-7 | Settings sync: signed out (Continue with Apple / Google), signed in (account, last sync, Sign out, Delete cloud data), result alerts | P1 |
| ST-8 | Turning off "Confirm approvals with Touch ID" → warning + Touch ID | P2 |
| ST-9 | Log out confirmation (action sheet, destructive) | P1 |
| ST-10 | About (version, privacy, licences) | P2 |

**Root sections, in order:**
1. **Account card**: initial avatar, email, server host, certificate status (›).
2. **Security**:
   - Confirm approvals with Touch ID (switch);
   - Auto-lock (value ›);
   - Lock when phone is closed (switch, Duo only);
   - Wipe PIN tools when phone is closed (switch, Duo only).
3. **Requests**:
   - Check for requests (value ›);
   - Live Activity (switch; footer "Shows only the count and time left").
4. **Appearance**: Theme (value ›), Language (value ›).
5. **Sync**: Settings sync (value ›).
6. **PIN tools**: Show legacy tools (switch).
7. **About**: Version (value), About ›.
8. **Log out**: red centred row, in its own group.

Switches appear only inside rows. No chips, no On/Off pills.

### 4.10 Outside the app (iOS)
| ID | Surface | Content | Pri |
|---|---|---|---|
| EX-1 | Live Activity, Lock Screen/StandBy | Glyph, "2 sign-in requests", "Check in the app · 4:32", ring; opaque; no blue, no phrase, no device, no IP; "Expired" then ends | P1 |
| EX-2 | Dynamic Island compact / minimal / expanded; Duo narrow strip (28 pt circle: numeral + ring) | Count + time only; expanded has "Open" | P1 |
| EX-3 | Widgets: accessoryCircular (glyph), systemSmall (glyph, "Sign-in requests", "Open") | No count (no shared storage) | P2 |
| EX-4 | Control Center control "Sign-in requests" | Opens `vaultapprover://pending` behind Touch ID | P2 |

### 4.11 Global components to spec once
Alert, action sheet, medium sheet, inline error, banner (caution/danger/info), trust chip, outcome chip, countdown,
row (request / history / settings value / switch / navigation), phrase tiles (large / small read-only), dock, tab
bar, Duo strip column, pane header, text field (plain / secure / code), segmented control (only inside panes),
side-button cue, empty/status block, skeleton.

---

## 5. Layout rules per form factor

### 5.1 Geometry (pt; mockups use the same numbers in CSS px)

| Form factor | Window | App content | Nav container | Fold |
|---|---|---|---|---|
| iPhone | 402×874 | top inset 54, bottom 34 | floating glass tab bar, bottom (≈62 tall + 34 inset) | — |
| Duo outer portrait | 466×678 | 375×678, no top inset, bottom 21 | strip x 375–466 (system: camera, time, battery at top); app items in a 44-wide column | — |
| Duo outer landscape | 678×466 | ≈587×466 | strip follows the camera (left or right) | — |
| Duo inner landscape | 951×669 | 867×669 | strip x 867–951 | x 475 (clear band 455–495) |
| Duo inner portrait / tabletop | 669×951 | top inset 40 | horizontal bar at top (40–92) | y 475 (clear band 455–495) |
| Android compact / medium+ | — | — | M3 bottom bar / leading rail | from `displayFeatures` |

### 5.2 iPhone (402×874)
- **Requests:**
  - status header at the top (no large title): avatar initial + email (Headline), server (Subhead, secondary), then
    "● Listening · checked 12 s ago" + "Check now";
  - "…" menu trailing (demo only);
  - sections below; the tab bar floats at the bottom.
- **Verify is pushed and hides the tab bar.**
  - Nav row: Back ("‹ Requests") leading, countdown trailing.
  - The dock is pinned above the home indicator.
  - Extra height goes to 24 pt tiles and the trust explanation, never to chrome.
  - Vertical budget: ≈682 of 874 used, so the type-word field and the concurrency banner fit without scrolling.
- PIN, Settings and History are standard pushed pages with an inline title (17 semibold). No large titles anywhere,
  except the Setup step titles (Title 1, 28).

### 5.3 Duo outer display (375×678 + 91 strip): the primary design target
- **No horizontal bar at all.** Content starts at y≈12.
- **Strip:**
  - System part at the top: camera, time, battery.
  - App part, top-aligned: Back (only on pushed pages), then page actions with symbol + title (e.g. History "…"). Order:
    Back/Close first.
  - App part, bottom-aligned: the tab items Requests (badge) · PIN · Settings, each 44×56 with a symbol and an 11 pt label.
  - Overflow empties from the bottom up when the Island grows; Requests overflows last.
  - Position the column from the bridge's `bar(onEdge:)` frame, never by hand.
- **Requests:**
  - header ≈64 (account + status);
  - "All clear" anchored in the upper third;
  - rows 64–72 tall;
  - one line of chrome or less.
- **Verify:**
  - pushed; the strip shows Back at the top and hides the tab items (task view);
  - Approve is bottom-right, next to the strip and the side button;
  - budget: 573 of 678 for the worst case (new IP + explanation), 625 with the concurrency banner. Over that (Dynamic Type) the body scrolls and the dock stays pinned;
  - with the keyboard up (type-word), the phrase, field and dock stay visible in ≈418 pt.
- **PIN:**
  - the result card is pinned at the top;
  - steps follow as grouped sections;
  - the active field sits right above the keyboard.
- **Settings:**
  - pushed grouped list;
  - pickers are pushed sub-pages, not sheets.
- **Setup:**
  - one step per screen;
  - Continue pinned above the keyboard;
  - small mark.
- **Lock:**
  - mark and text in the upper half;
  - "Unlock with Touch ID" in the lower half;
  - a cue on the right edge at the side button's height ([U], to be measured).
- **Outer landscape** (rare): a single column ≤ 560 wide, centred in the content area. Verify uses a 3+2 phrase at 22 pt and a pinned dock.

### 5.4 Duo inner landscape (951×669): list | Verify
- **Split exactly at the fold, in flat and book poses alike:**
  - leading pane 0–455 (list);
  - 40 pt clear band;
  - trailing pane 495–867 (≈372 wide, the same box as the outer display, which sits behind this half);
  - strip 867–951.
- *Deliberate deviation:* Apple's Notes narrows the leading pane when the phone is flat. We keep the fold split because:
  - Verify then has one tested size;
  - nothing moves between poses;
  - the leading pane is already the wider one.
- **Leading pane:**
  - its own horizontal header (pane title "Requests", account line, "…");
  - waiting rows, then answered rows;
  - the selected row gets a quiet highlight: a `surface2` fill with its title in `tint`. No blue outline, no edge stripe.
- **Trailing pane:**
  - *is* Verify: no card, no extra margins;
  - background surface (#1C1C1E dark) against the black list pane;
  - the tab items stay in the strip, because the root list is on screen.
- **Nothing selected:**
  - 0 pending: a "Listening" status in the trailing pane, top third;
  - 1 pending: it is selected (deterministic);
  - 2+ pending: "Choose a request on the left · 2 waiting"; never auto-picked.
- **History rows** open the read-only detail in the trailing pane.
- **PIN** (companion pane):
  - leading pane: the tool switcher (a title menu in the pane header) + inputs;
  - trailing pane: the result (large mono, hidden by default) + options + disclosures;
  - the keyboard spans the bottom, and the result stays visible.
- **Settings:** sections on the leading side, the selected section's detail on the trailing side.
- **Setup:**
  - leading pane: mark, one sentence, and a step list (done/current/next);
  - trailing pane: the form, fields ≤ 340 wide; no full-width buttons.
- **Lock:** mark on the leading side; unlock + cue on the trailing side.
- **Alerts, sheets and dialogs** are anchored to the trailing half, never across the fold.
- **RTL:** pane *contents* mirror. The pane *order* stays list-left/Verify-right, because the strip, the side button and the outer display are on the right.
  Check against Mail in Arabic on the device (**OWNER**/[U]).

### 5.5 Duo inner portrait (669×951): read on top, decide below
- **Top bar** (40–92): pane title leading + the three tab items as a horizontal group (symbol + label) trailing. No
  bottom tab bar, so the bottom half stays free for decisions and the keyboard.
- **Read zone** (92–455):
  - countdown in the header;
  - question, account, phrase (3+2 tiles, 28 pt);
  - device + IP/trust as one line each.
- **Decide zone** (495–951):
  - "Also waiting" rows directly under the fold;
  - trust explanation / type-word field;
  - dock at the bottom edge: ≤ 560 wide, centred, buttons ≤ 260 each, ≥ 48 pt from the fold.
  - Choosing another waiting row swaps the read zone and re-arms the guard. The dock never scrolls.
- 0 pending: status on top, Answered today below.
- 2+ pending with none selected: banner + "Choose a request" on top, rows below.
- **PIN:**
  - top half: result + active input;
  - bottom half: other fields, or the keyboard while typing.
- **Settings:** one column ≤ 600 wide, top-aligned. Scrolling content may cross the fold.
- **Setup:** fields on top; Continue + keyboard below.
- **Lock:** mark/status on top; unlock at the bottom; cue at the top-left edge ([U]).

### 5.6 Tabletop / laptop pose ("Desk mode")
- **Same layout as inner portrait.** Only the margins around the active fold region grow.
- The phrase may step up to the largest size that fits (≤ 32 pt), since the viewer sits at arm's length.
- Alerts go to the top half. The system biometric sheet places itself.
- Optional keep-awake while Verify is open in tabletop: default off (**OWNER**).

### 5.7 Continuity (fold / unfold / rotate)
| From → To | Result | Motion |
|---|---|---|
| Outer Verify(X) → unfold | list \| Verify(X); X stays selected; timer continues | the list slides in from the fold, 24 pt, 350–450 ms spring; Verify stays still; guard re-arms; Reduce Motion: 150 ms fade |
| Outer list → unfold | list \| (N = 1 ? Verify : status / "Choose") | same |
| Inner list \| Verify(X) → fold | Verify(X) on outer, Back → list | instant |
| Inner landscape ↔ portrait | list \| Verify(X) ↔ Read/Decide(X); selection, scroll, timer kept | system rotation; guard |
| Inner portrait ↔ tabletop | margins only | 200 ms |
| Any fold with "Lock when closed" | instant veil, Touch ID on reopen | — |
| PIN / Setup / Settings, any change | values, drafts, scroll and **keyboard focus** kept (unless "Wipe PIN when closed") | — |
| X vanishes mid-transition | "No longer pending", no dock, no auto-advance | — |

State lives above layout: selection, scroll controllers, `FocusNode`s and form controllers sit outside the layout
switch, and the Verify subtree keeps a `GlobalKey`.

### 5.8 Android, iPad, other sizes
- **Splitting:**
  - split along a reported hinge;
  - otherwise split when the short side ≥ 560 (side by side if wider than tall, stacked if taller);
  - without a hinge the list pane is 360 (412 from 1200 wide) and Verify content ≤ 560.
- **Navigation:** M3 bottom bar when compact; rail on the leading edge from medium width.
- **Look:** the same visual language (not Material styling). Back gesture, FLAG_SECURE on PIN.

### 5.9 Localisation and RTL
- **Text length:** EN, RU, AR, ZH. Russian strings are about 30 % longer, so dock buttons hold "Отклонить" / "Одобрить" at 17 pt in 165 pt.
  Chinese gets 1.4× line height on body text.
- **LTR isolates:** the phrase, IPs, PIN digits, URLs, emails and serials stay LTR inside Arabic.
- **Countdown:** the ring sweep is not mirrored; linear progress (setup steps) is.
- **Duo strip:** stays on the hardware edge in RTL. The dock mirrors (Deny is on the right in Arabic).

---

## 6. Visual language

### 6.1 One signature design, not three styles (recommendation)
**Replace Night Glass / Console / Daylight with one design in Dark (default) and Light, plus Increase Contrast variants.**

Why:
1. **The owner rejected the result as a whole.** Three styles split the effort three ways, so no screen got finished craft.
2. **The styles varied a security-critical component.** Daylight rendered the phrase as a sentence and Console as a
   01–05 column. The research says the phrase must be one consistent, chunked, equal-weight form. A choice of forms is a risk, not a feature.
3. **Testing cost.** 3 styles × 2 themes × 4+ sizes is 24+ golden sets. One design is 2 × 4, plus IC, which is affordable and keeps quality high.
4. **The HIG.** It already advises against an app-specific appearance setting. Keeping Theme (owner wish) is one documented exception; a second style layer has no justification.
5. **Screenshots.** Store screenshots, Duo screenshots and the brand need one recognisable look.

Keep the token architecture (`lib/theme/`, the lint test). It makes the switch cheap:
- delete the Style setting, `DEMO_STYLE` and the Firestore `style` field (old values are ignored on read);
- keep Theme with Dark · Light · System, default **Dark** [O].

### 6.2 Colour (contrast measured with the WCAG 2 formula by `tools/contrast.py`)
| Token | Dark | Light | Use |
|---|---|---|---|
| `bg` | #000000 | #F2F2F7 | screen / list pane |
| `surface` | #1C1C1E | #FFFFFF | grouped sections, Verify pane on inner, sheets' content |
| `surface2` | #2C2C2E | #F2F2F7 (on white) | phrase tiles, fields, selected row |
| `separator` | #38383A | #D1D1D6 | hairlines (0.5 pt) |
| `label` | #FFFFFF (≥13.9:1) | #000000 (≥16.7:1) | primary text, phrase words |
| `label2` | #98989F (≥4.86:1 on all dark surfaces) | #636366 (≥4.77:1 on all light surfaces) | secondary text; never lighter |
| `tint` | #3D9DFF (≥4.95:1) | #0066CC (≥4.99:1 on white/#F2F2F7) | selection, active tab, links |
| `approveFill` | #0A68F0, white label 4.94:1 | same | **Approve only** (and the one tinted button on Setup/Lock steps) |
| `success` | #30D158 | #007A2E | outcome "Approved", PIN "Round-trip OK" |
| `caution` | #FF9F0A | #B25000 | new IP, concurrency, < 1:00 |
| `danger` | #FF6961 | #D70015 | denied-before, destructive rows, Denied outcome |

- **Chips and banners:** a 14 % (dark) / 10 % (light) tint of the status colour behind status-coloured text + glyph.
  Verify each chip ≥ 4.5:1.
- **Increase Contrast:** label2 #AEAEB2 / #3A3A3C; tint #5CB8FF / #0040DD; borders on tiles and fields.
- **Nothing else is coloured:** no browser brand tints, no second green, orange or blue, no gradients, no blob scene, no
  noise texture. Pure black base in dark (OLED, Apple-native).
- **Mockups:** colours go inline as listed. Inter stands in for SF Pro, JetBrains Mono is the mono face (the app bundles it).

### 6.3 Type (SF Pro / SF Arabic / PingFang SC; mono JetBrains Mono)
| Style | Size/leading, weight | Used for |
|---|---|---|
| Title 1 | 28/34 bold | Setup step titles only |
| Title 2 | 22/28 bold | Verify question, empty-state title |
| Title 3 | 20/25 semibold | pane titles on inner, sheet titles |
| Headline | 17/22 semibold | row titles, account email, buttons |
| Body | 17/22 regular | body text, field values |
| Subhead | 15/20 regular | account line, row second lines |
| Footnote | 13/18 regular/semibold | labels, hints, explanations |
| Caption 2 | 11/13 medium | strip/tab labels only |
| Mono phrase | 22–32 semibold | phrase tiles (auto-fit) |
| Mono data | 15–17 medium | IP, serials, URLs |
| Mono PIN | 34 semibold, tabular | PIN result digits |
| Mono digits (timer) | 15 semibold, tabular | countdown |

- 8 fixed text sizes plus the auto-fitting phrase (down from 17), no Light or Thin weights, and body text at 17, not 14.
- Section headers: Footnote semibold uppercase in `label2` with 0.4 tracking, the iOS grouped-list style. One header
  style across the app; never "Label:" with a colon.

### 6.4 Shape, spacing, elevation
- **Grid:** 4 pt. Margins: 16 compact, 20 on panes ≥ 400, 24 on inner portrait.
  Gaps: 8 within a group, 16 between groups, 24–32 between sections.
- **Radii:**
  - tiles and fields 12;
  - grouped sections and banners 16;
  - pane corners 0 (panes are edges, not cards);
  - sheets 28 (system);
  - buttons are capsules, 50 tall (dock, Continue) or 36 (secondary inline).
- **Rows:** ≥ 44 tall (52 with two lines; request rows 64–72). Hit targets ≥ 44×44 with 12 pt spacing.
- **Elevation:** none on content (no card shadows). Depth comes from bg → surface → surface2 only. Sheets and the tab bar get
  system glass.

### 6.5 Glass and materials
- **Glass (Liquid Glass via `liquid_glass_widgets`, or a regular material fallback):**
  - floating tab bar (phone);
  - strip item capsules (Duo);
  - sheets;
  - the floating "…" button.
- **Never glass:** request rows, Verify, phrase, PIN results, Settings rows, banners.
- A scroll-edge effect (soft blur) under the floating tab bar. No hard dividers under bars.
- Reduce Transparency: glass becomes opaque `surface`.

### 6.6 Components (rules the mockups must follow)
- **Buttons:**
  - at most one tinted button per view;
  - Deny / Cancel are neutral filled (`surface2`, label colour);
  - destructive actions are red text rows or red text buttons, never red fills;
  - every button has a pressed state (0.97 scale, darken 8 %).
- **Request row:**
  - device glyph tile 36 (neutral);
  - title "Chrome · macOS";
  - second line: mono IP + trust chip;
  - trailing: countdown ring + "4:32", chevron.
- **History row:**
  - outcome glyph + word (Approved green / Denied red / Expired secondary);
  - device;
  - trailing: time;
  - second line: IP + trust.
- **Trust chip:** glyph + short words, ≤ 1 line. The three levels differ in glyph shape and lightness, not only hue.
- **Banner:** a 16-radius block with glyph, one line of text and an optional action on the trailing side. No left-border stripes.
- **Fields:**
  - filled `surface2`, 12 radius, 48 tall;
  - secure fields have an eye toggle and are never prefilled;
  - code fields use 6 boxes.
- **Pickers:** checkmark lists on a pushed page. A segmented control only for 2–3 short options inside a pane (e.g.
  PIN Shift direction Encode/Decode, History filter).
- **Alerts:** Cupertino, verb titles, no OK/Yes/No, no default when reading matters.
  Action sheets for destructive confirmations: the destructive choice on top in red, Cancel at the bottom.
- **Side-button cue:**
  - a 6×64 capsule on the screen edge at the side button's height, pulsing, plus "Touch ID" text next to it;
  - unknown pose: text only ("Use Touch ID on the side button").

### 6.7 Icons
- **In the app:** SF Symbols, regular weight, outline for inline glyphs and filled for selected tabs.
- **Set:**
  - tabs: `checkmark.shield` (Requests), `key.horizontal` (PIN), `gearshape` (Settings);
  - devices: `laptopcomputer` / `desktopcomputer` / `iphone` / `globe`;
  - trust: `checkmark.shield` / `exclamationmark.triangle` / `xmark.octagon`;
  - Touch ID: `touchid`.
- **In mockups:** inline stroke SVGs that imitate these shapes. No emoji.
- **App mark:** a simple shield with a checkmark in the approve blue on black, used small (28–56) on Lock/Setup/empty.
  The final icon is a separate task.

### 6.8 Motion and haptics
- **Motion:** one spring (`appSpring`, ζ 0.8). Push/pop 350 ms. List insertions 250 ms with a 1 s highlight. Pane swap 120 ms cross-fade.
  Arming sweep 500 ms. Unfold slide 350–450 ms.
- **Reduce Motion:** fades only, no blur animation (lock reveal becomes a 150 ms fade).
- **Haptics:** success (approved), warning (denied), error (failed), selection (tab change, picker). None on arrival.

### 6.9 Voice and core copy (EN / RU; AR and ZH via translators)
| Key | EN | RU |
|---|---|---|
| tab | Requests · PIN · Settings | Запросы · PIN · Настройки |
| status | Listening · checked 12 s ago | На связи · проверено 12 с назад |
| empty | No sign-in requests — start "Log in with device" on the other device; it appears here. | Запросов на вход нет — начните «Вход с устройства» на другом устройстве, запрос появится здесь. |
| question | Is this you signing in? | Это вы входите? |
| phrase label | Compare all 5 words with the other screen | Сверьте все 5 слов с другим экраном |
| trust | Seen before · 6 approvals / New IP · never seen / Denied here before | Знакомый IP · одобрен 6 раз / Новый IP · не встречался / С этого IP уже отклоняли |
| concurrency | 2 requests at once — only one can be yours | 2 запроса одновременно — ваш только один |
| dock hint | Approve only if you started this sign-in | Одобряйте, только если вход начали вы |
| buttons | Deny · Approve (VO: Approve with Touch ID) | Отклонить · Одобрить (VO: Одобрить с Touch ID) |
| type-word | Type word 3 from the other screen | Введите 3-е слово с другого экрана |
| captured | Approve is off while the screen is shared or recorded. Deny still works. | Пока экран записывается или транслируется, одобрить нельзя. Отклонить можно. |
| vanished | No longer pending — answered on another device, withdrawn or expired. | Запрос уже неактуален — ответили на другом устройстве, отозвали или истекло время. |
| approved | Approved. The other device is signing in. | Одобрено. Другое устройство входит. |
| deny follow-up | Did someone else try to sign in? — Yes, it wasn't me / No, it was me | Кто-то другой пытался войти? — Да, это был не я / Нет, это был я |
| secure | Secure your account: Change master password · Review devices · Deauthorize sessions | Защитите аккаунт: Сменить мастер-пароль · Проверить устройства · Завершить все сеансы |
| lock | Vault Approver is locked · Unlock with Touch ID | Vault Approver заблокирован · Разблокировать с Touch ID |
| deny all | Deny all | Отклонить все |

Help text in the UI is at most 2 lines. Anything longer goes into a disclosure. Never name scripts, YAML or internal tools.
On the Duo, never say "Face ID" (check the biometry type).

---

## 7. What to avoid (from the audit and the rejected attempts)

1. **Approve outside the dock:**
   - Approve in list rows or cards, several Approve targets on one screen;
   - Approve as an icon-only control, in the strip, in a notification, the Live Activity or a widget;
   - a filled Approve placed first or above Deny (Bitwarden's order).
2. **A weak phrase:**
   - small grey phrase chips smaller than the device name;
   - the phrase as a sentence or hyphen-joined string in Verify;
   - one word emphasised;
   - a decoy "pick the matching phrase" picker.
3. **A new IP that looks calm.** Trust drawn as a 1 px border, colour as the only signal, or alarm styling on every request (users stop noticing it).
4. **Stacked navigation:**
   - big title + text tabs + segmented control + server line;
   - the word "Vault" for requests;
   - navigation that changes model between sizes;
   - "Refresh" next to destinations.
5. **Glass and decoration on content:**
   - glass on content, a decorative blob/noise scene, colour stains through glass;
   - card shadows, gradient washes, left-border stripes.
6. **Inconsistent controls:**
   - chip walls for enums;
   - On/Off pills for booleans;
   - switches outside rows;
   - mixed primary button colours (white/grey/blue/salmon);
   - Material AlertDialogs in an iOS app.
7. **SnackBars and stale overlays** covering a live request. A FAB covering content or Approve (the demo "+").
8. **Fold and pane mistakes:**
   - anything centred on the whole inner display;
   - dialogs across the fold;
   - controls in the ±20 pt band;
   - a floating card inside a pane (the owner said: "the right half itself is the verify pane");
   - dead strips between pane and strip; text clipped under the strip;
   - full-width buttons and fields on panes ≥ 600;
   - a PIN 24 text column crushed to 1–2 words per line.
9. **Auto-advance and auto-select:**
   - auto-advancing to the next request;
   - auto-selecting one of several after unfold or arrival;
   - views that close themselves on expiry.
10. **Type and colour sprawl:**
    - 17 type sizes;
    - 14 pt body;
    - two greens, two oranges or two blues;
    - "terminal green" PIN cells;
    - brand-tinted browser icons that read as status.
11. **Wordiness:**
    - paragraphs instead of design (12-line warnings, a 5-line logout body);
    - "Test build" chips on every tool;
    - script names in the UI;
    - "Face ID" on Touch-ID-only hardware;
    - OK/Yes/No labels.
12. **Map or city shown as fact.** Any future geo data must say "approximate".
13. **Three selectable styles**, or any per-style variation of security components.

---

## 8. Must-keep behaviour (contract; how it looks is free)

- **Approve:**
  - never the default or first focus (`decisionFocusGroup`);
  - `DecisionGuard` 500 ms after any list, selection, layout, fold or theme change (now shown as arming);
  - unavailable while captured, mirrored or on AirPlay, while Deny works;
  - fresh Touch ID before each Approve when the setting is on (default on [O]). Turning it off needs owner auth. Deny never asks.
- **Requests:**
  - the selection never moves by itself;
  - a vanished request keeps its snapshot, shows "No longer pending" and has no buttons.
- **Lock:**
  - the veil sits over a data-free skeleton, and routes close on lock;
  - timeout, plus "Lock when phone is closed" (default off [O]);
  - retry, unavailable and key-missing paths.
- **PIN:**
  - values hidden by default and revealed per field;
  - wiped on background, after 120 s idle, on tab leave, and on fold (setting, default off [O]);
  - privacy cover; screenshot warning + Wipe; FLAG_SECURE;
  - the clipboard clears after 60 s;
  - **no copy button on the PIN Shift result**;
  - the PIN 24 warnings stay present (shorter).
- **Outside the app:** count and time only; deep links open `vaultapprover://pending` behind fresh Touch ID; Live Activity on by default [O].
- **Setup:**
  - plain-http warning;
  - setup refuses without biometrics;
  - TOTP / email / YubiKey OTP / recovery / new-device OTP;
  - mTLS import;
  - logout confirmation;
  - demo by 5 taps on the version;
  - store builds hide the demo controls.
- **Semantics ids:** kept as code ids (§3.1).

---

## 9. Mockup plan (what the canvas must contain)

### 9.1 Rules for every artboard (in addition to `FORMAT.md`)
- **A full, realistic screen.**
  - Use the demo data in §9.2 and real copy from §6.9.
  - No empty frames, no lorem, no "placeholder" boxes.
  - A board that renders blank or near-blank is a failed board.
- **Draw the system parts:**
  - Duo strip: system part at the top (camera circle, 9:41, battery) and the app items in a 44-wide column (§5.3);
  - phone: status bar 54 (time, Island pill) and home indicator.
  - The fold is drawn as a 1 px dashed guide at 15 % opacity, a review aid only.
- **Sizes:** phone 402×874, outer 466×678, inner landscape 951×669, inner portrait / tabletop 669×951. Sum the heights
  before finishing (FORMAT.md); content must fit or scroll visibly (fade + cut row) where a real screen scrolls.
- **Accessible markup:** real `<button>`, `<input>`, `<label>`; contrast per §6.2.
- **Canvas files:**
  - every board is listed in `project/canvas.json` (`boards` + `order`), with rows grouped by form factor and a `title1` note over each row;
  - `Main.dc.html` is the first board (= `ph-verify-new`, below);
  - the existing empty placeholder `Artboard-hfs4.dc.html` was made by hand in the editor. Do not delete it without the owner; place the new rows below it.

### 9.2 Canonical demo data (use exactly; neutral test values only)
- **Account:** `alex@example.com` on `vault.example.com` (self-hosted). Time 9:41.
- **Waiting requests:**
  - **A:** Chrome · macOS, 203.0.113.42, **New IP · never seen**, phrase `lantern · tundra · unwrapped · quartz · meadow`, 4:32 left.
  - **B:** Safari · macOS, 192.0.2.50, **Seen before · 6 approvals**, phrase `saffron · raven · willow · anchor · pebble`, 3:05 left.
  - **C:** Firefox · Windows, 198.51.100.18, **Denied here before**, phrase `marble · ember · violet · candle · harbor`, 0:48 left.
- **Answered:**
  - Today 10:02 Approved Safari · macOS 192.0.2.50 (3 s);
  - Today 09:40 Denied Edge · Windows 198.51.100.18;
  - Yesterday 18:21 Approved iPhone · Bitwarden app 192.0.2.15;
  - Dec 14 Expired Chrome · Linux 203.0.113.9.
- **PIN Shift:** base PIN and vector hidden (`••••`, `•••• ••••`); revealed result `4819 0273`; "Round-trip OK".
  **YubiKey:** serials `31415926`, `27182818`.
- **Version:** 1.2.0 (42).

### 9.3 Artboards
**Row 1 (P0), the sign-off set:**
| File | Size | Content |
|---|---|---|
| `Main.dc.html` (ph-verify-new) | 402×874 | Verify A: new IP, type-word step for word 3, dock |
| `ph-requests-waiting.dc.html` | 402×874 | A, B, C waiting + concurrency banner + Deny all; Answered today; tab bar |
| `ph-requests-clear.dc.html` | 402×874 | All clear + Answered today |
| `ph-verify-known.dc.html` | 402×874 | Verify B: known IP, dock armed |
| `ph-deny-followup.dc.html` | 402×874 | Deny follow-up sheet over Verify |
| `out-requests-waiting.dc.html` | 466×678 | Requests on outer with strip (tabs bottom, badge 3) |
| `out-verify-new.dc.html` | 466×678 | Verify A on outer, strip with Back |
| `out-verify-captured.dc.html` | 466×678 | Verify B captured state |
| `out-verify-vanished.dc.html` | 466×678 | Verify C no longer pending |
| `inL-list-verify.dc.html` | 951×669 | list (A selected, B, C, answered) \| Verify A, strip |
| `inL-history-detail.dc.html` | 951×669 | history list \| read-only detail of Today 09:40 Denied |
| `inP-read-decide.dc.html` | 669×951 | read zone A on top, B/C + dock below |
| `tab-desk.dc.html` | 669×951 | tabletop: same as inP with grown phrase and fold margins |
| `ph-lock.dc.html` / `out-lock.dc.html` | phone / outer | Lock placeholder + cue |
| `ph-settings.dc.html` | 402×874 | Settings root |
| `out-pin-shift.dc.html` | 466×678 | PIN Shift with revealed result pinned |
| `ph-verify-known-light.dc.html`, `inL-list-verify-light.dc.html` | — | light theme of two key boards |

**Row 2 (P1):**
- `ph-history`;
- `ph-pin-tools` (tool list);
- `ph-pin24`; `ph-yubikey`;
- `inL-pin-shift`; `inP-pin-keyboard`;
- `inL-settings`;
- `ph-setup-server`; `ph-setup-selfhosted-cert`; `ph-setup-account`; `ph-setup-2fa-method`; `ph-setup-2fa-code`;
- `inL-setup`;
- `out-verify-approved`; `out-verify-touchid`; `out-verify-expired`;
- `ph-secure-account`;
- `ph-settings-sync`; `ph-logout-sheet`;
- `out-verify-ar` (RTL); `ph-verify-ru`;
- `ex-live-activity` (one board showing the Lock Screen activity, Island compact/minimal/expanded and the Duo strip circle).

**Row 3 (P2):**
- loading; storage error; offline; demo;
- History empty;
- clear-history sheet;
- PIN privacy cover; screenshot warning;
- legacy tool;
- the remaining pickers;
- widgets and control;
- Dynamic Type AX Verify.

---

## 10. Decisions for the owner (short list)

1. **One design (Dark default + Light), no Style setting.** Recommended (§6.1).
2. **IA:** 3 tabs Requests · PIN · Settings; History inside Requests; no large title.
3. **New safety behaviours:**
   - type-word step for risky requests;
   - Deny follow-up and Secure card;
   - Deny all;
   - repeated-denial card;
   - neutral/caution/danger trust labels including "New IP".
   Each is small in code but changes behaviour.
4. **Inner landscape split on the fold in both poses** (deviation from Apple's Notes, §5.4). In RTL, Verify stays in the right half (verify on device).
5. **Lock screen shows the waiting count** (same data as the Live Activity), or nothing.
6. **Keep:** the in-app Theme with Dark as default, the language picker and the Touch-ID-per-approve setting (HIG
   deviations, documented).
7. **Optional:** keep-awake in tabletop Desk mode (default off).
