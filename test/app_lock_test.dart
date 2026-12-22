// R6: when the app locks, every route above home (dialogs, sheets) closes —
// but only for a real signed-in session, never in demo mode, never on the
// setup screen and never while a system file picker is open. Logout resets
// the lock flag.
//
// On the "Cover & Signal" shell (DESIGN.md §5.19, §8; security rule: "a lock
// closes every route and view"): the shell's own overlays — action sheets,
// alerts, menus, the decision sheets — close with the lock and confirm
// nothing, and every view closes too: the next unlock starts on Requests.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/requests/history_views.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/utils/external_picker.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui/ui_harness.dart';

final _session = UserSession(
  email: 'user@example.com',
  serverUrl: 'https://vault.example.com',
  accessToken: 'access',
  refreshToken: 'refresh',
  accessTokenExpiry: DateTime(2100),
);

class _FakeStorage extends SecureStorageService {
  _FakeStorage(this.session);

  UserSession? session;

  @override
  Future<UserSession?> loadSession() async => session;

  @override
  Future<void> clearSessionData({
    bool keepTwoFactorRemember = false,
    UserSession? session,
  }) async =>
      this.session = null;

  @override
  Future<void> clearAll({bool keepDeviceId = true}) async => session = null;
}

class _NoBiometrics extends BiometricService {
  @override
  Future<bool> isAvailable() async => false;
}

class _NoNetworkRequests extends AuthRequestsNotifier {
  @override
  Future<List<AuthRequest>> build() async => const [];

  @override
  void resume() {}

  @override
  void pause() {}
}

const _dialogText = 'probe dialog';

void _resetLifecycleOnTearDown(WidgetTester tester) =>
    addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required UserSession? session,
}) async {
  final settings = SettingsService(await SharedPreferences.getInstance());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(settings),
      secureStorageProvider.overrideWithValue(_FakeStorage(session)),
      biometricServiceProvider.overrideWithValue(_NoBiometrics()),
      authRequestsProvider.overrideWith(_NoNetworkRequests.new),
    ],
    child: const App(),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

Future<void> _unlock(WidgetTester tester, ProviderContainer container) async {
  container.read(isLockedProvider.notifier).state = false;
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void _openDialog(WidgetTester tester, Type over) {
  showDialog<void>(
    context: tester.element(find.byType(over)),
    builder: (_) => const AlertDialog(content: Text(_dialogText)),
  );
}

// ── The shell with requests, history and scripted biometrics ──

class _Shell {
  _Shell(this.h, this.spy, this.bio);

  final Harness h;
  final SpyRequests spy;
  final UiBio bio;

  ProviderContainer get c => h.container;
  bool get locked => c.read(isLockedProvider);
  HomeNav get nav => c.read(homeNavProvider);
  HomeNavNotifier get navigator => c.read(homeNavProvider.notifier);
}

/// The App on an iPhone window, signed in and unlocked, with [requests]
/// waiting (default: two, `r1` and `r2`: with exactly one, §8.1 opens its
/// Verify on every open event) and [history] answered.
Future<_Shell> _pumpShellApp(
  WidgetTester tester, {
  List<AuthRequest>? requests,
  List<HistoryEntry> history = const [],
  Map<String, Object> prefs = const {},
}) async {
  tester.view.physicalSize = phone.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
      top: phone.padding.top * 3, bottom: phone.padding.bottom * 3);
  addTearDown(tester.view.reset);
  _resetLifecycleOnTearDown(tester);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  mockPrivacyChannel(tester);
  final spy = SpyRequests(requests ??
      [pendingRequest('r1'), pendingRequest('r2', ip: '192.0.2.50')]);
  final bio = UiBio();
  final h = await Harness.create(prefs: prefs, overrides: [
    biometricServiceProvider.overrideWithValue(bio),
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(history)),
  ]);
  await h.signIn();
  await tester.pumpWidget(
    UncontrolledProviderScope(container: h.container, child: const App()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  expect(find.byType(HomeShell), findsOneWidget);
  return _Shell(h, spy, bio);
}

Future<void> _finish(WidgetTester tester, _Shell shell) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  shell.h.dispose();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(byId('btn_open_settings'));
  await _settle(tester);
}

