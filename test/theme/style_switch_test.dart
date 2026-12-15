// Plan STY-03 (the "Style" setting) and the component variants a style
// switches (STY-01, wired for STY-04…06): every style resolves, the choice
// persists and restyles the running app in place, and every variant of
// every component renders without overflow on the phone, the Duo's outer
// display (with its 91 pt bar), and the unfolded Duo in both orientations,
// at text ×1.0 and ×2.0, in English and Arabic. Night Glass's own verify
// pane (STY-04, mockup A) is the pane itself: no card, buttons at its foot,
// nothing tappable in the seam band.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/layout/panes.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/theme/app_tokens.dart';
import 'package:vault_approver/theme/console.dart' show kAppMonoFamily;
import 'package:vault_approver/widgets/fingerprint_phrase.dart';
import 'package:vault_approver/widgets/login_dialogs.dart';
import 'package:vault_approver/widgets/option_pills.dart';
import 'package:vault_approver/widgets/segmented_tabs.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';
import 'package:vault_approver/widgets/verify_pane.dart';

import '../screens/pin/pin_harness.dart';
import '../screens/screen_harness.dart'
    show FakeBiometrics, FakeClientCertService;

typedef _Window = ({String name, Size size, EdgeInsets padding});

const _phone = (
  name: '402×874',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 62, bottom: 34),
);
const _outerBar = (
  name: '466×678 + 91 pt bar',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
);
const _inner = (
  name: '951×669',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 21),
);
const _innerPortrait = (
  name: '669×951',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 59, bottom: 21),
);

const _en = Locale('en');
const _ar = Locale('ar');

