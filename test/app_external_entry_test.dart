// Plan stage 7 at the App level, on the "Cover & Signal" shell (DESIGN.md
// §8.1; plan RD-49):
//
// * DUO-58: an entry from outside (vaultapprover://…) always locks — the
//   key leaves memory and Touch ID is asked again — whatever the lock
//   timeout (60 s, "never"), also on a cold start. `pending` only opens
//   Requests after the unlock: Verify of the request when exactly one
//   waits, the Requests root when two or more (or none) wait. No link ever
//   answers a request, also not one that arrives while the Approve check is
//   up, and a tap aimed at the Unlock button never lands on the dock that
//   opens in its place.
// * DUO-57: "Lock when the phone is closed" — on: closing the iPhone Duo
//   (UIHinge closed) clears the key and every route above home within one
//   frame, with a medium haptic, whatever the lock timeout; off: nothing
//   changes; partiallyOpen / unknown do nothing.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/link_service.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui/ui_harness.dart';

const _codec = StandardMethodCodec();
const _link = MethodChannel(LinkService.channelName);
const _duo = MethodChannel(DuoGeometryService.channelName);

/// Biometrics that are there and answer [result] — or, while [gate] is set,
/// when the test completes it; counts the prompts.
class _CountingBiometrics extends Fake implements BiometricService {
  bool result = false;
  Completer<bool>? gate;
  int prompts = 0;
  final reasons = <String>[];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    prompts++;
    reasons.add(reason);
    return gate?.future ?? result;
  }
}

/// Sends a native call [method] on [channel] to the Dart side.
Future<void> _native(String channel, String method, Object? args) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel,
      _codec.encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );

int _seq = 100;

/// An entry from outside, as `SceneDelegate` reports it.
Future<void> _enter(String url) =>
    _native(LinkService.channelName, 'entry', {'seq': ++_seq, 'url': url});

Map<String, Object?> _hinge(String status, int seq) => {
      'seq': seq,
      'hinge': status,
      'window': [466.0, 678.0],
    };

/// The bridge's full report for the Duo window [w]: fold, bar and hinge.
Map<String, Object?> _windowReport(UiWindow w, int seq) {
  final g = w.geometry!;
  final fold = g.fold;
  return {
    'seq': seq,
    'hinge': switch (g.hinge) {
      HingeStatus.closed => 'closed',
      HingeStatus.halfOpen => 'partiallyOpen',
      HingeStatus.flat => 'fullyOpen',
      HingeStatus.unknown => 'unknown',
    },
    if (fold != null)
      'division': [
        {
          'x': fold.left,
          'y': fold.top,
          'width': fold.width,
          'height': fold.height,
          'active': g.hinge == HingeStatus.halfOpen,
        },
      ],
    'verticalBarEdge': g.verticalBarEdge.name,
    'window': [w.size.width, w.size.height],
  };
}

/// A Duo report pushed by the native side.
Future<void> _report(String status, int seq) =>
    _native(DuoGeometryService.channelName, 'state', _hinge(status, seq));

class _App {
  _App(this.h, this.bio);

  final Harness h;
  final _CountingBiometrics bio;

  ProviderContainer get c => h.container;
  HomeNav get nav => c.read(homeNavProvider);
}

