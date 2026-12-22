// Setup's Welcome step has the language menu (`globe`, DESIGN.md B17; the
// theme toggle is gone — Theme lives in Settings): the settings' choices,
// applied to the steps at once, saved like Settings saves them, and still in
// effect once signed in.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../providers/provider_fakes.dart';
import 'pin/pin_harness.dart' show byId, fieldById, mockPrivacyChannel;
import 'screen_harness.dart';

final _en = lookupAppLocalizations(const Locale('en'));
final _ru = lookupAppLocalizations(const Locale('ru'));
final _ar = lookupAppLocalizations(const Locale('ar'));

/// The real App (not a fixed-locale test app), signed out: the setup screen
/// on an 874-pt iPhone.
Future<Harness> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(402 * 3, 874 * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 62 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.0.5',
    buildNumber: '35',
    buildSignature: '',
  );
  mockPrivacyChannel(tester);
  final h = await Harness.create(overrides: [
    biometricServiceProvider.overrideWithValue(FakeBiometrics()),
    clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
    certificateFilePickerProvider.overrideWithValue(FakePicker(null).call),
  ]);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: const App(),
  ));
  await tester.pump();
  await tester.pump();
  expect(find.byType(SetupScreen), findsOneWidget);
  return h;
}

Future<void> _finish(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _choose(WidgetTester tester, String tag) async {
  await tester.tap(byId('btn_language'));
  await tester.pumpAndSettle();
  await tester.tap(byId('lang_$tag'));
  await tester.pumpAndSettle();
}

Future<Locale?> _storedLocale() async =>
    SettingsService(await SharedPreferences.getInstance()).locale;

/// The menu row of [tag] is the current choice (checkmark, "selected").
bool _checked(WidgetTester tester, String tag) =>
    tester.widget<Semantics>(byId('lang_$tag')).properties.selected ?? false;

void main() {
  testWidgets('language menu: the steps switch at once, the choice is saved',
      (tester) async {
    final h = await _pumpApp(tester);
    expect(find.text(_en.setupUiWelcomeBody), findsOneWidget);
    // In the nav row's trailing glass circle; no theme toggle on Setup.
    expect(byId('btn_theme'), findsNothing);
    final language = tester.getRect(byId('btn_language'));
    expect(language.right, moreOrLessEquals(402 - 16, epsilon: 0.5));
    expect(language.width, greaterThanOrEqualTo(44));

    // The settings' choices; the device language is the current one.
    await tester.tap(byId('btn_language'));
    await tester.pumpAndSettle();
    for (final option in appLanguageOptions(_en)) {
      expect(find.text(option.label), findsOneWidget, reason: option.label);
    }
    expect(_checked(tester, 'system'), isTrue);
    expect(_checked(tester, 'ru'), isFalse);
    await tester.tap(byId('lang_ru'));
    await tester.pumpAndSettle();

    expect(find.text(_ru.setupUiWelcomeBody), findsOneWidget);
    expect(find.text(_ru.setupUiContinue), findsOneWidget);
    expect(find.text(_en.setupUiContinue), findsNothing);
    expect(h.container.read(localeProvider), const Locale('ru'));
    expect(await _storedLocale(), const Locale('ru'));

    await tester.tap(byId('btn_language'));
    await tester.pumpAndSettle();
    expect(_checked(tester, 'ru'), isTrue);
    expect(_checked(tester, 'system'), isFalse);
    await tester.tap(byId('lang_ar'));
    await tester.pumpAndSettle();
    expect(find.text(_ar.setupUiContinue), findsOneWidget);
    expect(Directionality.of(tester.element(find.text(_ar.setupUiContinue))),
        TextDirection.rtl);
    expect(await _storedLocale(), const Locale('ar'));

    // "System" follows the device again (en in tests) and forgets the choice.
    await _choose(tester, 'system');
    expect(find.text(_en.setupUiContinue), findsOneWidget);
    expect(h.container.read(localeProvider), isNull);
    expect(await _storedLocale(), isNull);
    await _finish(tester, h);
  });

  testWidgets('the language picked before signing in stays after sign-in',
      (tester) async {
    final h = await _pumpApp(tester);
    final protectedKey = await h.protectedUserKey();
    h.api.onLogin = (_) => {
          'access_token': 'at',
          'refresh_token': 'rt',
          'expires_in': 3600,
          'Key': protectedKey,
        };
    await _choose(tester, 'ru');

    await tester.tap(byId('btn_continue'));
    await _settle(tester);
    await tester.enterText(fieldById('input_server_url'), kServer);
    await tester.tap(byId('btn_continue'));
    await _settle(tester);
    expect(find.text(_ru.setupUiSignInTitle), findsOneWidget);
    await tester.enterText(fieldById('input_email'), kEmail);
    await tester.enterText(fieldById('input_master_password'), kPassword);
    await tester.tap(byId('btn_submit_setup'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Step 4 reads Russian too; Touch ID stores the keys.
    expect(find.text(_ru.setupUiStepOf(4, 4).toUpperCase()), findsOneWidget);
    await tester.tap(byId('btn_setup_biometric'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(h.container.read(sessionProvider).value, isNotNull);
    expect(find.byType(SetupScreen), findsNothing);
    // The signed-in app reads Russian too.
    expect(find.text(_ru.tabRequests), findsWidgets);
    expect(await _storedLocale(), const Locale('ru'));
    await _finish(tester, h);
  });
}
