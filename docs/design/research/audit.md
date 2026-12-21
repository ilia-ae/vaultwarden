# VaultApprover: design audit of the current app (build 1.2.0 (42), Night Glass)

Date: 2026-12-18. Source: branch `feature/iphone-duo` @ 39e0589. Read-only audit; the repo was not changed.

## How this was done

- **Renders.** The real screens were rendered in the runtime demo in a scratch worktree:
  - 159 PNGs in `scratchpad/redesign2/audit_png/` (the two `*_x3_history_clear.fail.txt` files there are harness misses on outer and inner; the dialog was captured on the phone);
  - harnesses saved as `research/audit_render_test.dart.txt` and `research/audit_extra_test.dart.txt`;
  - contact sheets in `sheets/` and `sheets2/`.
- **Window sizes (pt):**
  - phone 402×874 (top 62, bottom 34);
  - Duo outer 466×678 (right system strip 91, bottom 21);
  - Duo inner landscape 951×669 (right strip 84, fold x≈455–495);
  - Duo inner portrait 669×951 (top 59, fold y≈455–495).
- **Coverage.** Every size was rendered in dark. Main scenes were also rendered in light. Extra renders: Arabic (RTL) and Chinese, Setup with the mTLS card, and the History "Clear all" dialog.
- **Fonts.** SF Pro (SFNS), Menlo/monospace and JetBrains Mono were loaded.
- **Harness artefacts. These are not app bugs, so ignore them:**
  - Arabic and Chinese glyphs render as tofu boxes. Font fallback does not work in `flutter test`, so only the RTL *layout* was judged.
  - The "Request approved" SnackBar renders as white blocks.
  - The word "open" behind the 2FA dialogs is the harness's opener button.
  - The phone and outer Setup render with demo off is blurred: it was caught mid-entrance.
  - A black ring around the demo "+" in some sheets comes from downscaling. Full-resolution PNGs show a soft shadow.
- **Not renderable here:**
  - the iOS widget extension (Live Activity, widgets, control): taken from the Swift code;
  - system biometric prompts;
  - the real Touch ID button position;
  - the partially folded (tabletop/book) postures.

---

## 1. Inventory: every screen, state, dialog, sheet and overlay

### 1.1 App shell (`lib/app.dart`)
| Surface | Contents |
|---|---|
| Native splash, then `AppLoadingScreen` | App icon (blue "VA" shield) centred, plus a tiny spinner. |
| `StorageErrorScreen` | Red lock-restore icon, "Can't read secure storage", body text, Retry pill, "Log out" text button. "Log out" opens an AlertDialog to confirm. |
| Routing | No session: `SetupScreen`. Session: `UnlockShell(LockSkeleton or RequestsScreen)`. |
| App-level SnackBars | Demo-mode notice (3 s). "Session ended on server" or "Signed out by server" (8 s). |
| Demo ribbon | Material `Banner`, top-end corner, shown in the runtime demo or demo builds. |
| Route handling | Locking closes routes (`_closeRoutesOnLock`). The app can lock when the Duo is closed. |

### 1.2 Lock (`lib/widgets/unlock_shell.dart`)
| Surface | Contents |
|---|---|
| `UnlockShell` veil | Frosted veil (alpha 0.35 dark / 0.45 light) over a data-free `LockSkeleton`, a list- or Verify-shaped silhouette. A "de-blur reveal" plays on unlock. |
| `_LockOverlay` | Lock glyph, "Locked", pill "Unlock" with a fingerprint icon. Variants: "Retry" when biometrics fail, "Biometrics unavailable", "Key missing" (with Log out). In two-pane tiers it sits inside the decision pane (`_InDecisionPane`). |

