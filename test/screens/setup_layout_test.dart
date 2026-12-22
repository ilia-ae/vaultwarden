// The Setup steps on an 874-pt iPhone (DESIGN.md B17–B22): each step's one
// primary is pinned under its scrolling content, on screen with the
// self-hosted form and a certificate row, and rides 12 above the keyboard;
// the version line (5-tap demo gesture) is on Welcome when the keyboard is
// down; text ×2 lays out without overflow.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/client_cert_service.dart';
import 'package:vault_approver/theme/app_theme.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../providers/provider_fakes.dart';
import 'pin/pin_harness.dart' show byId, fieldById;
import 'screen_harness.dart';

final _l = en();
const _screenH = 874.0;
const _homeIndicator = 34.0;
const _keyboardH = 336.0;

Future<(Harness, FakeClientCertService)> _pump(WidgetTester tester,
    {double textScale = 1}) async {
  tester.view.physicalSize = const Size(402 * 3, _screenH * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.padding =
      const FakeViewPadding(top: 62 * 3, bottom: _homeIndicator * 3);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.0.5',
    buildNumber: '35',
    buildSignature: '',
  );
  final certs = FakeClientCertService();
  final h = await Harness.create(overrides: [
    biometricServiceProvider.overrideWithValue(FakeBiometrics()),
    clientCertServiceProvider.overrideWithValue(certs),
    certificateFilePickerProvider.overrideWithValue(FakePicker(null).call),
  ]);
  await tester.pumpWidget(testApp(h.container, const SetupScreen()));
  await tester.pump();
  await tester.pump();
  return (h, certs);
}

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

Future<void> _finish(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
}

final _version = find.text('1.0.5 (35)');

/// [finder] is fully on screen above [bottom] and a tap on its centre
/// reaches it (nothing covers it).
void _expectReachable(WidgetTester tester, Finder finder, double bottom) {
  final rect = tester.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(bottom));
  expect(finder.hitTestable(), findsOneWidget);
}

/// Collects layout overflows instead of failing at the first one.
Future<List<String>> _overflowsDuring(Future<void> Function() body) async {
  final overflows = <String>[];
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      overflows.add(text.split('\n').first);
    } else {
      reportError!(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = reportError;
  }
  return overflows;
}

