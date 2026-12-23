import 'package:flutter/foundation.dart';

/// Demo-mode flags, kept in a leaf library (no provider imports) so any file —
/// including app.dart — can read them without an import cycle.

/// Compile-time demo mode for App Store screenshot capture
/// (`--dart-define=DEMO_MODE=<main|lock|setup|totp|off>`).
const String demoMode =
    String.fromEnvironment('DEMO_MODE', defaultValue: 'off');

bool get isDemoMode => demoMode != 'off';

/// The screenshot pipeline passes --dart-define=DEMO_BANNER=off for store
/// screenshots (no ribbon is drawn any more: the DEMO pill in the Requests
/// header marks the demo, §5.13).
const String _demoBannerFlag = String.fromEnvironment('DEMO_BANNER');

/// Whether [define] (`DEMO_BANNER`) makes this a store-screenshot build:
/// `off`, and only in a compile-time demo build ([demo], `DEMO_MODE` ≠ off),
/// like every other DEMO_* define.
bool storeScreenshotsFor(String define, {required bool demo}) =>
    demo && define.trim().toLowerCase() == 'off';

/// A store-screenshot build (DEMO_MODE set, DEMO_BANNER=off): demo-only
/// controls such as the "add request" button, the setup version line and
/// the PIN tools' "screenshots allowed" banner stay hidden.
bool get storeScreenshotBuild =>
    storeScreenshotsFor(_demoBannerFlag, demo: isDemoMode);

/// Runtime demo toggle for testers: tap the build version on the setup screen
/// five times. Independent of the compile-time screenshot flag, so a normal
/// production build can drop into demo data on demand. A [ValueNotifier] so the
/// DEMO ribbon rebuilds the moment it flips.
final ValueNotifier<bool> demoRuntime = ValueNotifier<bool>(false);

/// True when the app should serve demo fixtures instead of real data — either
/// the compile-time screenshot flag or the runtime tester toggle.
bool get demoActive => isDemoMode || demoRuntime.value;

/// Where a demo build opens (screenshot automation: Maestro cannot drive
/// the iPhone Duo's inner display, so the capture pipeline launches the app
/// already there).
enum DemoStartTab {
  /// Requests (the default anyway); `DEMO_TAB=requests`, or the old name
  /// `vault`.
  vault,

  /// Requests › History.
  history,

  /// The PIN tools.
  pin,

  /// The Settings tab.
  settings,

  /// Requests with Verify of the first waiting request open (the store's
  /// request screen: Maestro cannot tap the Duo's inner display).
  verify,
}

/// `--dart-define=DEMO_TAB=requests|history|pin|settings|verify` (plan
/// RD-29; the old name `vault` stays a synonym of `requests`).
const String _demoTabDefine = String.fromEnvironment('DEMO_TAB');

/// The [DemoStartTab] named by [define] (case-insensitive), only in a
/// compile-time demo build ([demo], `DEMO_MODE` ≠ off): null for a
/// production build, an empty or unknown value. The tester's runtime demo
/// never reads it.
DemoStartTab? demoStartTabFor(String define, {required bool demo}) {
  if (!demo) return null;
  final name = define.trim().toLowerCase();
  if (name == 'requests') return DemoStartTab.vault;
  for (final tab in DemoStartTab.values) {
    if (tab.name == name) return tab;
  }
  return null;
}

/// This build's `DEMO_TAB`, see [demoStartTabFor].
DemoStartTab? get demoStartTab =>
    demoStartTabFor(_demoTabDefine, demo: isDemoMode);

/// The theme a demo build starts in (store screenshots are captured light
/// or dark without touching the app's saved preference).
enum DemoTheme { light, dark, system }

/// `--dart-define=DEMO_THEME=light|dark|system`.
const String _demoThemeDefine = String.fromEnvironment('DEMO_THEME');

/// The [DemoTheme] named by [define] (case-insensitive), only in a
/// compile-time demo build ([demo], `DEMO_MODE` ≠ off): null for a
/// production build, an empty or unknown value. It wins over a saved theme
/// for that run and is not saved; the tester's runtime demo never reads it.
DemoTheme? demoThemeFor(String define, {required bool demo}) {
  if (!demo) return null;
  final name = define.trim().toLowerCase();
  for (final theme in DemoTheme.values) {
    if (theme.name == name) return theme;
  }
  return null;
}