### 1.3 Setup (`lib/screens/setup_screen.dart`, `widgets/server_selector.dart`, `client_cert_section.dart`, `login_dialogs.dart`)
| Surface | Contents |
|---|---|
| Top bar | Empty title; two icon buttons: language (translate glyph) and theme (moon). |
| Brand block | `BrandMark` (blue shield tile, 72 pt on phone, 56 pt in split), "Vault Approver", "One-time setup with your master password". |
| Server card | Pills `bitwarden.com` / `bitwarden.eu` / `Self-hosted`. Self-hosted shows a "Server URL" outlined field prefilled `https://`. Cloud shows a caption line "Bitwarden cloud: vault.bitwarden.com". |
| Client certificate card (mTLS; self-hosted, not in demo) | "Client certificate (mTLS)", status line (needs URL / none / issued by / valid until / expires soon / expired), "Import .p12 / .pfx". Opens `CertificatePasswordDialog`. |
| Account card | Email field; Master password field with an eye toggle. |
| CTA + footer | Full-width pill "Set up" (light grey on dark, black on light). Version "v1.2.0 (42)": tapping it 5 times starts the tester demo. |
| Dialogs | "Unencrypted connection" (plain http). "Biometrics required". 2FA method picker: Authenticator / Email / YubiKey OTP / Passkey (disabled, "not supported") / Recovery code (red caption). Verification-code dialog for TOTP, email, YubiKey OTP, recovery code and new-device OTP, with "Remember this device" and Cancel/Verify. |
| SnackBars | Setup errors and the session-ended reason. |

### 1.4 Main screen (`lib/screens/requests_screen.dart`, `widgets/*`)
The main screen has three layers of navigation:
- **Top bar (`GlassTopBar`):** a large bar title that changes with the tab ("Login requests" / "PIN tools"), Refresh (Vault tab only), Settings, and text tabs **Vault | PIN** with an underline.
- **Duo side rail (`GlassSideRail`):** on the outer display and inner landscape, the tabs, Refresh and Settings move into a glass capsule in the system strip: Refresh / Vault / PIN / Settings.
- **Segmented control:** inside Vault, **Pending N | History**.

| Surface | Contents |
|---|---|
| List header | Server host ("vault.example.com") and "N sign-ins waiting" / "No sign-ins waiting". |
| Pending, one column (phone, outer): `AuthRequestCard` per request | Device icon tile (globe tinted per browser); device name; "Xs ago / m:ss left" (two lines, top-end); IP with a globe icon; trust label (Known IP green / Denied IP red; **new IP: no label**); "Fingerprint phrase:" with 5 mono chips; **Deny (outlined) + Approve (filled blue) in every card**. The card outline is tinted by trust. |
| Pending, two panes (inner): list rows + Verify pane | Rows: icon, device, "IP · trust", timer. Selected row: blue frame. Verify pane (`verify_pane.dart`): device title, "Requested … ago", countdown ring with m:ss, IP field (green-tinted for known), eyebrow "FINGERPRINT PHRASE", numbered word tiles (23 pt mono, 2-up landscape, 3-up portrait), "Match these words with the ones shown on the device that is signing in.", decision dock Deny / Approve. |
| List footer (two panes) | "Requests expire after 5 minutes. Only approve one you started yourself." Not shown on the phone. |
| Screen-capture state | `CaptureBlockedNotice`: "Approve is unavailable while the screen is being recorded, mirrored or shown over AirPlay. Deny still works." Approve is disabled. |
| Vanished state (two panes) | Snapshot: device, status ("Approved" / …), "No longer pending", hourglass notice "answered, expired or withdrawn — choose another". No buttons. |
| Empty / offline | Check-circle, "No pending requests / Pull down to refresh". Cloud-off, "No connection to the server", hint, Retry pill. Two panes add a placeholder: fingerprint glyph, "A request you select appears here…". |
| History | One card per entry: status icon + "Approved/Denied", "Xm ago"; device-type icon, name, globe, IP; stopwatch "Responded in Ns"; fingerprint glyph, hyphen-joined phrase in mono. A red "Clear all" at the end opens the "Clear history?" dialog (trash icon, salmon "Clear"). Two panes: the right pane is a placeholder ("History — Answered sign-in requests. Nothing here needs a decision"). |
| Demo FAB | Neutral "+" ("Add demo request"). Shown only in demo, Vault › Pending, not in store-screenshot builds. |
| SnackBars | Request approved; approve failed; deny failed; biometric failed / locked out / unavailable. |
| Approve flow | Fresh biometric prompt from the system (local_auth) unless turned off, with 500 ms re-arm after list or style changes (`DecisionGuard`). |
| Logout dialog | "Log out?" with long consequences text, Cancel / Log out (white filled). |
| Settings | Phone and outer: `showModalBottomSheet` + `DraggableScrollableSheet` at 92 %, glass. Two panes: `_SettingsPanelRoute` side panel over the second pane with a close ×. Sections, all as wrapping pill chips except Security:
  - Server (read-only: type, URL, "Logged in as …", plus the certificate of this server);
  - Style (Night Glass / Console / Daylight);
  - Theme (Auto / Light / Dark);
  - Language (System / English / Русский / العربية / 中文);
  - Lock timeout (Immediately / 15 s / 1 min / 5 min / 15 min / Never);
  - Auto-refresh (5 s / 15 s / 30 s / 1 min);
  - Cloud settings sync (Firebase: Continue with Apple / Google, signed-in state, Sign out, Delete cloud account, result dialogs), shown only when Firebase is ready;
  - Security switches: Biometrics for every approval (turning it off needs owner auth), plus on Duo only Lock when the phone is closed and Wipe PIN when the phone is closed;
  - Live Activity On/Off pills + caption;
  - Log out (red outlined, full width). |

