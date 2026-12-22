// Routes at the App level, on the "Cover & Signal" shell:
//
// * a system file picker never locks the app;
// * the server ends the session (a dead refresh token, F11; the hub's
//   LogOut, A9) while Settings — a tab now, no sheet or side panel — shows a
//   picker page, the "Log out?" action sheet or the turn-off alert: the app
//   ends on the Setup screen with the notice visible and nothing left above
//   it. The notice is the Setup screen's banner (plan RD-61a), never a
//   SnackBar (RD-17);
// * the system Back (Android) closes an overlay first, then steps back
//   through the pages; it confirms nothing.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/utils/external_picker.dart';

import '../ui/ui_harness.dart';

/// The default test surface (800 × 600): two zones, stacked.
const _default = UiWindow('default 800×600', Size(800, 600), EdgeInsets.zero);

Future<Harness> _signedInApp(
  WidgetTester tester, {
  UiWindow? window,
  List<AuthRequest> pending = const [],
}) async {
  if (window != null && window != _default) {
    tester.view.physicalSize = window.size * 3;
    tester.view.devicePixelRatio = 3;
    tester.view.padding = FakeViewPadding(
      left: window.padding.left * 3,
      top: window.padding.top * 3,
      right: window.padding.right * 3,
      bottom: window.padding.bottom * 3,
    );
    addTearDown(tester.view.reset);
  }
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.2.0',
    buildNumber: '43',
    buildSignature: '',
  );
  mockPrivacyChannel(tester);
  final h = await Harness.create(overrides: [
    biometricServiceProvider.overrideWithValue(UiBio()),
  ]);
  h.api.pending = pending;
  await h.signIn();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: const App(),
  ));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(HomeShell), findsOneWidget);
  expect(h.container.read(isLockedProvider), isFalse);
  return h;
}

Future<void> _tearDown(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
}

