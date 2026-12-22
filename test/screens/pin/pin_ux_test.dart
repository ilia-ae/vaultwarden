// Cross-tool UX of the PIN tab (UX #4, #5, #16, #23, #18/#8, C-UI-t) in the
// new design: YubiKey ↔ PIN 24 for the seed, values that exist nowhere else,
// alerts without a default (destructive vs sensitive), VoiceOver names and
// hidden outputs, the test-build banner and the clipboard promise.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/pin_tools/yubikey_secrets.dart' show ykFields;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/services/privacy_service.dart';
import 'package:vault_approver/ui/kit/controls.dart' show DsButton;
import 'package:vault_approver/ui/kit/rows.dart' show SwitchRow;

import 'pin_harness.dart';

const _masterA = 'SYNTHETIC-TEST-MASTER-KEY-A-0123456789abcdef';

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
}

bool _switchOn(WidgetTester tester, String id) => tester
    .widget<SwitchRow>(find.byWidgetPredicate(
        (w) => w is SwitchRow && w.identifier == id,
        description: 'SwitchRow#$id'))
    .value;

DsButton _button(WidgetTester tester, String id) => tester.widget<DsButton>(
    find.byWidgetPredicate(
        (w) => w is DsButton && w.semanticsIdentifier == id,
        description: 'DsButton#$id'));