### 1.5 PIN tools (`lib/screens/pin/*`)
| Surface | Contents |
|---|---|
| `PinSection` | Segmented **PIN Shift / PIN 24 / YubiKey** (+ **Legacy** when "Show legacy tools" is on). Offline disclaimer paragraph. "Test build: screenshots of this screen are allowed." chip (test builds). "Show legacy tools" switch. Privacy cover (`pin_privacy_cover`) while inactive or captured. Screenshot warning with a Wipe action. 120 s idle wipe. Wipe on leaving the tab, on background, on fold (setting). Clipboard reminder and "clear clipboard". Sticky result above the keyboard on short viewports (`PinStickyResult`). Dense mode on the outer display. |
| PIN Shift | Cards:
  1 · PIN (Base PIN, secret field + eye);
  2 · Shift vector (secret field, "Save on this device" + ⓘ, long help; saved and named vectors; delete dialogs);
  3 · Result (8 digit cells in green-on-green, "Base PIN and vector hidden…", "Round-trip OK" in green, "No copy button on purpose…");
  4 · Settings (Direction Encode/Decode, formula, Length 4/6/8, custom length −/+, Reveal base PIN & vector switch).
  Disclosures: "Per-digit breakdown", "How to compute this on paper", "Threat model & limitations". Dialog: Save vector. |
| PIN 24 | Card "PIN 24" with an orange 12-line "Recovery-only tool…" warning and an "About PIN 24" disclosure. Then:
  1 · Seed phrase (BIP39, masked, passphrase / 25th word);
  2 · Service nickname (+ import from a nickname backup: "Nickname from the list" dialog, replace dialog);
  3 · Mode (charset, length, special characters dialog);
  4 · Output (digit cells, "Tap to copy — clears after 60 s", "Show the PIN as text" switch, "Show the full derived password" switch).
  Also: threat model / recovery checklist / post-recovery cleanup, "Wipe everything?" dialog, cached seed wipe. |
| YubiKey | Card "YubiKey" with an intro that names `yk-batch.sh`, `yk-provision.sh`, YAML manifests. Then:
  1 · Source (Ledger seed / Master key / Random, with explanatory paragraph);
  2 · Serial numbers;
  3 · Applets;
  4 · Values ("Enter one or more serial numbers", Clear).
  Plus "Notes & limits" disclosures (card limits, Bio, policy, derivation, OTP codes) and dialogs: Replace random values?, Copy all as CSV?, CSV not copied, Erase random values?. |
| Legacy mask | 1 · Mask (8 digits), 2 · Input string (20 chars), 3 · Output; "Strength and limits". |
| Switch-tool confirm | `confirmPinDialog` when leaving a tool with input. |

