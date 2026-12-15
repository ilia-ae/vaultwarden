// DEMO_PIN=fill (screenshot builds): PIN Shift and PIN 24 open filled with
// fixed demo inputs, so a capture needs no typing; nothing is saved and every
// wipe still clears them.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/pin_tools/ledger_pin24.dart' show derivePin;
import 'package:vault_approver/pin_tools/pin_shift.dart';
import 'package:vault_approver/screens/pin/pin24_engine.dart'
    show kPin24DefaultLength;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/shift_vectors.dart';

import '../screens/pin/pin_harness.dart';

/// Digits shown in the cell row with Semantics identifier [id].
String _digits(WidgetTester tester, String id) => tester
    .widgetList<Text>(
        find.descendant(of: byId(id), matching: find.byType(Text)))
    .map((t) => t.data ?? '')
    .join()
    .replaceAll(RegExp(r'[^0-9]'), '');

Future<Map<String, Object>> _stored() async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)!};
}

/// A store that records every save (there must be none).
class _RecordingStore extends InMemoryShiftVectorStore {
  int saves = 0;

  @override
  Future<void> save(List<ShiftVector> vectors) {
    saves++;
    return super.save(vectors);
  }
}

void main() {
  group('DEMO_PIN parsing', () {
    test('fill, case-insensitively, only in a compile-time demo build', () {
      expect(demoPinFillFor('fill', demo: true), isTrue);
      expect(demoPinFillFor(' FILL ', demo: true), isTrue);
      expect(demoPinFillFor('fill', demo: false), isFalse);
      expect(demoPinFillFor('', demo: true), isFalse);
      expect(demoPinFillFor('yes', demo: true), isFalse);
    });

    test('a non-demo build never fills', () {
      expect(demoPinFill, isFalse);
    }, skip: isDemoMode ? 'run as a demo build' : false);

    test('the define reaches demoPinFill in a demo build', () {
      // flutter test --dart-define=DEMO_MODE=main --dart-define=DEMO_PIN=fill
      expect(demoPinFill, isTrue);
    }, skip: isDemoMode ? false : 'needs DEMO_MODE + DEMO_PIN=fill');

    test('the tester runtime demo does not turn it on', () {
      final container = ProviderContainer(overrides: runtimeDemoOverrides());
      addTearDown(container.dispose);
      expect(container.read(pinDemoFillProvider), isFalse);
    }, skip: isDemoMode ? 'run as a demo build' : false);
  });

  group('DEMO_PIN=fill', () {
    setUp(setPinPrefs);

    testWidgets('PIN Shift opens filled and shows its result; nothing saved',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      resetLifecycleOnTearDown(tester);
      final before = await _stored();
      final store = _RecordingStore();
      await pumpPin(tester, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
        shiftVectorStoreProvider.overrideWithValue(store),
      ]);
      await tester.pump();

      expect(byId('pin_shift_view'), findsOneWidget);
      expect(fieldText(tester, 'pin_shift_pin'), kDemoShiftPin);
      expect(fieldText(tester, 'pin_shift_vector'), kDemoShiftVector);
      final expected = shiftPin(kDemoShiftPin, kDemoShiftVector);
      expect(expected, '02152831');
      expect(_digits(tester, 'pin_shift_output'), expected);

      // Nothing persisted: no vector saved, no preference written.
      expect(store.saves, 0);
      expect(await store.load(), isEmpty);
      expect(await _stored(), before);

      // A background wipe still clears the demo inputs.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
      expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
      expect(_digits(tester, 'pin_shift_output'), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PIN 24 opens filled and shows its PIN', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final before = await _stored();
      await pumpPin(tester, tool: PinTool.pin24, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
      ]);
      await settleDerivation(tester);

      expect(fieldText(tester, 'pin24_seed'), kDemoPin24Seed);
      expect(fieldText(tester, 'pin24_nickname'), kDemoPin24Nickname);
      final expected = derivePin(
        seedPhrase: kDemoPin24Seed,
        nickname: kDemoPin24Nickname,
        length: kPin24DefaultLength,
      );
      expect(displayedPin(tester), expected);
      expect(await _stored(), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('off (every production build): the tools open empty',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, overrides: [
        pinDemoFillProvider.overrideWithValue(false),
      ]);
      expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
      expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
      expect(_digits(tester, 'pin_shift_output'), isEmpty);
    });
  });
}
