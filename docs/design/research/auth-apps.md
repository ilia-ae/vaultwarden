# How login-approval and authenticator apps design the "approve this sign-in" moment

Research for the VaultApprover redesign (all screens + iPhone Duo). Compiled 2026-12-18.
Scope: Microsoft Authenticator, Okta Verify, Duo Mobile, Google sign-in prompts, Apple Account
two-factor, Bitwarden (official source code), 1Password, Proton, Authy, Yubico Authenticator. Also
peer-reviewed usability studies of push approval and fingerprint comparison, CISA guidance and the Apple HIG.

How reliable each claim is: **[official]** = vendor docs or vendor source code; **[code]** = read
directly from the vendor's open-source repo; **[2nd]** = a university IT guide, press article or forum
quoting the UI (the wording may be out of date); **[paper]** = a peer-reviewed study. Exact UI strings are
quoted only when a source shows them. These are patterns to learn from. Do not copy any vendor's visuals,
icons, colours or brand.

---

## 0. TL;DR

1. **Every approver puts the question first, then the identity and the context, then the challenge, then the buttons.**
   The title is a yes/no question to the user: "Are you trying to sign in?" (Microsoft), "Did you just try to
   sign in?" (Okta), "Are you logging in to [app]?" (Duo), "Trying to sign in?" (Google), "Are you trying to
   access your account?" (Bitwarden).
2. **Approving by reading alone is no longer enough.** Microsoft makes the user type a number. Google makes them
   tap 1 of 3 numbers. Duo Verified Push asks for a 3–6 digit code. Okta asks for a number on high-risk sign-ins.
   1Password has the user select the matching number. Bitwarden asks only for a visual phrase comparison, and that
   is the weakest form: compare-and-confirm without care had a 20% fatal error rate [paper].
3. **Raise friction with risk.** Okta's number challenge can be set to "Only for high risk", and Duo moves up to
   Verified Push after "push harassment". Microsoft hides risky requests from notifications and shows them only
   inside the app.
4. **The deny path names the user's intent.** Examples: "No, it's not me", "I'm not logging in", "No, don't allow".
   After a deny, the app asks one follow-up: "Was this a suspicious login?". Duo then **mutes notifications for 20
   minutes** and the user can still approve inside the app.
5. **Location is always shown with a disclaimer.** Apple, Duo, Microsoft and Okta all warn that IP geolocation is
   approximate, and Microsoft says it can be off by hundreds of km. VaultApprover has IP + "seen before / denied
   before" data. That is a more honest trust signal than a map.
6. **History rarely lives in the authenticator.** Microsoft says the app keeps no detailed log. History lives on
   web pages: Microsoft "Recent activity" (30 days), Google "Recent security activity" (28 days), Bitwarden
   "Devices" with time buckets. Each entry offers "This wasn't me" / "Secure your account". A good in-app History
   would set VaultApprover apart.
7. **Single-purpose approvers have no tab bar.** Duo, Okta, Microsoft and Authy use a home list, a modal request
   and settings behind a gear. Multi-tool apps use tabs: 1Password has Home/Items/Search/Watchtower, Bitwarden has
   Vault/Send/Generator/Settings. Bitwarden puts approvals in Settings → Account security, and users complain
   and ask for a badge.
8. **Research warning:** near-simultaneous requests cannot be told apart by people. The HIENA attack succeeded
   68% of the time without spoofing and about 99% with the victim's city spoofed. When 2 or more requests are
   pending, the UI must slow down and must not offer a one-tap approve.

---

## 1. App-by-app teardown

### 1.1 Microsoft Authenticator (Entra ID / Microsoft account)

- **Hierarchy (number matching, mandatory for all Authenticator push since May 2023)** [official][2nd]
  - Browser: "Approve sign in request" with "Open your Authenticator app, and enter the number shown to sign in."
  - App: heading **"Are you trying to sign in?"**, then the org / account (e.g. tenant + email), then **"Enter the
    number shown to sign in."** with a number field.
  - Buttons: **"YES"**, **"NO, IT'S NOT ME"**, **"I CAN'T SEE THE NUMBER"**.
  - With "additional context" turned on, the request also shows the **application name** and the **geographic location
    based on the sign-in IP, on a map**.
  - Source: learn.microsoft.com how-to-mfa-number-match; how-to-mfa-additional-context; Hennepin Tech KB screenshots.
- **Number goes in, not just a tap.** The user must type the number from the sign-in screen. This is "copy", the
  strongest of the classic pairing methods (§2.3).
  - In iOS broker flows, the request covers the number after **2 s**, and a **"Show me the number again"** link brings it back.
  - On the same device, Microsoft goes back to plain Approve/Deny because "the prompt only shows on the device that
    initiated the sign in". [official]
