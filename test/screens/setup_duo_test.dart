// The Setup steps on the iPhone Duo and wide windows (DESIGN.md B38, B46,
// §4, R8): the cover keeps 375 pt of content with Back in the strip; the
// spread puts the steps on the left page and the form on the right page
// (physical, also in Arabic) with the primary trailing; Stand / Desk is one
// column split by the fold. Nothing tappable or textual sits in the fold
// band; every field and the primary stay reachable at text ×2 and with the
// keyboard up.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';

import '../providers/provider_fakes.dart';
import 'pin/pin_harness.dart' show byId, fieldById;
import 'screen_harness.dart';

typedef _Window = ({
  String name,
  Size size,
  EdgeInsets padding,
  DuoGeometry? geometry,
  UiFrame frame,
});

const List<_Window> _windows = [
  (
    name: 'Duo spread 951×669',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 20),
    geometry: DuoGeometry(
      fold: Rect.fromLTWH(455.5, 0, 40, 669),
      verticalBarEdge: VerticalBarEdge.trailing,
      hinge: HingeStatus.flat,
    ),
    frame: UiFrame.spread,
  ),
  (
    name: 'Duo Stand 669×951',
    size: Size(669, 951),
    padding: EdgeInsets.only(top: 40, bottom: 20),
    geometry: DuoGeometry(
        fold: Rect.fromLTWH(0, 455.5, 669, 40), hinge: HingeStatus.flat),
    frame: UiFrame.stand,
  ),
  (
    name: 'Duo Desk 669×951',
    size: Size(669, 951),
    padding: EdgeInsets.only(top: 40, bottom: 20),
    geometry: DuoGeometry(
        fold: Rect.fromLTWH(0, 455.5, 669, 40), hinge: HingeStatus.halfOpen),
    frame: UiFrame.desk,
  ),
  (
    name: 'Duo cover 466×678',
    size: Size(466, 678),
    padding: EdgeInsets.only(right: 91, bottom: 21),
    geometry: DuoGeometry(
        verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
    frame: UiFrame.cover,
  ),
  (
    name: 'Duo outer 678×466, landscape (compact)',
    size: Size(678, 466),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    geometry: null,
    frame: UiFrame.phone,
  ),
  (
    name: 'wide window 951×669, no bridge',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    geometry: null,
    frame: UiFrame.spread,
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
  final geometry = ValueNotifier<DuoGeometry?>(w.geometry);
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

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(SetupScreen)));

/// [r] (what is on screen of it) keeps out of the fold band.
void _expectClearOfFold(FrameGeometry g, Rect r, String what) {
  final fold = g.fold;
  if (fold == null) return;
  final hits = r.deflate(0.5).overlaps(fold.deflate(0.5));
  expect(hits, isFalse, reason: '$what $r on the fold $fold');
}

void _expectInSafeArea(_Window w, Rect r, String what) {
  final safe = w.padding.deflateRect(Offset.zero & w.size).inflate(0.5);
  expect(safe.contains(r.topLeft) && safe.contains(r.bottomRight), isTrue,
      reason: '$what $r outside $safe');
}