void main() {
  setUp(setPinPrefs);

  group('UX #4: YubiKey ↔ PIN 24', () {
    testWidgets('settings survive the trip; the seed works without a nickname',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester);
      final l = l10n(tester);

      await openPinTool(tester, PinTool.yubikey);
      await tester.enterText(fieldById('yk_serials'), '38715242');
      await tester.pump();
      await _tap(tester, 'yk_phase_fido2'); // off
      await tester.pump();
      expect(_switchOn(tester, 'yk_phase_fido2'), isFalse);
      expect(find.text(l.pinYkGateNoSeed), findsOneWidget);

      // "No seed" leads to PIN 24, without the switch question.
      await _tap(tester, 'yk_go_pin24');
      await tester.pumpAndSettle();
      expect(byId('pin_tool_switch_confirm'), findsNothing);
      expect(byId('pin24_back_to_yk'), findsOneWidget);
      final seedRect = tester.getRect(byId('pin24_seed'));
      expect(seedRect.top, greaterThanOrEqualTo(0));
      expect(seedRect.bottom, lessThanOrEqualTo(844),
          reason: 'PIN 24 scrolled to its seed field');

      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await settleDerivation(tester);
      final cache = container.read(pinSeedProvider);
      expect(cache.hasSeed, isTrue, reason: 'cached as soon as it validated');
      expect(byId('pin24_seed_kept'), findsOneWidget);
      expect(byId('pin24_output'), findsNothing);

      await _tap(tester, 'pin24_back_to_yk');
      await tester.pumpAndSettle();
      await settleDerivation(tester);
      expect(byId('yk_view'), findsOneWidget);
      expect(fieldText(tester, 'yk_serials'), '38715242');
      expect(_switchOn(tester, 'yk_phase_fido2'), isFalse);
      expect(find.text(l.pinYkUsingSeed(12)), findsOneWidget);
      expect(byId('yk_result_38715242'), findsOneWidget);
      expect(byId('yk_row_38715242_34'), findsNothing, reason: 'FIDO2 off');

      // A switch by hand asks (the YubiKey values would go).
      await openPinTool(tester, PinTool.pin24);
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(byId('pin24_back_to_yk'), findsNothing);
      expect(byId('pin24_seed_in_memory'), findsOneWidget);
      await _tap(tester, 'pin_wipe_cached_seed');
      await tester.pump();
      expect(cache.hasSeed, isFalse);
      expect(byId('pin24_seed_in_memory'), findsNothing);
    });

    testWidgets('a full wipe clears the serials kept for the YubiKey tool',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester);
      await openPinTool(tester, PinTool.yubikey);
      await tester.enterText(fieldById('yk_serials'), '38715242');
      await tester.pump();
      await openPinTool(tester, PinTool.pin24);
      container.read(pinSessionProvider).wipe(reason: PinWipeReason.inactivity);
      await tester.pump();
      await openPinTool(tester, PinTool.yubikey);
      expect(fieldText(tester, 'yk_serials'), isEmpty);
    });
  });

  group('UX #5: random values are not lost silently', () {
    Future<void> randomValues(WidgetTester tester) async {
      await openPinTool(tester, PinTool.yubikey);
      await _tap(tester, 'yk_source_random');
      await tester.pump();
      await tester.enterText(fieldById('yk_serials'), '12345678');
      await settleDerivation(tester);
      expect(byId('yk_random_warning'), findsOneWidget);
    }

    testWidgets('Clear asks first', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester);
      final l = l10n(tester);
      await randomValues(tester);
      expect(l.pinYkRandomWarning, contains('tool'));

      await _tap(tester, 'yk_clear');
      await tester.pumpAndSettle();
      expect(find.text(l.pinYkRandomLoseTitle), findsOneWidget);
      await tester.tap(byId('yk_clear_cancel'));
      await tester.pumpAndSettle();
      expect(byId('yk_result_12345678'), findsOneWidget);

      await _tap(tester, 'yk_clear');
      await tester.pumpAndSettle();
      await tester.tap(byId('yk_clear_confirm'));
      await tester.pumpAndSettle();
      expect(byId('yk_result_12345678'), findsNothing);
      expect(fieldText(tester, 'yk_serials'), isEmpty);
    });

    testWidgets('the Wipe circle asks first while random values exist',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester);
      final l = l10n(tester);
      await randomValues(tester);

      await tester.tap(byId('pin_wipe'));
      await tester.pumpAndSettle();
      expect(find.text(l.pinYkRandomLoseTitle), findsOneWidget);
      await tester.tap(byId('pin_wipe_cancel'));
      await tester.pumpAndSettle();
      expect(byId('yk_result_12345678'), findsOneWidget);

      await tester.tap(byId('pin_wipe'));
      await tester.pumpAndSettle();
      await tester.tap(byId('pin_wipe_confirm'));
      await tester.pumpAndSettle();
      expect(byId('yk_result_12345678'), findsNothing);
    });

    testWidgets('switching tool asks first; from an empty tool it does not',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester);
      await randomValues(tester);

      await tester.tap(byId('pin_tool_menu'));
      await tester.pumpAndSettle();
      await tester.tap(byId('pin_menu_shift'));
      await tester.pumpAndSettle();
      expect(byId('pin_tool_switch_confirm'), findsOneWidget);
      await tester.tap(byId('pin_tool_switch_cancel'));
      await tester.pumpAndSettle();
      expect(byId('yk_view'), findsOneWidget);
      expect(byId('yk_result_12345678'), findsOneWidget);

      await openPinTool(tester, PinTool.pinShift);
      expect(byId('pin_shift_view'), findsOneWidget);

      // PIN Shift holds nothing: no question on the way out.
      await tester.tap(byId('pin_tool_menu'));
      await tester.pumpAndSettle();
      await tester.tap(byId('pin_menu_yubikey'));
      await tester.pumpAndSettle();
      expect(byId('pin_tool_switch_confirm'), findsNothing);
      expect(byId('yk_view'), findsOneWidget);
    });
  });

  group('UX #16: alerts', () {
    testWidgets(
        'destructive vs sensitive; no default; every Cancel has an id',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      await _tap(tester, 'pin24_wipe_all');
      await tester.pumpAndSettle();
      expect(_button(tester, 'pin24_wipe_all_confirm').destructive, isTrue);
      expect(byId('pin24_wipe_all_cancel'), findsOneWidget);
      // No default: Return does nothing.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(byId('pin24_wipe_all_confirm'), findsOneWidget);
      await tester.tap(byId('pin24_wipe_all_cancel'));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'pin24_seed'), abandon12);

      await openPinTool(tester, PinTool.yubikey);
      await _tap(tester, 'yk_source_random');
      await tester.pump();
      await tester.enterText(fieldById('yk_serials'), '12345678');
      await settleDerivation(tester);
      await _tap(tester, 'yk_regenerate');
      await tester.pumpAndSettle();
      expect(_button(tester, 'yk_regenerate_confirm').destructive, isTrue,
          reason: 'regenerating destroys values that exist nowhere else');
      await tester.tap(byId('yk_regenerate_cancel'));
      await tester.pumpAndSettle();

      await _tap(tester, 'yk_copy_csv');
      await tester.pumpAndSettle();
      expect(_button(tester, 'yk_csv_confirm').destructive, isFalse,
          reason: 'copying is sensitive, not destructive');
      await tester.tap(byId('yk_csv_cancel'));
      await tester.pumpAndSettle();
    });
  });

  group('UX #23: accessibility labels and ids', () {
    testWidgets('eye and copy buttons name their field; chips have ids',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), 'abandon ab');
      await tester.pump();
      await _tap(tester, 'pin24_show_words');
      await tester.pump();
      expect(byId('pin24_suggest_2_about'), findsOneWidget);
      await tester.tap(byId('pin24_suggest_2_about'));
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'abandon about ');

      await openPinTool(tester, PinTool.yubikey);
      await _tap(tester, 'yk_source_master');
      await tester.pump();
      await tester.enterText(fieldById('yk_master_key'), _masterA);
      await tester.enterText(fieldById('yk_serials'), '12345678');
      await settleDerivation(tester);
      final handle = tester.ensureSemantics();
      // "Show <field>" / "Copy <field>": the field is named, never the value.
      RegExp named(String Function(String) template) => RegExp(
          '^${RegExp.escape(template('\u0000')).replaceFirst('\u0000', '.*')}\$');
      expect(
          find.descendant(
              of: byId('yk_reveal_12345678_00'),
              matching: find.bySemanticsLabel(named(l.pinShowField)),
              matchRoot: true),
          findsOneWidget);
      expect(
          find.descendant(
              of: byId('yk_copy_12345678_00'),
              matching: find.bySemanticsLabel(named(l.pinCopyField)),
              matchRoot: true),
          findsOneWidget);

      await openPinTool(tester, PinTool.pinShift);
      expect(
          find.descendant(
              of: byId('pin_shift_vector_eye'),
              matching: find.bySemanticsLabel(named(l.pinShowField)),
              matchRoot: true),
          findsOneWidget);
      expect(find.bySemanticsLabel(l.stripWipe), findsOneWidget);
      handle.dispose();
    });

    testWidgets('PIN Shift reads its result aloud only while shown',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pinShift);
      final handle = tester.ensureSemantics();
      await tester.enterText(fieldById('pin_shift_pin'), '12345678');
      await tester.enterText(fieldById('pin_shift_vector'), '37193719');
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('4 9 4 3 8 3 8 7')), findsNothing);
      await _tap(tester, 'pin_result_show');
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('4 9 4 3 8 3 8 7')), findsOneWidget);
      // A wipe hides it again.
      await tester.tap(byId('pin_wipe'));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('4 9 4 3')), findsNothing);
      handle.dispose();
    });
  });

  group('C-UI-t: test-build screenshot banner', () {
    for (final allowed in [true, false]) {
      testWidgets('isScreenshotsAllowedBuild = $allowed', (tester) async {
        useTallSurface(tester);
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel(PrivacyService.channelName),
          (call) async => switch (call.method) {
            'isScreenshotsAllowedBuild' => allowed,
            'isScreenCaptured' => false,
            _ => true,
          },
        );
        messenger.setMockMethodCallHandler(
            const MethodChannel(PrivacyService.eventChannelName),
            (call) async => null);
        addTearDown(() {
          messenger.setMockMethodCallHandler(
              const MethodChannel(PrivacyService.channelName), null);
          messenger.setMockMethodCallHandler(
              const MethodChannel(PrivacyService.eventChannelName), null);
        });
        await pumpPin(tester);
        final l = l10n(tester);
        expect(byId('pin_screenshots_allowed'),
            allowed ? findsOneWidget : findsNothing);
        expect(find.text(l.pinScreenshotsAllowedBuild),
            allowed ? findsOneWidget : findsNothing);
        // On the tool pages too.
        await openPinTool(tester, PinTool.pin24);
        expect(byId('pin_screenshots_allowed'),
            allowed ? findsOneWidget : findsNothing);
      });
    }
  });

  group('UX #18 / #8', () {
    testWidgets('RTL: field name and origin label keep a gap', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, locale: const Locale('ar'));
      final l = l10n(tester);
      await openPinTool(tester, PinTool.yubikey);
      await _tap(tester, 'yk_source_random');
      await tester.pump();
      await tester.enterText(fieldById('yk_serials'), '12345678');
      await settleDerivation(tester);
      final row = byId('yk_row_12345678_24');
      final name = tester.getRect(find.descendant(
          of: row,
          matching: find.textContaining(ykFields['24']!.name)).first);
      final origin = tester.getRect(
          find.descendant(of: row, matching: find.text(l.pinYkOriginRandom)));
      // Stacked or side by side, they never touch.
      expect(name.overlaps(origin), isFalse);
    });

    testWidgets('the clipboard promise matches the platform', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);
      expect(l.pin24ThreatProtectsBody, isNot(contains('not shared')));
      expect(l.pinYkCsvConfirmBody(3), isNot(contains('not shared')));
      expect(pinClipboardPrivacyNote(l), l.pinClipboardNoteAndroid);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        expect(pinClipboardPrivacyNote(l), l.pinClipboardNoteIos);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await _tap(tester, 'pin24_threat_model');
      await tester.pumpAndSettle();
      expect(find.textContaining(l.pinClipboardNoteAndroid), findsOneWidget);
    });
  });
}