/// Pumps the App on an iPhone-sized window (or the Duo [window]) over the
/// fake API with [requests] waiting (default: one, `r1`). [seenBefore]
/// gives their IP an approval in the local history, so Verify asks for no
/// word (level L0) and Approve is live once the guard armed.
Future<_App> _pumpApp(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Object? coldStartEntry,
  String startHinge = 'fullyOpen',
  bool signedIn = true,
  List<AuthRequest>? requests,
  UiWindow? window,
  bool seenBefore = false,
}) async {
  tester.view.physicalSize = (window?.size ?? const Size(402, 874)) * 3;
  tester.view.devicePixelRatio = 3;
  if (window != null) {
    tester.view.padding = FakeViewPadding(
      left: window.padding.left * 3,
      top: window.padding.top * 3,
      right: window.padding.right * 3,
      bottom: window.padding.bottom * 3,
    );
  }
  addTearDown(tester.view.reset);
  addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));
  // On screen, as on a device (the automatic Touch ID prompt waits for it).
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  mockPrivacyChannel(tester);
  final messenger = tester.binding.defaultBinaryMessenger;
  var taken = coldStartEntry;
  messenger.setMockMethodCallHandler(_link, (call) async {
    if (call.method != 'take') return null;
    final entry = taken;
    taken = null;
    return entry;
  });
  messenger.setMockMethodCallHandler(
      _duo,
      (call) async => call.method != 'start'
          ? null
          : window?.geometry != null
              ? _windowReport(window!, 1)
              : _hinge(startHinge, 1));
  addTearDown(() {
    messenger.setMockMethodCallHandler(_link, null);
    messenger.setMockMethodCallHandler(_duo, null);
  });

  final bio = _CountingBiometrics();
  final h = await Harness.create(prefs: prefs, overrides: [
    biometricServiceProvider.overrideWithValue(bio),
    linkServiceProvider.overrideWith((ref) {
      final service = LinkService(supported: true);
      service.start();
      ref.onDispose(service.dispose);
      return service;
    }),
    duoGeometryServiceProvider.overrideWith((ref) {
      final service = DuoGeometryService(supported: true);
      service.start();
      ref.onDispose(service.dispose);
      return service;
    }),
  ]);
  h.api.pending = requests ?? [testRequest('r1')];
  // Signed in and unlocked, or (cold start) only stored on the device.
  signedIn ? await h.signIn() : await h.seedAccount();
  if (seenBefore) {
    final at = DateTime.now().subtract(const Duration(days: 1));
    for (final r in h.api.pending) {
      await h.container.read(historyProvider.notifier).add(HistoryEntry(
            requestId: 'earlier-${r.id}',
            deviceType: r.requestDeviceType,
            ipAddress: r.requestIpAddress,
            fingerprint: r.fingerprint,
            approved: true,
            respondedAt: at,
            requestCreatedAt: at,
          ));
    }
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(container: h.container, child: const App()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return _App(h, bio);
}

Future<void> _finish(WidgetTester tester, _App app) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  app.h.dispose();
}

bool _unlocked(_App app) =>
    !app.c.read(isLockedProvider) && app.c.read(userKeyProvider) != null;

Iterable<String> _responses(_App app) =>
    app.h.api.calls.where((c) => c.startsWith('respond'));