- **Anti-fatigue**
  - (a) Number matching. Users cannot opt out.
  - (b) **Risky requests are suppressed.** Since Sept 2023 there is no pop-up for requests from an unfamiliar location
    or with other anomalies. The request "can still be accessed by the user within the Authenticator App". Microsoft
    reports more than 6 million hacker-initiated notifications prevented. [2nd: Help Net Security, Thurrott, Petri]
  - (c) **Report suspicious activity.** After "No, it's not me", a "Report suspicious activity" dialog has a
    **"Report"** button. A report sets the user to **High user risk**, which policies can act on (block, forced
    reset, session revocation). [official + 2nd]
  - (d) **Wearables dropped.** Number matching is not supported on Apple Watch or Android wearables, and the watch
    app was removed. [official]
- **Location honesty.** The map comes from the IP and "could be several 00s of kilometres" away, depending on
  routing. Spoofed device GPS gets the request denied for location-based policies. [2nd][official]
- **History.** "The app doesn't keep a detailed log of each notification." Users go to mysignins.microsoft.com,
  which shows app, location, IP and success/denied. The consumer "Recent activity" page covers 30 days in two
  sections:
  - **Recent activity**, with the action **"Secure your account"**
  - **Unusual activity**, with **"This was me" / "This wasn't me"**
  - [2nd: Microsoft Q&A]
- **Navigation.** Home is an accounts list. Since Aug 2025 the password and autofill tabs are gone, so the app is
  now 2FA codes + passkeys. The late-2026 refresh redesigned the home screen to flag "accounts that need action"
  prominently. [2nd: heise]
- **Learn:** typed challenge; context = app + place; risky requests are not pushed; report → risk; "Show me the
  number again". **Avoid:** maps presented as precise.

### 1.2 Okta Verify

- **Hierarchy.** The push asks **"Did you just try to sign in?"** and names the application.
  - For unusual sign-ins there is a **Review** step that shows **location, device type and authentication time**.
  - Approve only "if the details match your device and current location".
  - Buttons: **"Yes, It's Me"** / **"No, It's Not Me"**.
  - [official end-user docs + 2nd: Parkland, NYIT, Williams]
- **Number challenge.** The admin chooses **Never / Only for high-risk sign-in attempts / All push challenges**.
  The user taps the number shown in the sign-in widget. NYIT gives the triggers: a new device, an unfamiliar location,
  or an unusual number of attempts. Optional Touch ID / Face ID can be added after the push. [official]
- **Expiry.** **5 minutes**, then "return to the app and select the push option again". [official]
- **Deny / report.** "No, It's Not Me" blocks the attempt and is logged as `user.mfa.okta_verify.deny_push`.
  Reporting is separate: "This wasn't me" or "Report Suspicious Activity" from emails or the dashboard Recent
  Activity sets risk to High. [official]
- **UI complaint.** An App Store review (2026) says that when several pushes arrive in a row, a "You have
  successfully responded to the push notification" overlay hides the Yes/No buttons. Lesson: **stale confirmations
  must never sit on top of a live request.** [2nd]
- **Navigation.** A single accounts list plus Settings (theme Light/Dark/System). The iOS UI adopted Liquid Glass.
  The Android notes say the app "no longer returns to the home screen by default when a user responds to a push
  notification". [2nd]
- **Learn:** a risk-adaptive challenge; a "Review" screen for unusual sign-ins; plain-language Yes/No that names
  the person. **Avoid:** overlays that stack over live requests.

### 1.3 Duo Mobile (Cisco)

- **Hierarchy.** **"Are you logging in to [Application]?"**, then the location (city/region from the IP) and the
  time, then **Deny | Approve**. In the classic design Deny (red) is on the leading side and Approve (green) on the
  trailing side. [2nd: UCSF QSG, Cornell]
- **Verified Duo Push.**
  - The login screen shows a **3–6 digit code** (default 6). The user types it into Duo Mobile and taps **"Verify"**.
  - There is **no Deny button**. It is replaced by **"I'm not logging in"**.
  - Since 4.58 the code can be typed straight into the notification ("Enter code").
  - [official guide.duo.com + docs]
- **After a deny, one follow-up question.**
  - **"Was this a suspicious login?"** Yes / No. In older builds the deny reasons included "It seems fraudulent" and
    "It's unusual – I'm not sure I should approve it".
  - **Yes → Duo silences Duo Mobile notifications for 20 minutes.** The user can still approve inside the app.
  - The report also revokes remembered-device sessions.
  - [official + 2nd]
- **Risk-Based Factor Selection.** Duo detects **push harassment** (one user targeted), **push spray** (many users)
  and **user-marked fraud**. It then requires Verified Push or a stronger factor "until the user completes one secure
  authentication". Plain push is blocked during that step-up. [official duo.com/docs/risk-based-auth]
- **Location.** "Approximate location based on our geographic IP address mapping provider". VPNs, proxies and iCloud
  Private Relay affect it. The IP is **not shown** to the user; only admins see it. [official help 7366]
- **Lock-screen actions.** A long-press on the notification gives Approve / Deny, and both **require
  passcode/biometric**. Tapping the body opens the full request screen. [official]
