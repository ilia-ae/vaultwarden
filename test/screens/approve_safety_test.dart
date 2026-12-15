// Plan stage 7 on the requests screen:
//
// * DUO-69 "Biometrics for every approval" (on by default): Approve sends
//   nothing without a successful fresh biometric check (failed, cancelled,
//   unavailable, an error); off: approves at once as before; Deny never
//   asks; the demo never asks.
// * DUO-66: while the screen is being recorded, mirrored or AirPlayed
//   (PrivacyChannel CaptureChanged), Approve is unavailable with an
//   explanation, on a phone and in the Verify pane; Deny works; capture
//   that starts during the biometric prompt still sends nothing.
// * The Security section of Settings: the biometric switch, and the fold
//   switches (DUO-56/57) only where the bridge reports a hinge.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/pin/pin_section.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart' show PinSwitchRow;
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/privacy_service.dart';
import 'package:vault_approver/widgets/auth_request_card.dart';
import 'package:vault_approver/widgets/verify_pane.dart';

import '../providers/provider_fakes.dart';
import 'pin/pin_harness.dart';

final _l = lookupAppLocalizations(const Locale('en'));
const _codec = StandardMethodCodec();
const _duo = MethodChannel(DuoGeometryService.channelName);

/// Biometrics with a scripted answer; records each prompt's reason.
class _Bio extends Fake implements BiometricService {
  _Bio({
    this.available = true,
    this.answer,
    this.deviceSupported = true,
    this.ownerAnswer = true,
  });

  bool available;

  /// A passcode is set (the device can confirm its owner).
  bool deviceSupported;

  /// The answer of owner prompts (biometrics or passcode), like [answer].
  Object? ownerAnswer;
  final ownerReasons = <String>[];

  /// The answer of the next prompts: a bool, an error to throw, or a
  /// Completer the test completes.
  Object? answer;
  final reasons = <String>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    reasons.add(reason);
    return _answer(answer);
  }

  @override
  Future<bool> isDeviceSupported() async => deviceSupported;

  @override
  Future<bool> authenticateOwner({
    required String reason,
    BiometricAlerts? alerts,
  }) async {
    ownerReasons.add(reason);
    return _answer(ownerAnswer);
  }

  static Future<bool> _answer(Object? a) async {
    if (a is Completer<bool>) return a.future;
    if (a is Exception) throw a;
    return a == true;
  }
}

/// One pending request; records the decisions instead of calling the
/// server (the real notifier's approve/deny are what call
/// respondToAuthRequest).
class _Spy extends AuthRequestsNotifier {
  _Spy(this.items);

  final List<AuthRequest> items;
  final approved = <String>[];
  final denied = <String>[];

  @override
  Future<List<AuthRequest>> build() async => items;

  @override
  void pause() {}

  @override
  void resume() {}

  @override
  Future<void> approve(AuthRequest request) async => approved.add(request.id);

  @override
  Future<void> deny(AuthRequest request) async => denied.add(request.id);
}

class _Screen {
  _Screen(this.h, this.spy, this.bio);

  final Harness h;
  final _Spy spy;
  final _Bio bio;
}

Future<_Screen> _pump(
  WidgetTester tester, {
  _Bio? bio,
  Map<String, Object> prefs = const {},
  Size size = const Size(402, 874),
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  mockPrivacyChannel(tester);
  final spy = _Spy([testRequest('r1')]);
  final b = bio ?? _Bio(answer: true);
  final h = await Harness.create(prefs: prefs, overrides: [
    authRequestsProvider.overrideWith(() => spy),
    biometricServiceProvider.overrideWithValue(b),
    ...overrides,
  ]);
  await h.signIn();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      theme: appTheme(Brightness.dark),
      builder: (context, child) => AppFrame(child: child!),
      home: const RequestsScreen(),
    ),
  ));
  await tester.pump();
  // Past the first load's decision guard.
  await tester.pump(const Duration(milliseconds: 700));
  return _Screen(h, spy, b);
}

Future<void> _finish(WidgetTester tester, _Screen s) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  s.h.dispose();
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.tap(byId(id).first, warnIfMissed: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// The native side reports the capture state (event channel).
Future<void> _capture(WidgetTester tester, bool captured) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    PrivacyService.eventChannelName,
    _codec.encodeSuccessEnvelope(captured),
    (_) {},
  );
  // The event reaches the screen a microtask later; then it rebuilds.
  await tester.pump();
  await tester.pump();
}

FilledButton _approveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.descendant(
        of: byId('btn_approve'), matching: find.byType(FilledButton)));

