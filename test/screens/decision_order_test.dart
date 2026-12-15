// The decision buttons across styles (finish list FIN-S1…S4):
//
// * FIN-S1: a style change — the setting, a theme that changes under the
//   screen, cloud sync from another device — and a text-size change move
//   Deny and Approve (Daylight stacks Approve above Deny; the others put
//   them side by side), so the 500 ms decision guard starts again: a tap
//   aimed at the old layout never lands on Approve.
// * FIN-S2: screen readers and keyboard focus meet Deny before Approve in
//   every style, also where Daylight draws Approve on top.
// * FIN-S3/S4: Daylight's geometry — Approve above Deny, both full width —
//   on a phone, in the Verify pane and in the unfolded portrait's decision
//   bar (the pane button height there too).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/glass.dart' show ContentCard;
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/theme/app_tokens.dart';
import 'package:vault_approver/widgets/verify_pane.dart';

import '../providers/provider_fakes.dart';
import 'pin/pin_harness.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;

class _Bio extends Fake implements BiometricService {
  _Bio({this.available = true});

  /// Biometrics enrolled (and not locked out).
  final bool available;

  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> authenticate(
          {String reason = '', BiometricAlerts? alerts}) async =>
      true;
  @override
  Future<bool> isDeviceSupported() async => true;
  @override
  Future<bool> authenticateOwner(
          {required String reason, BiometricAlerts? alerts}) async =>
      true;
}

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

/// What the screen is themed with: the style setting, or — when
/// [themeStyle] is given — a theme that does not follow the setting (the
/// path where only the theme reaches the screen).
Future<(Harness, _Spy)> _pump(
  WidgetTester tester,
  Size size,
  AppStyle style, {
  ValueNotifier<AppStyle>? themeStyle,
  EdgeInsets padding = EdgeInsets.zero,
  TextDirection? direction,
  bool approveBiometric = false,
  List<AuthRequest>? requests,
  BiometricService? biometrics,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    top: padding.top * 3,
    bottom: padding.bottom * 3,
    left: padding.left * 3,
    right: padding.right * 3,
  );
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  mockPrivacyChannel(tester);
  final spy = _Spy(requests ?? [testRequest('r1')]);
  final h = await Harness.create(prefs: {
    'settings.approve_biometric': approveBiometric,
    'settings.style': style.name,
  }, overrides: [
    authRequestsProvider.overrideWith(() => spy),
    biometricServiceProvider.overrideWithValue(biometrics ?? _Bio()),
    ...overrides,
  ]);
  await h.signIn();
  Widget app(AppStyle s) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: direction == TextDirection.rtl
            ? const Locale('ar')
            : const Locale('en'),
        theme: appTheme(Brightness.light, style: s),
        darkTheme: appTheme(Brightness.dark, style: s),
        themeMode: ThemeMode.dark,
        builder: (context, child) => AppFrame(child: child!),
        home: const RequestsScreen(),
      );
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: themeStyle != null
        ? ValueListenableBuilder<AppStyle>(
            valueListenable: themeStyle,
            builder: (_, s, __) => app(s),
          )
        : Consumer(
            builder: (context, ref, _) => app(ref.watch(appStyleProvider))),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  return (h, spy);
}

Future<void> _finish(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  h.dispose();
}

Rect _rect(WidgetTester tester, String id) => tester.getRect(byId(id).first);