- **App structure (4.x).** A list of **account cards**.
  - Tapping a card shows a passcode with a 30 s countdown. Search appears at 3 or more accounts.
  - Refresh by pull-down or a refresh icon (reopening the app also checks for pending pushes).
  - Landscape mode with compact cards. "Move / Rename / Delete" in a menu.
  - Appearance: Light / Dark / Auto.
  - 4.0 (Oct 2021) was redesigned for accessibility: Dynamic Type, landscape, contrast. Duo's research found that
    "most Duo users only use a single authentication method" and that account management was hard to find.
  - [official + 2nd]
- **Usability numbers (DuoLungo, 2,559 users at UC Irvine).** A push adds about **7.8 s**. **4.35%** of attempts
  fail because the Duo step is not completed. SUS = **70** ("good", but "somewhat annoying"). Friction was worst
  when in-notification buttons did not work. [paper, arXiv 2602.01489]
- **Learn:** intent-worded deny; one "suspicious?" follow-up; mute after a report; step-up after harassment;
  biometric for every action. **Avoid:** green/red as the only signal (it fails for colour-blind users and RTL).

### 1.4 Google: "Trying to sign in?" prompts (Android, Gmail and Google apps on iOS)

- **Hierarchy.** Title **"Trying to sign in?"**. Shows **device, location and time** of the attempt. Buttons:
  **"Yes, it's me"** / **"No, don't allow"**. [official support.google.com/accounts/answer/7026266 + 2nd]
- **Number tap.** "If we notice something different about how you sign in, like your location", the phone shows
  **three buttons, each with a two-digit number**, and the user taps the one shown on the computer. As Google learns
  the user's usual devices it "may drop the numbers match game". In short: **friction only when the context is new.**
  [official + 2nd PCWorld]
- **Expiry.** "Request Expired". "If your phone shows an expired or timed out prompt, there was an unsuccessful
  attempt to sign in." [official]
- **History.** The Security page has a "Recent security activity" panel. **Empty state: "No security activity or
  alerts in the last 28 days."** Each alert shows device type, time and location, with **"Yes"** / **"No, secure
  account"**. Reviewing an event offers **"No, it wasn't me"**, which signs out all other devices. The "Your devices"
  panel is labelled "Where you're signed in" and shows each device with location, OS and last used. [official + 2nd]
- **Learn:** short question title; risk-adaptive number tap; a calm, dated empty state; one-tap "secure account".
  **Note:** Google's 3-option pick works for numbers the user reads in that moment. For *fingerprint phrases*,
  research says compare-and-*select* backfires (§2.2).

### 1.5 Apple Account two-factor (trusted-device prompt)

- **Hierarchy.** A system alert: "Your Apple Account is being used to sign in on a device near [City]", over a
  **map of the approximate location**. Buttons: **Don't Allow** / **Allow**.
  - **Allow does not finish the sign-in.** It reveals a **6-digit verification code** that the user types on the
    new device.
  - That is a two-step "approve, then copy". The user moves the code, so approving on the trusted device alone is
    never enough.
  - [official support.apple.com/102606, personal-safety guide]
- **Location honesty.** "This location is based on the new device's IP address and might reflect the network that
  it's connected to, rather than the exact physical location." "If you know that you're the person trying to sign in
  but don't recognize the location, you can still tap Allow." [official]
- **Deny follow-up.** Advice to change the password and review the device list. The personal-safety guide suggests
  taking a screenshot of the notification before dismissing it. [official]
- **HIG on alerts** (applies to our Approve/Deny):
  - "If you want to encourage people to read an alert and not just automatically press Return to dismiss it,
    **avoid making any button the default button**."
  - "Place the button people are most likely to choose on the trailing side in a row … Cancel buttons are typically
    on the leading side of a row or at the bottom of a stack."
  - Use verbs, not OK/Yes/No.
  - [official HIG Alerts]
- **HIG on Live Activities:** "Avoid displaying sensitive information … display an innocuous summary and let people
  tap the Live Activity to view the sensitive information in your app." Alert only for essential updates. End the
  activity immediately when the task ends. [official HIG Live Activities]
- **Learn:** approval is bound to a code the user carries across; an explicit "approximate" label; no default
  button when reading matters. **Avoid:** a map as the hero element without the caveat.

### 1.6 Bitwarden: "Log in with device" approval (the protocol VaultApprover implements)

Read from `bitwarden/android` main: `LoginApprovalScreen.kt`, `PendingRequestsScreen.kt`, `strings.xml`. [code]

- **Approval screen, in order:**
  1. Top bar **"Access requested"** with a close (X) button.
  2. Centered title **"Are you trying to access your account?"**
  3. **"Access attempt by {email} on {server domain}"**. This tells the user which account and which server.
  4. Grouped card: **"Fingerprint phrase"** label, then the phrase in a monospaced "sensitive info" style in a
     distinct accent colour; then rows **"Device type"**, **"IP address"**, **"Time"**.
  5. A filled **"Confirm access"** on top, then an outlined **"Deny access"** below it, both full width.
- **Notice:** Bitwarden puts the **filled Approve first**, above Deny. That goes against VaultApprover's rule that
  Approve is never the default or first focus, and against the HIG advice above.