void main() {
  testWidgets('Welcome: Continue and the version line are on screen',
      (tester) async {
    final (h, _) = await _pump(tester);
    final cont = byId('btn_continue');
    _expectReachable(tester, cont, _screenH - _homeIndicator);
    _expectReachable(tester, _version, _screenH - _homeIndicator);
    expect(tester.getRect(_version).bottom,
        lessThanOrEqualTo(tester.getRect(cont).top));
    // 8 above the home indicator (B17: primary 782–832).
    expect(tester.getRect(cont).bottom,
        moreOrLessEquals(_screenH - _homeIndicator - 8, epsilon: 0.5));
    await _finish(tester, h);
  });

  testWidgets(
      'server step with a certificate row: Continue stays on screen, the '
      'form scrolls above it', (tester) async {
    final (h, certs) = await _pump(tester);
    certs.stored[ClientCertService.originOf(kServer)] = ClientCertificateInfo(
      commonName: 'e2e-final-client',
      issuer: 'CN=E2E Final Throwaway CA',
      notAfter: DateTime.now().toUtc().add(const Duration(days: 400)),
    );
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await tester.pump(const Duration(milliseconds: 500)); // debounce
    await tester.pump();
    expect(find.text('e2e-final-client'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    _expectReachable(tester, byId('btn_continue'), _screenH - _homeIndicator);
    await tester.ensureVisible(byId('btn_cert_open'));
    await tester.pump();
    expect(byId('btn_cert_open').hitTestable(), findsOneWidget);
    await _finish(tester, h);
  });

  testWidgets(
      'keyboard up: the primary rides 12 above it, the version '
      'steps aside', (tester) async {
    final (h, _) = await _pump(tester);
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await _tapId(tester, 'btn_continue');
    await tester.showKeyboard(fieldById('input_email'));
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboardH * 3);
    await tester.pump();
    final signIn = byId('btn_submit_setup');
    _expectReachable(tester, signIn, _screenH - _keyboardH);
    expect(tester.getRect(signIn).bottom,
        moreOrLessEquals(_screenH - _keyboardH - 12, epsilon: 0.5));
    // The password field is above the button, not under it.
    expect(tester.getRect(fieldById('input_master_password')).bottom,
        lessThanOrEqualTo(tester.getRect(signIn).top));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    _expectReachable(tester, signIn, _screenH - _homeIndicator);

    // Back on Welcome with the keyboard up: no version line.
    await _tapId(tester, 'btn_back');
    await _tapId(tester, 'btn_back');
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboardH * 3);
    await tester.pump();
    expect(_version, findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    _expectReachable(tester, _version, _screenH - _homeIndicator);
    await _finish(tester, h);
  });

  testWidgets('Sign in with an invalid field out of view scrolls it back',
      (tester) async {
    final (h, _) = await _pump(tester, textScale: 2);
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await _tapId(tester, 'btn_continue');
    // A short viewport (keyboard up, text ×2), scrolled to the bottom: the
    // e-mail field is above the visible part.
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboardH * 3);
    await tester.pump();
    final scrollable = find.byType(Scrollable).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();

    await tester.tap(byId('btn_submit_setup'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final error = tester.getRect(find.text(_l.emailRequired));
    expect(
        error.bottom, lessThan(tester.getRect(byId('btn_submit_setup')).top));
    expect(error.top, greaterThan(0));
    expect(h.api.preloginUrls, isEmpty, reason: 'nothing was sent');
    tester.view.viewInsets = FakeViewPadding.zero;
    await _finish(tester, h);
  });

  for (final scale in const [1.5, 2.0]) {
    testWidgets('text ×$scale: every step lays out without overflow',
        (tester) async {
      late Harness h;
      final overflows = await _overflowsDuring(() async {
        (h, _) = await _pump(tester, textScale: scale);
        await _tapId(tester, 'btn_continue');
        await tester.enterText(fieldById('input_server_url'), kServer);
        await tester.pump(const Duration(milliseconds: 500));
        await _tapId(tester, 'btn_cert_open');
        await _tapId(tester, 'btn_back');
        await _tapId(tester, 'btn_continue');
        for (final id in ['input_email', 'input_master_password']) {
          await tester.ensureVisible(fieldById(id));
          await tester.pump();
          expect(fieldById(id).hitTestable(), findsOneWidget, reason: id);
        }
        expect(byId('btn_submit_setup').hitTestable(), findsOneWidget);
      });
      expect(overflows, isEmpty);
      await _finish(tester, h);
    });
  }

  // §5.17: the kit's field draws the only box and focus ring. The app
  // theme's field decoration is borderless, so Setup needs no local
  // override (the former "plainFields" workaround) to avoid a second,
  // Material outline around a focused field.
  testWidgets('under the app theme a focused field has only the kit ring',
      (tester) async {
    tester.view.physicalSize = const Size(402 * 3, _screenH * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final h = await Harness.create(overrides: [
      biometricServiceProvider.overrideWithValue(FakeBiometrics()),
      clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
      certificateFilePickerProvider.overrideWithValue(FakePicker(null).call),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SetupScreen(),
      ),
    ));
    await tester.pump();
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await tester.pump(const Duration(milliseconds: 500));
    await _tapId(tester, 'btn_continue');
    await tester.tap(fieldById('input_master_password'));
    await tester.pump();
    final decorators =
        tester.widgetList<InputDecorator>(find.byType(InputDecorator));
    expect(decorators, isNotEmpty);
    for (final d in decorators) {
      final deco = d.decoration;
      for (final border in [
        deco.border,
        deco.enabledBorder,
        deco.focusedBorder,
        deco.errorBorder,
        deco.focusedErrorBorder,
      ]) {
        expect(border == null || border == InputBorder.none, isTrue,
            reason: 'no Material outline or underline: $border');
      }
      expect(deco.filled ?? false, isFalse);
    }
    await _finish(tester, h);
  });
}