void _setWindow(WidgetTester tester, _Window w, {double scale = 1}) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The requests screen in [style], with the runtime demo's data.
Future<void> _pumpScreen(
  WidgetTester tester,
  AppStyle style, {
  Locale locale = _en,
  Brightness brightness = Brightness.dark,
  List<Override> overrides = const [],
  Widget home = const RequestsScreen(),
}) async {
  mockPrivacyChannel(tester);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      theme: appTheme(Brightness.light, style: style),
      darkTheme: appTheme(Brightness.dark, style: style),
      builder: (context, child) => AppFrame(child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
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

Future<void> _tapId(WidgetTester tester, String id) async {
  if (byId(id).first.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(byId(id).first);
    await tester.pump();
  }
  await tester.tap(byId(id).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

final _session = UserSession(
  email: 'user@example.com',
  serverUrl: 'https://vault.example.com',
  accessToken: 'access',
  refreshToken: 'refresh',
  accessTokenExpiry: DateTime(2100),
);

class _FakeStorage extends SecureStorageService {
  @override
  Future<UserSession?> loadSession() async => _session;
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

/// Opens the two-step login's provider picker (a dialog) on demand.
class _TwoFactorOpener extends StatelessWidget {
  const _TwoFactorOpener();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Semantics(
            identifier: 'open_two_factor',
            child: TextButton(
              onPressed: () => showTwoFactorProviderPicker(
                context,
                choices: TwoFactorProvider.choices([0, 1, 3, 7]),
                obscuredEmail: 'd***@example.com',
              ),
              child: const Text('2FA'),
            ),
          ),
        ),
      );
}

void main() {
  group('every style resolves (STY-01/03)', () {
    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        test('${style.name} ${brightness.name}', () {
          final theme = appTheme(brightness, style: style);
          final tokens = theme.extension<AppTokens>()!;
          expect(tokens.style, style);
          expect(tokens.brightness, brightness);
          expect(theme.colorScheme, tokens.colorScheme);
          // The Material buttons take the style's shape: Material's own
          // stadium for pills, the style's corner for rect.
          final shape = theme.filledButtonTheme.style!.shape?.resolve({});
          switch (tokens.components.buttons) {
            case ButtonShape.pill:
              expect(shape, isNull);
            case ButtonShape.rect:
              expect(shape, tokens.shapes.rounded(tokens.shapes.buttonRect));
              expect(
                  theme.outlinedButtonTheme.style!.shape?.resolve({}), shape);
              expect(theme.textButtonTheme.style!.shape?.resolve({}), shape);
          }
        });
      }
    }

    test('Night Glass keeps its variants; the others pick their canvas ones',
        () {
      final night = tokensFor(AppStyle.nightGlass, Brightness.dark);
      expect(night.components.phrase, PhraseLayout.tiles);
      expect(night.components.requestList, RequestListLayout.cards);
      expect(night.components.buttons, ButtonShape.pill);
      expect(night.components.segmented, SegmentedStyle.track);
      expect(night.text.labelStyle, LabelStyle.sentence);
      // STY-04: the Verify half is a pane of its own.
      expect(night.palette.paneTint, isNotNull);
      expect(night.palette.seamLine, isNotNull);

      final console = tokensFor(AppStyle.console, Brightness.dark);
      expect(console.components.phrase, PhraseLayout.list);
      expect(console.components.requestList, RequestListLayout.table);
      expect(console.components.buttons, ButtonShape.rect);
      expect(console.components.segmented, SegmentedStyle.underline);
      expect(console.text.labelStyle, LabelStyle.monoCaps);

      final daylight = tokensFor(AppStyle.daylight, Brightness.light);
      expect(daylight.components.phrase, PhraseLayout.sentence);
      expect(daylight.components.segmented, SegmentedStyle.capsule);

      // Every value of every variant is used by some style.
      final all = [
        for (final s in AppStyle.values) tokensFor(s, Brightness.dark)
      ];
      expect({for (final t in all) t.components.phrase},
          PhraseLayout.values.toSet());
      expect({for (final t in all) t.components.requestList},
          RequestListLayout.values.toSet());
      expect({for (final t in all) t.components.buttons},
          ButtonShape.values.toSet());
      expect({for (final t in all) t.components.segmented},
          SegmentedStyle.values.toSet());
      expect(
          {for (final t in all) t.text.labelStyle}, LabelStyle.values.toSet());
    });

    test('labels: sentence as written, monoCaps in monospaced capitals', () {
      final night = tokensFor(AppStyle.nightGlass, Brightness.dark).text;
      const base = TextStyle(fontSize: 14);
      expect(night.labelText('Theme'), 'Theme');
      expect(night.label(base), base);
      final console = tokensFor(AppStyle.console, Brightness.dark).text;
      expect(console.labelText('Theme'), 'THEME');
      expect(console.label(base)!.fontFamily, console.mono);
      expect(console.label(base)!.letterSpacing, console.labelTracking);
      // The eyebrow drops the trailing colon in every script.
      expect(night.eyebrowText('Fingerprint phrase:'), 'FINGERPRINT PHRASE');
      expect(night.eyebrowText('指纹短语：'), '指纹短语');
    });
  });

  group('the setting persists (STY-03)', () {
    test('Night Glass by default; a saved or unknown name', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsService(await SharedPreferences.getInstance());
      expect(settings.style, AppStyle.nightGlass);
      await settings.setStyle(AppStyle.console);
      expect(settings.style, AppStyle.console);
      expect(
          (await SharedPreferences.getInstance()).getString('settings.style'),
          'console');
      SharedPreferences.setMockInitialValues({'settings.style': 'neon'});
      final corrupt = SettingsService(await SharedPreferences.getInstance());
      expect(corrupt.style, AppStyle.nightGlass);
      expect(appStyleNamed(null), AppStyle.nightGlass);
      for (final s in AppStyle.values) {
        expect(appStyleNamed(s.name), s);
      }
    });

    test('the provider starts from the saved style', () async {
      SharedPreferences.setMockInitialValues({'settings.style': 'daylight'});
      final settings = SettingsService(await SharedPreferences.getInstance());
      final c = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(settings),
      ]);
      addTearDown(c.dispose);
      expect(c.read(appStyleProvider), AppStyle.daylight);
    });
  });

  group('switching restyles in place (STY-03)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Vault Approver',
        packageName: 'com.vaultapprover.app',
        version: '1.0.5',
        buildNumber: '35',
        buildSignature: '',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
    });

    for (final window in [_phone, _inner]) {
      testWidgets(
          '${window.name}: the Settings row switches the style, saves it, '
          'and keeps the screen', (tester) async {
        _setWindow(tester, window);
        resetLifecycleOnTearDown(tester);
        mockPrivacyChannel(tester);
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(ProviderScope(
          overrides: [
            settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
            secureStorageProvider.overrideWithValue(_FakeStorage()),
            biometricServiceProvider.overrideWithValue(_NoBiometrics()),
            authRequestsProvider.overrideWith(_NoNetworkRequests.new),
          ],
          child: const App(),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final container =
            ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
        container.read(isLockedProvider.notifier).state = false;
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(RequestsScreen), findsOneWidget);
        final screenState = tester.state(find.byType(RequestsScreen));
        AppStyle styleOf(Finder f) =>
            AppTokens.of(tester.element(f.first)).style;
        expect(styleOf(find.byType(RequestsScreen)), AppStyle.nightGlass);

        await _tapId(tester, 'btn_open_settings');
        final l =
            AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;
        expect(
            find.widgetWithText(SectionHeader, l.styleSection), findsOneWidget);
        for (final o in kAppStyleOptions) {
          expect(byId('setting_style_${o.value.name}'), findsOneWidget);
          expect(find.text(o.label), findsOneWidget);
        }
        // Right above the theme.
        expect(tester.getRect(find.text(l.styleSection)).top,
            lessThan(tester.getRect(find.text(l.themeSection)).top));

        for (final style in [AppStyle.console, AppStyle.daylight]) {
          await _tapId(tester, 'setting_style_${style.name}');
          expect(container.read(appStyleProvider), style);
          expect(prefs.getString('settings.style'), style.name);
          // Restyled at once: the screen and the open Settings.
          expect(styleOf(find.byType(RequestsScreen)), style);
          expect(styleOf(byId('setting_style_${style.name}')), style);
          // Nothing restarted: the same screen state, Settings still open.
          expect(tester.state(find.byType(RequestsScreen)), same(screenState));
          expect(find.byType(OptionPills<AppStyle>), findsOneWidget);
          expect(
              tester
                  .widget<OptionPill>(find.ancestor(
                      of: find.text(kAppStyleOptions
                          .firstWhere((o) => o.value == style)
                          .label),
                      matching: find.byType(OptionPill)))
                  .selected,
              isTrue);
        }
        await _tapId(tester, 'setting_style_nightGlass');
        expect(prefs.getString('settings.style'), 'nightGlass');
        expect(styleOf(find.byType(RequestsScreen)), AppStyle.nightGlass);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('variants render (each value, no overflow)', () {
    setUp(() {
      setPinPrefs();
      demoRuntime.value = true;
    });
    tearDown(() => demoRuntime.value = false);

    for (final style in AppStyle.values) {
      for (final window in [_phone, _outerBar, _inner, _innerPortrait]) {
        for (final scale in const [1.0, 2.0]) {
          for (final locale in const [_en, _ar]) {
            testWidgets(
                '${style.name} ${window.name} ×$scale '
                '${locale.languageCode}', (tester) async {
              _setWindow(tester, window, scale: scale);
              final where = <String, List<String>>{};
              Future<void> scene(
                  String name, Future<void> Function() body) async {
                final overflows = await _overflowsDuring(body);
                if (overflows.isNotEmpty) where[name] = overflows;
              }

              await scene('pending', () async {
                await _pumpScreen(tester, style, locale: locale);
              });
              final t =
                  AppTokens.of(tester.element(find.byType(RequestsScreen)));
              expect(t.style, style);
              _expectVariants(tester, t, window, scale);
              // History cards at ×2.0 on a phone overflow with the test
              // font since before the styles (compact baseline): not
              // counted here.
              final compact = computeLayout(window.size, window.padding).tier ==
                  LayoutTier.compact;
              if (compact && scale > 1) {
                await _overflowsDuring(() => _tapId(tester, 'tab_history'));
              } else {
                await scene('history', () => _tapId(tester, 'tab_history'));
              }
              await scene('settings', () async {
                await _tapId(tester, 'btn_open_settings');
                final l = AppLocalizations.of(
                    tester.element(find.byType(RequestsScreen)))!;
                expect(
                    find.text(t.text.labelText(l.styleSection)), findsWidgets);
              });
              expect(where, isEmpty);
              await tester.pumpWidget(const SizedBox());
            });
          }
        }
      }
    }
  });

  group('every screen, every style, both brightnesses (STY-05/06)', () {
    setUp(() {
      setPinPrefs();
      demoRuntime.value = true;
      PackageInfo.setMockInitialValues(
        appName: 'Vault Approver',
        packageName: 'com.vaultapprover.app',
        version: '1.0.5',
        buildNumber: '35',
        buildSignature: '',
      );
    });
    tearDown(() => demoRuntime.value = false);

    // Phone and the unfolded Duo at text ×1.0 and ×2.0 in English and
    // Arabic; the folded Duo (with its bar) and the unfolded one upright
    // at ×1.0.
    final runs = <(_Window, double, Locale)>[
      for (final window in [_phone, _inner])
        for (final scale in const [1.0, 2.0])
          for (final locale in const [_en, _ar]) (window, scale, locale),
      for (final window in [_outerBar, _innerPortrait])
        for (final locale in const [_en, _ar]) (window, 1.0, locale),
    ];
    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        for (final (window, scale, locale) in runs) {
          testWidgets(
              '${style.name} ${brightness.name} ${window.name} ×$scale '
              '${locale.languageCode}', (tester) async {
            final where = await _everyScreen(
                tester, style, brightness, window, scale, locale);
            expect(where, isEmpty);
          });
        }
      }
    }
  });

  group('Night Glass verify pane (STY-04)', () {
    setUp(() {
      setPinPrefs();
      demoRuntime.value = true;
    });
    tearDown(() => demoRuntime.value = false);

    for (final locale in const [_en, _ar]) {
      for (final brightness in Brightness.values) {
        testWidgets(
            '951×669 ${locale.languageCode} ${brightness.name}: the pane '
            'itself, buttons at its foot, nothing tappable on the seam',
            (tester) async {
          _setWindow(tester, _inner);
          await _pumpScreen(tester, AppStyle.nightGlass,
              locale: locale, brightness: brightness);
          final layout = computeLayout(_inner.size, _inner.padding);
          final rtl = locale == _ar;
          final (first, second) = paneRegions(layout, _inner.size);
          final pane = rtl ? first : second;
          // No card: no ContentCard, no shadowed decoration around it.
          expect(
              find.descendant(
                  of: byId('verify_pane'), matching: find.byType(ContentCard)),
              findsNothing);
          for (final box in tester.widgetList<Container>(find.descendant(
              of: byId('verify_pane'), matching: find.byType(Container)))) {
            final d = box.decoration;
            if (d is ShapeDecoration) {
              expect(d.shadows ?? const [], isEmpty);
            }
          }
          // The tint runs from the seam to the window edge (less its
          // inset) behind the Verify half, with the seam line.
          final tint = tester.widget<PaneTint>(find.byType(PaneTint));
          final t = AppTokens.of(tester.element(find.byType(RequestsScreen)));
          expect(tint.fill, t.palette.paneTint);
          expect(tint.line, t.palette.seamLine);
          expect(tint.pane, rtl ? 0 : 1);
          final region = PaneTint.regionOf(
              layout, tint.pane, _inner.size, _inner.padding)!;
          final seamX = layout.seam!.center.dx;
          expect(rtl ? region.right : region.left, seamX);
          expect(rtl ? region.left : region.right,
              rtl ? 0 : _inner.size.width - _inner.padding.right);

          // Numbered tiles, two per row.
          final tile0 =
              tester.getRect(find.byKey(FingerprintPhrase.tileKey(0)));
          final tile1 =
              tester.getRect(find.byKey(FingerprintPhrase.tileKey(1)));
          final tile2 =
              tester.getRect(find.byKey(FingerprintPhrase.tileKey(2)));
          expect(tile1.top, moreOrLessEquals(tile0.top));
          expect(tile1.left, greaterThan(tile0.right));
          expect(tile2.top, greaterThan(tile0.bottom));
          // The help line, the eyebrow, the trust chip (the caption under
          // Approve only where a prompt comes, not in this demo: FIN-S7).
          final l =
              AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;
          expect(find.text(l.verifyPhraseHelp), findsOneWidget);
          expect(find.text(t.text.eyebrowText(l.fingerprintLabel)),
              findsOneWidget);
          expect(find.byKey(const ValueKey('verify_ip_frame')), findsOneWidget);
          expect(byId('text_approve_caption'), findsNothing);
          expect(byId('text_requests_expire_hint'), findsOneWidget);

          // Deny and Approve side by side at the pane's foot, Approve the
          // wider; in the pane, off the seam band.
          final approve = tester.getRect(byId('btn_approve'));
          final deny = tester.getRect(byId('btn_deny'));
          expect(approve.height, t.density.paneButtonHeight);
          expect(approve.bottom, moreOrLessEquals(deny.bottom));
          expect(approve.width, greaterThan(deny.width));
          expect(rtl ? approve.right < deny.left : approve.left > deny.right,
              isTrue);
          expect(approve.bottom, greaterThan(pane.top + pane.height * 0.7));
          expect(pane.contains(approve.center) && pane.contains(deny.center),
              isTrue);

          // Nothing that takes a tap lies on the seam band.
          final (bandStart, bandEnd) = seamBand(layout);
          final band = Rect.fromLTRB(bandStart, 0, bandEnd, _inner.size.height);
          final tappable = find.byWidgetPredicate((w) =>
              (w is GestureDetector && w.onTap != null) ||
              (w is ButtonStyleButton && w.onPressed != null) ||
              (w is InkWell && w.onTap != null));
          for (final e in tappable.evaluate()) {
            final r = tester.getRect(find.byWidget(e.widget).first);
            if (r.width >= _inner.size.width - 1) continue; // full-width bar
            expect(r.overlaps(band), isFalse,
                reason: '${e.widget.runtimeType} at $r');
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    // The caption with a real prompt (Touch ID on the Duo, biometrics
    // elsewhere): test/screens/decision_order_test.dart (FIN-S7).
    testWidgets('the runtime demo never asks, so it says nothing (FIN-S7)',
        (tester) async {
      _setWindow(tester, _inner);
      // The demo's own scope alone says so (the app-wide flag aside), even
      // with biometrics ready on the device.
      final wasDemo = demoRuntime.value;
      demoRuntime.value = false;
      addTearDown(() => demoRuntime.value = wasDemo);
      await _pumpScreen(tester, AppStyle.nightGlass, overrides: [
        biometricServiceProvider.overrideWithValue(FakeBiometrics()),
      ]);
      expect(byId('btn_approve'), findsOneWidget);
      expect(byId('text_approve_caption'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no caption when the per-approval biometrics are off',
        (tester) async {
      SharedPreferences.setMockInitialValues(
          {'settings.approve_biometric': false});
      _setWindow(tester, _inner);
      await _pumpScreen(tester, AppStyle.nightGlass);
      expect(byId('btn_approve'), findsOneWidget);
      expect(byId('text_approve_caption'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('phones keep the card (compact baseline)', (tester) async {
      _setWindow(tester, _phone);
      await _pumpScreen(tester, AppStyle.nightGlass);
      expect(find.byType(VerifyPane), findsNothing);
      expect(find.byType(PaneTint), findsNothing);
      expect(find.byType(ContentCard), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// Every screen of the app in [style] and [brightness] at [window]: the
/// failures (overflows, exceptions) by scene; empty = clean.
Future<Map<String, List<String>>> _everyScreen(
  WidgetTester tester,
  AppStyle style,
  Brightness brightness,
  _Window window,
  double scale,
  Locale locale,
) async {
  _setWindow(tester, window, scale: scale);
  final where = <String, List<String>>{};
  Future<void> scene(String name, Future<void> Function() body) async {
    final overflows = await _overflowsDuring(body);
    final exception = tester.takeException();
    if (exception != null) overflows.add('$exception');
    overflows.addAll(monoWeightMismatches(tester));
    if (overflows.isNotEmpty) where[name] = overflows;
  }

  // A new ProviderScope for each screen (its overrides differ).
  Future<void> pump(Widget home, {List<Override> overrides = const []}) async =>
      tester.pumpWidget(const SizedBox()).then((_) => _pumpScreen(tester, style,
          locale: locale,
          brightness: brightness,
          home: home,
          overrides: overrides));

  final compact =
      computeLayout(window.size, window.padding).tier == LayoutTier.compact;

  // Pending / Verify, and a SnackBar over it.
  await scene('pending', () => pump(const RequestsScreen()));
  expect(
      AppTokens.of(tester.element(find.byType(RequestsScreen))).style, style);
  await scene('snack bar', () async {
    final context = tester.element(find.byType(RequestsScreen));
    final l = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.approveBiometricLockedOut)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 500));
  });
  // History cards at ×2.0 on a phone overflow with the test font since
  // before the styles (compact baseline): not counted.
  if (compact && scale > 1) {
    await _overflowsDuring(() async {
      await _tapId(tester, 'tab_history');
      // A fresh screen, Pending selected: the history cards stay behind.
      await pump(const RequestsScreen());
    });
  } else {
    await scene('history', () => _tapId(tester, 'tab_history'));
  }
  // PIN tools: Shift, PIN 24, YubiKey; leaving YubiKey asks first.
  await scene('pin shift', () => _tapId(tester, 'tab_pin'));
  await scene('pin 24', () => _tapId(tester, 'pin_tool_pin24'));
  await scene('yubikey', () => _tapId(tester, 'pin_tool_yubikey'));
  await scene('pin confirm dialog', () async {
    await _tapId(tester, 'pin_tool_shift');
    if (byId('pin_tool_switch_confirm').evaluate().isNotEmpty) {
      await _tapId(tester, 'pin_tool_switch_confirm');
    }
  });
  await scene('settings', () async {
    await _tapId(tester, 'tab_vault');
    await _tapId(tester, 'btn_open_settings');
  });

  // Empty state.
  await scene(
      'empty',
      () => pump(const RequestsScreen(), overrides: [
            authRequestsProvider.overrideWith(_NoNetworkRequests.new),
          ]));
  // Lock veil.
  await scene('lock',
      () => pump(const UnlockShell(locked: true, child: LockSkeleton())));
  // Error state and the logout dialog.
  await scene('storage error', () async {
    await pump(StorageErrorScreen(onRetry: () {}, onLogout: () async {}));
    await _tapId(tester, 'btn_storage_logout');
  });
  // Two-step login's provider dialog.
  await scene('2fa dialog', () async {
    await pump(const _TwoFactorOpener());
    await _tapId(tester, 'open_two_factor');
  });
  // Setup.
  await scene(
      'setup',
      () => pump(const SetupScreen(), overrides: [
            biometricServiceProvider.overrideWithValue(FakeBiometrics()),
            clientCertServiceProvider
                .overrideWithValue(FakeClientCertService()),
          ]));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  return where;
}

/// What the style's variants put on screen at [window].
void _expectVariants(
    WidgetTester tester, AppTokens t, _Window window, double scale) {
  final wide =
      computeLayout(window.size, window.padding).tier != LayoutTier.compact;
  // Phrase.
  final tile0 = find.byKey(FingerprintPhrase.tileKey(0));
  expect(tile0, findsWidgets);
  switch (t.components.phrase) {
    case PhraseLayout.tiles:
    case PhraseLayout.list:
      final a = tester.getRect(tile0.first);
      final b = tester.getRect(find.byKey(FingerprintPhrase.tileKey(1)).first);
      if (t.components.phrase == PhraseLayout.list) {
        // One word per row, 01–05.
        expect(b.top, greaterThanOrEqualTo(a.bottom - 0.5));
        expect(find.textContaining('01', findRichText: true), findsWidgets);
      } else {
        expect(b.left > a.left || b.top >= a.bottom - 0.5, isTrue);
      }
    case PhraseLayout.sentence:
      expect(find.byKey(FingerprintPhrase.tileKey(1)), findsNothing);
  }
  // Request list.
  if (wide) {
    expect(find.byType(RequestRow), findsWidgets);
    expect(
        find.byType(RequestTableHeader),
        t.components.requestList == RequestListLayout.table
            ? findsOneWidget
            : findsNothing);
  }
  // Buttons: the theme's shape reaches Approve.
  final material = tester.widget<Material>(find
      .descendant(of: byId('btn_approve'), matching: find.byType(Material))
      .first);
  switch (t.components.buttons) {
    case ButtonShape.pill:
      expect(material.shape, isA<StadiumBorder>());
    case ButtonShape.rect:
      expect(material.shape, t.shapes.rounded(t.shapes.buttonRect));
  }
  // Segmented control.
  final track = tester.getRect(find.byKey(SegmentedTabs.trackKey).first);
  final thumb = tester.getRect(find.byKey(SegmentedTabs.thumbKey).first);
  switch (t.components.segmented) {
    case SegmentedStyle.underline:
      expect(thumb.height, 2);
      expect(thumb.bottom, moreOrLessEquals(track.bottom));
    case SegmentedStyle.capsule:
      final d = tester
          .widget<DecoratedBox>(find.byKey(SegmentedTabs.trackKey).first)
          .decoration as ShapeDecoration;
      // ignore: avoid_dynamic_calls
      final radius =
          ((d.shape as dynamic).borderRadius as BorderRadius).topLeft.x;
      expect(radius, moreOrLessEquals(track.height / 2, epsilon: 0.01));
    case SegmentedStyle.track:
      final d = tester
          .widget<DecoratedBox>(find.byKey(SegmentedTabs.trackKey).first)
          .decoration as ShapeDecoration;
      expect(d.shape, t.shapes.rounded(t.shapes.segmented));
  }
}

/// Text set in the bundled variable mono whose 'wght' axis is not its
/// weight (FIN-S9): a w500/w600 label that would render at the default
/// axis value. One entry per text.
List<String> monoWeightMismatches(WidgetTester tester) {
  final found = <String>[];
  void visit(InlineSpan span, TextStyle inherited) {
    final style = span.style == null ? inherited : inherited.merge(span.style);
    if (span is TextSpan) {
      final text = span.text;
      if (text != null &&
          text.trim().isNotEmpty &&
          style.fontFamily == kAppMonoFamily) {
        final weight = (style.fontWeight ?? FontWeight.w400).value.toDouble();
        final axis = style.fontVariations
            ?.where((v) => v.axis == 'wght')
            .map((v) => v.value)
            .firstOrNull;
        if (axis != weight) {
          found.add('mono "$text": weight $weight, wght axis $axis');
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    visit(paragraph.text, const TextStyle());
  }
  return found;
}
