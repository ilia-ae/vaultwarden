import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, SystemUiOverlayStyle;
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'debug/duo_probe.dart';
import 'demo_fixtures.dart';
import 'glass.dart';
import 'l10n/app_localizations.dart';
import 'layout/adaptive.dart';
import 'models/settings_snapshot.dart';
import 'models/user_session.dart';
import 'providers/service_providers.dart';
import 'providers/session_provider.dart';
import 'widgets/unlock_shell.dart';
import 'screens/requests_screen.dart';
import 'screens/setup_screen.dart';
import 'services/duo_geometry.dart';
import 'services/link_service.dart';
import 'services/live_activity_service.dart';
import 'services/settings_service.dart';
import 'services/settings_sync.dart';
import 'theme/app_tokens.dart';
import 'utils/external_picker.dart';
import 'widgets/app_background.dart';
import 'widgets/brand_mark.dart';

/// True once Firebase.initializeApp succeeded (set in main). Gates all cloud
/// sync — when false, FirebaseAuth/Firestore are never touched.
bool firebaseReady = false;

/// Floating, rounded, dark translucent SnackBar — same in light and dark so the
/// default Material 3 light bar never jars against the dark theme.
SnackBarThemeData _snackBarTheme(AppTokens t) => SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.shapes.snackBar)),
      ),
      backgroundColor: t.palette.snackBar,
      contentTextStyle:
          TextStyle(color: t.palette.onSnackBar, fontSize: t.text.body),
      elevation: t.elevation.snackBar,
      insetPadding: t.density.snackBarInset,
    );

/// Local settings store. Overridden in main() with a loaded instance; the
/// settings providers below read their initial values from it, and the App
/// widget writes changes back through it.
final settingsServiceProvider = Provider<SettingsService>(
  (_) => throw UnimplementedError('settingsServiceProvider must be overridden'),
);

/// Theme mode: system (default), light, or dark. Persisted locally.
/// A demo build's `DEMO_THEME` (store screenshots) wins for that run.
final themeModeProvider = StateProvider<ThemeMode>(
  (ref) =>
      themeModeForDemo(demoTheme) ??
      ref.watch(settingsServiceProvider).themeMode,
);

/// The app's look (plan STY-03): Night Glass (default), Console or
/// Daylight. Persisted locally and cloud-synced with the theme. A demo
/// build's `DEMO_STYLE` (store screenshots) wins for that run.
final appStyleProvider = StateProvider<AppStyle>(
  (ref) => demoStyle ?? ref.watch(settingsServiceProvider).style,
);

/// The style choices of the Settings "Style" row: their proper names, the
/// same in every language.
const List<({AppStyle value, String label})> kAppStyleOptions = [
  (value: AppStyle.nightGlass, label: 'Night Glass'),
  (value: AppStyle.console, label: 'Console'),
  (value: AppStyle.daylight, label: 'Daylight'),
];

/// The [ThemeMode] for a demo build's `DEMO_THEME`, or null.
ThemeMode? themeModeForDemo(DemoTheme? theme) => switch (theme) {
      DemoTheme.light => ThemeMode.light,
      DemoTheme.dark => ThemeMode.dark,
      DemoTheme.system => ThemeMode.system,
      null => null,
    };

/// The screenshot pipeline passes --dart-define=DEMO_BANNER=off so store
/// screenshots stay clean; every other demo build shows the ribbon.
const String _demoBannerFlag =
    String.fromEnvironment('DEMO_BANNER', defaultValue: 'on');

/// A store-screenshot build (DEMO_BANNER=off): demo-only controls such as
/// the "add request" button stay hidden too.
const bool storeScreenshotBuild = _demoBannerFlag == 'off';