- **Pending list.** Title "Pending access requests". Rows show fingerprint phrase, platform and timestamp.
  Pull-to-refresh. A bottom **"Decline all requests"** button asks "Are you sure you want to decline all pending
  login requests?". **Empty state: "No pending requests".** Other strings: "Access request has already expired.",
  "Access denied".
- **Requesting side copy:** "Make sure the Fingerprint phrase matches the one below before approving." and
  "Resend notification".
- **Devices list (newer).** Platform rows ("Mobile - iOS", "Extension - Firefox"). Labels **"Current session"**,
  **"Pending request"/"Request pending"**, **"Trusted"**, **"First login: …"**, **"Recently active: …"**. Time
  buckets: **Today / Past 7 days / Past 14 days / Past 30 days / Over 30 days ago**. [code + official manage-devices]
- **Where approvals live.** Settings → Account security → Pending login requests (or Devices). A community thread
  (2024) calls this "fiddly" and asks for an inbox icon with a **pending count** in the top bar. Users also report
  that the notification arrives only when the app is opened (iOS), and that the client times out while they verify
  ("extend by ~20 s"). [2nd forum]
- **Expiry.** Bitwarden cloud: requests expire after **15 min**; the browser extension waits about 2 min. (Project
  note: Vaultwarden uses about a 5-minute window.) The fingerprint is **per request**, not the account fingerprint.
  [official]
- **Learn:** account@server line; grouped detail card; "Decline all"; the time-bucket vocabulary.
  **Avoid:** Approve as the filled first button; approvals buried in Settings; a phrase in small type in a row.

### 1.7 1Password

- **New-device approval.**
  - QR sign-in: "Set up another device…" on the trusted device; scan; **"select the number on your other device
    that matches the one on your new device"**; approve.
  - SSO flow: a pop-up **"New app or browser found"**, or **Manage Account → "Pending Sign-ins" → View →
    "Transfer key"**, then a verification code entered on the new device.
  - The QR code "does not contain any secrets, so it's resistant to screenshots and over-the-shoulder scans".
  - [official + 2nd]