/// Taps Approve right after a change, then once the guard is quiet again.
Future<void> _expectGuarded(WidgetTester tester, _Spy spy) async {
  await tester.pump(const Duration(milliseconds: 100));
  // Larger text can push the pane's foot below the window.
  await tester.ensureVisible(byId('btn_approve').first);
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(byId('btn_approve').first, warnIfMissed: false);
  await tester.pump();
  expect(spy.approved, isEmpty,
      reason: 'Approve took a tap inside the 500 ms after the layout moved');
  await tester.pump(const Duration(milliseconds: 600));
  await tester.ensureVisible(byId('btn_approve').first);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(byId('btn_approve').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(spy.approved, ['r1'], reason: 'and works once the guard re-arms');
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
        appName: 'Vault Approver',
        packageName: 'com.vaultapprover.app',
        version: '1.2.0',
        buildNumber: '41',
        buildSignature: '');
  });

  group('FIN-S1 a style or text-size change re-arms the decision guard', () {
    for (final size in const [Size(951, 669), Size(402, 874)]) {
      testWidgets('$size: a synced style switch (Daylight → Night Glass)',
          (tester) async {
        final (h, spy) = await _pump(tester, size, AppStyle.daylight);
        // Daylight: Deny is the full-width bottom button; aim at its end,
        // where Night Glass then puts Approve.
        final deny = _rect(tester, 'btn_deny');
        final aim = Offset(deny.right - 30, deny.center.dy);
        // What SettingsSyncCoordinator._applyRemote does.
        h.container.read(appStyleProvider.notifier).state = AppStyle.nightGlass;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tapAt(aim);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(spy.approved, isEmpty,
            reason: 'a tap aimed at Deny before the style switch approved');
        await _finish(tester, h);
      });

      testWidgets('$size: the setting changes before the theme follows',
          (tester) async {
        // The theme here never follows the setting: only the setting's own
        // listener can re-arm the guard (in the app the theme catches up
        // a frame later).
        final themeStyle = ValueNotifier(AppStyle.nightGlass);
        addTearDown(themeStyle.dispose);
        final (h, spy) = await _pump(tester, size, AppStyle.nightGlass,
            themeStyle: themeStyle);
        h.container.read(appStyleProvider.notifier).state = AppStyle.daylight;
        await tester.pump();
        await _expectGuarded(tester, spy);
        await _finish(tester, h);
      });

      testWidgets('$size: the theme alone changes style', (tester) async {
        final themeStyle = ValueNotifier(AppStyle.nightGlass);
        addTearDown(themeStyle.dispose);
        final (h, spy) = await _pump(tester, size, AppStyle.nightGlass,
            themeStyle: themeStyle);
        themeStyle.value = AppStyle.daylight;
        await tester.pump();
        await _expectGuarded(tester, spy);
        await _finish(tester, h);
      });

      testWidgets('$size: the text size changes', (tester) async {
        final (h, spy) = await _pump(tester, size, AppStyle.nightGlass);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        await tester.pump();
        await _expectGuarded(tester, spy);
        await _finish(tester, h);
      });
    }
  });

  group('FIN-S2 Deny comes before Approve for screen readers and focus', () {
    for (final style in AppStyle.values) {
      for (final size in const [Size(951, 669), Size(402, 874)]) {
        testWidgets('${style.name} $size', (tester) async {
          final handle = tester.ensureSemantics();
          final (h, _) = await _pump(tester, size, style);
          final ids = [
            for (final n in tester.semantics.simulatedAccessibilityTraversal())
              n.getSemanticsData().identifier
          ].where((i) => i == 'btn_approve' || i == 'btn_deny').toList();
          expect(ids, ['btn_deny', 'btn_approve']);
          // One container holds just the two, so their sort keys order
          // them against each other.
          // (The id's node is merged up into the button's node, which
          // carries the sort key.)
          SemanticsNode button(String id) =>
              tester.getSemantics(byId(id).first).parent!;
          final row = button('btn_deny').parent!;
          expect(button('btn_approve').parent, same(row));
          expect(row.childrenCount, 2);

          // Keyboard focus: from Deny, the next stop is Approve.
          final denyFocus = Focus.of(tester.element(find.descendant(
              of: byId('btn_deny').first, matching: find.byType(Text))));
          denyFocus.requestFocus();
          await tester.pump();
          expect(denyFocus.hasFocus, isTrue);
          FocusManager.instance.primaryFocus!.nextFocus();
          await tester.pump();
          final approveFocus = Focus.of(tester.element(find.descendant(
              of: byId('btn_approve').first, matching: find.byType(Text))));
          expect(approveFocus.hasFocus, isTrue,
              reason: 'Tab from Deny lands on Approve');
          handle.dispose();
          await _finish(tester, h);
        });
      }
    }
  });

  group('FIN-S3/S4 Daylight: Approve above Deny, full width', () {
    void expectStacked(WidgetTester tester, {double? height}) {
      final deny = _rect(tester, 'btn_deny');
      final approve = _rect(tester, 'btn_approve');
      expect(approve.bottom, lessThanOrEqualTo(deny.top),
          reason: 'Approve is drawn above Deny');
      expect(approve.left, moreOrLessEquals(deny.left));
      expect(approve.width, moreOrLessEquals(deny.width));
      if (height != null) {
        expect(approve.height, moreOrLessEquals(height));
        expect(deny.height, moreOrLessEquals(height));
      }
    }

    testWidgets('phone 402×874: the card', (tester) async {
      final (h, _) =
          await _pump(tester, const Size(402, 874), AppStyle.daylight);
      expectStacked(tester,
          height: tokensFor(AppStyle.daylight, Brightness.dark)
              .density
              .paneButtonHeight);
      // Full width of the card's content.
      final approve = _rect(tester, 'btn_approve');
      expect(approve.width, greaterThan(402 - 2 * 60));
      await _finish(tester, h);
    });

    testWidgets('unfolded 951×669: the Verify pane', (tester) async {
      final (h, _) =
          await _pump(tester, const Size(951, 669), AppStyle.daylight);
      expect(byId('verify_pane'), findsOneWidget);
      expectStacked(tester,
          height: tokensFor(AppStyle.daylight, Brightness.dark)
              .density
              .paneButtonHeight);
      final pane = tester.getRect(byId('verify_pane'));
      expect(_rect(tester, 'btn_approve').width, greaterThan(pane.width * 0.7));
      await _finish(tester, h);
    });

    testWidgets('unfolded portrait 669×951: the decision bar', (tester) async {
      final (h, _) = await _pump(
          tester, const Size(669, 951), AppStyle.daylight,
          padding: const EdgeInsets.only(top: 59, bottom: 21));
      expect(find.byType(VerifyDecisionBar), findsOneWidget);
      expectStacked(tester,
          height: tokensFor(AppStyle.daylight, Brightness.dark)
              .density
              .paneButtonHeight);
      await _finish(tester, h);
    });

    testWidgets('Night Glass keeps them side by side in the portrait bar',
        (tester) async {
      final (h, _) = await _pump(
          tester, const Size(669, 951), AppStyle.nightGlass,
          padding: const EdgeInsets.only(top: 59, bottom: 21));
      expect(find.byType(VerifyDecisionBar), findsOneWidget);
      final deny = _rect(tester, 'btn_deny');
      final approve = _rect(tester, 'btn_approve');
      expect(deny.center.dy, moreOrLessEquals(approve.center.dy));
      expect(deny.right, lessThan(approve.left));
      await _finish(tester, h);
    });
  });

  group('FIN-S4 Console on a phone: a table row, not a card', () {
    BorderDirectional? startEdge(WidgetTester tester) {
      for (final box in tester.widgetList<Container>(find.ancestor(
          of: byId('btn_approve').first, matching: find.byType(Container)))) {
        final d = box.decoration;
        if (d is BoxDecoration && d.border is BorderDirectional) {
          return d.border! as BorderDirectional;
        }
      }
      return null;
    }

    testWidgets('console', (tester) async {
      final (h, _) =
          await _pump(tester, const Size(402, 874), AppStyle.console);
      expect(
          find.ancestor(
              of: byId('btn_approve').first,
              matching: find.byType(ContentCard)),
          findsNothing);
      final edge = startEdge(tester);
      expect(edge, isNotNull, reason: 'the trust colour along the start edge');
      expect(edge!.start.width, 2);
      expect(edge.end, BorderSide.none);
      await _finish(tester, h);
    });

    testWidgets('night glass keeps the card', (tester) async {
      final (h, _) =
          await _pump(tester, const Size(402, 874), AppStyle.nightGlass);
      expect(
          find.ancestor(
              of: byId('btn_approve').first,
              matching: find.byType(ContentCard)),
          findsOneWidget);
      expect(startEdge(tester), isNull);
      await _finish(tester, h);
    });
  });
  group('FIN-S7 the Touch ID / biometrics caption only when a prompt comes',
      () {
    const inner = Size(951, 669);
    final l = lookupAppLocalizations(const Locale('en'));
    String caption(WidgetTester tester) => tester
        .widget<Text>(find.descendant(
            of: byId('text_approve_caption'), matching: find.byType(Text)))
        .data!;

    testWidgets('biometrics available: said under Approve', (tester) async {
      final (h, _) = await _pump(tester, inner, AppStyle.nightGlass,
          approveBiometric: true);
      expect(caption(tester), l.approveAsksBiometrics);
      // 10 pt under the buttons.
      expect(tester.getRect(byId('text_approve_caption')).top,
          moreOrLessEquals(_rect(tester, 'btn_approve').bottom + 10));
      await _finish(tester, h);
    });

    testWidgets('on the iPhone Duo (a hinge): Touch ID', (tester) async {
      const channel = MethodChannel(DuoGeometryService.channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'start'
            ? {
                'seq': 1,
                'hinge': 'fullyOpen',
                'division': [
                  {
                    'x': 455.5,
                    'y': 0.0,
                    'width': 40.0,
                    'height': 669.0,
                    'active': false,
                  },
                ],
                'occlusion': const [],
                'verticalBarEdge': 'trailing',
                'layoutDirection': 'ltr',
                'reduceTransparency': false,
                'window': [951.0, 669.0],
              }
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final duo = DuoGeometryService(supported: true);
      addTearDown(duo.dispose);
      await duo.start();
      final (h, _) = await _pump(tester, inner, AppStyle.nightGlass,
          approveBiometric: true,
          overrides: [duoGeometryServiceProvider.overrideWithValue(duo)]);
      expect(caption(tester), l.approveAsksTouchId);
      await _finish(tester, h);
    });

    testWidgets('no biometrics on the device: nothing', (tester) async {
      final (h, _) = await _pump(tester, inner, AppStyle.nightGlass,
          approveBiometric: true, biometrics: _Bio(available: false));
      expect(byId('text_approve_caption'), findsNothing);
      await _finish(tester, h);
    });

    testWidgets('the check turned off: nothing', (tester) async {
      final (h, _) = await _pump(tester, inner, AppStyle.nightGlass);
      expect(byId('text_approve_caption'), findsNothing);
      await _finish(tester, h);
    });
  });

  group('FIN-V4 the Verify pane never cuts the device name at text ×2', () {
    for (final style in AppStyle.values) {
      testWidgets(style.name, (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        final base = testRequest('r1');
        final (h, _) =
            await _pump(tester, const Size(951, 669), style, requests: [
          AuthRequest(
            id: base.id,
            publicKey: base.publicKey,
            // Three short words: with the test font (1 em a glyph) they
            // need three lines at ×2 unless the title is clamped.
            requestDeviceType: 'Brave on iPad',
            requestIpAddress: base.requestIpAddress,
            creationDate: base.creationDate,
            fingerprint: base.fingerprint,
          ),
        ]);
        final title = find.descendant(
            of: find.byType(VerifyPane), matching: find.text('Brave on iPad'));
        expect(title, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(title);
        expect(paragraph.didExceedMaxLines, isFalse);
        await _finish(tester, h);
      });
    }
  });

  group('FIN-V8 Console table: the address is never cut', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('951×669 ×$scale, a long IPv6', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        const ip = '2001:db8:85a3:8d3:1319:8a2e:370:7348';
        final (h, _) = await _pump(
            tester, const Size(951, 669), AppStyle.console,
            requests: [testRequest('r1', ip: ip)]);
        final cell = find.byKey(const ValueKey('request_row_address'));
        expect(cell, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: cell, matching: find.byType(RichText)));
        expect(paragraph.text.toPlainText(), ip);
        expect(paragraph.didExceedMaxLines, isFalse);
        // Scaled into its column, not clipped by it.
        final column = tester.getRect(
            find.ancestor(of: cell, matching: find.byType(Expanded)).first);
        final shown = tester.getRect(
            find.descendant(of: cell, matching: find.byType(RichText)));
        expect(shown.left, greaterThanOrEqualTo(column.left - 0.5));
        expect(shown.right, lessThanOrEqualTo(column.right + 0.5));
        await _finish(tester, h);
      });
    }
  });

  group('FIN-P7 back from History, Approve waits again', () {
    testWidgets('951×669', (tester) async {
      final (h, spy) =
          await _pump(tester, const Size(951, 669), AppStyle.nightGlass);
      await tester.tap(byId('tab_history').first);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(byId('tab_pending').first);
      await tester.pump();
      await _expectGuarded(tester, spy);
      await _finish(tester, h);
    });
  });
}