OutlinedButton _denyButton(WidgetTester tester) =>
    tester.widget<OutlinedButton>(find.descendant(
        of: byId('btn_deny'), matching: find.byType(OutlinedButton)));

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

  group('DUO-69: biometrics for every approval', () {
    testWidgets('on by default: approves only after a successful check',
        (tester) async {
      final s = await _pump(tester);
      expect(s.h.container.read(approveBiometricProvider), isTrue);
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, [_l.approveBiometricReason]);
      expect(s.spy.approved, ['r1']);
      await _finish(tester, s);
    });

    for (final (name, answer) in <(String, Object?)>[
      ('fails', false),
      ('is cancelled', PlatformException(code: 'UserCancelled')),
      ('is locked out', PlatformException(code: 'LockedOut')),
    ]) {
      testWidgets('the check $name: nothing is sent', (tester) async {
        final s = await _pump(tester, bio: _Bio(answer: answer));
        await _tap(tester, 'btn_approve');
        expect(s.bio.reasons, hasLength(1));
        expect(s.spy.approved, isEmpty);
        expect(find.text(_l.approveBiometricFailed), findsOneWidget);
        // The buttons are back for another try.
        expect(_approveButton(tester).onPressed, isNotNull);
        await _finish(tester, s);
      });
    }

    testWidgets(
        'biometrics unavailable with a passcode (a lockout reads the same): '
        'nothing is sent, how to clear a lockout is said', (tester) async {
      final s = await _pump(tester, bio: _Bio(available: false, answer: true));
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, isEmpty);
      expect(s.spy.approved, isEmpty);
      expect(find.text(_l.approveBiometricLockedOut), findsOneWidget);
      // Not pushed towards turning the protection off.
      expect(find.text(_l.approveBiometricUnavailable), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('no passcode (so no biometrics): the way out is said',
        (tester) async {
      final s = await _pump(tester,
          bio: _Bio(available: false, deviceSupported: false, answer: true));
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, isEmpty);
      expect(s.spy.approved, isEmpty);
      expect(find.text(_l.approveBiometricUnavailable), findsOneWidget);
      await _finish(tester, s);
    });

    testWidgets('off: approves at once, no prompt', (tester) async {
      final s = await _pump(tester,
          bio: _Bio(answer: false),
          prefs: {'settings.approve_biometric': false});
      expect(s.h.container.read(approveBiometricProvider), isFalse);
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, isEmpty);
      expect(s.spy.approved, ['r1']);
      await _finish(tester, s);
    });

    testWidgets('Deny never asks', (tester) async {
      final s = await _pump(tester, bio: _Bio(answer: false));
      await _tap(tester, 'btn_deny');
      expect(s.bio.reasons, isEmpty);
      expect(s.spy.denied, ['r1']);
      await _finish(tester, s);
    });

    testWidgets('a second tap during the prompt does not prompt again',
        (tester) async {
      final pending = Completer<bool>();
      final s = await _pump(tester, bio: _Bio(answer: pending));
      await _tap(tester, 'btn_approve');
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, hasLength(1));
      pending.complete(true);
      await tester.pump();
      await tester.pump();
      expect(s.spy.approved, ['r1']);
      await _finish(tester, s);
    });

    testWidgets('the demo never asks', (tester) async {
      final s = await _pump(tester,
          bio: _Bio(answer: false),
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await _tap(tester, 'btn_approve');
      expect(s.bio.reasons, isEmpty);
      expect(s.spy.approved, ['r1']);
      await _finish(tester, s);
    });
  });

  group('DUO-66: no Approve while the screen is captured', () {
    testWidgets('phone: Approve disabled with the reason, Deny works',
        (tester) async {
      final s = await _pump(tester);
      expect(byId('text_approve_blocked_capture'), findsNothing);
      await _capture(tester, true);
      expect(byId('text_approve_blocked_capture'), findsOneWidget);
      expect(find.text(_l.approveBlockedCaptured), findsOneWidget);
      expect(_approveButton(tester).onPressed, isNull);
      expect(_denyButton(tester).onPressed, isNotNull);
      await tester.pump(const Duration(milliseconds: 600));
      await _tap(tester, 'btn_approve');
      expect(s.spy.approved, isEmpty);
      expect(s.bio.reasons, isEmpty);
      await _tap(tester, 'btn_deny');
      expect(s.spy.denied, ['r1']);
      await _finish(tester, s);
    });

    testWidgets('capture ends: Approve is back after the decision guard',
        (tester) async {
      final s = await _pump(tester);
      await _capture(tester, true);
      await _capture(tester, false);
      expect(byId('text_approve_blocked_capture'), findsNothing);
      expect(_approveButton(tester).onPressed, isNotNull);
      // A tap right away is held back (the button just changed)…
      await _tap(tester, 'btn_approve');
      expect(s.spy.approved, isEmpty);
      // …and accepted after 500 ms.
      await tester.pump(const Duration(milliseconds: 500));
      await _tap(tester, 'btn_approve');
      expect(s.spy.approved, ['r1']);
      await _finish(tester, s);
    });

    testWidgets('capture that starts during the prompt: nothing is sent',
        (tester) async {
      final pending = Completer<bool>();
      final s = await _pump(tester, bio: _Bio(answer: pending));
      await _tap(tester, 'btn_approve');
      await _capture(tester, true);
      pending.complete(true);
      await tester.pump();
      await tester.pump();
      expect(s.spy.approved, isEmpty);
      await _finish(tester, s);
    });

    testWidgets('Duo inner display: the Verify pane says why', (tester) async {
      final s = await _pump(tester, size: const Size(951, 669));
      expect(find.byType(VerifyPane), findsOneWidget);
      await _capture(tester, true);
      expect(
        find.descendant(
            of: find.byType(VerifyPane),
            matching: byId('text_approve_blocked_capture')),
        findsOneWidget,
      );
      expect(find.byType(AuthRequestCard), findsNothing);
      expect(_approveButton(tester).onPressed, isNull);
      expect(_denyButton(tester).onPressed, isNotNull);
      await tester.pump(const Duration(milliseconds: 600));
      // The notice makes the request taller than the pane: it scrolls.
      await tester.ensureVisible(byId('btn_deny').first);
      await tester.pump();
      await _tap(tester, 'btn_deny');
      expect(s.spy.denied, ['r1']);
      await _finish(tester, s);
    });
  });

  group('Settings › Security', () {
    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(byId('btn_open_settings').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> scrollTo(WidgetTester tester, String id) async {
      await tester.scrollUntilVisible(byId(id), 120,
          scrollable: find
              .descendant(
                  of: find.byType(DraggableScrollableSheet),
                  matching: find.byType(Scrollable))
              .first);
      await tester.pump();
    }

    Future<void> flip(WidgetTester tester, String id) async {
      await tester
          .tap(find.descendant(of: byId(id), matching: find.byType(Switch)));
      await tester.pump();
      await tester.pump();
    }

    testWidgets(
        'without a hinge: only the biometric switch; turning it off asks '
        'for the device owner once', (tester) async {
      final s = await _pump(tester);
      await openSettings(tester);
      await scrollTo(tester, 'setting_approve_biometric');
      expect(find.text(_l.securitySection), findsOneWidget);
      expect(find.text(_l.approveBiometricSetting), findsOneWidget);
      expect(byId('setting_lock_on_fold'), findsNothing);
      expect(byId('setting_wipe_pin_on_fold'), findsNothing);
      await flip(tester, 'setting_approve_biometric');
      expect(s.bio.ownerReasons, [_l.securityTurnOffReason]);
      expect(s.bio.reasons, isEmpty);
      expect(s.h.container.read(approveBiometricProvider), isFalse);
      // Turning it back on asks nothing.
      await flip(tester, 'setting_approve_biometric');
      expect(s.bio.ownerReasons, hasLength(1));
      expect(s.h.container.read(approveBiometricProvider), isTrue);
      await _finish(tester, s);
    });

    for (final (name, answer) in <(String, Object?)>[
      ('fails', false),
      ('is cancelled', PlatformException(code: 'UserCancelled')),
    ]) {
      testWidgets('turning biometrics off: the check $name, it stays on',
          (tester) async {
        final s = await _pump(tester, bio: _Bio(ownerAnswer: answer));
        await openSettings(tester);
        await scrollTo(tester, 'setting_approve_biometric');
        await flip(tester, 'setting_approve_biometric');
        expect(s.bio.ownerReasons, hasLength(1));
        expect(s.h.container.read(approveBiometricProvider), isTrue);
        await _finish(tester, s);
      });
    }

    testWidgets(
        'turning biometrics off: a second tap during the prompt '
        'does not prompt again', (tester) async {
      final pending = Completer<bool>();
      final s = await _pump(tester, bio: _Bio(ownerAnswer: pending));
      await openSettings(tester);
      await scrollTo(tester, 'setting_approve_biometric');
      await flip(tester, 'setting_approve_biometric');
      await flip(tester, 'setting_approve_biometric');
      expect(s.bio.ownerReasons, hasLength(1));
      pending.complete(true);
      await tester.pump();
      await tester.pump();
      expect(s.h.container.read(approveBiometricProvider), isFalse);
      await _finish(tester, s);
    });

    testWidgets('no passcode: biometrics turn off without a prompt',
        (tester) async {
      final s = await _pump(tester,
          bio: _Bio(available: false, deviceSupported: false));
      await openSettings(tester);
      await scrollTo(tester, 'setting_approve_biometric');
      await flip(tester, 'setting_approve_biometric');
      expect(s.bio.ownerReasons, isEmpty);
      expect(s.h.container.read(approveBiometricProvider), isFalse);
      await _finish(tester, s);
    });

    testWidgets('the demo: biometrics turn off without a prompt',
        (tester) async {
      final s = await _pump(tester,
          bio: _Bio(ownerAnswer: false),
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await openSettings(tester);
      await scrollTo(tester, 'setting_approve_biometric');
      await flip(tester, 'setting_approve_biometric');
      expect(s.bio.ownerReasons, isEmpty);
      expect(s.h.container.read(approveBiometricProvider), isFalse);
      await _finish(tester, s);
    });

    testWidgets('switches are neutral on Android, system on iOS',
        (tester) async {
      final s = await _pump(tester);
      await openSettings(tester);
      await scrollTo(tester, 'setting_approve_biometric');
      final cs = appTheme(Brightness.dark).colorScheme;
      Switch sw() => tester.widget<Switch>(find.descendant(
          of: byId('setting_approve_biometric'),
          matching: find.byType(Switch)));
      expect(sw().value, isTrue);
      expect(sw().activeTrackColor, cs.onSurface);
      expect(sw().activeThumbColor, cs.surface);
      await _finish(tester, s);
    });

    testWidgets('iOS keeps the system switch colours', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.dark).copyWith(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: PinSwitchRow(label: 'x', value: true, onChanged: (_) {}),
        ),
      ));
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.activeTrackColor, isNull);
      expect(sw.activeThumbColor, isNull);
    });

    testWidgets('the PIN tab gets the live "wipe when closed" setting',
        (tester) async {
      final s = await _pump(tester, prefs: {'settings.wipe_pin_on_fold': true});
      await tester.tap(byId('tab_pin').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final section = tester.widget<PinSection>(find.byType(PinSection));
      expect(section.wipeOnFold!(), isTrue);
      s.h.container.read(wipePinOnFoldProvider.notifier).state = false;
      expect(section.wipeOnFold!(), isFalse);
      await _finish(tester, s);
    });

    testWidgets('on the Duo: the fold switches too, off by default',
        (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _duo,
        (call) async => call.method == 'start'
            ? {
                'seq': 1,
                'hinge': 'fullyOpen',
                'window': [402.0, 874.0]
              }
            : null,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(_duo, null));
      final s = await _pump(tester, overrides: [
        duoGeometryServiceProvider.overrideWith((ref) {
          final service = DuoGeometryService(supported: true);
          service.start();
          ref.onDispose(service.dispose);
          return service;
        }),
      ]);
      await openSettings(tester);
      await scrollTo(tester, 'setting_wipe_pin_on_fold');
      expect(find.text(_l.lockOnFoldSetting), findsOneWidget);
      expect(find.text(_l.wipePinOnFoldSetting), findsOneWidget);
      expect(s.h.container.read(lockOnFoldProvider), isFalse);
      expect(s.h.container.read(wipePinOnFoldProvider), isFalse);
      for (final (id, provider) in [
        ('setting_lock_on_fold', lockOnFoldProvider),
        ('setting_wipe_pin_on_fold', wipePinOnFoldProvider),
      ]) {
        await flip(tester, id);
        expect(s.h.container.read(provider), isTrue, reason: id);
      }
      // Turning them on asked nothing.
      expect(s.bio.ownerReasons, isEmpty);
      // Turning "lock when closed" off needs the device owner; refused,
      // it stays on. "Wipe PIN" turns off freely.
      s.bio.ownerAnswer = false;
      await flip(tester, 'setting_lock_on_fold');
      expect(s.bio.ownerReasons, [_l.securityTurnOffReason]);
      expect(s.h.container.read(lockOnFoldProvider), isTrue);
      s.bio.ownerAnswer = true;
      await flip(tester, 'setting_lock_on_fold');
      expect(s.h.container.read(lockOnFoldProvider), isFalse);
      await flip(tester, 'setting_wipe_pin_on_fold');
      expect(s.bio.ownerReasons, hasLength(2));
      expect(s.h.container.read(wipePinOnFoldProvider), isFalse);
      await _finish(tester, s);
    });
  });
}