void main() {
  for (final w in _windows) {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
          '${w.name} ${locale.languageCode}: each step in its frame, nothing '
          'on the fold', (tester) async {
        final h = await _pump(tester, w, locale: locale);
        final g = _geometry(tester);
        expect(g.frame, w.frame);

        Future<void> check(List<String> ids) async {
          for (final id in ids) {
            final f = byId(id);
            expect(f, findsOneWidget, reason: id);
            await tester.ensureVisible(f);
            await tester.pump();
            final r = tester.getRect(f);
            expect(f.hitTestable(), findsOneWidget, reason: id);
            final stripItem = (w.frame == UiFrame.cover ||
                    w.frame == UiFrame.spread) &&
                (id == 'btn_back' || id == 'btn_language');
            // Strip items live in the system bar's inset (§4.2).
            if (!stripItem) _expectInSafeArea(w, r, id);
            _expectClearOfFold(g, r, id);
            if (w.frame == UiFrame.spread && id != 'btn_back' &&
                id != 'btn_language') {
              // The form is on the right page, also in Arabic (§13 A1).
              expect(r.left, greaterThanOrEqualTo(g.right!.left), reason: id);
            }
            if (w.frame == UiFrame.cover || w.frame == UiFrame.spread) {
              final inStrip = g.strip!.inflate(0.5).contains(r.center);
              expect(inStrip, id == 'btn_back' || id == 'btn_language',
                  reason: '$id strip ${g.strip}');
            }
          }
        }

        await check(['btn_continue', 'btn_language']);
        await _tapId(tester, 'btn_continue');
        await check(['btn_back', 'input_server_url', 'btn_continue']);
        await tester.enterText(fieldById('input_server_url'), kServer);
        await _tapId(tester, 'btn_continue');
        await check([
          'btn_back',
          'input_email',
          'input_master_password',
          'btn_submit_setup'
        ]);
        // The password field is above the primary, not under it.
        expect(tester.getRect(byId('input_master_password')).bottom,
            lessThanOrEqualTo(tester.getRect(byId('btn_submit_setup')).top));
        if (w.frame == UiFrame.spread) {
          // B46: the primary trails the right page, 200 wide.
          final r = tester.getRect(byId('btn_submit_setup'));
          expect(r.width, moreOrLessEquals(200, epsilon: 0.5));
          final trailing = locale.languageCode == 'ar'
              ? r.left - g.right!.left
              : g.right!.right - r.right;
          expect(trailing, lessThan(40));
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
  }

  for (final w in [_windows[0], _windows[3]]) {
    testWidgets('${w.name}, keyboard up: the account and Sign in stay usable',
        (tester) async {
      final h = await _pump(tester, w);
      await _tapId(tester, 'btn_continue');
      await tester.enterText(fieldById('input_server_url'), kServer);
      await _tapId(tester, 'btn_continue');
      await tester.showKeyboard(fieldById('input_master_password'));
      const keyboard = 260.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 3);
      await tester.pump();
      final top = w.size.height - keyboard;
      final signIn = byId('btn_submit_setup');
      // 12 above the keyboard (§9.3).
      expect(tester.getRect(signIn).bottom,
          moreOrLessEquals(top - 12, epsilon: 0.5));
      for (final f in [
        fieldById('input_email'),
        fieldById('input_master_password'),
        signIn,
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

  testWidgets('Stand, a tall keyboard: Sign in rides above it, off the fold',
      (tester) async {
    final w = _windows[1];
    final h = await _pump(tester, w);
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await _tapId(tester, 'btn_continue');
    final g = _geometry(tester);
    for (final keyboard in const [300.0, 520.0]) {
      await tester.showKeyboard(fieldById('input_email'));
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
      await tester.pump();
      final signIn = byId('btn_submit_setup');
      expect(signIn.hitTestable(), findsOneWidget, reason: '$keyboard');
      final r = tester.getRect(signIn);
      expect(r.bottom, lessThanOrEqualTo(w.size.height - keyboard - 12 + 0.5),
          reason: '$keyboard');
      _expectClearOfFold(g, r, 'btn_submit_setup');
      await tester.ensureVisible(fieldById('input_email'));
      await tester.pump();
      expect(tester.getRect(fieldById('input_email')).bottom,
          lessThanOrEqualTo(r.top));
    }
    tester.view.viewInsets = FakeViewPadding.zero;
    await _finish(tester, h);
  });

  testWidgets('spread: the steps page shows where the flow is (B46)',
      (tester) async {
    final h = await _pump(tester, _windows[0]);
    final l = lookupAppLocalizations(const Locale('en'));
    await _tapId(tester, 'btn_continue');
    await tester.enterText(fieldById('input_server_url'), kServer);
    await _tapId(tester, 'btn_continue');
    final g = _geometry(tester);
    // "Server" done with its host, "Account" current; on the left page.
    final server = find.bySemanticsLabel(l.setupUiStepDone(l.serverSection));
    final account =
        find.bySemanticsLabel(l.setupUiStepCurrent(l.accountSection));
    expect(server, findsOneWidget);
    expect(account, findsOneWidget);
    expect(tester.getRect(account).right, lessThanOrEqualTo(g.fold!.left));
    expect(find.textContaining('vault.example.com'), findsWidgets);
    await _finish(tester, h);
  });

  // G11 (device-only: the half-open division width is unmeasured, §11): a
  // division wider than the 40 pt band moves the form with it, 16 from its
  // edge (x 511 at the 40 pt band, §3.5).
  testWidgets('spread, a 100 pt division: the form keeps 16 from it',
      (tester) async {
    const _Window wide = (
      name: 'Duo spread 951×669, 100 pt division',
      size: Size(951, 669),
      padding: EdgeInsets.only(right: 84, bottom: 20),
      geometry: DuoGeometry(
        fold: Rect.fromLTRB(425.5, 0, 525.5, 669),
        verticalBarEdge: VerticalBarEdge.trailing,
        hinge: HingeStatus.halfOpen,
      ),
      frame: UiFrame.spread,
    );
    final lefts = <double>[];
    for (final w in [_windows[0], wide]) {
      final h = await _pump(tester, w);
      await _tapId(tester, 'btn_continue');
      final g = _geometry(tester);
      expect(g.frame, UiFrame.spread);
      final field = tester.getRect(byId('input_server_url'));
      lefts.add(field.left);
      _expectClearOfFold(g, field, 'input_server_url');
      _expectClearOfFold(
          g, tester.getRect(byId('btn_continue')), 'btn_continue');
      await _finish(tester, h);
    }
    // The page's content edge moves from 511.5 to 541.5 (525.5 + 16).
    expect(lefts[1] - lefts[0], moreOrLessEquals(30, epsilon: 0.01));
  });
}