/// Compile-time DEMO_LOCALE override for screenshot capture builds.
///
/// On iOS the simulator's `-AppleLanguages` launch argument changes the
/// app's locale before MaterialApp resolves system default, so the
/// existing pipeline works without recompiling. On Android the
/// equivalent (`adb shell setprop persist.sys.locale` + reboot) doesn't
/// always propagate to Flutter's Window.locale reliably — Flutter caches
/// the value at engine init and post-reboot launches sometimes still
/// see the previous locale. To make per-locale screenshot batches
/// deterministic the capture pipeline rebuilds the APK with
/// `--dart-define=DEMO_LOCALE=<asc-code>` and we honor it here. Empty
/// string falls through to system default (production behavior).
const String _demoLocale =
    String.fromEnvironment('DEMO_LOCALE', defaultValue: '');

/// Parse an ASC-style locale code (en-US, ru, ar-SA, zh-Hans) into a
/// Flutter Locale. Distinguishes 4-letter script subtags (Hans/Hant)
/// from 2-letter region codes.
Locale? _parseAscLocale(String code) {
  if (code.isEmpty) return null;
  final parts = code.split('-');
  if (parts.length == 1) return Locale(parts[0]);
  final second = parts[1];
  if (second.length == 4) {
    return Locale.fromSubtags(languageCode: parts[0], scriptCode: second);
  }
  return Locale(parts[0], second);
}

/// App locale: null = system default; non-null overrides MaterialApp.locale.
/// DEMO_LOCALE (screenshot builds) wins; otherwise the persisted choice.
final localeProvider = StateProvider<Locale?>((ref) {
  if (_demoLocale.isNotEmpty) return _parseAscLocale(_demoLocale);
  return ref.watch(settingsServiceProvider).locale;
});

/// The language choices for [localeProvider], shared by the settings sheet
/// and the setup screen: follow the system, then every supported language
/// in its own name.
List<({Locale? value, String label})> appLanguageOptions(AppLocalizations l) =>
    [
      (value: null, label: l.languageSystem),
      (value: const Locale('en'), label: 'English'),
      (value: const Locale('ru'), label: 'Русский'),
      (value: const Locale('ar'), label: 'العربية'),
      (
        value: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        label: '简体中文'
      ),
    ];

/// Lock timeout in seconds. 0 = immediate, -1 = never. Persisted locally.
/// A stored value outside [kLockTimeoutOptions] reads as 0 (lock at once).
final lockTimeoutProvider = StateProvider<int>(
  (ref) => sanitizeLockTimeout(ref.watch(settingsServiceProvider).lockTimeout),
);

/// Poll interval in seconds for auth request refresh. Persisted locally.
/// Clamped to ≥ 5 s so a corrupt value can never poll in a tight loop (R2).
final pollIntervalProvider = StateProvider<int>(
  (ref) =>
      sanitizePollInterval(ref.watch(settingsServiceProvider).pollInterval),
);

/// Fresh biometrics before every Approve (plan DUO-69; on by default). Deny
/// never asks. Persisted locally, never cloud-synced.
final approveBiometricProvider = StateProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).approveBiometric,
);

/// Wipe the PIN tools when the iPhone Duo is closed (DUO-56; off by
/// default). Persisted locally, never cloud-synced.
final wipePinOnFoldProvider = StateProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).wipePinOnFold,
);

/// Lock the app when the iPhone Duo is closed, whatever the lock timeout
/// (DUO-57; off by default). Persisted locally, never cloud-synced.
final lockOnFoldProvider = StateProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).lockOnFold,
);

/// True only inside the runtime demo's own ProviderContainer (see [App]).
final runtimeDemoScopeProvider = Provider<bool>((_) => false);

