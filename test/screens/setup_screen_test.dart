// The Setup flow, step by step (DESIGN.md §8.3; RD-61, RD-61a, RD-61b):
// Welcome → Server (+ certificate) → Account → [Two-step: method → code] →
// Touch ID (step 4 stores the keys; nothing reaches the keychain before).
// Every behaviour of the former one-form screen is kept: server choice
// (F16), two-step login (F12, A4, A6), new-device verification (F6, A3),
// errors (F1, F9, A8), the session-ended notice (F11), plain http (security
// review), biometrics before any server contact, demo builds (F7).
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart' show isLockedProvider;
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/models/api_error.dart';
import 'package:vault_approver/models/server_environment.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../providers/provider_fakes.dart';
import '../widgets/client_cert_section_test.dart' show FileNameCertService;
import '../widgets/control_id_test.dart' show idsOnBareContainers;
import 'pin/pin_harness.dart' show byId, fieldById;
import 'screen_harness.dart';

final _l = en();

/// Wraps [s] like the app does for emails and hosts inside a sentence.
String _ltr(String s) => '\u2066$s\u2069';

class _Setup {
  _Setup(this.h, this.certs, this.picker);
  final Harness h;
  final FakeClientCertService certs;
  final FakePicker picker;
}

Future<_Setup> _pump(WidgetTester tester,
    {BiometricService? biometrics, SetupPreview? preview}) async {
  // A phone-sized portrait screen.
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final certs = FileNameCertService();
  final picker = FakePicker(null);
  final h = await Harness.create(overrides: [
    biometricServiceProvider.overrideWithValue(biometrics ?? FakeBiometrics()),
    clientCertServiceProvider.overrideWithValue(certs),
    certificateFilePickerProvider.overrideWithValue(picker.call),
  ]);
  await tester.pumpWidget(testApp(h.container, SetupScreen(preview: preview)));
  await tester.pump();
  return _Setup(h, certs, picker);
}

/// Lets the async login chain run without waiting for spinners to stop.
Future<void> _run(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a step change (cross-fade) finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapId(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
  await _settle(tester);
}

/// Welcome → Server (with [serverUrl] typed, or a cloud [region]) →
/// Account.
Future<void> _toAccount(
  WidgetTester tester, {
  String? serverUrl = kServer,
  String? region,
}) async {
  await _tapId(tester, 'btn_continue');
  if (region != null) await _tapId(tester, region);
  if (serverUrl != null) {
    await tester.enterText(fieldById('input_server_url'), serverUrl);
    await tester.pump();
  }
  await _tapId(tester, 'btn_continue');
}

Future<void> _fillAccount(WidgetTester tester) async {
  await tester.enterText(fieldById('input_email'), kEmail);
  await tester.enterText(fieldById('input_master_password'), kPassword);
  await tester.pump();
}

Future<void> _signIn(WidgetTester tester) async {
  await tester.ensureVisible(byId('btn_submit_setup'));
  await tester.pump();
  await tester.tap(byId('btn_submit_setup'));
  await _run(tester);
}

/// The whole way to a sign-in attempt.
Future<void> _signInWith(WidgetTester tester,
    {String? serverUrl = kServer}) async {
  await _toAccount(tester, serverUrl: serverUrl);
  await _fillAccount(tester);
  await _signIn(tester);
}

/// Step 4: "Turn on Touch ID" (here: fingerprint) and let the keys be
/// stored.
Future<void> _touchId(WidgetTester tester) async {
  expect(find.text(_l.setupUiStepOf(4, 4).toUpperCase()), findsOneWidget,
      reason: 'the Touch ID step');
  await tester.ensureVisible(byId('btn_setup_biometric'));
  await tester.pump();
  await tester.tap(byId('btn_setup_biometric'));
  await _run(tester);
}

Future<void> _enterCode(WidgetTester tester, String code) async {
  await tester.enterText(fieldById('input_totp'), code);
  await tester.pump();
}

Future<void> _verify(WidgetTester tester) async {
  await tester.tap(byId('btn_totp_verify'));
  await _run(tester);
}

Future<void> _finish(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
}

/// Answers each Touch ID prompt in turn from [answers]: `true` / `false`,
/// a [Future<bool>] (a prompt still open), or anything else to throw (a
/// locked or missing sensor). Answers `true` once they run out.
class _ScriptedBiometrics extends FakeBiometrics {
  _ScriptedBiometrics(this.answers);

  final List<Object> answers;
  int prompts = 0;
  bool available = true;
  bool deviceSupported = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> isDeviceSupported() async => deviceSupported;

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    prompts++;
    final answer = answers.isEmpty ? true : answers.removeAt(0);
    if (answer is bool) return answer;
    if (answer is Future<bool>) return answer;
    throw answer;
  }
}

/// What a sign-in stores for the account (not the device id, certificates
/// or preferences).
Map<String, String> _accountEntries(Map<String, String> keychain) => {
      for (final e in keychain.entries)
        if (e.key == SecureStorageService.keySession ||
            e.key == SecureStorageService.keyEncryptedUserKey ||
            e.key == SecureStorageService.keyBiometricStorageKey ||
            e.key.startsWith(SecureStorageService.twoFactorRememberPrefix))
          e.key: e.value,
    };

class _NoBiometrics extends FakeBiometrics {
  int checks = 0;

