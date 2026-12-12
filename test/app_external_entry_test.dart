// Plan stage 7 at the App level:
//
// * DUO-58: an entry from outside (vaultapprover://…) always locks — the
//   key leaves memory and Touch ID is asked again — whatever the lock
//   timeout (60 s, "never"), also on a cold start; `pending` only opens
//   Vault › Pending after the unlock; no link ever answers a request.
// * DUO-57: "Lock when the phone is closed" — on: closing the iPhone Duo
//   (UIHinge closed) clears the key and every route above home within one
//   frame, with a medium haptic, whatever the lock timeout; off: nothing
//   changes; partiallyOpen / unknown do nothing.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/link_service.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'providers/provider_fakes.dart';
import 'screens/pin/pin_harness.dart';

const _codec = StandardMethodCodec();
const _link = MethodChannel(LinkService.channelName);
const _duo = MethodChannel(DuoGeometryService.channelName);

/// Biometrics that are there and answer [result]; counts the prompts.
class _CountingBiometrics extends Fake implements BiometricService {
  bool result = false;
  int prompts = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    prompts++;
    return result;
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

/// A Duo report pushed by the native side.
Future<void> _report(String status, int seq) =>
    _native(DuoGeometryService.channelName, 'state', _hinge(status, seq));

class _App {
  _App(this.h, this.bio);

  final Harness h;
  final _CountingBiometrics bio;

  ProviderContainer get c => h.container;
}

Future<_App> _pumpApp(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Object? coldStartEntry,
  String startHinge = 'fullyOpen',
  bool signedIn = true,
}) async {
  tester.view.physicalSize = const Size(402, 874) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  resetLifecycleOnTearDown(tester);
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
  messenger.setMockMethodCallHandler(_duo,
      (call) async => call.method == 'start' ? _hinge(startHinge, 1) : null);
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
  h.api.pending = [testRequest('r1')];
  // Signed in and unlocked, or (cold start) only stored on the device.
  signedIn ? await h.signIn() : await h.seedAccount();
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

const _dialogText = 'probe dialog';

void _openDialog(WidgetTester tester) {
  showDialog<void>(
    context: tester.element(find.byType(RequestsScreen)),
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
      expect(find.byType(RequestsScreen), findsOneWidget);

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
        'no link ever answers a request; pending opens Vault › Pending after '
        'Touch ID', (tester) async {
      final app = await _pumpApp(tester);
      // On the PIN tab when the widget is tapped.
      await tester.tap(byId('tab_pin'));
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 3; i++) {
        await _enter('vaultapprover://pending');
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(app.c.read(openPendingRequestedProvider), isTrue);
      expect(find.byType(RequestsScreen), findsNothing);

      // The automatic prompt was refused; the user taps Unlock and Touch ID
      // succeeds: the real unlock decrypts the stored key.
      expect(app.bio.prompts, greaterThan(0));
      app.bio.result = true;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(_unlocked(app), isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RequestsScreen), findsOneWidget);
      expect(app.c.read(openPendingRequestedProvider), isFalse);
      // Vault › Pending, with the request listed, nothing answered.
      final l = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l.authRequestsTitle), findsWidgets);
      expect(byId('btn_approve'), findsOneWidget);
      expect(_responses(app), isEmpty);
      await _finish(tester, app);
    });

    testWidgets('cold start: the launching link locks; Touch ID, then Pending',
        (tester) async {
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
      // Touch ID: then Pending, nothing answered.
      app.bio.result = true;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(_unlocked(app), isTrue);
      expect(app.c.read(openPendingRequestedProvider), isFalse);
      expect(byId('btn_approve'), findsOneWidget);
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
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(_dialogText), findsNothing);
        expect(find.byType(LockSkeleton), findsOneWidget);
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