/// Whether the app is locked (biometric required before showing content).
/// Starts as true — the very first frame never shows sensitive data.
final isLockedProvider = StateProvider<bool>((_) => true);

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> with WidgetsBindingObserver {
  DateTime? _pausedAt;

  /// The app's navigator. `UnlockShell` only covers the home route, so every
  /// route above it (Settings sheet, dialogs) is closed here: when the app
  /// locks (R6, [_closeRoutesOnLock]) — otherwise it would stay visible and
  /// usable over the lock — and when the session ends
  /// ([_closeRoutesOnSignOut]).
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// App-level messenger: SnackBars that must survive a switch of the home
  /// screen (session ended → setup screen, entering the demo).
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// This App runs inside the runtime demo's container.
  late final bool _inDemoScope = ref.read(runtimeDemoScopeProvider);

  /// The runtime demo's container while the tester demo is on (root App
  /// only). The whole UI then runs in it: a child of the real container
  /// that overrides session, requests, history, lock and user key, so no
  /// demo state can reach the real session or the server, and vice versa
  /// (F7). Settings and services are shared with the parent.
  ProviderContainer? _demoContainer;

  /// Entries from outside the app (plan DUO-58), root App only.
  StreamSubscription<ExternalEntry>? _links;

  /// The Duo bridge whose reports [_stopPhoneClosed] listens to (DUO-57).
  DuoGeometryService? _hingeSource;
  VoidCallback? _stopPhoneClosed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    duoProbeEnabled.addListener(_onDuoProbeChanged);
    if (_inDemoScope) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showDemoNotice());
    } else {
      demoRuntime.addListener(_onRuntimeDemoChanged);
      if (demoRuntime.value) _openDemoContainer();
      _links = ref.read(linkServiceProvider).entries.listen(_onExternalEntry);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    duoProbeEnabled.removeListener(_onDuoProbeChanged);
    unawaited(_links?.cancel());
    _stopPhoneClosed?.call();
    if (!_inDemoScope) demoRuntime.removeListener(_onRuntimeDemoChanged);
    final demo = _demoContainer;
    _demoContainer = null;
    if (demo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => demo.dispose());
    }
    super.dispose();
  }

  void _openDemoContainer() {
    _demoContainer ??= ProviderContainer(
      parent: ProviderScope.containerOf(context, listen: false),
      overrides: runtimeDemoOverrides(),
    );
  }

  /// The diagnostics probe is decided before `runApp` ([initDuoProbe]), so
  /// this normally never fires. If it does, the probe's host comes or goes
  /// around the routes; the navigator keeps its state ([_navigatorKey] is a
  /// global key) and a probe turned off leaves no overlay behind.
  void _onDuoProbeChanged() {
    if (!mounted) return;
    if (!duoProbeEnabled.value) DuoProbe.visible.value = false;
    setState(() {});
  }

  void _onRuntimeDemoChanged() {
    if (!mounted) return;
    if (demoRuntime.value) {
      if (_demoContainer != null) return;
      setState(_openDemoContainer);
      return;
    }
    final demo = _demoContainer;
    if (demo == null) return;
    setState(() => _demoContainer = null);
    // Leaving the demo: the real container starts from a clean slate
    // (nothing in storage is touched, R4). Dispose the demo container once
    // its widgets are gone.
    ref.read(sessionProvider.notifier).resetLiveState();
    WidgetsBinding.instance.addPostFrameCallback((_) => demo.dispose());
  }

  void _showDemoNotice() {
    final messenger = _messengerKey.currentState;
    final context = _messengerKey.currentContext;
    if (messenger == null || context == null) return;
    messenger.showSnackBar(SnackBar(
      content: Text(AppLocalizations.of(context)!.demoModeNotice),
      duration: const Duration(seconds: 3),
    ));
  }

  /// F11/A9: tell the user why they are back on the setup screen.
  void _showSessionEndNotice(SessionEndNotice notice) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final messenger = _messengerKey.currentState;
      final context = _messengerKey.currentContext;
      if (messenger == null || context == null) return;
      final l = AppLocalizations.of(context)!;
      messenger.showSnackBar(SnackBar(
        content: Text(switch (notice) {
          SessionEndNotice.sessionEnded => l.sessionEndedOnServer,
          SessionEndNotice.signedOutByServer => l.signedOutByServer,
        }),
        duration: const Duration(seconds: 8),
      ));
    });
  }

  /// Locks at once, whatever the lock timeout: the key leaves memory, so
  /// only a fresh biometric unlock opens the app again, and every route
  /// above home closes ([_closeRoutesOnLock]). Only for a real signed-in
  /// session; the demo never locks.
  void _lockNow() {
    if (demoActive) return;
    if (ref.read(sessionProvider).valueOrNull == null) return;
    // A resume must not count a pause from before: this lock is final.
    _pausedAt = null;
    ref.read(sessionProvider.notifier).lock();
    ref.read(isLockedProvider.notifier).state = true;
  }

  /// DUO-58: the app was entered from outside (its widget, Live Activity,
  /// control). That always needs a fresh Touch ID, whatever the lock
  /// timeout (even "never"): an entry from outside may come from iPhone
  /// Mirroring on a Mac. It never acts on a request; `pending` only asks
  /// the requests screen to show Vault › Pending once it is unlocked.
  ///
  /// Runs inside the native call, before the scene's `resumed` arrives.
  void _onExternalEntry(ExternalEntry entry) {
    if (demoActive) return;
    _lockNow();
    if (entry.target == ExternalEntryTarget.pending) {
      ref.read(openPendingRequestedProvider.notifier).state = true;
    }
  }

  /// Follows [duo]'s reports for the "lock when the phone is closed"
  /// setting (DUO-57).
  void _watchPhoneClosed(DuoGeometryService duo) {
    if (identical(duo, _hingeSource)) return;
    _stopPhoneClosed?.call();
    _hingeSource = duo;
    _stopPhoneClosed = listenForPhoneClosed(duo.state, _onPhoneClosed);
  }

  /// DUO-57: the user closed the iPhone Duo. With the setting on, that is
  /// a lock — `sessionProvider.lock()`, not just the veil — regardless of
  /// the lock timeout. Off: nothing changes here.
  void _onPhoneClosed() {
    if (!mounted || demoActive || !ref.read(lockOnFoldProvider)) return;
    if (ref.read(sessionProvider).valueOrNull == null) return;
    HapticFeedback.mediumImpact();
    _lockNow();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Demo never locks: testers have no real key to unlock with.
    if (demoActive) return;
    final isLocked = ref.read(isLockedProvider);

    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      // A system file picker backgrounds the app (Android: another
      // activity). Locking now would pop the route waiting for the file.
      if (externalPickerActive) return;
      // Lock immediately when leaving foreground.
      // This runs BEFORE iOS captures the app snapshot, so
      // the snapshot (and the first resumed frame) show LockScreen.
      if (!isLocked) {
        final timeout = ref.read(lockTimeoutProvider);
        if (timeout != -1) {
          _pausedAt ??= DateTime.now();
          ref.read(isLockedProvider.notifier).state = true;
        }
      }
    } else if (state == AppLifecycleState.resumed) {
      // Keychain changes held back while protected data was unavailable
      // (device locked) are written now (SecureStorageService write guard).
      unawaited(ref.read(secureStorageProvider).flushPending());
      final timeout = ref.read(lockTimeoutProvider);
      if (timeout == -1) return; // never-lock mode

      if (_pausedAt != null) {
        final elapsed = DateTime.now().difference(_pausedAt!).inSeconds;
        _pausedAt = null;

        if (elapsed < timeout) {
          // Timeout not reached — unlock without biometric.
          // The key is still in memory; just flip the flag.
          ref.read(isLockedProvider.notifier).state = false;
        } else {
          // Timeout exceeded — clear key, LockScreen will ask for biometric.
          ref.read(sessionProvider.notifier).lock();
        }
      }
      // If _pausedAt == null (e.g. biometric dialog triggered pause/resume),
      // do nothing — LockScreen handles its own flow.
    }
  }

  /// Closes every route above home when the app locks (R6). Only for a real
  /// signed-in session: the setup screen's dialogs (2FA code) must survive a
  /// trip to the authenticator app, demo mode never locks, and a system file
  /// picker must find the route that asked for the file still there.
  void _closeRoutesOnLock() {
    if (demoActive || externalPickerActive) return;
    if (ref.read(sessionProvider).valueOrNull == null) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  /// Logout or a server-ended session (F11, A9): home becomes the setup
  /// screen, so close whatever the old session left above it. Otherwise the
  /// Settings sheet stays open over the setup screen (its "Log out" would
  /// act on a disposed screen) and covers the "session ended" SnackBar.
  void _closeRoutesOnSignOut() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The shared Live Activity (iOS 16.1+, plan DUO-61) follows the real
    // session from here; the demo container shares this instance.
    ref.watch(liveActivityControllerProvider);

    // Runtime tester demo: the whole app runs in the demo's own container.
    final demo = _demoContainer;
    if (demo != null) {
      return UncontrolledProviderScope(container: demo, child: const App());
    }

    ref.listen<bool>(isLockedProvider, (previous, locked) {
      if (locked && previous == false) _closeRoutesOnLock();
    });
    ref.listen<SessionEndNotice?>(sessionEndNoticeProvider, (_, notice) {
      if (notice != null) _showSessionEndNotice(notice);
    });
    ref.listen<AsyncValue<UserSession?>>(sessionProvider, (previous, next) {
      if (previous?.valueOrNull != null &&
          next is AsyncData<UserSession?> &&
          next.value == null) {
        // Back to the initial locked state, so a stale "unlocked" never
        // carries over to the next session.
        _pausedAt = null;
        ref.read(isLockedProvider.notifier).state = true;
        _closeRoutesOnSignOut();
      }
    });

    // Persist settings changes locally. ref.listen fires only on change
    // (not for the loaded initial value), so this never clobbers on startup.
    final settings = ref.read(settingsServiceProvider);
    ref.listen<ThemeMode>(
        themeModeProvider, (_, next) => settings.setThemeMode(next));
    ref.listen<AppStyle>(appStyleProvider, (_, next) {
      // A demo build's DEMO_STYLE is never saved.
      if (demoStyle == null) settings.setStyle(next);
    });
    ref.listen<Locale?>(localeProvider, (_, next) {
      if (_demoLocale.isEmpty) settings.setLocale(next);
    });
    ref.listen<int>(
        lockTimeoutProvider, (_, next) => settings.setLockTimeout(next));
    ref.listen<int>(
        pollIntervalProvider, (_, next) => settings.setPollInterval(next));
    ref.listen<bool>(approveBiometricProvider,
        (_, next) => settings.setApproveBiometric(next));
    ref.listen<bool>(
        wipePinOnFoldProvider, (_, next) => settings.setWipePinOnFold(next));
    ref.listen<bool>(
        lockOnFoldProvider, (_, next) => settings.setLockOnFold(next));

    // Activate two-way cloud sync (no-op until a user signs in).
    if (firebaseReady) {
      ref.watch(settingsSyncCoordinatorProvider);
    }

    final sessionAsync = ref.watch(sessionProvider);
    final themeMode = ref.watch(themeModeProvider);
    final style = ref.watch(appStyleProvider);
    final locale = ref.watch(localeProvider);
    final isLocked = ref.watch(isLockedProvider);
    // The iPhone Duo bridge (null reports everywhere but iOS 27.1+).
    final duo = ref.watch(duoGeometryServiceProvider);
    if (!_inDemoScope) _watchPhoneClosed(duo);

    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) {
        // Status bar style, scene background, adaptive layout and the
        // Duo's fold, see [AppFrame]. The diagnostics probe (DUO_PROBE
        // build or TestFlight, [duoProbeEnabled]) adds its recorder and
        // overlay above every route.
        final content = AppFrame(
          duoGeometry: duo.geometry,
          child: duoProbeEnabled.value
              ? DuoProbeHost(service: duo, child: child!)
              : child!,
        );
        // Ribbon rebuilds live when a tester flips the runtime demo toggle.
        return ValueListenableBuilder<bool>(
          valueListenable: demoRuntime,
          builder: (context, runtimeDemo, _) {
            final showBanner =
                runtimeDemo || (isDemoMode && _demoBannerFlag != 'off');
            if (!showBanner) return content;
            return Banner(
              message: AppLocalizations.of(context)!.demoRibbon,
              location: BannerLocation.topEnd,
              color: AppTokens.of(context).palette.demoRibbon,
              child: content,
            );
          },
        );
      },
      themeMode: themeMode,
      // A new style restyles every route in place: the theme changes, the
      // tree (and its state) stays.
      theme: appTheme(Brightness.light, style: style),
      darkTheme: appTheme(Brightness.dark, style: style),
      highContrastTheme:
          appTheme(Brightness.light, highContrast: true, style: style),
      highContrastDarkTheme:
          appTheme(Brightness.dark, highContrast: true, style: style),
      home: sessionAsync.when(
        data: (session) {
          FlutterNativeSplash.remove();
          if (session == null) return const SetupScreen();
          // Locked: a data-free skeleton sits under the frosted veil; the
          // real screen mounts under FULL blur on unlock, then the veil
          // evaporates (biometric de-blur reveal: Face ID or Touch ID).
          return UnlockShell(
            locked: isLocked,
            child: isLocked ? const LockSkeleton() : const RequestsScreen(),
          );
        },
        loading: () {
          FlutterNativeSplash.remove();
          return const AppLoadingScreen();
        },
        // R4: a keychain read error is not "logged out" — offer a retry
        // instead of the setup screen (where a demo round-trip or a new
        // login would replace the real keys).
        error: (_, __) {
          FlutterNativeSplash.remove();
          return StorageErrorScreen(
            onRetry: () => ref.invalidate(sessionProvider),
            onLogout: () => ref.read(sessionProvider.notifier).logout(),
          );
        },
      ),
    );
  }
}

