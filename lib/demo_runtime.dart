import 'package:flutter/foundation.dart';

/// Demo-mode flags, kept in a leaf library (no provider imports) so any file —
/// including app.dart — can read them without an import cycle.

/// Compile-time demo mode for App Store screenshot capture
/// (`--dart-define=DEMO_MODE=<main|lock|setup|totp|off>`).
const String demoMode =
    String.fromEnvironment('DEMO_MODE', defaultValue: 'off');

bool get isDemoMode => demoMode != 'off';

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
  /// Vault › Pending (the default anyway).
  vault,

  /// Vault › History.
  history,

  /// The PIN tools.
  pin,

  /// Vault with Settings open (the side panel on two-pane windows, the
  /// sheet elsewhere).
  settings,
}

/// `--dart-define=DEMO_TAB=vault|history|pin|settings`.
const String _demoTabDefine = String.fromEnvironment('DEMO_TAB');

/// The [DemoStartTab] named by [define] (case-insensitive), only in a
/// compile-time demo build ([demo], `DEMO_MODE` ≠ off): null for a
/// production build, an empty or unknown value. The tester's runtime demo
/// never reads it.
DemoStartTab? demoStartTabFor(String define, {required bool demo}) {
  if (!demo) return null;
  final name = define.trim().toLowerCase();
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