void _background(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

void _foreground(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(byId('btn_open_settings'));
  await _settle(tester);
  expect(byId('setting_auto_lock'), findsOneWidget);
}

Future<void> _openLogoutSheet(WidgetTester tester) async {
  await tester.scrollUntilVisible(byId('btn_logout'), 200,
      // On Stand / Desk the list is two scroll views, above and below the
      // fold band (R8); Log out is in the lower one.
      scrollable: find
          .descendant(
              of: find.byType(SettingsRootView),
              matching: find.byType(Scrollable))
          .last);
  await tester.pump();
  await tester.tap(byId('btn_logout'));
  await _settle(tester);
}

/// What is open in Settings when the server ends the session: how to open
/// it and something that is only there while it is open.
final _open = <(String, Future<Finder> Function(WidgetTester))>[
  (
    'a picker page',
    (tester) async {
      await tester.tap(byId('setting_auto_lock'));
      await _settle(tester);
      return byId('option_60');
    },
  ),
  (
    'the "Log out?" action sheet',
    (tester) async {
      await _openLogoutSheet(tester);
      return byId('btn_logout_confirm');
    },
  ),
  (
    'the turn-off alert',
    (tester) async {
      await tester.tap(byId('setting_approve_biometric'));
      await _settle(tester);
      return find.text(en.setTurnOffBody);
    },
  ),
];

/// The app is on the Setup screen with [notice] visible and reachable, and
/// nothing is left above it.
void _expectSetupWithNotice(
    WidgetTester tester, Harness h, String notice, Size window) {
  expect(tester.takeException(), isNull);
  expect(find.byType(SetupScreen), findsOneWidget);
  expect(find.byType(HomeShell), findsNothing);
  expect(h.container.read(sessionProvider).value, isNull);
  expect(h.container.read(isLockedProvider), isTrue);
  expect(Navigator.of(tester.element(find.byType(SetupScreen))).canPop(),
      isFalse,
      reason: 'a route is left above the setup screen');
  // Said once, in the page: no SnackBar.
  final text = find.text(notice);
  expect(text, findsOneWidget);
  expect(find.byType(SnackBar), findsNothing);
  final rect = tester.getRect(text);
  expect((Offset.zero & window).contains(rect.topLeft), isTrue,
      reason: 'the notice is off the window: $rect');
  expect((Offset.zero & window).contains(rect.bottomRight), isTrue,
      reason: 'the notice is off the window: $rect');
  // Nothing covers it: a hit test at its centre reaches the text.
  final box = tester.renderObject(text);
  final hit = tester.hitTestOnBinding(tester.getCenter(text));
  expect(hit.path.any((e) => identical(e.target, box)), isTrue);
}

void main() {
  setUp(() => externalPickerDepth.value = 0);

  testWidgets('a system file picker does not lock the app (Android)',
      (tester) async {
    final h = await _signedInApp(tester);
    final picked = Completer<String?>();
    final pick = runExternalPicker(() => picked.future);
    expect(externalPickerActive, isTrue);

    _background(tester);
    await tester.pump();
    expect(h.container.read(isLockedProvider), isFalse);
    _foreground(tester);
    await tester.pump();
    expect(h.container.read(isLockedProvider), isFalse);
    expect(h.container.read(userKeyProvider), isNotNull);

    picked.complete('cert.p12');
    expect(await pick, 'cert.p12');
    expect(externalPickerActive, isFalse);

    // Without a picker, leaving the app still locks it.
    _background(tester);
    await tester.pump();
    expect(h.container.read(isLockedProvider), isTrue);
    _foreground(tester);
    await _tearDown(tester, h);
  });

  // Settings is a tab: one list on a phone, categories | detail on a wide
  // window, the list under the top bar on the default (stacked) surface.
  // Whatever it shows must be gone.
  for (final window in [phone, ipadLandscape, _default]) {
    for (final (what, open) in _open) {
      testWidgets(
          'session ended by the server with $what open in Settings ($window); '
          'the notice is visible', (tester) async {
        final h = await _signedInApp(tester, window: window);
        // Three different Settings layouts.
        expect(
            FrameGeometry.fromContext(tester.element(find.byType(HomeShell)))
                .frame,
            window == phone
                ? UiFrame.phone
                : window == ipadLandscape
                    ? UiFrame.spread
                    : UiFrame.stand);
        await _openSettings(tester);
        final inside = await open(tester);
        expect(tester.takeException(), isNull);
        expect(inside, findsOneWidget);

        h.api.simulateSessionEnded();
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(inside, findsNothing);
        expect(byId('setting_auto_lock'), findsNothing);
        expect(byId('btn_logout'), findsNothing);
        _expectSetupWithNotice(
            tester, h, en.sessionEndedOnServer, window.size);
        // The turn-off alert confirmed nothing on its way out.
        expect(h.container.read(approveBiometricProvider), isTrue);
        await _tearDown(tester, h);
      });
    }
  }

  testWidgets(
      'the hub logs this device out with a sheet open: the Setup screen '
      'says why', (tester) async {
    final h = await _signedInApp(tester, window: phone);
    await _openSettings(tester);
    await _openLogoutSheet(tester);
    expect(byId('btn_logout_confirm'), findsOneWidget);

    h.hub.emit(11); // LogOut
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(byId('btn_logout_confirm'), findsNothing);
    _expectSetupWithNotice(tester, h, en.signedOutByServer, phone.size);
    expect(find.text(en.sessionEndedOnServer), findsNothing);
    await _tearDown(tester, h);
  });

  testWidgets(
      'session ended while Verify is open: Setup, nothing answered, no dock',
      (tester) async {
    final h = await _signedInApp(tester,
        window: phone, pending: [testRequest('r1')]);
    // §8.1: with exactly one waiting, the open event shows its Verify.
    if (byId('request_row_0').evaluate().isNotEmpty) {
      await tester.tap(byId('request_row_0'));
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(byId('btn_approve'), findsOneWidget);

    h.api.simulateSessionEnded();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectSetupWithNotice(tester, h, en.sessionEndedOnServer, phone.size);
    expect(byId('btn_approve'), findsNothing);
    expect(byId('btn_deny'), findsNothing);
    expect(h.api.calls.where((c) => c.startsWith('respond')), isEmpty);
    await _tearDown(tester, h);
  });

  group('system Back', () {
    late List<String> platformCalls;

    void recordPlatform(WidgetTester tester) {
      platformCalls = [];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
    }

    testWidgets(
        'closes the action sheet first, then the page; nothing is confirmed',
        (tester) async {
      final h = await _signedInApp(tester, window: phone);
      HomeNav nav() => h.container.read(homeNavProvider);
      recordPlatform(tester);
      await _openSettings(tester);
      await tester.tap(byId('setting_auto_lock'));
      await _settle(tester);
      expect(nav().top, const SettingsSubPage('autoLock'));

      // Back on a pushed page: one step back, inside the app.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(nav().tab, HomeTab.settings);
      expect(nav().top, const SettingsRoot());
      expect(platformCalls, isNot(contains('SystemNavigator.pop')));

      // Back with "Log out?" open: the sheet goes, the account stays.
      await _openLogoutSheet(tester);
      expect(byId('btn_logout_confirm'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(byId('btn_logout_confirm'), findsNothing);
      expect(h.container.read(sessionProvider).value, isNotNull);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(nav().top, const SettingsRoot());
      expect(platformCalls, isNot(contains('SystemNavigator.pop')));
      expect(tester.takeException(), isNull);
      await _tearDown(tester, h);
    });

    testWidgets('on Verify returns to Requests and answers nothing',
        (tester) async {
      final h = await _signedInApp(tester, window: phone);
      recordPlatform(tester);
      h.container.read(homeNavProvider.notifier).openVerify('gone');
      await _settle(tester);
      expect(h.container.read(homeNavProvider).top, const VerifyPage('gone'));
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(h.container.read(homeNavProvider).top, const RequestsRoot());
      expect(h.api.calls.where((c) => c.startsWith('respond')), isEmpty);
      expect(platformCalls, isNot(contains('SystemNavigator.pop')));

      // On the tab's root there is nothing to step back to: the system
      // takes it (the app goes to the background), nothing else happens.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(platformCalls, contains('SystemNavigator.pop'));
      expect(find.byType(HomeShell), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tearDown(tester, h);
    });
  });
}