### 1.6 Outside the app (`ios/VaultApproverWidgets/*`)
| Surface | Contents |
|---|---|
| Live Activity, Lock Screen / StandBy | `lock.shield` glyph, "Login requests: N", "Awaiting approval · m:ss" (or "Expired"), "Verify and decide only in the app", 36 pt countdown ring. Opaque card #1C1D26 (dark) / white. No blue. |
| Dynamic Island | Compact: glyph · count + ring; on the Duo's reduced-width island, the ring only. Minimal: ring. Expanded: glyph, title, countdown, note, "Open". |
| Launcher widget | accessoryCircular (glyph) and systemSmall (glyph, "Login requests", "Vault Approver"). Opens `vaultapprover://pending`. |
| Control Center control | Button "Login requests" (glyph), `OpenPendingIntent`. |
| Not present | No push or local notifications: the app polls and uses a SignalR socket. |

---

## 2. Measurements from the renders (approximate, pt)

| | Phone 402×874 | Duo outer 375-wide content | Inner landscape 951×669 | Inner portrait 669×951 |
|---|---|---|---|---|
| Chrome above first request (title + tabs + segment + server line) | **≈272 (31 %)** | **≈162 (24 %)**, plus a 91 pt rail column | ≈155 over the list pane; the Verify pane has no header | ≈115 top bar; the list starts *below the fold* at ≈500 |
| Requests visible without scrolling | 2.5 cards (≈248 pt each) | 1.5 cards | 3 rows + Verify | 1 detail + 3 rows |
| Size of the thing to compare (phrase) | ≈15 pt mono chips, wrapping 4+1 | ≈15 pt | 23 pt tiles, 2 per row | ≈17 pt tiles, 3 per row |
| Size of the bar title | 28 bold | 28 bold | 28 bold | 22 bold |
| Distinct type sizes in Night Glass tokens | 17 (34, 30, 28, 26, 24, 23, 22, 20, 18, 17, 16, 15, 14, 13, 12, 11, 9); **body is 14** (iOS default 17) | | | |

---

## 3. Ranked critique (worst first)

### P0: the security decision is badly designed (it matters more than looks)
1. **The eye goes to Approve, not to the phrase.**
   - On phone and outer, every pending card carries its own filled blue Approve. With 3 requests that is three high-contrast blue targets stacked under the thumb.
   - The fingerprint phrase is ~15 pt grey chips under a 13 pt "Fingerprint phrase:" caption: smaller than the device name and much quieter than the button.
   - Research in `research/auth-apps.md` §2.1 (HIENA): concurrent requests cannot be told apart; with ≥2 pending, a one-tap Approve per row is exactly the failure mode.
   - Every reference approver (Microsoft, Okta, Duo, Google, Apple, Bitwarden) asks a question first ("Are you trying to sign in?"), then identity and context, then the challenge, then the buttons. This app has no question at all.
2. **The riskiest case looks the calmest.**
   - Known IP gets a green badge and a green card outline. Denied IP gets a subtle salmon outline and badge.
   - A **new, never-seen IP gets no label at all**: a neutral card that looks "fine".
   - The trust signal is encoded mostly as a 1 px tinted border, which is invisible to most people and to colour-blind users.
3. **Context is scattered.**
   - Device (top-left), age and time-left (top-right, two 13 pt lines, "0s ago" is noise), IP (row 2), trust (row 2 right), phrase (row 3), buttons (row 4).
   - The account being approved is not on the card; it appears only as the "vault.example.com" line above the list.
   - The countdown is a text pair on phones but a ring in panes: two different encodings of the same urgency.
4. **The key safety guidance is hidden in the wrong place.**
   - "Only approve one you started yourself" appears only as a footer in two-pane lists, in small grey text far from the buttons. On the phone it is absent.
   - "Match these words with the ones shown on the device…" exists only in the Verify pane.
5. **Deny has no follow-through.** There is no "Wasn't me?" step and no hint to change the master password or check devices (references: Duo, Microsoft, Google; see `auth-apps.md` §4.3). A Deny just makes the card vanish.