/// The app's theme for [brightness] in [style]. One definition for the light
/// and dark variants (and for widget tests that need the real dialog, snack
/// bar and app bar styling), built from the style's tokens ([tokensFor]),
/// which it carries as a theme extension ([AppTokens.of]).
///
/// The accent is the style's ([AppPalette.accent]; Night Glass: the system
/// blue, plan DUO-34);
/// [highContrast] picks its Increase Contrast variant (MaterialApp's
/// high-contrast themes).
///
/// The accent rule: the blue is only for the active top tab's underline
/// (and the side rail's indicator, which does the same job) and Approve,
/// which sets it itself ([requestDecisionButtons]). Material would put
/// `primary` on every text, outlined and filled button, on a focused
/// field's border and label and on spinners, so those defaults are neutral
/// here. Blue text would also miss 4.5:1 on the dialog surface (#007AFF on
/// #E6E8EE is 3.28:1, #0A84FF on #272A2F is 3.95:1).
ThemeData appTheme(
  Brightness brightness, {
  bool highContrast = false,
  AppStyle style = AppStyle.nightGlass,
}) {
  final tokens = tokensFor(style, brightness, highContrast: highContrast);
  final cs = tokens.colorScheme;
  final focusedSide = BorderSide(color: cs.onSurface, width: 2);
  // Pill: Material's own stadium (null); rect: the style's corner.
  final buttonShape = tokens.shapes.buttonBorder(tokens.components.buttons);
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    // The AppBackground scene shows through every screen.
    scaffoldBackgroundColor: Colors.transparent,
    fontFamily: tokens.text.uiFamily,
    extensions: [tokens],
    snackBarTheme: _snackBarTheme(tokens),
    // A transparent AppBar would otherwise pick light icons (it reads
    // its see-through colour as dark): white on the light scene.
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemOverlayStyleFor(brightness),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: cs.onSurface,
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: cs.onSurface,
        shape: buttonShape,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: cs.onSurface,
        foregroundColor: cs.surface,
        shape: buttonShape,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: cs.onSurfaceVariant,
    ),
    inputDecorationTheme: InputDecorationTheme(
      // Every app field is outlined with the default radius; a field with
      // its own shape sets its own focusedBorder (PinTextField).
      focusedBorder: OutlineInputBorder(borderSide: focusedSide),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.error)
              ? cs.error
              : states.contains(WidgetState.focused)
                  ? cs.onSurface
                  : cs.onSurfaceVariant,
        ),
      ),
    ),
  );
}