  @override
  Future<bool> isAvailable() async {
    checks++;
    return false;
  }
}

void main() {
  late String protectedKey;

  Map<String, dynamic> ok({String? rememberToken}) => {
        'access_token': 'at',
        'refresh_token': 'rt',
        'expires_in': 3600,
        'Key': protectedKey,
        if (rememberToken != null) 'TwoFactorToken': rememberToken,
      };

  group('steps', () {
    testWidgets('Welcome → Server → Account, Back walks back', (tester) async {
      final s = await _pump(tester);
      // Welcome: app facts, Continue, language; no theme toggle any more.
      expect(find.text(_l.setupUiWelcomeBody), findsOneWidget);
      expect(byId('btn_language'), findsOneWidget);
      expect(byId('btn_theme'), findsNothing);
      expect(byId('btn_back'), findsNothing);

      await _tapId(tester, 'btn_continue');
      expect(find.text(_l.setupUiStepOf(1, 4).toUpperCase()), findsOneWidget);
      expect(find.text(_l.setupUiServerTitle), findsOneWidget);
      expect(byId('btn_language'), findsNothing, reason: 'Welcome only');

      await tester.enterText(fieldById('input_server_url'), kServer);
      await _tapId(tester, 'btn_continue');
      expect(find.text(_l.setupUiStepOf(2, 4).toUpperCase()), findsOneWidget);
      expect(find.text(_l.setupUiSignInTo(_ltr('vault.example.com'))),
          findsOneWidget);

      await _tapId(tester, 'btn_back');
      expect(find.text(_l.setupUiServerTitle), findsOneWidget);
      await _tapId(tester, 'btn_back');
      expect(find.text(_l.setupUiWelcomeBody), findsOneWidget);
      expect(s.h.api.serverCalls, isEmpty);
      await _finish(tester, s.h);
    });

    testWidgets('the server URL is checked before the account step',
        (tester) async {
      final s = await _pump(tester);
      await _tapId(tester, 'btn_continue');
      await tester.enterText(fieldById('input_server_url'), 'https://');
      await _tapId(tester, 'btn_continue');
      expect(find.text(_l.serverUrlRequired), findsOneWidget);
      expect(find.text(_l.setupUiServerTitle), findsOneWidget);

      await tester.enterText(
          fieldById('input_server_url'), 'ftp://vault.example.com');
      await _tapId(tester, 'btn_continue');
      expect(find.text(_l.serverUrlInvalid), findsOneWidget);

      await tester.enterText(fieldById('input_server_url'), kServer);
      await tester.pump();
      expect(find.text(_l.serverUrlInvalid), findsNothing,
          reason: 'editing clears the error');
      expect(find.text(_l.setupUiHttps), findsOneWidget);
      await _finish(tester, s.h);
    });

    testWidgets('empty account fields are reported under each field',
        (tester) async {
      final s = await _pump(tester);
      await _toAccount(tester);
      await tester.tap(byId('btn_submit_setup'));
      await _settle(tester);
      expect(find.text(_l.emailRequired), findsOneWidget);
      expect(find.text(_l.masterPasswordRequired), findsOneWidget);
      await tester.enterText(fieldById('input_email'), 'nope');
      await tester.tap(byId('btn_submit_setup'));
      await _settle(tester);
      expect(find.text(_l.emailInvalid), findsOneWidget);
      expect(s.h.api.serverCalls, isEmpty);
      await _finish(tester, s.h);
    });
  });

  group('server selector (F16)', () {
    for (final (id, env) in [
      ('server_eu', ServerEnvironment.eu),
      ('server_us', ServerEnvironment.us),
    ]) {
      testWidgets('$id → ${env.region.name} environment', (tester) async {
        final s = await _pump(tester);
        protectedKey = await s.h.protectedUserKey();
        s.h.api.onLogin = (_) => ok();
        await _tapId(tester, 'btn_continue');

        // Self-hosted is the default: URL field and certificate row.
        expect(fieldById('input_server_url'), findsOneWidget);
        expect(find.text(_l.setupUiCertHeader.toUpperCase()), findsOneWidget);

        await _tapId(tester, id);
        expect(fieldById('input_server_url'), findsNothing);
        expect(find.text(_l.setupUiCertHeader.toUpperCase()), findsNothing,
            reason: 'no mTLS for the cloud');
        // The chosen region is selected, the cloud is encrypted.
        expect(tester.widget<Semantics>(byId(id)).properties.selected, isTrue);
        expect(find.text(_l.setupUiHttps), findsOneWidget);

        await _tapId(tester, 'btn_continue');
        expect(find.text(_l.setupUiSignInTo(_ltr(Uri.parse(env.baseUrl).host))),
            findsOneWidget);
        await _fillAccount(tester);
        await _signIn(tester);

        expect(s.h.api.preloginUrls, [env.baseUrl]);
        expect(s.h.api.loginCalls.single['serverUrl'], env.baseUrl);
        await _touchId(tester);
        final session = s.h.container.read(sessionProvider).value!;
        expect(session.serverUrl, env.baseUrl);
        expect(session.environment, env);
        expect(session.environment.apiUrl, env.apiUrl);
        await _finish(tester, s.h);
      });
    }

    testWidgets('self-hosted keeps the custom port', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok();
      await _signInWith(tester, serverUrl: 'vault-test.example.org:2053/');
      await _touchId(tester);
      final session = s.h.container.read(sessionProvider).value!;
      expect(session.serverUrl, 'https://vault-test.example.org:2053');
      expect(session.environment.region, ServerRegion.selfHosted);
      await _finish(tester, s.h);
    });
  });

  group('biometrics (setup refuses to store keys without)', () {
    testWidgets('checked before any server contact; Cancel stays',
        (tester) async {
      final none = _NoBiometrics();
      final s = await _pump(tester, biometrics: none);
      await _toAccount(tester);
      await _fillAccount(tester);
      await tester.tap(byId('btn_submit_setup'));
      await _settle(tester);
      expect(find.text(_l.biometricRequiredTitle), findsOneWidget);
      expect(none.checks, 1);
      expect(s.h.api.serverCalls, isEmpty);

      await _tapId(tester, 'btn_biometric_retry');
      expect(none.checks, 2, reason: 'Retry checks again');
      await _tapId(tester, 'btn_biometric_cancel');
      expect(find.text(_l.biometricRequiredTitle), findsNothing);
      expect(s.h.api.serverCalls, isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      await _finish(tester, s.h);
    });
  });

  group('Touch ID step (step 4 of 4, RD-61a)', () {
    testWidgets('the keys are stored only once Touch ID succeeds',
        (tester) async {
      final bio = _ScriptedBiometrics([true]);
      final s = await _pump(tester, biometrics: bio);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok(rememberToken: 'remember-me');
      await _signInWith(tester);

      // The server took it: step 4, and nothing stored or signed in yet.
      expect(find.text(_l.setupUiStepOf(4, 4).toUpperCase()), findsOneWidget);
      expect(find.text(_l.biometricFingerprintStart), findsOneWidget);
      expect(find.text(_l.setupUiBioBody(_l.biometricFingerprint)),
          findsOneWidget);
      expect(find.text(_l.setupUiBioTurnOn(_l.biometricFingerprint)),
          findsOneWidget);
      expect(bio.prompts, 0, reason: 'asked only from the button');
      expect(_accountEntries(await s.h.keychain()), isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      expect(s.h.container.read(userKeyProvider), isNull);
      expect(s.h.api.session, isNull, reason: 'the API is not signed in');
      expect(s.h.container.read(sessionProvider.notifier).hasPreparedSetup,
          isTrue);

      await _touchId(tester);
      expect(bio.prompts, 1);
      // The same end state as a one-go setup.
      final keychain = await s.h.keychain();
      expect(keychain[SecureStorageService.keySession], isNotNull);
      expect(keychain[SecureStorageService.keyEncryptedUserKey], isNotNull);
      expect(keychain[SecureStorageService.keyBiometricStorageKey], isNotNull);
      expect(
          await s.h.storage
              .loadTwoFactorRememberToken(serverUrl: kServer, email: kEmail),
          'remember-me');
      final session = s.h.container.read(sessionProvider).value!;
      expect(session.serverUrl, kServer);
      expect(session.email, kEmail);
      expect(session.accessToken, 'at');
      expect(session.refreshToken, 'rt');
      expect(s.h.api.session?.accessToken, 'at');
      expect(s.h.container.read(userKeyProvider), Harness.userKey);
      expect(s.h.container.read(isLockedProvider), isFalse);
      expect(s.h.container.read(sessionProvider.notifier).hasPreparedSetup,
          isFalse);
      // What was stored opens with biometrics like after any setup.
      final notifier = s.h.container.read(sessionProvider.notifier);
      notifier.lock();
      expect(await notifier.unlockWithBiometrics(), Harness.userKey);
      await _finish(tester, s.h);
    });

    testWidgets(
        'cancel or failure keeps step 4 with a line and Try again; nothing '
        'is stored', (tester) async {
      final bio = _ScriptedBiometrics([false, true]);
      final s = await _pump(tester, biometrics: bio);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok(rememberToken: 'remember-me');
      await _signInWith(tester);

      await tester.tap(byId('btn_setup_biometric'));
      await _run(tester);
      expect(bio.prompts, 1);
      expect(find.text(_l.setupUiStepOf(4, 4).toUpperCase()), findsOneWidget);
      expect(find.text(_l.setupUiBioNotConfirmed(_l.biometricFingerprintStart)),
          findsOneWidget);
      expect(find.text(_l.setupUiTryAgain), findsOneWidget);
      expect(_accountEntries(await s.h.keychain()), isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      expect(s.h.container.read(userKeyProvider), isNull);

      // Try again asks once more; the server is not asked again.
      await _touchId(tester);
      expect(bio.prompts, 2);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      expect(s.h.api.loginCalls, hasLength(1));
      await _finish(tester, s.h);
    });

    testWidgets('a locked or missing sensor says so; nothing is stored',
        (tester) async {
      final lockedOut = PlatformException(code: 'LockedOut');
      final bio = _ScriptedBiometrics([lockedOut, lockedOut]);
      final s = await _pump(tester, biometrics: bio);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok();
      await _signInWith(tester);

      // Locked after too many tries: the passcode still works.
      bio.available = false;
      await tester.tap(byId('btn_setup_biometric'));
      await _run(tester);
      expect(find.text(_l.setupUiBioLockedOut(_l.biometricFingerprintStart)),
          findsOneWidget);

      // No sensor and no passcode.
      bio.deviceSupported = false;
      await tester.tap(byId('btn_setup_biometric'));
      await _run(tester);
      expect(find.text(_l.setupUiBioUnavailable(_l.biometricFingerprintStart)),
          findsOneWidget);
      expect(_accountEntries(await s.h.keychain()), isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      await _finish(tester, s.h);
    });

    testWidgets('Back while Touch ID is asked does nothing', (tester) async {
      final prompt = Completer<bool>();
      final bio = _ScriptedBiometrics([prompt.future]);
      final s = await _pump(tester, biometrics: bio);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok();
      await _signInWith(tester);

      await tester.tap(byId('btn_setup_biometric'));
      await _run(tester);
      expect(find.text(_l.setupUiBioPending(_l.biometricFingerprintStart)),
          findsOneWidget);
      // No Back button meanwhile, and the system back gesture is ignored.
      expect(byId('btn_back'), findsNothing);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text(_l.setupUiStepOf(4, 4).toUpperCase()), findsOneWidget);
      expect(s.h.container.read(sessionProvider.notifier).hasPreparedSetup,
          isTrue);

      prompt.complete(true);
      await _run(tester);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      await _finish(tester, s.h);
    });

    testWidgets('Back from step 4 drops the sign-in: nothing stays',
        (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok(rememberToken: 'remember-me');
      await _signInWith(tester);
      final notifier = s.h.container.read(sessionProvider.notifier);
      expect(notifier.hasPreparedSetup, isTrue);

      await _tapId(tester, 'btn_back');
      expect(find.text(_l.setupUiStepOf(2, 4).toUpperCase()), findsOneWidget);
      expect(notifier.hasPreparedSetup, isFalse);
      await expectLater(notifier.commitSetup(), throwsStateError);
      expect(_accountEntries(await s.h.keychain()), isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      expect(s.h.container.read(userKeyProvider), isNull);

      // Signing in again asks the server again.
      await _signIn(tester);
      expect(s.h.api.loginCalls, hasLength(2));
      await _touchId(tester);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      await _finish(tester, s.h);
    });

    testWidgets('leaving Setup at step 4 drops the sign-in', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok(rememberToken: 'remember-me');
      await _signInWith(tester);
      final notifier = s.h.container.read(sessionProvider.notifier);
      expect(notifier.hasPreparedSetup, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(notifier.hasPreparedSetup, isFalse);
      await expectLater(notifier.commitSetup(), throwsStateError);
      expect(_accountEntries(await s.h.keychain()), isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);
      await _finish(tester, s.h);
    });
  });

  group('two-step login (F12, A4)', () {
    testWidgets(
        'method list → e-mail sends the code first; a wrong code keeps the '
        'step', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (call) {
        final token = call['twoFactorToken'];
        if (token == null) {
          throw const TwoFactorRequiredException(
            availableProviders: [0, 1],
            providerData: {
              1: {'Email': 'u***@example.com'},
            },
          );
        }
        if (token != '123456') {
          throw const InvalidTwoFactorCodeException(
              statusCode: 400, serverMessage: 'Token is invalid');
        }
        return ok(rememberToken: 'remember-me');
      };

      await _signInWith(tester);

      // Method step: both methods plus the recovery code.
      expect(find.text(_l.twoFactorTitle), findsOneWidget);
      expect(find.text(_l.setupUiStepOf(3, 4).toUpperCase()), findsOneWidget);
      expect(find.text(_l.twoFactorProviderAuthenticator), findsOneWidget);
      expect(find.text(_l.twoFactorProviderRecoveryCode), findsOneWidget);
      expect(find.text(_l.setupUi2faEmailHintTo(_ltr('u***@example.com'))),
          findsOneWidget);
      expect(s.h.api.emailCodeRequests, isEmpty);

      await tester.tap(byId('twofactor_provider_1'));
      await _run(tester);
      // send-email-login ran before the code input appeared.
      expect(s.h.api.emailCodeRequests, [kServer]);
      expect(
          find.text(_l.codeSentTo(_ltr('u***@example.com'))), findsOneWidget);
      expect(find.text(_l.twoFactorPromptEmailTo(_ltr('u***@example.com'))),
          findsOneWidget);

      await tester.tap(byId('btn_resend_code'));
      await _run(tester);
      expect(s.h.api.emailCodeRequests, hasLength(2));

      await _enterCode(tester, '000000');
      await _verify(tester);
      expect(find.text(_l.errorInvalidTwoFactorCode), findsOneWidget);
      expect(byId('btn_totp_verify'), findsOneWidget, reason: 'still here');

      await _enterCode(tester, '123456');
      await _verify(tester);
      expect(byId('btn_totp_verify'), findsNothing);

      final logins = s.h.api.loginCalls;
      expect(
          logins.map((c) => c['twoFactorToken']), [null, '000000', '123456']);
      expect(logins.last['twoFactorProvider'], 1);
      expect(logins.last['twoFactorRemember'], isTrue);
      // The same device id on every attempt (F6).
      expect(logins.map((c) => c['deviceId']).toSet(), hasLength(1));
      await _touchId(tester);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      // "Remember this device" stored the server's token (F12/A6).
      expect(
        await s.h.storage
            .loadTwoFactorRememberToken(serverUrl: kServer, email: kEmail),
        'remember-me',
      );
      // One KDF run for the whole flow (keys cached for the retries).
      expect(s.h.api.preloginCalls, 1);
      await _finish(tester, s.h);
    });

    testWidgets(
        'a single authenticator: code step directly, wrong code stays, '
        '"remember" can be turned off', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (call) {
        final token = call['twoFactorToken'];
        if (token == null) {
          throw const TwoFactorRequiredException(availableProviders: [0]);
        }
        if (token != '654321') {
          throw const InvalidTwoFactorCodeException(
              statusCode: 400,
              serverMessage: 'Invalid TOTP code! Server time: 12:00 IP: x');
        }
        return ok();
      };

      await _signInWith(tester);
      expect(find.text(_l.twoFactorTitle), findsNothing);
      expect(find.text(_l.setupUiCodeTitle), findsOneWidget);
      expect(find.text(_l.setupUiCodeFromApp), findsOneWidget);
      // Remember is on by default.
      expect(
          tester
              .widget<Semantics>(byId('chk_remember_device'))
              .properties
              .toggled,
          isTrue);

      await tester.tap(find.text(_l.twoFactorRemember));
      await tester.pump();

      // 6 digits submit on their own.
      await _enterCode(tester, '111111');
      await _run(tester);
      expect(find.text(_l.errorInvalidTwoFactorCode), findsOneWidget);
      expect(find.text(_l.setupUiCodeFromApp), findsOneWidget);

      await _enterCode(tester, '654321');
      await _run(tester);
      expect(find.text(_l.setupUiCodeFromApp), findsNothing);
      expect(s.h.api.loginCalls.last['twoFactorProvider'], 0);
      expect(s.h.api.loginCalls.last['twoFactorRemember'], isFalse);
      await _touchId(tester);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      await _finish(tester, s.h);
    });

    testWidgets('unsupported methods only: explained, not selectable',
        (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) =>
          throw const TwoFactorRequiredException(availableProviders: [7, 2]);

      await _signInWith(tester);
      expect(find.text(_l.twoFactorNoSupportedMethod), findsOneWidget);
      expect(find.text(_l.twoFactorProviderWebAuthn), findsOneWidget);
      expect(find.text(_l.twoFactorNotSupported), findsNWidgets(2));

      await tester.tap(find.text(_l.twoFactorProviderWebAuthn));
      await _run(tester);
      expect(find.text(_l.twoFactorTitle), findsOneWidget,
          reason: 'inactive row');

      // Back ends the attempt: the account step again, nothing more sent.
      await _tapId(tester, 'btn_back');
      await _run(tester);
      expect(find.text(_l.setupUiStepOf(2, 4).toUpperCase()), findsOneWidget);
      expect(s.h.api.loginCalls, hasLength(1));
      // Nothing usable: the caution line says it, not the passkey footer.
      expect(find.text(_l.setupUi2faPasskeyFooter), findsNothing);
      await _finish(tester, s.h);
    });

    testWidgets(
        'a passkey on the account is explained under the list (B21); the '
        'other methods stay usable', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) =>
          throw const TwoFactorRequiredException(availableProviders: [0, 1, 7]);
      await _signInWith(tester);
      expect(find.text(_l.twoFactorTitle), findsOneWidget);
      expect(find.text(_l.setupUi2faPasskeyFooter), findsOneWidget);
      expect(find.text(_l.twoFactorNoSupportedMethod), findsNothing);
      // The passkey row stays, inactive; the footer sits under the box.
      expect(byId('twofactor_provider_7'), findsOneWidget);
      expect(tester.getRect(find.text(_l.setupUi2faPasskeyFooter)).top,
          greaterThan(tester.getRect(byId('twofactor_provider_8')).bottom));
      await _finish(tester, s.h);
    });

    testWidgets(
        'another method goes back to the list; Back from the list '
        'ends the attempt', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) =>
          throw const TwoFactorRequiredException(availableProviders: [0, 3]);
      await _signInWith(tester);
      await tester.tap(byId('twofactor_provider_0'));
      await _run(tester);
      expect(find.text(_l.setupUiCodeTitle), findsOneWidget);

      await _tapId(tester, 'btn_another_method');
      expect(find.text(_l.twoFactorTitle), findsOneWidget);
      await tester.tap(byId('twofactor_provider_3'));
      await _run(tester);
      expect(find.text(_l.twoFactorPromptYubiKey), findsOneWidget);
      // Back from a code goes to the list when there is one.
      await _tapId(tester, 'btn_back');
      expect(find.text(_l.twoFactorTitle), findsOneWidget);
      await _tapId(tester, 'btn_back');
      await _run(tester);
      expect(find.text(_l.setupUiStepOf(2, 4).toUpperCase()), findsOneWidget);
      expect(s.h.api.loginCalls, hasLength(1));
      await _finish(tester, s.h);
    });

    testWidgets('recovery code is normalised and warned about', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (call) {
        if (call['twoFactorToken'] == null) {
          throw const TwoFactorRequiredException(availableProviders: [0, 1]);
        }
        return ok();
      };
      await _signInWith(tester);
      // B21: "Turns off two-step login".
      expect(find.text(_l.setupUi2faRecoveryHint), findsOneWidget);
      await tester.tap(find.text(_l.twoFactorProviderRecoveryCode));
      await _run(tester);
      expect(find.text(_l.twoFactorPromptRecoveryCode), findsOneWidget);
      expect(find.text(_l.twoFactorRemember), findsNothing);
      await _enterCode(tester, 'ABCD EFGH 1234');
      await _verify(tester);
      expect(s.h.api.loginCalls.last['twoFactorToken'], 'abcdefgh1234');
      expect(s.h.api.loginCalls.last['twoFactorProvider'], 8);
      await _finish(tester, s.h);
    });
  });

  group('new-device verification (F6, A3)', () {
    testWidgets('wrong OTP keeps the step; resend; right OTP signs in',
        (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (call) {
        final otp = call['newDeviceOtp'];
        if (otp == null) {
          throw const NewDeviceVerificationRequiredException(
              statusCode: 400,
              serverMessage: 'new device verification required');
        }
        if (otp != '24680135') {
          throw const InvalidNewDeviceOtpException(
              statusCode: 400, serverMessage: 'invalid new device otp');
        }
        return ok();
      };

      await _signInWith(tester);
      expect(find.text(_l.newDeviceTitle), findsOneWidget);
      expect(find.text(_l.twoFactorRemember), findsNothing);

      await _enterCode(tester, '111111');
      await _verify(tester);
      expect(find.text(_l.errorInvalidNewDeviceOtp), findsOneWidget);
      expect(find.text(_l.newDeviceTitle), findsOneWidget);

      await tester.tap(byId('btn_resend_code'));
      await _run(tester);
      expect(s.h.api.newDeviceOtpResends, hasLength(1));
      expect(find.text(_l.codeSent), findsOneWidget);

      await _enterCode(tester, '24680135');
      await _verify(tester);
      expect(find.text(_l.newDeviceTitle), findsNothing);
      final logins = s.h.api.loginCalls;
      expect(
          logins.map((c) => c['newDeviceOtp']), [null, '111111', '24680135']);
      expect(logins.map((c) => c['deviceId']).toSet(), hasLength(1));
      expect(s.h.api.newDeviceOtpResends.single, logins.first['deviceId']);
      await _touchId(tester);
      expect(s.h.container.read(sessionProvider).value, isNotNull);
      await _finish(tester, s.h);
    });
  });

  group('errors (F1, F9): a line under the form, no SnackBar', () {
    testWidgets('a server demanding a client certificate says so',
        (tester) async {
      final s = await _pump(tester);
      s.h.api.onLogin = (_) => throw const ClientCertificateRequiredException();
      await _signInWith(tester);
      expect(find.text(_l.errorClientCertRequired), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      // The way to the certificate page is right there; the server step's
      // row and the page say the server asks for one.
      await _tapId(tester, 'btn_setup_open_cert');
      expect(find.text(_l.setupUiCertRequired), findsOneWidget);
      await _tapId(tester, 'btn_back');
      expect(find.text(_l.setupUiCertRequired), findsOneWidget);
      await _finish(tester, s.h);
    });

    testWidgets('wrong credentials go under the password field',
        (tester) async {
      final s = await _pump(tester);
      s.h.api.onLogin = (_) => throw const InvalidCredentialsException(
          statusCode: 400, serverMessage: 'Username or password is incorrect');
      await _signInWith(tester);
      expect(find.text(_l.setupUiWrongPassword), findsOneWidget);
      expect(byId('text_setup_error'), findsNothing);
      // Typing again clears it.
      await tester.enterText(fieldById('input_master_password'), 'x');
      await tester.pump();
      expect(find.text(_l.setupUiWrongPassword), findsNothing);
      await _finish(tester, s.h);
    });

    testWidgets('429 shows the wait time', (tester) async {
      final s = await _pump(tester);
      s.h.api.onLogin = (_) => throw const RateLimitedException(
          statusCode: 429, retryAfter: Duration(seconds: 30));
      await _signInWith(tester);
      expect(find.text(_l.errorTooManyAttemptsWait(30)), findsOneWidget);
      await _finish(tester, s.h);
    });

    testWidgets("Vaultwarden's own message is shown (F9)", (tester) async {
      final s = await _pump(tester);
      s.h.api.onLogin = (_) => throw ApiException.fromResponse(400, {
            'message': 'This user has been disabled',
            'error': '',
            'error_description': '',
          });
      await _signInWith(tester);
      expect(find.text('This user has been disabled'), findsOneWidget);
      await _finish(tester, s.h);
    });

    testWidgets('an account without a user key gets a clear message (A8)',
        (tester) async {
      final s = await _pump(tester);
      s.h.api.onLogin = (_) => {
            'access_token': 'at',
            'refresh_token': 'rt',
            'expires_in': 3600,
          };
      await _signInWith(tester);
      expect(find.text(_l.errorMissingUserKey), findsOneWidget);
      expect(s.h.container.read(sessionProvider).value, isNull);
      await _finish(tester, s.h);
    });
  });

  group('client certificate on the setup screen (F1)', () {
    testWidgets('the row opens the page; import errors, then a valid import',
        (tester) async {
      final s = await _pump(tester);
      await _tapId(tester, 'btn_continue');
      await tester.enterText(
        fieldById('input_server_url'),
        'https://vault-test.example.org:2053',
      );
      await tester.pump(const Duration(milliseconds: 500)); // debounce
      await tester.pump();
      expect(find.text(_l.setupUiCertNone), findsOneWidget);

      await _tapId(tester, 'btn_cert_open');
      expect(find.text(_l.setupUiCertStatus.toUpperCase()), findsOneWidget);

      s.picker.file = PickedCertificateFile(
        name: 'broken.p12',
        bytes: FakeClientCertService.badFile,
      );
      await tester.tap(find.text(_l.setupUiCertImport));
      await tester.pumpAndSettle();
      await tester.enterText(fieldById('input_cert_password'), 'x');
      await tester.tap(byId('btn_cert_password_import'));
      await tester.pumpAndSettle();
      expect(find.text(_l.errorClientCertUnsupported), findsOneWidget);
      await tester.tap(byId('btn_cert_password_cancel'));
      await tester.pumpAndSettle();

      s.picker.file = PickedCertificateFile(
        name: 'ilia-android.p12',
        bytes: Uint8List.fromList(List.filled(32, 7)),
      );
      await tester.tap(find.text(_l.setupUiCertImport));
      await tester.pumpAndSettle();
      await tester.enterText(fieldById('input_cert_password'), 'nope');
      await tester.tap(byId('btn_cert_password_import'));
      await tester.pumpAndSettle();
      expect(find.text(_l.errorClientCertBadPassword), findsOneWidget);

      await tester.enterText(
          fieldById('input_cert_password'), FakeClientCertService.goodPassword);
      await tester.tap(byId('btn_cert_password_import'));
      await tester.pumpAndSettle();
      expect(s.certs.stored.keys, ['https://vault-test.example.org:2053']);
      expect(find.text('ilia-android'), findsOneWidget);
      expect(find.text('ilia-android.p12'), findsOneWidget);

      // Back on the server step the row names the file (B18).
      await _tapId(tester, 'btn_back');
      expect(find.text('ilia-android.p12'), findsOneWidget);
      await _finish(tester, s.h);
    });
  });

  group('layout', () {
    for (final locale in const [
      Locale('en'),
      Locale('ru'),
      Locale('ar'),
      Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    ]) {
      testWidgets('every step fits 320 pt ($locale)', (tester) async {
        tester.view.physicalSize = const Size(640, 1136);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final certs = FakeClientCertService();
        final h = await Harness.create(overrides: [
          biometricServiceProvider.overrideWithValue(FakeBiometrics()),
          clientCertServiceProvider.overrideWithValue(certs),
        ]);
        h.container.read(sessionEndNoticeProvider.notifier).state =
            SessionEndNotice.signedOutByServer;
        h.api.onLogin = (_) => throw const TwoFactorRequiredException(
              availableProviders: [0, 1, 3, 7],
            );
        await tester.pumpWidget(
            testApp(h.container, const SetupScreen(), locale: locale));
        await tester.pump();
        await _toAccount(tester);
        await _fillAccount(tester);
        await _signIn(tester);
        expect(byId('twofactor_provider_3'), findsOneWidget);
        // The method list scrolls on a small screen.
        await tester.ensureVisible(byId('twofactor_provider_3'));
        await tester.pump();
        await tester.tap(byId('twofactor_provider_3'));
        await _run(tester);
        expect(fieldById('input_totp'), findsOneWidget);
        expect(byId('btn_totp_verify'), findsOneWidget);
        await _finish(tester, h);
      });
    }
  });

  testWidgets('a server-ended session is explained on Welcome (F11)',
      (tester) async {
    final s = await _pump(tester);
    s.h.container.read(sessionEndNoticeProvider.notifier).state =
        SessionEndNotice.sessionEnded;
    await tester.pump();
    expect(find.text(_l.sessionEndedOnServer), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await _finish(tester, s.h);
  });

  group('plain http (security review)', () {
    testWidgets(
        'http:// to another host asks first (no default); Cancel stays on '
        'the server step', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok();
      await _tapId(tester, 'btn_continue');
      await tester.enterText(
          fieldById('input_server_url'), 'http://vault.example.com');
      await tester.pump();
      expect(find.text(_l.setupUiHttp), findsOneWidget);
      await _tapId(tester, 'btn_continue');
      expect(find.text(_l.setupUiHttpTitle), findsOneWidget);
      expect(s.h.api.serverCalls, isEmpty);

      await _tapId(tester, 'btn_plain_http_cancel');
      expect(find.text(_l.setupUiHttpTitle), findsNothing);
      expect(find.text(_l.setupUiServerTitle), findsOneWidget);
      expect(s.h.api.serverCalls, isEmpty);
      expect(s.h.container.read(sessionProvider).value, isNull);

      await _tapId(tester, 'btn_continue');
      await _tapId(tester, 'btn_plain_http_continue');
      expect(find.text(_l.setupUiStepOf(2, 4).toUpperCase()), findsOneWidget);
      await _fillAccount(tester);
      await _signIn(tester);
      expect(s.h.api.loginCalls, hasLength(1));
      await _touchId(tester);
      expect(s.h.container.read(sessionProvider).value?.serverUrl,
          'http://vault.example.com');
      await _finish(tester, s.h);
    });

    testWidgets('http to this device does not ask', (tester) async {
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) => ok();
      await _signInWith(tester, serverUrl: 'http://127.0.0.1:18080');
      expect(find.text(_l.setupUiHttpTitle), findsNothing);
      expect(s.h.api.loginCalls, hasLength(1));
      await _finish(tester, s.h);
    });
  });

  testWidgets('demo builds never sign in or touch certificates (F7)',
      (tester) async {
    demoRuntime.value = true;
    addTearDown(() => demoRuntime.value = false);
    final s = await _pump(tester);
    await _tapId(tester, 'btn_continue');
    expect(find.text(_l.setupUiCertHeader.toUpperCase()), findsNothing);
    await tester.enterText(fieldById('input_server_url'), kServer);
    await _tapId(tester, 'btn_continue');
    await _fillAccount(tester);
    await _signIn(tester);
    expect(s.h.api.serverCalls, isEmpty);
    await expectLater(
      s.h.container.read(sessionProvider.notifier).setup(
            serverUrl: kServer,
            email: kEmail,
            masterPassword: kPassword,
            onProgress: (_) {},
          ),
      throwsStateError,
    );
    expect(s.h.api.serverCalls, isEmpty);
    expect(await s.h.keychain(), isEmpty);
    await _finish(tester, s.h);
  });

  testWidgets('five taps on the version within 2 s open the runtime demo',
      (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.2.0',
      buildNumber: '42',
      buildSignature: '',
    );
    addTearDown(() => demoRuntime.value = false);
    final s = await _pump(tester);
    await tester.pump();
    expect(find.text('1.2.0 (42)'), findsOneWidget);
    // Four taps, a pause longer than 2 s: the count starts over.
    for (var i = 0; i < 4; i++) {
      await tester.tap(byId('text_app_version'));
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The window is wall-clock time.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await tester.tap(byId('text_app_version'));
    await tester.pump();
    expect(demoRuntime.value, isFalse);
    for (var i = 0; i < 4; i++) {
      await tester.tap(byId('text_app_version'));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(demoRuntime.value, isTrue);
    await _finish(tester, s.h);
  });

  group('accessibility', () {
    testWidgets('every step: targets ≥ 44, labelled, ids on their controls',
        (tester) async {
      final handle = tester.ensureSemantics();
      final s = await _pump(tester);
      protectedKey = await s.h.protectedUserKey();
      s.h.api.onLogin = (_) =>
          throw const TwoFactorRequiredException(availableProviders: [0, 1]);
      Future<void> check(String step) async {
        // Every tap target is at least 44×44 (§13 A3). Text fields are
        // the kit's 48 boxes; their editable line is checked there.
        for (final node in find.semantics.byPredicate((n) {
          final d = n.getSemanticsData();
          return !n.isMergedIntoParent &&
              d.hasAction(SemanticsAction.tap) &&
              !d.flagsCollection.isTextField;
        }).evaluate()) {
          expect(node.rect.width, greaterThanOrEqualTo(44 - 0.5),
              reason: '$step: $node');
          expect(node.rect.height, greaterThanOrEqualTo(44 - 0.5),
              reason: '$step: $node');
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline),
            reason: step);
        expect(idsOnBareContainers(), isEmpty, reason: step);
      }

      await check('welcome');
      await _tapId(tester, 'btn_continue');
      await tester.enterText(fieldById('input_server_url'), kServer);
      await tester.pump(const Duration(milliseconds: 500));
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester);
      await check('server');
      await _tapId(tester, 'btn_cert_open');
      await check('certificate');
      await _tapId(tester, 'btn_back');
      await _tapId(tester, 'btn_continue');
      await check('account');
      await _fillAccount(tester);
      await _signIn(tester);
      await check('two-step method');
      await tester.tap(byId('twofactor_provider_1'));
      await _run(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester);
      await check('code');
      handle.dispose();
      await _finish(tester, s.h);
    });
  });

  group('store screenshots (DEMO_MODE previews)', () {
    testWidgets('setup → the server step (B18) with the demo certificate',
        (tester) async {
      final s = await _pump(tester, preview: SetupPreview.forDemoMode('setup'));
      expect(find.text(_l.setupUiServerTitle), findsOneWidget);
      // B18 names the file: "client.p12".
      expect(find.text('client.p12'), findsOneWidget);
      expect(find.text(_l.setupUiCertExpiresIn(9)), findsOneWidget);
      // Nothing reaches a server or the keychain from a preview.
      await tester.tap(byId('btn_continue'));
      await _settle(tester);
      await _fillAccount(tester);
      await _signIn(tester);
      expect(s.h.api.serverCalls, isEmpty);
      expect(s.certs.imports, isEmpty);
      await _finish(tester, s.h);
    });

    testWidgets('totp → the code step (B22)', (tester) async {
      final s = await _pump(tester, preview: SetupPreview.forDemoMode('totp'));
      expect(find.text(_l.setupUiCodeTitle), findsOneWidget);
      expect(
          tester.widget<EditableText>(fieldById('input_totp')).controller.text,
          '481');
      expect(
          tester
              .widget<Semantics>(byId('chk_remember_device'))
              .properties
              .toggled,
          isTrue);
      await _finish(tester, s.h);
    });

    test('other modes start at Welcome', () {
      expect(SetupPreview.forDemoMode('off'), isNull);
      expect(SetupPreview.forDemoMode('main'), isNull);
    });
  });
}