### P1: information architecture
6. **Three stacked navigation levels plus a fourth header row before any content:**
   - a big bar title that just repeats the tab name;
   - top text tabs Vault | PIN;
   - the segmented control Pending | History;
   - the server line "vault.example.com / 1 sign-in waiting", which repeats the count already in "Pending 1".

   That is 31 % of a phone screen and a quarter of the Duo outer screen spent on chrome.
7. **The navigation model changes with the screen size:**
   - phone: top text tabs (an Android/Material pattern, not iOS);
   - Duo outer and inner landscape: a floating side capsule;
   - inner portrait: top tabs again.

   Refresh and Settings jump from top-right icons into the rail. Vault/PIN move from top to side. People relearn the app at every fold, which the HIG says to avoid ("keep controls' relative positions as similar as possible").
8. **"Vault" is the wrong word.** The tab holds login requests. In the Bitwarden world, "Vault" means your items. The title "Login requests" and the tab "Vault" name the same place twice with two different words.
9. **PIN tools are a peer tab with equal weight.** The app's job is approving sign-ins; the PIN tools are rare, offline, expert utilities with heavy warnings. As a top-level peer they:
   - put the PIN tab under the thumb next to the safety-critical tab;
   - force the whole app into a tab structure;
   - add a third and fourth navigation level inside (PIN Shift / PIN 24 / YubiKey / Legacy segment, then numbered step cards).
10. **History is a dead end.** It is a flat feed of 4-line cards:
    - "Responded in 2s" gets a full line and an icon;
    - the phrase is repeated hyphen-joined;
    - nothing is grouped by day, and no entry can be opened.

    On the inner display, the right pane shows a placeholder that says there is nothing to see. History is where the inner display could add a hierarchy level (list → detail), and it doesn't.
11. **Settings is one long undifferentiated sheet of chip groups.**
    - Every enum is a row of wrapping pills: 6 lock-timeout chips in 2 rows, 4 refresh chips in 2 rows, 5 language chips in 2 rows.
    - Booleans are sometimes switches (Security) and sometimes On/Off pills (Live Activity).
    - Account and server are a read-only paragraph at the top. Log out is at the bottom. Cloud sync is a separate block.
    - It opens as a 92 % bottom sheet on phones but as a floating card over the Verify pane on the inner display: two containers for one screen.
    - The **Style picker (Night Glass / Console / Daylight)** is the rejected 3-style experiment. It should go.
12. **The empty and lock states waste the moment.**
    - "Locked" plus a grey pill shows no app identity, no "N requests waiting", and no reason.
    - The empty state is a generic check icon with "Pull down to refresh", while Refresh also exists in the top bar and in the rail.

### P1: the iPhone Duo is used poorly
13. **Outer display (the main screen; reviewers spend ~85 % of their time on it, `foldables.md` §0):**
    - It still has a horizontal 28 pt title bar and a segmented control at the top, plus a side rail. The HIG moves bars to the side *to free vertical space*; the app moved only the tabs and kept the vertical cost.
    - The rail is a short floating glass capsule mixing an action (Refresh) with destinations (Vault, PIN) and an action (Settings). Labels are 11 pt. The bottom ~60 % of the strip, the thumb zone, is empty.
    - The HIG order is the reverse: toolbar items at the top of the strip, tab items bottom-aligned.
14. **The demo "+" covers the Approve button on the outer display** (`outer466_dark_02_pending_multi.png`). It is demo-only, but testers and store reviewers live in the demo.
15. **Inner landscape:**
    - List | Verify at the fold is the right idea, but the top bar and title sit only over the left pane; the right pane has no header.
    - The Verify pane leaves ~40 % empty between the phrase and the dock.
    - A narrow dead strip separates the Verify pane from the rail.
    - The History placeholder text is **clipped under the rail** ("…needs a decis", `inner951_light_06_history.png`).
16. **Things centred on the whole inner screen land on the fold:**
    - the loading icon (`inner951_dark_22_loading.png`);
    - the 2FA method picker and the TOTP dialog (`inner951_dark_19/20`);
    - storage-error text;
    - the Setup split, where the CTA sits top-right with nothing under it and the left half is vertically centred while the right half is top-aligned.

    The HIG says to never centre on the full inner display.