/// The user taps Unlock and Touch ID succeeds: the real unlock decrypts the
/// stored key.
Future<void> _unlock(WidgetTester tester, _App app) async {
  app.bio.result = true;
  await tester.tap(byId('btn_unlock'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  expect(_unlocked(app), isTrue);
  await tester.pump(const Duration(seconds: 1));
}

const _dialogText = 'probe dialog';

void _openDialog(WidgetTester tester) {
  showDialog<void>(
    context: tester.element(find.byType(HomeShell)),
    builder: (_) => const AlertDialog(content: Text(_dialogText)),
  );
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.2.0',
      buildNumber: '41',
      buildSignature: '',
    );
  });

  group('DUO-58: an entry from outside always needs a fresh Touch ID', () {
    testWidgets('lock timeout 60 s: a resume alone unlocks, a link does not',
        (tester) async {
      final app = await _pumpApp(tester, prefs: {'settings.lock_timeout': 60});
      expect(_unlocked(app), isTrue);
      expect(find.byType(HomeShell), findsOneWidget);

      // Control: back within the timeout, no Touch ID.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(_unlocked(app), isTrue);
      expect(app.bio.prompts, 0);

      // The same trip, but the app is opened by its widget.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      await _enter('vaultapprover://pending');
      // Locked inside the native call, before `resumed` arrives.
      expect(app.c.read(userKeyProvider), isNull);
      expect(app.c.read(isLockedProvider), isTrue);
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(isLockedProvider), isTrue);
      expect(find.byType(LockSkeleton), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(app.bio.prompts, 1, reason: 'Touch ID is asked at once');
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets('lock timeout "never": a link still locks', (tester) async {
      final app = await _pumpApp(tester, prefs: {'settings.lock_timeout': -1});
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(_unlocked(app), isTrue, reason: '"never" does not lock');

      // Opened from outside while on screen (e.g. iPhone Mirroring).
      await _enter('vaultapprover://pending');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(userKeyProvider), isNull);
      expect(app.c.read(isLockedProvider), isTrue);
      expect(app.bio.prompts, 1);

      // And through a background trip: unlocked again, away, back by link.
      await app.h.signIn();
      await tester.pump(const Duration(seconds: 1));
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      expect(_unlocked(app), isTrue, reason: '"never" does not lock');
      await _enter('vaultapprover://pending');
      expect(app.c.read(userKeyProvider), isNull);
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(isLockedProvider), isTrue);
      expect(app.bio.prompts, 2);
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets('a link with a request id, another host or a query only locks',
        (tester) async {
      final app = await _pumpApp(tester, prefs: {'settings.lock_timeout': 300});
      for (final url in [
        'vaultapprover://request/r1',
        'vaultapprover://pending/r1',
        'vaultapprover://evil.example',
        'vaultapprover://pending?approve=r1',
      ]) {
        // Unlocked again as after a successful Touch ID.
        await app.h.signIn();
        await tester.pump();
        await _enter(url);
        await tester.pump();
        expect(app.c.read(userKeyProvider), isNull, reason: url);
        expect(app.c.read(isLockedProvider), isTrue, reason: url);
        expect(app.c.read(openPendingRequestedProvider), isFalse, reason: url);
      }
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets(
        'no link ever answers a request; pending opens the one waiting '
        'request\'s Verify after Touch ID', (tester) async {
      final app = await _pumpApp(tester);
      // §8.1: the cold start opened the one waiting request's Verify; Back
      // leads to the tabs.
      expect(app.nav.top, const VerifyPage('r1'));
      await tester.tap(byId('btn_back'));
      await tester.pump(const Duration(seconds: 1));
      // On the PIN tab when the widget is tapped.
      await tester.tap(byId('tab_pin'));
      await tester.pump(const Duration(seconds: 1));
      expect(app.nav.tab, HomeTab.pin);
      for (var i = 0; i < 3; i++) {
        await _enter('vaultapprover://pending');
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(openPendingRequestedProvider), isTrue);
      expect(find.byType(HomeShell), findsNothing);

      // The automatic prompt was refused; the user taps Unlock and Touch ID
      // succeeds: the real unlock decrypts the stored key.
      expect(app.bio.prompts, greaterThan(0));
      await _unlock(tester, app);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(app.c.read(openPendingRequestedProvider), isFalse);
      // RD-49: exactly one request waits, so Requests shows its Verify —
      // opened, with Deny and Approve, and nothing answered.
      expect(app.nav.tab, HomeTab.requests);
      expect(app.nav.top, const VerifyPage('r1'));
      expect(find.byType(VerifyView), findsOneWidget);
      expect(byId('verify_pane'), findsOneWidget);
      expect(byId('btn_approve'), findsOneWidget);
      expect(byId('btn_deny'), findsOneWidget);
      expect(_responses(app), isEmpty);

      // §8.1: Back → Requests, with the request listed.
      await tester.tap(byId('btn_back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(app.nav.top, const RequestsRoot());
      expect(byId('request_row_0'), findsOneWidget);
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    for (final n in [0, 2, 3]) {
      testWidgets(
          'pending with $n waiting: the Requests root, nothing selected, '
          'nothing answered', (tester) async {
        final app = await _pumpApp(tester, requests: [
          for (var i = 0; i < n; i++) testRequest('r$i', ip: '203.0.113.${i + 1}'),
        ]);
        // On Settings when the widget is tapped.
        await tester.tap(byId('btn_open_settings'));
        await tester.pump(const Duration(seconds: 1));
        expect(app.nav.tab, HomeTab.settings);
        await _enter('vaultapprover://pending');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(app.c.read(openPendingRequestedProvider), isTrue);

        await _unlock(tester, app);
        expect(app.c.read(openPendingRequestedProvider), isFalse);
        expect(app.nav.tab, HomeTab.requests);
        expect(app.nav.top, const RequestsRoot());
        // R9: with two or more nothing is picked for the user.
        expect(find.byType(VerifyView), findsNothing);
        expect(byId('btn_approve'), findsNothing);
        expect(byId('btn_deny'), findsNothing);
        for (var i = 0; i < n; i++) {
          expect(byId('request_row_$i'), findsOneWidget);
        }
        if (n == 0) expect(find.text(en.reqEmptyTitle), findsOneWidget);
        expect(_responses(app), isEmpty);
        await _finish(tester, app);
      });
    }

    testWidgets(
        'pending on the Duo spread: Requests with the request selected | '
        'its Verify on the right page', (tester) async {
      final app = await _pumpApp(tester, window: spread);
      await _enter('vaultapprover://pending');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(isLockedProvider), isTrue);
      await _unlock(tester, app);
      expect(tester.takeException(), isNull);

      expect(app.nav.top, const VerifyPage('r1'));
      final g = FrameGeometry.fromContext(
          tester.element(find.byType(HomeShell)));
      expect(g.frame, UiFrame.spread);
      // The list stays on the left page, the decision is on the right one.
      expect(tester.getRect(byId('request_row_0')).right,
          lessThanOrEqualTo(g.fold!.left));
      expect(tester.getRect(find.byType(VerifyView)).left,
          greaterThanOrEqualTo(g.fold!.center.dx));
      expect(tester.getRect(byId('btn_approve')).left,
          greaterThanOrEqualTo(g.fold!.right));
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets(
        'cold start: the launching link locks; Touch ID, then the request\'s '
        'Verify', (tester) async {
      final app = await _pumpApp(
        tester,
        signedIn: false,
        coldStartEntry: {'seq': 1, 'url': 'vaultapprover://pending'},
      );
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(openPendingRequestedProvider), isTrue);
      expect(app.c.read(isLockedProvider), isTrue);
      expect(app.c.read(userKeyProvider), isNull);
      expect(app.bio.prompts, 1);
      expect(find.byType(HomeShell), findsNothing);
      // Touch ID: then the one waiting request, nothing answered.
      app.bio.result = true;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(_unlocked(app), isTrue);
      expect(app.c.read(openPendingRequestedProvider), isFalse);
      expect(app.nav.tab, HomeTab.requests);
      expect(app.nav.top, const VerifyPage('r1'));
      expect(byId('btn_approve'), findsOneWidget);
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets(
        'the unlock opens Verify where the Unlock button was: taps there '
        'are lost for 500 ms', (tester) async {
      // A known IP: no word to type, Approve is live once the guard armed.
      final app = await _pumpApp(tester, seenBefore: true);
      await _enter('vaultapprover://pending');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(isLockedProvider), isTrue);
      final unlock = tester.getRect(byId('btn_unlock'));
      final asked = app.bio.prompts;

      app.bio.result = true;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      // The first frames after the unlock: Verify is there, under the veil.
      for (var i = 0; i < 10 && byId('btn_deny').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(_unlocked(app), isTrue);
      expect(app.bio.prompts, asked + 1);
      // "Seen before": nothing to type, only the guard is in the way.
      expect(
          find.descendant(
              of: find.byType(VerifyView),
              matching: find.text(en.bandSeenBefore)),
          findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      final deny = tester.getRect(byId('btn_deny'));
      final approve = tester.getRect(byId('btn_approve'));
      expect(unlock.overlaps(deny), isTrue,
          reason: 'the dock opens under the Unlock button');
      expect(unlock.overlaps(approve), isTrue);

      // The impatient second and third tap land on Deny and on Approve.
      await tester.tapAt(deny.center);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(approve.center);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_responses(app), isEmpty);
      expect(app.bio.prompts, asked + 1, reason: 'Approve did not even ask');

      // Once the guard armed, Deny is one tap — the user's own.
      await tester.pump(const Duration(milliseconds: 600));
      expect(_responses(app), isEmpty);
      await tester.tapAt(deny.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_responses(app), ['respond:r1:false']);
      expect(app.bio.prompts, asked + 1, reason: 'Deny never asks');
      await _finish(tester, app);
    });

    for (final frameFirst in [false, true]) {
      testWidgets(
          'a link while the Approve check is up: the app locks and nothing '
          'is sent (${frameFirst ? 'after' : 'before'} the next frame)',
          (tester) async {
        final app = await _pumpApp(tester, seenBefore: true);
        await tester.tap(byId('request_row_0'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(app.nav.top, const VerifyPage('r1'));

        // Approve: the fresh biometric check is up and stays up.
        final check = Completer<bool>();
        app.bio.gate = check;
        await tester.tap(byId('btn_approve'));
        await tester.pump();
        expect(app.bio.reasons, [en.approveBiometricReason]);
        expect(_responses(app), isEmpty);
        // Whatever is asked from now on is refused.
        app.bio.gate = null;
        app.bio.result = false;

        await _enter('vaultapprover://pending');
        expect(app.c.read(userKeyProvider), isNull);
        expect(app.c.read(isLockedProvider), isTrue);
        if (frameFirst) await tester.pump();

        // The check succeeds after all: too late.
        check.complete(true);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_responses(app), isEmpty);
        expect(app.c.read(isLockedProvider), isTrue);
        expect(app.c.read(userKeyProvider), isNull);
        expect(find.byType(HomeShell), findsNothing);
        expect(find.byType(LockSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _finish(tester, app);
      });
    }

    testWidgets(
        'a link closes what is open; nothing was confirmed, and the unlock '
        'starts on Requests', (tester) async {
      final app = await _pumpApp(tester, requests: [
        testRequest('r1'),
        testRequest('r2', ip: '192.0.2.50'),
      ]);
      // Settings, with the "Log out?" sheet above it.
      await tester.tap(byId('btn_open_settings'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.scrollUntilVisible(byId('btn_logout'), 200,
          scrollable: find.descendant(
              of: find.byType(SettingsRootView),
              matching: find.byType(Scrollable)));
      await tester.pump();
      await tester.tap(byId('btn_logout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final sheet = ModalRoute.of(
          tester.element(byId('btn_logout_confirm')))!;
      expect(sheet.isActive, isTrue);

      await _enter('vaultapprover://pending');
      expect(app.c.read(userKeyProvider), isNull);
      await tester.pump();
      expect(sheet.isActive, isFalse, reason: 'no route above home');
      await tester.pump(const Duration(seconds: 1));
      expect(byId('btn_logout_confirm'), findsNothing);
      expect(find.byType(LockSkeleton), findsOneWidget);
      expect(app.c.read(sessionProvider).value, isNotNull,
          reason: 'not logged out');

      await _unlock(tester, app);
      expect(app.nav.tab, HomeTab.requests);
      expect(app.nav.top, const RequestsRoot());
      expect(app.nav.settings, const [SettingsRoot()]);
      expect(byId('request_row_1'), findsOneWidget);
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });
  });

  testWidgets('the security switches are saved locally', (tester) async {
    final app = await _pumpApp(tester);
    expect(app.c.read(approveBiometricProvider), isTrue);
    expect(app.c.read(lockOnFoldProvider), isFalse);
    expect(app.c.read(wipePinOnFoldProvider), isFalse);
    app.c.read(approveBiometricProvider.notifier).state = false;
    app.c.read(lockOnFoldProvider.notifier).state = true;
    app.c.read(wipePinOnFoldProvider.notifier).state = true;
    await tester.pump();
    final saved = app.c.read(settingsServiceProvider);
    expect(saved.approveBiometric, isFalse);
    expect(saved.lockOnFold, isTrue);
    expect(saved.wipePinOnFold, isTrue);
    await _finish(tester, app);
  });

  group('DUO-57: lock when the phone is closed', () {
    late List<Object?> haptics;

    void recordHaptics(WidgetTester tester) {
      haptics = [];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
    }

    for (final (timeout, start) in [
      (300, 'fullyOpen'),
      (-1, 'fullyOpen'),
      (0, 'partiallyOpen'),
    ]) {
      testWidgets('on, timeout $timeout, $start → closed: locked in one frame',
          (tester) async {
        final app = await _pumpApp(tester, startHinge: start, prefs: {
          'settings.lock_timeout': timeout,
          'settings.lock_on_fold': true,
        });
        recordHaptics(tester);
        _openDialog(tester);
        await tester.pumpAndSettle();
        final dialog = ModalRoute.of(tester.element(find.text(_dialogText)))!;
        expect(_unlocked(app), isTrue);

        await _report('closed', 2);
        await tester.pump();
        expect(app.c.read(userKeyProvider), isNull);
        expect(app.c.read(isLockedProvider), isTrue);
        expect(dialog.isActive, isFalse, reason: 'no route above home');
        expect(haptics, ['HapticFeedbackType.mediumImpact']);
        // §8.2: an instant veil — the shell is gone in that very frame.
        expect(find.byType(HomeShell), findsNothing);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(_dialogText), findsNothing);
        expect(find.byType(LockSkeleton), findsOneWidget);
        expect(byId('btn_unlock'), findsOneWidget);
        await _finish(tester, app);
      });
    }

    testWidgets('off (the default): closing changes nothing', (tester) async {
      final app = await _pumpApp(tester, prefs: {'settings.lock_timeout': 300});
      recordHaptics(tester);
      expect(app.c.read(lockOnFoldProvider), isFalse);
      _openDialog(tester);
      await tester.pumpAndSettle();
      await _report('closed', 2);
      await tester.pump(const Duration(seconds: 1));
      expect(_unlocked(app), isTrue);
      expect(find.text(_dialogText), findsOneWidget);
      expect(haptics, isEmpty);
      await _finish(tester, app);
    });

    testWidgets('on: partiallyOpen and unknown do not lock', (tester) async {
      final app = await _pumpApp(tester, prefs: {
        'settings.lock_timeout': 300,
        'settings.lock_on_fold': true,
      });
      await _report('partiallyOpen', 2);
      await _report('unknown', 3);
      await _report('fullyOpen', 4);
      await tester.pump(const Duration(seconds: 1));
      expect(_unlocked(app), isTrue);
      await _finish(tester, app);
    });

    testWidgets('on, but launched with the phone already closed: no lock loop',
        (tester) async {
      final app = await _pumpApp(tester, startHinge: 'closed', prefs: {
        'settings.lock_timeout': 300,
        'settings.lock_on_fold': true,
      });
      await _report('closed', 2);
      await tester.pump(const Duration(seconds: 1));
      expect(_unlocked(app), isTrue);
      await _finish(tester, app);
    });
  });
}