/// What [MaterialApp.builder] puts around every route: the window's
/// [AdaptiveLayout] ([AdaptiveScope], with the Duo bridge's [duoGeometry]),
/// the Duo's fold in [MediaQueryData.displayFeatures] ([DuoDisplayFeatures],
/// so dialogs and sheets keep off it), dialog size limits for the window ([dialogConstraintsFor]),
/// a status bar that matches the theme on every screen — setup,
/// lock and requests alike (an AppBar applies the same style via
/// [appTheme]'s appBarTheme, since its own region wins over this one) — and
/// the scene background under every screen (scaffolds are transparent).
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, this.duoGeometry, required this.child});

  /// The iPhone Duo bridge's reports (plan DUO-29,
  /// [DuoGeometryService.geometry]); null = no bridge.
  final ValueListenable<DuoGeometry?>? duoGeometry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final geometry = duoGeometry;
    if (geometry == null) return _frame(context);
    return DuoDisplayFeatures(
      geometry: geometry,
      child: Builder(builder: _frame),
    );
  }

  Widget _frame(BuildContext context) {
    final theme = Theme.of(context);
    return AdaptiveRoot(
      geometry: duoGeometry,
      child: Theme(
        data: theme.copyWith(
          dialogTheme: theme.dialogTheme.copyWith(
            constraints: dialogConstraintsFor(MediaQuery.sizeOf(context)),
            insetPadding: dialogInsetFor(MediaQuery.sizeOf(context)),
          ),
        ),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemOverlayStyleFor(theme.brightness),
          child: AppBackground(child: child),
        ),
      ),
    );
  }
}