17. **Inner portrait:**
    - "Read on top, decide below" is implemented: the phrase is above the fold; Deny/Approve and the list are below.
    - But the top half is ~45 % empty under the phrase.
    - The Deny/Approve pair floats right-aligned directly above the list rows, a mis-tap neighbourhood.
    - The selected request appears twice (detail and highlighted row).
18. **RTL on the inner display** mirrors the panes. The Verify pane moves to the *left* half, away from the side strip, the Touch ID side and the half the outer display sits behind. The rail correctly stays on the right. Arabic and Chinese typography is unmeasured (tofu in the harness).
19. **PIN tools on the inner display:**
    - The two-column split is arbitrary: inputs + disclaimer + legacy switch on the left, result + settings on the right.
    - In PIN 24 the "Show the PIN as text" and "Show the full derived password" rows are crushed to a ~100 pt text column wrapping one or two words per line (`inner951_dark_08_pin24.png`). That is a real layout defect.
20. **Settings caption copy says "Face ID, Touch ID or a fingerprint"** on a device that has only Touch ID.

### P2: visual craft
21. **Typography has no scale discipline:**
    - 17 token sizes, and body text is 14 pt (below the iOS default 17; dense paragraphs run at 12–13 pt);
    - the bar title is 28 bold on every screen and is the largest thing on screen, larger than the phrase;
    - eyebrow styles conflict: "FINGERPRINT PHRASE" in uppercase in panes, "Fingerprint phrase:" with a colon on phones;
    - the IP is mono in panes and proportional on phones.
22. **Spacing rhythm is uneven:**
    - card paddings, gaps between cards and gaps between sections differ from screen to screen;
    - the list header row sits tight under the segment and loose above the first card;
    - PIN cards stack long help paragraphs (60–80 words) inside cards, so cards are 2–3× taller than their controls.
