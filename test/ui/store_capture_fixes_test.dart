// Fixes found by the store-screenshot captures of 1.2.0 (43), 2026-12-22.
// The iPad lock column lives in lock_test.dart ("the lock without a fold").
//
// 1. iOS names the biometric after the sensor the system reports
//    (`LAContext.biometryType`). A device with nothing enrolled yet says
//    Face ID on a Face ID iPhone or iPad, not Touch ID.
// 3. The Android store-screenshot build (allow-screenshots, DEMO_MODE set,
//    DEMO_BANNER=off) does not show "Test build: screenshots of this screen
//    are allowed." on the PIN tools; every other screenshot-allowed build
//    still does.
// 2. A segmented label never breaks inside a word, e.g. "Декодировать" in
//    PIN Shift's 168 control on the Duo cover. PIN Shift stacks the control
//    under its label when the labels do not fit; the control itself scales
//    a too-wide word down whole.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:vault_approver/demo_runtime.dart'
    show storeScreenshotBuild, storeScreenshotsFor;
import 'package:vault_approver/screens/pin/pin_section.dart'
    show showsScreenshotsAllowedBanner;
import 'package:vault_approver/screens/pin/pin_session.dart' show PinTool;
import 'package:vault_approver/services/privacy_service.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/requests/request_view.dart';

import 'ui_harness.dart';

/// One line of `footnoteStrong` (18) at ×1, with room for rounding; two
/// lines would be 36.
const double _oneLine = 26;