/// This build's `DEMO_THEME`, see [demoThemeFor].
DemoTheme? get demoTheme => demoThemeFor(_demoThemeDefine, demo: isDemoMode);

/// `--dart-define=DEMO_PIN=fill`.
const String _demoPinDefine = String.fromEnvironment('DEMO_PIN');

/// Whether [define] asks the PIN tools to open filled with the fixed demo
/// inputs below (`fill`, case-insensitive), only in a compile-time demo
/// build ([demo], `DEMO_MODE` ≠ off): false for a production build, an
/// empty or unknown value. The tester's runtime demo never reads it.
///
/// The inputs are typed into the fields as if by hand and nothing more:
/// they are never saved (no vector, no preference, no secure storage), and
/// every wipe clears them like typed ones. What the boards show (DESIGN.md
/// §7, §9 B12–B14, B36, B44):
/// * PIN Shift (B12): base PIN and vector masked, the result **shown**
///   ("4819 0273", Round-trip OK, Encode, 8 digits);
/// * PIN 24 (B13): a 24-word phrase and `github`, the 8-digit PIN hidden;
/// * YubiKey (B14): the two demo serials from the demo phrase (Ledger
///   seed), every value hidden.
bool demoPinFillFor(String define, {required bool demo}) =>
    demo && define.trim().toLowerCase() == 'fill';

/// This build's `DEMO_PIN`, see [demoPinFillFor].
bool get demoPinFill => demoPinFillFor(_demoPinDefine, demo: isDemoMode);

/// `--dart-define=DEMO_VERIFY=typed` (with `DEMO_TAB=verify`).
const String _demoVerifyDefine = String.fromEnvironment('DEMO_VERIFY');

/// Whether [define] asks the Verify that `DEMO_TAB=verify` opens to have
/// its word typed already (`typed`, case-insensitive): the store's request
/// screen then shows the word in place and, past the guard, a live
/// Approve. Only in a compile-time demo build ([demo]); the tester's
/// runtime demo never reads it. Nothing is approved by it.
bool demoVerifyTypedFor(String define, {required bool demo}) =>
    demo && define.trim().toLowerCase() == 'typed';

/// This build's `DEMO_VERIFY`, see [demoVerifyTypedFor].
bool get demoVerifyTyped =>
    demoVerifyTypedFor(_demoVerifyDefine, demo: isDemoMode);

/// PIN Shift's demo base PIN (`DEMO_PIN=fill`). §7 draws the base as
/// "••••" next to an 8-digit vector, but the tool shifts position by
/// position and needs both of the same length ([kDemoShiftVector]): the
/// base is 8 digits too and shows as "•••• ••••".
const String kDemoShiftPin = '30571946';

/// PIN Shift's demo shift vector (`DEMO_PIN=fill`): with [kDemoShiftPin]
/// it encodes to [kDemoShiftResult]. Not a weak vector (no zeros only, no
/// fives only, not the base).
const String kDemoShiftVector = '18629337';

/// The result the PIN Shift demo shows, revealed (§7 "4819 0273"):
/// `shiftPin(kDemoShiftPin, kDemoShiftVector)`.
const String kDemoShiftResult = '48190273';

/// PIN 24's demo seed phrase (`DEMO_PIN=fill`, §7 "seed 24 words"): the
/// public all-zero-entropy 24-word BIP39 test vector, which no real wallet
/// should hold. The YubiKey demo derives its Ledger values from it too.
const String kDemoPin24Seed = 'abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon art';

/// PIN 24's demo nickname (`DEMO_PIN=fill`, §7 / B13).
const String kDemoPin24Nickname = 'github';

/// PIN 24's demo length (`DEMO_PIN=fill`, B13 "PIN · 8 DIGITS"), used for
/// that visit only: the saved length is not changed.
const int kDemoPin24Length = 8;

/// The YubiKey demo's serial list (`DEMO_PIN=fill`, §7 / B14).
const String kDemoYkSerials = '31415926, 27182818';
