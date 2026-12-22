// DEMO_PIN=fill (screenshot builds, plan RD-29a): PIN Shift, PIN 24 and
// YubiKey open filled with the fixed demo inputs of DESIGN.md §7 and look as
// on B12–B14 (PIN Shift's result shown, the PIN 24 and YubiKey values
// hidden), so a capture needs no typing; nothing is saved and every wipe
// still clears them.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/pin_tools/ledger_pin24.dart'
    show bip39ToSeed, derivePin;
import 'package:vault_approver/pin_tools/pin_shift.dart';
import 'package:vault_approver/pin_tools/yubikey_secrets.dart' show YkPhase;
import 'package:vault_approver/screens/pin/pin24_engine.dart'
    show analyzeSeedText;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/yubikey_engine.dart'
    show ykParseSerials;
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

  group('DEMO_PIN=fill values (DESIGN.md §7)', () {
    test('PIN Shift: base and vector of one length, result 4819 0273', () {
      // The tool shifts position by position: §7's "••••" base next to an
      // 8-digit vector cannot be; both are 8 digits.
      expect(kDemoShiftPin, hasLength(8));
      expect(kDemoShiftVector, hasLength(kDemoShiftPin.length));
      expect(shiftPin(kDemoShiftPin, kDemoShiftVector), kDemoShiftResult);
      expect(kDemoShiftResult, '48190273');
      expect(shiftPin(kDemoShiftResult, kDemoShiftVector, decode: true),
          kDemoShiftPin);
      // No weak-vector notice could describe it.
      expect(kDemoShiftVector, isNot(kDemoShiftPin));
      expect(kDemoShiftVector, isNot(matches(RegExp(r'^0+$'))));
      expect(kDemoShiftVector, isNot(matches(RegExp(r'^5+$'))));
    });

    test('PIN 24: a valid 24-word public test phrase, github, 8 digits', () {
      final analysis = analyzeSeedText(kDemoPin24Seed);
      expect(analysis.validation.isValid, isTrue);
      expect(analysis.words, hasLength(24));
      expect(kDemoPin24Nickname, 'github');
      expect(kDemoPin24Length, 8);
    });

    test('YubiKey: the serials of §7', () {
      expect(ykParseSerials(kDemoYkSerials).serials, ['31415926', '27182818']);
    });
  });

  group('DEMO_PIN=fill', () {
    setUp(setPinPrefs);

    testWidgets(
        'PIN Shift opens filled with its result shown (B12); '
        'nothing saved', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      resetLifecycleOnTearDown(tester);
      final before = await _stored();
      final store = _RecordingStore();
      await pumpPin(tester, tool: PinTool.pinShift, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
        shiftVectorStoreProvider.overrideWithValue(store),
      ]);
      await tester.pump();
      final l = l10n(tester);

      expect(byId('pin_shift_view'), findsOneWidget);
      expect(fieldText(tester, 'pin_shift_pin'), kDemoShiftPin);
      expect(fieldText(tester, 'pin_shift_vector'), kDemoShiftVector);
      // The result is shown without a tap, with Hide, "Round-trip OK" and
      // the Encode meta; the inputs stay masked (§7: "••••", "•••• ••••").
      expect(_digits(tester, 'pin_shift_output'), '48190273');
      expect(byId('pin_shift_roundtrip'), findsOneWidget);
      expect(
          find.descendant(
              of: byId('pin_result_show'), matching: find.text(l.pinHide)),
          findsOneWidget);
      expect(find.text(l.pinShiftMetaEncode(l.pinShiftDigitsCount(8))),
          findsOneWidget);
      for (final id in ['pin_shift_pin', 'pin_shift_vector']) {
        expect(tester.widget<EditableText>(fieldById(id)).obscureText, isTrue,
            reason: id);
      }

      // Nothing persisted: no vector saved, no preference written.
      expect(store.saves, 0);
      expect(await store.load(), isEmpty);
      expect(await _stored(), before);

      // A background wipe still clears the demo inputs and hides the result
      // again: typed values are hidden until Show, as always (R11).
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
      expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
      expect(_digits(tester, 'pin_shift_output'), isEmpty);
      await tester.enterText(fieldById('pin_shift_pin'), kDemoShiftPin);
      await tester.enterText(fieldById('pin_shift_vector'), kDemoShiftVector);
      await tester.pump();
      expect(byId('pin_shift_roundtrip'), findsOneWidget);
      expect(_digits(tester, 'pin_shift_output'), isEmpty);
      await revealResult(tester);
      expect(_digits(tester, 'pin_shift_output'), kDemoShiftResult);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PIN 24 opens filled with its PIN hidden (B13)',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final before = await _stored();
      await pumpPin(tester, tool: PinTool.pin24, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
      ]);
      await settleDerivation(tester);
      final l = l10n(tester);

      expect(fieldText(tester, 'pin24_seed'), kDemoPin24Seed);
      expect(fieldText(tester, 'pin24_nickname'), kDemoPin24Nickname);
      expect(tester.widget<EditableText>(fieldById('pin24_seed')).obscureText,
          isTrue);
      // "PIN · 8 DIGITS", the value hidden until Show.
      expect(find.text(l.pin24PlatePin(kDemoPin24Length).toUpperCase()),
          findsOneWidget);
      expect(displayedPin(tester), isEmpty);
      final expected = derivePin(
        seedPhrase: kDemoPin24Seed,
        nickname: kDemoPin24Nickname,
        length: kDemoPin24Length,
      );
      expect(expected, hasLength(8));
      expect(await revealedPin(tester), expected);
      // Neither the mode nor the length was saved.
      expect(await _stored(), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'YubiKey opens on the two demo serials from the demo phrase, '
        'every value hidden (B14)', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      resetLifecycleOnTearDown(tester);
      final before = await _stored();
      final container =
          await pumpPin(tester, tool: PinTool.yubikey, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
      ]);
      await settleDerivation(tester);
      final l = l10n(tester);
      final session = container.read(pinSessionProvider);

      expect(fieldText(tester, 'yk_serials'), kDemoYkSerials);
      expect(find.textContaining('31415926 · 27182818'), findsOneWidget);
      expect(find.text('${l.pinYkContextKeys(2)} · ${l.pinYkSourceLedger}'),
          findsOneWidget);
      // The demo phrase, as if typed in PIN 24: cached in the session only.
      expect(session.seed.hasSeed, isTrue);
      expect(session.seed.wordCount, 24);
      expect(byId('yk_seed_status'), findsOneWidget);
      expect(session.yk.phases, {YkPhase.openpgp, YkPhase.fido2});
      expect(byId('yk_result_31415926'), findsOneWidget);
      expect(byId('yk_result_27182818'), findsOneWidget);
      for (final f in ['00', '14', '23', '34']) {
        expect(byId('yk_row_31415926_$f'), findsOneWidget, reason: f);
      }
      expect(byId('yk_row_31415926_41'), findsNothing); // OATH off
      // Nothing shown: §7's "482913" is not what the demo phrase gives.
      expect(
          find.byWidgetPredicate((w) =>
              w is Semantics &&
              (w.properties.identifier ?? '').startsWith('yk_sha_')),
          findsNothing);
      expect(await _stored(), before);

      // A background wipe clears the serials and zeroes the seed.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(fieldText(tester, 'yk_serials'), isEmpty);
      expect(session.seed.hasSeed, isFalse);
      expect(byId('yk_result_31415926'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('YubiKey keeps a phrase typed in PIN 24', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, overrides: [
        pinDemoFillProvider.overrideWithValue(true),
      ]);
      final seed = container.read(pinSessionProvider).seed;
      seed.store(PinSeedCache.keyFor(speculos24, ''), bip39ToSeed(speculos24),
          wordCount: 24);
      final key = PinSeedCache.keyFor(speculos24, '');
      await openPinTool(tester, PinTool.yubikey);
      await settleDerivation(tester);
      final kept = seed.lookup(key);
      expect(kept, isNotNull);
      kept!.fillRange(0, kept.length, 0);
      expect(byId('yk_result_31415926'), findsOneWidget);
    });

    testWidgets('off (every production build): the tools open empty',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container =
          await pumpPin(tester, tool: PinTool.pinShift, overrides: [
        pinDemoFillProvider.overrideWithValue(false),
      ]);
      expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
      expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
      expect(_digits(tester, 'pin_shift_output'), isEmpty);
      await openPinTool(tester, PinTool.pin24);
      await settleDerivation(tester);
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(fieldText(tester, 'pin24_nickname'), isEmpty);
      await openPinTool(tester, PinTool.yubikey);
      await settleDerivation(tester);
      expect(fieldText(tester, 'yk_serials'), isEmpty);
      expect(container.read(pinSessionProvider).seed.hasSeed, isFalse);
    });
  });
}