23. **Colour:**
    - two greens (#34C759 iOS vs #2EA043/#3FB950 GitHub-style for PIN), two oranges (#FF9500 vs #D97706/#E89A3C), two blues (system blue vs #4B6FFF "pin info");
    - browser icons tinted red, orange and blue with no meaning, competing with status colours (a red Vivaldi globe reads as "danger");
    - the PIN result in "terminal green" cells looks like a different app;
    - light mode puts white cards on a near-white gradient with weak separation.
24. **Glass misuse:**
    - The app paints a blurred colour-blob "scene" behind everything and puts glass on the top bar, the rail and the Settings sheet.
    - Through the Settings glass, the blob shows as a **blue smudge next to the "Dark" chip** that reads like a rendering stain (`phone402_dark_11_settings.png`).
    - The HIG keeps glass for the control layer only and asks for restraint. The content-layer cards are opaque (correct), but the decorative scene adds noise to a security tool.
25. **Component inconsistency:**
    - Primary buttons: Approve is a blue pill; "Set up", "Unlock", "Retry" and the dialog confirms are white or light-grey pills; "Clear" is salmon; Log out in Settings is red outlined.
    - Dialogs are stock Material 3 AlertDialogs (left-aligned 24 pt titles, Material checkbox) inside an otherwise custom iOS-ish app.
    - The Setup server picker uses tiny 11–12 pt chips. Option pills, segmented controls and text tabs all do the "pick one" job.
26. **Wordiness:**
    - On-screen paragraphs replace design: the PIN 24 warning is 12 lines, PIN Shift's "Save" help is 5 lines, the YubiKey intro mentions `yk-batch.sh` and YAML manifests, and the logout dialog body is 5 lines.
    - The "Test build: screenshots allowed" chip appears on every PIN tool.
27. **The brand is generic.** The blue "VA" shield tile reads as a placeholder. The Setup top bar is an empty 130 pt band holding only two icons.

### P3: small but visible
28. The "Pending" segment shows "Pending" with no count when empty, but "Pending 3" otherwise. History has no count.
29. The device naming mixes styles: "macOS Browser", "Safari on macOS", "Linux Firefox", "iPhone iOS".
30. The 2FA code field placeholder "000000" has the caret in the middle of it. The passkey option is shown disabled with an apology.
31. Settings has no section for About/version/diagnostics; the version appears only on Setup.

### What works and should survive the redesign
- On the inner display, the numbered phrase tiles (23 pt mono, numbered 1–5) are the best thing in the app. Make them the hero everywhere.
- List | Verify on the inner landscape, and read-top / decide-bottom in inner portrait.
- The capture-blocked notice and the disabled Approve. The vanished "no longer pending" state with no buttons.
- The dense PIN Shift layout on the outer display (steps 1–3 on one screen). The step numbering, as a concept.
- Live Activity, widgets and the control: count only, opaque, no blue, "Verify and decide only in the app". This is correct and restrained.

---

## 4. Must be preserved (behaviour, not visuals)

These are code-level contracts. The new design must keep each control and state *addressable and behaving the same*. How they look is free.

- **Decision safety:**
  - Approve is never the default or first focus (`decisionFocusGroup`).
  - `DecisionGuard` disarms the buttons for 500 ms after any list, selection, layout, style or fold change.
  - Approve is unavailable while the screen is captured, mirrored or on AirPlay (`ApproveBlock`, `CaptureBlockedNotice`); Deny still works.
  - Fresh biometrics right before each Approve is sent (Touch ID on Duo). Deny never asks. Turning the setting off needs owner authentication.
  - The selection never moves by itself. A vanished request keeps its snapshot with "no longer pending" and no buttons.
- **Lock:**
  - The veil sits over a data-free skeleton, and routes close on lock.
  - Lock on fold (setting), lock timeout, and unlock by biometrics with retry, "unavailable" and "key missing" paths.
- **PIN tools:**
  - Values are hidden by default and revealed per field.
  - Everything is wiped on background, after 120 s idle, on leaving the tab, and on fold (setting). The privacy cover shows while inactive or captured.
  - A screenshot triggers a warning with Wipe. FLAG_SECURE on Android. The clipboard clears after 60 s.
  - The PIN Shift result deliberately has no copy button.
  - The PIN 24 seed warnings stay; they can be shorter but must be present.
- **Outside the app:** no secrets on the Lock Screen, Dynamic Island, widgets or control. They show the count and the timer only and open `vaultapprover://pending`.
- **Setup:**
  - Plain-http warning; setup refuses without biometrics.
  - 2FA methods (TOTP, email, YubiKey OTP, recovery) and new-device OTP; mTLS certificate import.
  - Logout confirmation; demo via 5 taps on the version; store-screenshot builds hide the demo "+".
- **Semantics identifiers** (`btn_approve`, `btn_deny`, `tab_vault`, `tab_pin`, `tab_history`, `request_row_N`, `btn_open_settings`, `settings_panel`, `pin_tool_*`, `setting_*`, `input_server_url`, `btn_submit_setup`, …) are test and Maestro contracts. They must survive as code-level ids on the equivalent new controls. They are not design constraints.
- **Localisation:** EN, RU, AR (RTL), ZH. The Duo's side strip stays on the hardware edge in RTL.

---

## 5. Implications for the redesign (one line each)
1. Make it one decision surface. Approve exists only in a Verify view: question, account, device, trust, then a large numbered phrase, then a countdown, then the dock with Deny first. List rows never carry Approve.
2. Flag the unknown IP loudly ("New location — never seen"). Use icons and words for trust, not only colour or borders.
3. Use one navigation level. Requests is the home. History and PIN tools sit behind it: a toolbar or rail item, not a peer tab with a sub-segment. Settings is a proper grouped list with pickers, not chip walls.
4. On the Duo outer display, drop the horizontal title bar. Put toolbar actions at the top of the strip and destinations bottom-aligned. Content gets the full 678 pt height.
5. Inner display: list | Verify at an even fold split, each pane with its own header. History gets list → detail. Nothing centres on the whole screen; dialogs live in one half.
6. Use one type ramp (iOS text styles, body 17) and one green, one orange, one red. Keep glass for controls only, with no decorative blob scene. Drop the Style picker; keep Auto/Light/Dark with dark as the default.