/// The space a dialog keeps from the window's edges: Material's default
/// (40 × 24 pt), but only 12 pt above and below on a short window, where a
/// list dialog (the PIN 24 nickname chooser on the Duo's outer display in
/// landscape) needs every point of height to show three rows.
EdgeInsets dialogInsetFor(Size size) => EdgeInsets.symmetric(
      horizontal: 40,
      vertical: size.height < kSplitMinHeight ? 12 : 24,
    );

/// Dialog size limits for a window of [size]. A tall window (iPhone Duo
/// inner display, iPad) keeps dialogs readable: never wider than
/// [kDialogMaxWidth]. A short one (landscape, the Duo's outer display in
/// landscape) lets them use the width, which saves the height they lack.
/// On a phone in portrait the inset padding already keeps dialogs narrower
/// than the cap, so nothing changes there.
BoxConstraints dialogConstraintsFor(Size size) => BoxConstraints(
      minWidth: 280,
      maxWidth:
          size.height < kSplitMinHeight ? double.infinity : kDialogMaxWidth,
    );

/// Shown while the session is read from the keychain at launch.
class AppLoadingScreen extends StatelessWidget {
  const AppLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kContentMaxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandMark(size: 120),
                const SizedBox(height: 32),
                // Neutral: the accent is kept for Approve.
                CircularProgressIndicator(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      );
}

/// Shown when the session could not be read from the keychain (device
/// locked, keystore unavailable…). Retry re-reads it; "Log out" (confirmed)
/// is the way out when the keychain stays unreadable.
class StorageErrorScreen extends StatelessWidget {
  const StorageErrorScreen({
    super.key,
    required this.onRetry,
    required this.onLogout,
  });

  final VoidCallback onRetry;
  final Future<void> Function() onLogout;

  Future<void> _confirmLogout(BuildContext context) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.logoutTitle),
        content: Text(l.logoutConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.logout),
          ),
        ],
      ),
    );
    if (confirmed == true) await onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          // ≤ 560 pt on a wide window (iPhone Duo inner display, iPad); the
          // cap never bites on a phone in portrait.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kContentMaxWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_reset_outlined,
                    size: 64,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l.storageErrorTitle,
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.storageErrorMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    identifier: 'btn_storage_retry',
                    child: FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: Text(l.retry),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    identifier: 'btn_storage_logout',
                    child: TextButton(
                      onPressed: () => _confirmLogout(context),
                      child: Text(l.logout),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