Future<void> _openPinShift(WidgetTester tester, Ui ui) async {
  ui.navigator.selectTab(HomeTab.pin);
  await tester.pump();
  ui.navigator.push(PinToolPage(PinTool.pinShift.name));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

void main() {
  group('biometricKindFor: the sensor the system reports wins', () {
    test('nothing enrolled on a Face ID iPhone or iPad: Face ID', () {
      expect(
          biometricKindFor(
              platform: TargetPlatform.iOS,
              hasHinge: false,
              available: const [],
              hardware: 'faceID'),
          BiometricKind.faceId);
    });

    test('a Touch ID sensor: Touch ID, whatever is enrolled', () {
      expect(
          biometricKindFor(
              platform: TargetPlatform.iOS,
              hasHinge: false,
              available: const [BiometricType.face],
              hardware: 'touchID'),
          BiometricKind.touchId);
    });

    test('a reported hinge does not override a Face ID sensor', () {
      expect(
          biometricKindFor(
              platform: TargetPlatform.iOS,
              hasHinge: true,
              available: const [],
              hardware: 'faceID'),
          BiometricKind.faceId);
    });

    test('no answer or no sensor: the enrolled list decides, as before', () {
      for (final hw in [null, 'none']) {
        expect(
            biometricKindFor(
                platform: TargetPlatform.iOS,
                hasHinge: false,
                available: const [BiometricType.face],
                hardware: hw),
            BiometricKind.faceId);
        expect(
            biometricKindFor(
                platform: TargetPlatform.iOS,
                hasHinge: true,
                available: const [],
                hardware: hw),
            BiometricKind.touchId);
        expect(
            biometricKindFor(
                platform: TargetPlatform.iOS,
                hasHinge: false,
                available: const [],
                hardware: hw),
            BiometricKind.touchId);
      }
    });

    test('Android always says fingerprint', () {
      expect(
          biometricKindFor(
              platform: TargetPlatform.android,
              hasHinge: false,
              available: const [],
              hardware: 'faceID'),
          BiometricKind.fingerprint);
    });

    testWidgets('the service asks the native side for the sensor',
        (tester) async {
      const channel = MethodChannel(PrivacyService.channelName);
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'biometryType' ? 'faceID' : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = PrivacyService();
      addTearDown(service.dispose);
      expect(await service.biometryType(), 'faceID');
      expect(calls, ['biometryType']);
    });

    testWidgets('a non-string answer (old native side) counts as none',
        (tester) async {
      const channel = MethodChannel(PrivacyService.channelName);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = PrivacyService();
      addTearDown(service.dispose);
      expect(await service.biometryType(), isNull);
    });

    test('the native handler exists and reads LAContext.biometryType', () {
      final swift = File('ios/VaultApprover/AppDelegate.swift')
          .readAsStringSync();
      expect(swift, contains('case "biometryType":'));
      expect(swift, contains('import LocalAuthentication'));
      expect(swift, contains('context.biometryType'));
    });
  });

  group('segmented labels never break inside a word', () {
    for (final w in [cover, phone, stand]) {
      testWidgets('${w.name}, Russian PIN Shift: Кодировать / Декодировать '
          'whole, the control under "Направление"', (tester) async {
        final ui =
            await pumpShell(tester, window: w, locale: const Locale('ru'));
        await _openPinShift(tester, ui);

        for (final word in const ['Кодировать', 'Декодировать']) {
          final f = find.text(word);
          expect(f, findsOneWidget, reason: word);
          expect(tester.getSize(f).height, lessThan(_oneLine),
              reason: '$word stays on one line');
        }
        final control = tester.getRect(find.byType(DsSegmented<bool>));
        final label = tester.getRect(find.text('Направление'));
        expect(control.top, greaterThanOrEqualTo(label.bottom - 0.5),
            reason: 'stacked: the labels do not fit 168');
        expect(control.width, greaterThan(168));
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // B12: "Direction" + the 168 control on one row when the labels fit
    // (English in SF Pro: Encode 46, Decode 46); stacked otherwise. The test
    // font draws every glyph 1 em wide, so here the rule is checked against
    // the control's own measure rather than a fixed outcome.
    for (final locale in const [Locale('en'), Locale('ru')]) {
      testWidgets('$locale: beside its label exactly when the labels fit 168',
          (tester) async {
        final ui = await pumpShell(tester, window: cover, locale: locale);
        await _openPinShift(tester, ui);
        final f = find.byType(DsSegmented<bool>);
        final context = tester.element(f);
        final labels = [
          for (final s in tester.widget<DsSegmented<bool>>(f).segments)
            s.label
        ];
        final fits = DsSegmented.widthFor(context, labels) <= 168;
        final control = tester.getRect(f);
        expect(control.width == 168, fits, reason: 'width ${control.width}');
        await finish(tester, ui);
      });
    }

    testWidgets('a word wider than its segment is scaled down whole',
        (tester) async {
      final ui = await pumpShell(tester, window: phone);
      final context = tester.element(find.byType(HomeShell));
      await tester.pumpWidget(Theme(
        data: Theme.of(context),
        child: MediaQuery(
          data: MediaQuery.of(context),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 120,
                child: Material(
                  type: MaterialType.transparency,
                  child: DsSegmented<int>(
                    segments: const [
                      DsSegment(0, 'Декодировать'),
                      DsSegment(1, 'Кодировать'),
                    ],
                    selected: 0,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      for (final word in const ['Кодировать', 'Декодировать']) {
        final f = find.text(word);
        expect(tester.getSize(f).height, lessThan(_oneLine), reason: word);
        expect(find.ancestor(of: f, matching: find.byType(FittedBox)),
            findsOneWidget,
            reason: '$word is wider than its 50 pt segment');
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      ui.h.dispose();
    });
  });

  group('the screenshots-allowed banner', () {
    test('shown on a screenshot-allowed build, also a demo with the ribbon',
        () {
      expect(
          showsScreenshotsAllowedBanner(
              allowed: true, demo: false, storeScreenshots: false),
          isTrue);
      expect(
          showsScreenshotsAllowedBanner(
              allowed: true, demo: true, storeScreenshots: false),
          isTrue);
      // DEMO_BANNER=off alone (no demo data) is not a store capture.
      expect(
          showsScreenshotsAllowedBanner(
              allowed: true, demo: false, storeScreenshots: true),
          isTrue);
    });

    test('hidden in the store-screenshot demo build', () {
      expect(
          showsScreenshotsAllowedBanner(
              allowed: true, demo: true, storeScreenshots: true),
          isFalse);
    });

    test('DEMO_BANNER=off counts only in a demo build', () {
      expect(storeScreenshotsFor('off', demo: true), isTrue);
      expect(storeScreenshotsFor('OFF ', demo: true), isTrue);
      expect(storeScreenshotsFor('off', demo: false), isFalse);
      expect(storeScreenshotsFor('', demo: true), isFalse);
      expect(storeScreenshotsFor('on', demo: true), isFalse);
    });

    // Run with --dart-define=DEMO_MODE=main --dart-define=DEMO_BANNER=off
    // (the Android store capture's defines): the screenshot-allowed build
    // shows no banner on the PIN tab or a tool.
    testWidgets('store capture build: no banner on the PIN tools',
        (tester) async {
      final ui = await pumpShell(tester, window: phone);
      expect(ui.privacy.named('isScreenshotsAllowedBuild'), isEmpty);
      await _openPinShift(tester, ui);
      expect(ui.privacy.named('isScreenshotsAllowedBuild'), isNotEmpty,
          reason: 'the native side says screenshots are allowed');
      expect(byId('pin_screenshots_allowed'), findsNothing);
      await finish(tester, ui);
    }, skip: !storeScreenshotBuild); // needs the store capture defines

    test('never on a protected build', () {
      for (final demo in [false, true]) {
        for (final store in [false, true]) {
          expect(
              showsScreenshotsAllowedBanner(
                  allowed: false, demo: demo, storeScreenshots: store),
              isFalse);
        }
      }
    });
  });
}