Future<void> _scrollSettingsTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200,
      // On Stand / Desk the list is two scroll views, above and below the
      // fold band (R8); Log out is in the lower one.
      scrollable: find
          .descendant(
              of: find.byType(SettingsRootView),
              matching: find.byType(Scrollable))
          .last);
  await tester.pump();
}

/// Opens Verify of the first request and denies it (after the guard).
Future<void> _denyFirst(WidgetTester tester, _Shell shell) async {
  await tester.tap(byId('request_row_0'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  expect(find.byType(VerifyView), findsOneWidget);
  await tester.tap(byId('btn_deny'));
  await _settle(tester);
  expect(shell.spy.denied, hasLength(1));
}

/// One overlay of the shell: how to open it, something inside it, and what
/// must still hold once a lock closed it (nothing was confirmed).
typedef _Overlay = ({
  String name,
  int requests,
  Future<Finder> Function(WidgetTester tester, _Shell shell) open,
  void Function(_Shell shell) unchanged,
});

final List<_Overlay> _overlays = [
  (
    name: 'the "Log out?" action sheet',
    requests: 2,
    open: (tester, shell) async {
      await _openSettings(tester);
      await _scrollSettingsTo(tester, byId('btn_logout'));
      await tester.tap(byId('btn_logout'));
      await _settle(tester);
      return byId('btn_logout_confirm');
    },
    unchanged: (shell) =>
        expect(shell.c.read(sessionProvider).value, isNotNull),
  ),
  (
    name: 'the "Approve without …?" alert',
    requests: 2,
    open: (tester, shell) async {
      await _openSettings(tester);
      await tester.tap(byId('setting_approve_biometric'));
      await _settle(tester);
      return find.text(en.setTurnOffBody);
    },
    unchanged: (shell) {
      expect(shell.c.read(approveBiometricProvider), isTrue);
      expect(shell.bio.ownerReasons, isEmpty);
    },
  ),
  (
    name: 'the "Deny all?" action sheet',
    requests: 3,
    open: (tester, shell) async {
      await tester.tap(byId('btn_deny_all'));
      await _settle(tester);
      return byId('btn_deny_all_confirm');
    },
    unchanged: (shell) => expect(shell.spy.denied, isEmpty),
  ),
  (
    name: 'the History ⋯ menu',
    requests: 2,
    open: (tester, shell) async {
      await tester.tap(byId('btn_all_history'));
      await _settle(tester);
      expect(find.byType(HistoryList), findsOneWidget);
      await tester.tap(find.byWidgetPredicate(
          (w) => w is GlassCircle && w.glyph == AppGlyph.ellipsis));
      await _settle(tester);
      return find.text(en.histClear);
    },
    unchanged: (shell) => expect(shell.c.read(historyProvider), hasLength(1)),
  ),
  (
    name: 'the "Clear history?" action sheet',
    requests: 2,
    open: (tester, shell) async {
      await tester.tap(byId('btn_all_history'));
      await _settle(tester);
      await tester.tap(find.byWidgetPredicate(
          (w) => w is GlassCircle && w.glyph == AppGlyph.ellipsis));
      await _settle(tester);
      await tester.tap(find.text(en.histClear));
      await _settle(tester);
      return find.text(en.histClearAction);
    },
    unchanged: (shell) => expect(shell.c.read(historyProvider), hasLength(1)),
  ),
  (
    name: 'the Deny follow-up sheet',
    // Three: one denied leaves two, so the unlock stays on Requests (§8.1).
    requests: 3,
    open: (tester, shell) async {
      await _denyFirst(tester, shell);
      return byId('btn_deny_follow_yes');
    },
    // The deny itself was the user's tap; nothing more was sent.
    unchanged: (shell) => expect(shell.spy.denied, ['r1']),
  ),
  (
    name: '"Secure your account"',
    // Three: one denied leaves two, so the unlock stays on Requests (§8.1).
    requests: 3,
    open: (tester, shell) async {
      await _denyFirst(tester, shell);
      await tester.tap(byId('btn_deny_follow_yes'));
      await _settle(tester);
      return byId('btn_secure_done');
    },
    unchanged: (shell) => expect(shell.spy.denied, ['r1']),
  ),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.0.5',
      buildNumber: '35',
      buildSignature: '',
    );
  });

  setUp(() {
    // HistoryNotifier reads its list from secure storage.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
  });

  testWidgets('signed in: lock closes dialogs above home', (tester) async {
    _resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    final container = await _pumpApp(tester, session: _session);
    await _unlock(tester, container);
    expect(find.byType(HomeShell), findsOneWidget);

    _openDialog(tester, HomeShell);
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsOneWidget);

    final dialogRoute = ModalRoute.of(tester.element(find.text(_dialogText)))!;
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    expect(container.read(isLockedProvider), isTrue);
    // Popped at once; no frames run while paused, so its exit animation
    // finishes after resume.
    expect(dialogRoute.isActive, isFalse);
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsNothing);
    expect(find.byType(LockSkeleton), findsOneWidget);
  });

  testWidgets('setup screen: dialogs are NOT closed on lock', (tester) async {
    _resetLifecycleOnTearDown(tester);
    final container = await _pumpApp(tester, session: null);
    expect(find.byType(SetupScreen), findsOneWidget);

    _openDialog(tester, SetupScreen);
    await tester.pumpAndSettle();
    // A trip to the authenticator app for the 2FA code.
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsOneWidget);
    // The setup screen is never veiled either.
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(find.byType(LockSkeleton), findsNothing);

    // Even with a stale "unlocked" flag that flips to locked.
    container.read(isLockedProvider.notifier).state = false;
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    expect(container.read(isLockedProvider), isTrue);
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsOneWidget);
  });

  testWidgets('no lock and no route closing while a file picker is open',
      (tester) async {
    _resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    final container = await _pumpApp(tester, session: _session);
    await _unlock(tester, container);
    _openDialog(tester, HomeShell);
    await tester.pumpAndSettle();

    await runExternalPicker(() async {
      expect(externalPickerActive, isTrue);
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
    });
    expect(externalPickerActive, isFalse);
    expect(container.read(isLockedProvider), isFalse);
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsOneWidget);
  });

  testWidgets('demo mode never closes routes', (tester) async {
    _resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    demoRuntime.value = true;
    addTearDown(() => demoRuntime.value = false);
    final container = await _pumpApp(tester, session: null);
    await _unlock(tester, container);
    expect(find.byType(HomeShell), findsOneWidget);
    _openDialog(tester, HomeShell);
    await tester.pumpAndSettle();

    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    // Even if something locks in demo, the guard keeps the routes.
    container.read(isLockedProvider.notifier).state = true;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text(_dialogText), findsOneWidget);
  });

  testWidgets('logout resets the lock flag', (tester) async {
    _resetLifecycleOnTearDown(tester);
    mockPrivacyChannel(tester);
    final container = await _pumpApp(tester, session: _session);
    await _unlock(tester, container);
    expect(container.read(isLockedProvider), isFalse);

    await container.read(sessionProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(container.read(isLockedProvider), isTrue);
    expect(find.byType(SetupScreen), findsOneWidget);
  });

  group('the shell\'s own overlays close with the lock and confirm nothing',
      () {
    for (final overlay in _overlays) {
      testWidgets(overlay.name, (tester) async {
        final shell = await _pumpShellApp(
          tester,
          requests: [
            for (var i = 1; i <= overlay.requests; i++)
              pendingRequest('r$i', ip: '203.0.113.$i'),
          ],
          history: [answered('h1', ip: '192.0.2.50')],
        );
        final inside = await overlay.open(tester, shell);
        expect(tester.takeException(), isNull);
        expect(inside, findsOneWidget);
        final route = ModalRoute.of(tester.element(inside))!;
        expect(route.isActive, isTrue);
        expect(route.isFirst, isFalse);

        // Away: locked, and the route is gone in that very call.
        final gate = Completer<bool>();
        shell.bio.answer = gate;
        setLifecycle(tester, AppLifecycleState.paused);
        await tester.pump();
        expect(shell.locked, isTrue);
        expect(route.isActive, isFalse, reason: 'no route above home');
        setLifecycle(tester, AppLifecycleState.resumed);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(inside, findsNothing);
        expect(find.byType(LockSkeleton), findsOneWidget);
        expect(find.byType(HomeShell), findsNothing);
        expect(shell.c.read(userKeyProvider), isNull);
        overlay.unchanged(shell);

        // Unlocked again: Requests, and the overlay does not come back.
        gate.complete(true);
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(shell.locked, isFalse);
        expect(tester.takeException(), isNull);
        expect(inside, findsNothing);
        expect(Navigator.of(tester.element(find.byType(HomeShell))).canPop(),
            isFalse);
        expect(shell.nav.tab, HomeTab.requests);
        expect(shell.nav.top, const RequestsRoot());
        overlay.unchanged(shell);
        await _finish(tester, shell);
      });
    }
  });

  group('a lock closes every view: the next unlock starts on Requests', () {
    for (final (String name, void Function(HomeNavNotifier) go, HomePage top)
        in [
      ('Verify', (n) => n.openVerify('r1'), const VerifyPage('r1')),
      (
        'a History entry',
        (n) => n
          ..push(const HistoryPage())
          ..push(const HistoryDetailPage('h1')),
        const HistoryDetailPage('h1')
      ),
      (
        'a Settings picker',
        (n) => n
          ..selectTab(HomeTab.settings)
          ..push(const SettingsSubPage('autoLock')),
        const SettingsSubPage('autoLock')
      ),
      ('the PIN tab', (n) => n.selectTab(HomeTab.pin), const PinRoot()),
    ]) {
      for (final timeout in [0, 60]) {
        testWidgets(
            '$name, ${timeout == 0 ? 'locked at once' : 'back inside the lock timeout'}',
            (tester) async {
          final shell = await _pumpShellApp(
            tester,
            history: [answered('h1', ip: '192.0.2.50')],
            prefs: {'settings.lock_timeout': timeout},
          );
          go(shell.navigator);
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(shell.nav.top, top);

          setLifecycle(tester, AppLifecycleState.paused);
          await tester.pump();
          expect(shell.locked, isTrue);
          setLifecycle(tester, AppLifecycleState.resumed);
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));

          // Past the timeout the unlock needs the biometric; inside it the
          // veil lifts by itself. Either way the views are closed.
          expect(shell.locked, isFalse);
          expect(shell.bio.reasons, hasLength(timeout == 0 ? 1 : 0));
          expect(tester.takeException(), isNull);
          final nav = shell.nav;
          expect(nav.tab, HomeTab.requests);
          expect(nav.requests, const [RequestsRoot()]);
          expect(nav.pin, const [PinRoot()]);
          expect(nav.settings, const [SettingsRoot()]);
          expect(find.byType(VerifyView), findsNothing);
          expect(byId('request_row_0'), findsOneWidget);
          expect(shell.spy.approved, isEmpty);
          expect(shell.spy.denied, isEmpty);
          await _finish(tester, shell);
        });
      }
    }

    testWidgets(
        'back inside the lock timeout before a frame was drawn: the shell '
        'still navigates', (tester) async {
      final shell = await _pumpShellApp(tester,
          prefs: {'settings.lock_timeout': 60});
      // No frame is drawn in the background: paused and resumed reach the
      // app before the next one.
      setLifecycle(tester, AppLifecycleState.paused);
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(shell.locked, isFalse);
      expect(shell.bio.reasons, isEmpty);
      expect(find.byType(HomeShell), findsOneWidget);

      await tester.tap(byId('btn_open_settings'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(shell.nav.tab, HomeTab.settings);
      await tester.tap(byId('tab_vault'));
      await _settle(tester);
      expect(shell.nav.tab, HomeTab.requests);
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
      expect(shell.nav.top, const VerifyPage('r1'));
      expect(find.byType(VerifyView), findsOneWidget);
      await _finish(tester, shell);
    });
  });
}
