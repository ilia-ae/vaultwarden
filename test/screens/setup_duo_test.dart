// Setup on short, wide windows and on the iPhone Duo's inner display: one
// column there put the account card (e-mail, master password) under the
// pinned Set Up button (DEMO_MODE=setup screenshots, 951 × 669). The form
// now comes in two parts — the app and the server first, the account and
// Set Up second — side by side on short wide windows and in the two panes
// of the split tiers, clear of the fold.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/layout/panes.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../providers/provider_fakes.dart';
import 'screen_harness.dart';

typedef _Window = ({
  String name,
  Size size,
  EdgeInsets padding,
  Rect? fold,
});

const List<_Window> _windows = [
  (
    name: 'Duo inner 951×669, fold',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    fold: Rect.fromLTWH(455.5, 0, 40, 669),
  ),
  (
    name: 'Duo inner 669×951, fold',
    size: Size(669, 951),
    padding: EdgeInsets.only(top: 59, bottom: 21),
    fold: Rect.fromLTWH(0, 455.5, 669, 40),
  ),
  (
    name: 'Duo inner 951×669, no bridge',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    fold: null,
  ),
  (
    name: 'Duo outer 678×466',
    size: Size(678, 466),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    fold: null,
  ),
];

Future<Harness> _pump(
  WidgetTester tester,
  _Window w, {
  Locale locale = const Locale('en'),
  double textScale = 1,
}) async {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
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
  final h = await Harness.create(overrides: [
    biometricServiceProvider.overrideWithValue(FakeBiometrics()),
    clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
    certificateFilePickerProvider.overrideWithValue(FakePicker(null).call),
  ]);
  final geometry = ValueNotifier<DuoGeometry?>(w.fold == null
      ? null
      : DuoGeometry(fold: w.fold, hinge: HingeStatus.flat));
  addTearDown(geometry.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: geometry, child: child!),
      home: const SetupScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump();
  return h;
}

Future<void> _finish(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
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
  for (final w in _windows) {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
          '${w.name} ${locale.languageCode}: e-mail, password and Set Up on '
          'screen together, nothing on the fold', (tester) async {
        final h = await _pump(tester, w, locale: locale);
        final l = lookupAppLocalizations(locale);
        final email = find.widgetWithText(TextFormField, l.emailLabel);
        final password =
            find.widgetWithText(TextFormField, l.masterPasswordLabel);
        final setUp = find.widgetWithText(FilledButton, l.setUp);
        final server = find.text(l.serverSection);
        final safe = w.padding.deflateRect(Offset.zero & w.size);
        for (final f in [email, password, setUp]) {
          expect(f.hitTestable(), findsOneWidget, reason: '$f');
          final r = tester.getRect(f);
          expect(safe.inflate(0.5).contains(r.topLeft), isTrue,
              reason: '$f $r');
          expect(safe.inflate(0.5).contains(r.bottomRight), isTrue,
              reason: '$f $r');
        }
        // The password field is above Set Up, not under it.
        expect(tester.getRect(password).bottom,
            lessThanOrEqualTo(tester.getRect(setUp).top));
        final layout =
            AdaptiveScope.of(tester.element(find.byType(SetupScreen)));
        if (layout.isSplit) {
          final (start, end) = seamBand(layout);
          final vertical = layout.tier == LayoutTier.splitVertical;
          final cards = find.byType(ContentCard);
          for (final f in [email, password, setUp, cards]) {
            for (var i = 0; i < f.evaluate().length; i++) {
              // The fields and the server card are whole, not cut by their
              // part's scroll view, at text ×1 (the certificate card under
              // the server may need a scroll in the upper pane).
              var r = tester.getRect(f.at(i));
              final scroll =
                  find.ancestor(of: f.at(i), matching: find.byType(Scrollable));
              final whole = !identical(f, cards) || i == 0;
              if (whole && scroll.evaluate().isNotEmpty) {
                final view = tester.getRect(scroll.first);
                expect(view.inflate(0.5).contains(r.topLeft), isTrue,
                    reason: '$r cut by $view');
                expect(view.inflate(0.5).contains(r.bottomRight), isTrue,
                    reason: '$r cut by $view');
              }
              // What is on screen of it (its scroll view clips the rest).
              if (scroll.evaluate().isNotEmpty) {
                r = r.intersect(tester.getRect(scroll.first));
              }
              final a = vertical ? r.left : r.top;
              final b = vertical ? r.right : r.bottom;
              expect(b <= start + 0.5 || a >= end - 0.5, isTrue,
                  reason: '$r on the fold $start…$end');
            }
          }
          // Reading order: the server part first (left, right in RTL;
          // above when stacked), the account part second.
          final sr = tester.getRect(server);
          final er = tester.getRect(email);
          if (!vertical) {
            expect(sr.bottom, lessThan(er.top));
          } else if (locale.languageCode == 'ar') {
            expect(sr.left, greaterThan(er.right));
          } else {
            expect(sr.right, lessThan(er.left));
          }
        }
        await _finish(tester, h);
      });
    }

    for (final scale in const [1.5, 2.0]) {
      testWidgets('${w.name}, text ×$scale: no overflow, every field reachable',
          (tester) async {
        late Harness h;
        final overflows = await _overflowsDuring(() async {
          h = await _pump(tester, w, textScale: scale);
          final l = lookupAppLocalizations(const Locale('en'));
          for (final label in [l.emailLabel, l.masterPasswordLabel]) {
            final f = find.widgetWithText(TextFormField, label);
            await tester.ensureVisible(f);
            await tester.pump();
            expect(f.hitTestable(), findsOneWidget, reason: label);
          }
          expect(find.widgetWithText(FilledButton, l.setUp).hitTestable(),
              findsOneWidget);
        });
        expect(overflows, isEmpty);
        await _finish(tester, h);
      });
    }
  }

  testWidgets('phones in portrait keep one column', (tester) async {
    final h = await _pump(tester, (
      name: '402×874',
      size: const Size(402, 874),
      padding: const EdgeInsets.only(top: 62, bottom: 34),
      fold: null,
    ));
    final l = lookupAppLocalizations(const Locale('en'));
    final server = tester.getRect(find.text(l.serverSection));
    final email =
        tester.getRect(find.widgetWithText(TextFormField, l.emailLabel));
    expect(server.top, lessThan(email.top));
    expect((server.center.dx - email.center.dx).abs(), lessThan(80));
    await _finish(tester, h);
  });

  for (final w in [_windows[0], _windows[3]]) {
    testWidgets('${w.name}, keyboard up: the account and Set Up stay usable',
        (tester) async {
      final h = await _pump(tester, w);
      final l = lookupAppLocalizations(const Locale('en'));
      final password =
          find.widgetWithText(TextFormField, l.masterPasswordLabel);
      await tester.showKeyboard(password);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      await tester.pump();
      final top = w.size.height - 300;
      for (final f in [
        find.widgetWithText(TextFormField, l.emailLabel),
        password,
        find.widgetWithText(FilledButton, l.setUp),
      ]) {
        await tester.ensureVisible(f);
        await tester.pump();
        expect(f.hitTestable(), findsOneWidget);
        expect(tester.getRect(f).bottom, lessThanOrEqualTo(top + 0.5));
      }
      tester.view.viewInsets = FakeViewPadding.zero;
      await _finish(tester, h);
    });
  }
}