- **Wording lesson.** The button names the *consequence*: "Transfer key", not "Approve".
- **Navigation (v8 mobile).** A bottom bar with **Home, Items, Search, Watchtower**.
  - Home is customizable: pinned fields, favorites, recents.
  - Settings moved into a **user/account menu**, not a tab.
  - On iPad the bottom bar is replaced by a **sidebar**.
  - Watchtower is a security dashboard that makes "compromised" status very clear.
  - [2nd: 9to5Mac, iMore, 1Password Community EA #9]
- **Learn:** consequence-named actions; settings in an account menu, not a tab; sidebar instead of a tab bar on large
  screens (→ Duo inner screen).

### 1.8 Proton (Pass / Account)

- **Sign-in on a new device** goes the other way. The trusted ("origin") device chooses **"Sign in on another
  device" → "Scan QR code"** and scans the code on the new device. Nothing is pushed, so there is nothing to
  fatigue the user with. The origin device shows a confirmation afterwards. [official proton.me/support/qr-code-sign-in]
- **Requirement:** "your device must have a screen lock set up … If your device doesn't have a screen lock
  configured, the QR code sign-in option won't be available." [official]
- **Pass navigation** (2nd, reviews and UserVoice): the main tab is all items plus pinned items. Users complain that
  filters are buried in the Profile/Settings tab and that the home sort is not persistent. **Lesson: do not hide the
  main filter in Settings.**
- **Learn:** a hard requirement for device lock, and user-initiated scanning as a "pull, not push" mental model.

### 1.9 Authy (Twilio)

- Authy Android redesign (beta, about Dec 2023): the red top bar is gone in favour of a calm grey design, with
  **list/grid tabs** and a floating add button. The list shows **all codes at once**, and reviewers flagged that as
  **shoulder-surfing exposure**. iOS reviews in 2024 complained about oversized icons, lost list view and no
  reordering. [2nd: Android Police, AndroidGuys, App Store]
- **Learn (for PIN tools):** hidden-by-default secrets with reveal-one-at-a-time. A redesign that removes dense
  views and user ordering angers power users.

### 1.10 Yubico Authenticator 7.x (Flutter, like VaultApprover)

- **7.0 (May 2024)** added a **Home screen with device information**, customization (per-key **custom name and
  colour**) and factory reset. Then search, pinned accounts and a systray.
- **Responsive layouts:**
  - 6.4: "new UI layouts for wider windows to better utilize screen space"
  - 7.1: **grid views**, and a **right sidebar** that can be shown or hidden
  - 7.4: Android landscape support and a **navigation drawer**
  - 7.3: theme colours retuned for contrast (a11y)
  - 7.5 (Oct 2026): new typography, icons and colour scheme
  - [official release notes]
- NFC flows: an "NFC tap" UI with instructions for restricted devices. **PIN complexity info is shown on Home.**
  [official]
- **Learn (for YubiKey PIN/PUK tool and Duo inner):** device-context header + task panes; list-detail with a
  sidebar you can hide on wide screens; the per-device accent colour as identity.

---

## 2. Cross-cutting research findings

### 2.1 Push approval is weak when requests are concurrent (Jubur, Shrestha, Saxena, Prakash, ASIA CCS 2021) [paper]

- **HIENA attack.** The attacker logs in a moment after the victim, so two near-identical notifications arrive.
- **Attack success rates:**
  - **68.2%** when the attacker's info (city, etc.) differs
  - **98.7%** when the victim's city is spoofed (no different from benign acceptance, p=0.285)
  - **90–97%** if the attack is repeated 2–3 times
- Benign success was about 98% regardless of **Approve-left vs Approve-right**. Button side did not change benign
  accuracy.
- **60.6%** of participants answered **from the notification itself**, not from the full screen.
- Many participants put multiple notifications down to a "system glitch". Only a few always checked the details.
- The authors expect "compare code, then confirm" to be weak too, because "users are ill-equipped" for that task
  when rushed or habituated.
- **Implication:** when ≥2 requests are pending, or a new one arrives within seconds of another, show them
  **together** and force a real comparison or copy step. Never offer approve from the notification.

### 2.2 Fingerprint comparison (Tan, Bauer, Bonneau, Cranor, Thomas, Ur, CHI 2017; 661 participants) [paper]

- Attackers can produce fingerprints that are *similar but not equal*. Attack success ranged from **6%** (best
  configuration) to **72%** (worst).
- After many matching comparisons, "most participants refined their strategy to **compare only selected parts** of
  fingerprints", and missed attacks as a result. Time pressure and stress made this worse.
- **Compare-and-select** (pick the matching one from several options) "should be strongly discouraged" for
  fingerprints. Over time it "trains users that one of the options is always correct".
- Textual non-hex representations (words, sentences) are promising for usability. Chunking helps.
- **Implication:**
  - Render all 5 words with **equal visual weight**, chunked (for example 3+2 lines or numbered 1–5), large and
    monospaced.
  - Tell the user to compare **all five**.
  - Do **not** add a decoy picker.
  - A 5-word phrase where only the first and last words are checked gives an attacker much less to brute-force, so
    the layout must not visually favour the first or last word.

### 2.3 Pairing methods (Uzun, Karvonen, Asokan, USEC 2007, and follow-ups) [paper]

- Naive **compare-and-confirm** (Yes/No) took about 15 s and had a **20% fatal error rate**: people pressed Yes
  without reading. A redesigned interface brought it near 0.
- **Copy** (type the value from the other device) "has natural resistance against fatal errors". It is slower but
  seen as more secure and more professional.
- **Implication:** for risky requests only (new IP, previously denied IP, concurrent requests), ask the user to
  **type word N** (N random) from the phrase on the signing-in screen. The app already knows the phrase, so this
  needs **no server change**. It is the same idea as Microsoft's number entry and Duo Verified Push.

### 2.4 CISA (Oct 2022) [official gov]

- Defines MFA fatigue / "push bombing".
- Recommends **number matching** as the interim mitigation where phishing-resistant MFA is not possible.
- Lists push **without** number matching as a weak setup.
- Best practice: teach users to recognize spam pushes, and **investigate denied pushes**.

### 2.5 DuoLungo usability (UC Irvine, arXiv 2602.01489) [paper]

- About 8 s overhead. 4.35% of attempts fail because the Duo step is not completed. 43.9% of respondents had at
  least one failure.
- Friction peaks when the user must unlock the phone and open the app, or when in-notification buttons fail.
- So speed matters, but only on the *legitimate* path. Keep Touch ID to a single step.

---

## 3. Comparison matrix

| | Title (question) | Shows first | Context shown | Challenge | Approve label | Deny label | After deny | Expiry | History in app |
|---|---|---|---|---|---|---|---|---|---|
| Microsoft | Are you trying to sign in? | account + number field | app name, IP-geo map | type number (always) | YES | NO, IT'S NOT ME | Report → high risk | n/a | no (web: 30 d) |
| Okta | Did you just try to sign in? | app | location, device, time (Review if unusual) | tap number (configurable: high-risk/all) | Yes, It's Me | No, It's Not Me | logged; report via email/dashboard | 5 min | no (web) |
| Duo | Are you logging in to [app]? | app | approx. city, time | Verified Push code 3–6 digits (step-up on harassment) | Approve / Verify | Deny / I'm not logging in | "Was this a suspicious login?" → mute 20 min | short (orgs cite 60 s) | no (admin log) |
| Google | Trying to sign in? | question | device, location, time | tap 1 of 3 numbers when context is new | Yes, it's me | No, don't allow | secure account flow | "Request Expired" | web: 28 d |
| Apple | Sign-in requested (system alert) | map + "near [City]" | approx. location | Allow → show 6-digit code to copy | Allow | Don't Allow | change password, review devices | n/a | device list |
| Bitwarden | Are you trying to access your account? | account@server | phrase, device type, IP, time | visual phrase compare | Confirm access (filled, first) | Deny access (outlined) | — | 15 min (cloud) | Devices list w/ time buckets |
| 1Password | New app or browser found | device | — | select matching number (QR flow) | Transfer key | — | — | — | Pending Sign-ins |

---

## 4. Implications for VaultApprover (design recommendations, inferred from the above)

### 4.1 The approval screen (one request)

- **Order:**
  1. A question title: EN "Is this you signing in?" / RU «Это вы входите?»
  2. Account line: `email · server host`
  3. **Phrase card as the hero**: 5 words, monospaced, numbered or chunked, equal weight, high contrast, the label
     "Compare all 5 words with the screen you're signing in on"
  4. Context rows: device (type icon + name), IP + **trust chip**, requested "2 min ago"
  5. Expiry countdown, shown as text, not only as a ring
  6. Actions
- **Trust chip from local history** (honest, no geo lookup):
  - neutral "Seen before · approved 4×"
  - caution "New IP · first request"
  - danger "Denied here before"
  - Always use **icon + text**, never colour alone. If a geo lookup is ever added, label it "approximate" (Apple,
    Duo and Microsoft all do).
- **Actions:**
  - Two buttons in a row: **Deny on the leading side, Approve on the trailing side.** This matches Microsoft, Duo,
    Google and Apple and the HIG row rule, and mirrors correctly in RTL.
  - Or stacked with **Deny on top**. Do not copy Bitwarden's filled-Approve-first.
  - **No default button**, and the initial a11y focus goes to the title or the phrase.
  - Approve reads **"Approve with Touch ID"** (fingerprint glyph). Deny reads **"Not me — deny"**, which states
    intent like Okta/Microsoft/Duo.
  - Keep the 500 ms post-layout guard, and disable Approve while the screen is captured or mirrored.
- **Risk-adaptive step** (new IP, denied-before, or ≥2 pending): before Approve unlocks, show "Type word 3 from the
  other screen" (copy method; the word position is random). Low-risk known IPs skip it, as Google does after it
  learns the user's devices.
- **Gone or expired:** "This request is no longer pending" with no buttons. This matches Bitwarden's "Access
  request has already expired." and Google's "Request Expired".

### 4.2 Several requests at once (HIENA defence)

- Show a banner: "2 sign-in requests at the same time — only one can be yours" (RU «2 запроса одновременно —
  ваш только один»).
- Show the requests side by side or stacked, with their phrases visible together. The copy step is required.
- "Deny all" is available (Bitwarden pattern).

### 4.3 After a deny

- Ask one question: "Did someone else try to sign in?" — **Yes, it wasn't me** / **I just made a mistake**.
- "Yes" leads to an action card:
  - change the master password
  - deauthorize sessions (Bitwarden web)
  - review devices
  - optionally **mute request notifications for 20 min** (Duo pattern; requests still appear in the app)
- Repeated denies (for example 3 in 10 min) put a persistent "Someone may be trying to get in" card on Home
  (Duo harassment pattern, done locally).

### 4.4 Home / navigation (information architecture)

- VaultApprover's main job is to approve. Reference approvers (Duo, Okta, Microsoft) make **Home the request inbox**:
  - a status hero that reads "All clear · listening to vault.example" with the last-check time
  - pending request cards above everything
  - settings behind an account/gear button (1Password puts settings in the account menu, not a tab)
- **PIN tools** are a different tool, so they deserve their own top-level destination.
- **History** can be a second destination, or the lower part of Home ("Recent").
- **Avoid:** Bitwarden-style burying, and over-designed tab chrome (the owner rejected the glass top bar with text
  tabs and the segmented control).
- **Pending count is always visible** (forum request to Bitwarden): a badge, the app icon badge, the Live Activity
  count.

### 4.5 History

- Group by **Today / Yesterday / Earlier this week / Older** (Bitwarden time-bucket vocabulary).
- Row: outcome glyph + word (Approved / Denied / Expired), device, IP + trust chip, time.
- Filter chips: All / Approved / Denied / Expired.
- A "Places" or "IPs" summary turns history into the trust signal ("approved 4× from this IP").
- Each row has "This wasn't me" → the same action card as §4.3 (pattern from the Microsoft, Google and Okta web pages).

### 4.6 Empty states

- Calm and dated, like Google's "No security activity or alerts in the last 28 days".
- Proposed copy: "No pending requests · checked 12 s ago". Add one line on how requests arrive ("Start 'Log in with
  device' on your computer"). No large illustration.

### 4.7 Notifications / Lock Screen / Live Activity / Control

- The notification only *opens* the request. **No Approve action in the notification**: 60.6% of people answer from
  the notification body (HIENA). Microsoft also dropped watch approval.
- Live Activity: count + time left only (HIG: innocuous summary). End it as soon as no request is pending.
- Microsoft-style suppression: for a denied-before IP, do not pop a banner. Show the request in the app only (optional).

### 4.8 iPhone Duo mapping (inference)

- **Outer (≈375 pt content plus a 91 pt right system bar):** same as the phone. The request takes the full screen.
  Actions sit low, in the thumb zone. No tab bar chrome beyond 2–3 items.
- **Inner, landscape:** **list-detail.** The left half is the inbox and history, the right half is the verify pane,
  and the right half *is* the pane (owner feedback). This follows 1Password iPad (sidebar replaces tabs) and Yubico 7
  (wide layouts, a sidebar you can hide). Keep controls 20 pt clear of the fold.
- **Tabletop:** top half shows the phrase, readable from an angle next to the laptop being signed in. Bottom half
  holds the Deny / Approve controls and the copy-word field.
- **PIN tools on inner:** inputs on the left, result on the right (Yubico "device context + task pane").

### 4.9 PIN tools

- Values hidden by default, revealed one at a time (Authy shoulder-surfing lesson). Wiped on background.
- The YubiKey tool shows a device-context header, like Yubico's Home with device info and per-key colour.

---

## 5. Anti-patterns to avoid (seen in the references)

1. A filled Approve as the first or primary button (Bitwarden) or as any default button (HIG).
2. One-tap approve from a notification, watch or lock screen with no challenge (the HIENA and fatigue research; Microsoft dropped the watch).
3. A map or city shown as fact. Always say "approximate", or prefer "seen before" history.
4. A decoy "pick the matching phrase" picker (Tan et al.: compare-and-select backfires for fingerprints).
5. Phrase typography that lets users compare only the first or last word: small type, inline, one word highlighted.
6. Approvals buried in Settings (Bitwarden complaint). Filters buried in Settings (Proton complaint).
7. Confirmation overlays that hide a newer live request (Okta review).
8. Red/green as the only meaning carrier. Generic "OK" / "Yes" / "No" labels (HIG).
9. Alarm styling on every new IP. Escalate in steps (neutral → caution → danger) to avoid habituation.
10. Secrets in the Live Activity, widget or Control (HIG). Showing all PIN values at once (Authy).

## 6. Not verified / open

- The exact current Google button order (left/right) and full-screen layout. Sources only confirm the labels.
- Duo's current timestamp field on the push screen, and the exact 4.x layout beyond the "Are you logging in to [app]?" header.
- The full text of the MobiCom 2023 "Breaking Mobile Notification-based Authentication" paper (HTTP 403). Not read.
- Okta has no in-app "report" button; reporting is via email/dashboard. No vendor-side rate-limit numbers were found
  (Duo gives no thresholds).

---

## Sources

**Microsoft**
- Number matching: https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-number-match
- Additional context (app name, location): https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-additional-context
- Report suspicious activity → high risk: https://learn.microsoft.com/en-us/entra/identity/authentication/howto-mfa-mfasettings
- App UI strings (screenshots): https://services.hennepintech.edu/TDClient/2199/Portal/KB/Article/143413/Microsoft-Authenticator-Number-Matching-for-Office-365-Services
- No in-app log, mysignins: https://learn.microsoft.com/en-us/answers/questions/5941924/microsoft-authenticator-keeps-sending-unexpected-s
- Suppression of risky notifications: https://www.helpnetsecurity.com/2023/11/08/microsoft-authenticator-suspicious-notifications/ ; https://www.thurrott.com/microsoft/292446/microsoft-quietly-improved-authenticator-security-to-thwart-mfa-fatigue-attacks
- Report flow after "No, it's not me": https://dpatyk.com/en/blog/reporting-suspicious-mfa-requests-in-microsoft-365/
- 2026 UI refresh: https://www.heise.de/en/news/Microsoft-refreshes-Authenticator-s-interface-11498408.html
- Location imprecision: https://ecu.teamdynamix.com/TDClient/1409/Portal/KB/Article/67724/Overview-Authenticator-App-Number-Matching
- Recent activity page: https://learn.microsoft.com/en-us/answers/questions/5872894/where-do-i-find-my-account-activity-page

**Okta**
- Admin config: https://help.okta.com/en-us/content/topics/mobile/ov-admin-config.htm
- iOS sign-in: https://help.okta.com/eu/en-us/content/topics/end-user/ov-sign-in-ios.htm
- Android sign-in: https://help.okta.com/eu/en-us/content/topics/end-user/ov-sign-in-android.htm
- Review flow: https://kb.parkland.edu/page.php?id=104219
- Risk triggers: https://www3.nyit.edu/its/remote_instructions_okta_verify
- Check location: https://oit.williams.edu/announcements/dont-let-hackers-in-verify-the-location-on-your-okta-push/
- "This wasn't me": https://help.okta.com/oie/en-us/content/topics/itp/detections-this-wasnt-me.htm
- Suspicious activity reporting: https://help.okta.com/en-us/content/topics/security/suspicious-activity-reporting.htm

**Duo**
- iPhone guide: https://guide.duo.com/iphone
- Risk-based authentication: https://duo.com/docs/risk-based-auth
- Policy: https://duo.com/docs/policy
- Verified Duo Push blog: https://duo.com/blog/verified-duo-push-makes-mfa-more-secure
- Universal Prompt project: https://duo.com/blog/easier-more-effective-mfa-for-all-the-duo-universal-prompt-project
- Inaccurate location: https://help.duo.com/s/article/7366?language=en_US
- When to deny: https://it.cornell.edu/twostep/when-deny-two-step-login-request
- Duo Push login: https://it.cornell.edu/twostep/log-using-duo-push-two-step-login
- UCSF quick start (screenshots): https://sfch.ucsfhealth.org/sites/chn.ucsfhealth.org/files/2024-07/Duo-Multi-factor-Authentication-QSG.pdf
- Northwestern 4.0 notes: https://www.it.northwestern.edu/about/news-events/2021/duo-app-and-prompt-changes.html
- Duo Mobile 4.0 admin guide: https://help.duo.com/s/article/7000?language=en_US

**Google**
- Sign-in prompts: https://support.google.com/accounts/answer/7026266
- Security alerts: https://support.google.com/accounts/answer/2590353
- Compromised account: https://support.google.com/accounts/answer/6294825
- Number tap (PCWorld): https://www.pcworld.com/article/416053/forget-your-google-password-and-sign-in-with-your-phone.html

**Apple**
- Verification code sign-in: https://support.apple.com/en-us/102606
- Reject unknown sign-in attempts: https://support.apple.com/en-gb/guide/personal-safety/ipsf8e72746b/web
- Two-factor authentication: https://support.apple.com/en-us/102660
- HIG Alerts: https://developer.apple.com/design/human-interface-guidelines/alerts
- HIG Live Activities: https://developer.apple.com/design/human-interface-guidelines/live-activities

**Bitwarden**
- Log in with device: https://bitwarden.com/help/log-in-with-device/
- Add a trusted device: https://bitwarden.com/help/add-a-trusted-device/
- Manage devices: https://bitwarden.com/help/manage-devices/
- Android source, approval screen: https://github.com/bitwarden/android/blob/main/app/src/main/kotlin/com/x8bit/bitwarden/ui/platform/feature/settings/accountsecurity/loginapproval/LoginApprovalScreen.kt
- Android source, pending requests: https://github.com/bitwarden/android/blob/main/app/src/main/kotlin/com/x8bit/bitwarden/ui/platform/feature/settings/accountsecurity/pendingrequests/PendingRequestsScreen.kt
- Android strings: https://github.com/bitwarden/android/blob/main/ui/src/main/res/values/strings.xml
- Forum, pending requests hard to find: https://community.bitwarden.com/t/pending-login-requests-should-be-easier-to-find/65279
- Forum, timeout feedback: https://community.bitwarden.com/t/have-you-tried-out-the-new-login-with-device-functionality/47180
- Forum, iOS notifications: https://community.bitwarden.com/t/i-dont-receive-login-with-device-notifications-on-ios-unless-i-open-the-bitwarden-app/47357
- 2022 launch coverage: https://www.ghacks.net/2022/12/07/bitwardens-passwordless-authentication-method-lets-you-log-into-your-web-vault-using-the-mobile-app/

**1Password**
- SSO linked apps and browsers: https://support.1password.com/sso-linked-apps-browsers/
- QR setup guide: https://sdfoundation.happyfox.com/kb/article/167-set-up-1password-on-a-new-device-using-qr-code/?section_id=33
- 1Password 8 for iOS: https://9to5mac.com/2022/08/09/1password-8-launches-for-ios/
- Early Access #9: https://www.1password.community/1password-at-home-31/early-access-9-2763

**Proton**
- QR code sign-in: https://proton.me/support/qr-code-sign-in
- Pass home screen request: https://protonmail.uservoice.com/forums/953584-proton-pass/suggestions/46874512-change-default-home-screen-arrangement

**Authy**
- Android redesign: https://www.androidpolice.com/authy-favorite-authenticator-app-huge-ui-update/
- List view concern: https://androidguys.com/news/authy-android-beta-gets-new-design-adds-an-improved-list-view/

**Yubico**
- Release notes: https://developers.yubico.com/yubioath-flutter/Release_Notes.html
- Yubico Authenticator 7 announcement: https://www.yubico.com/blog/empowering-enterprise-security-at-scale-with-new-product-innovations-yubikey-5-7-and-yubico-authenticator-7/

**Research and government**
- Jubur et al., ASIA CCS 2021, https://doi.org/10.1145/3433210.3453084 (PDF: https://nsaxena.engr.tamu.edu/wp-content/uploads/sites/238/2023/10/3433210.3453084.pdf)
- Tan et al., CHI 2017: https://joshktan.com/papers/chi17.pdf
- Uzun et al., USEC 2007: https://sprout.ics.uci.edu/pubs/usability_analysis_method.pdf
- DuoLungo: https://arxiv.org/abs/2602.01489
- CISA number matching fact sheet: https://www.cisa.gov/sites/default/files/publications/fact-sheet-implement-number-matching-in-mfa-applications-508c.pdf
- MobiCom 2023 (not read): https://dl.acm.org/doi/10.1145/3570361.3613273
