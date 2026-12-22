import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/pin_tools/ledger_pin24.dart' show bip39ToSeed;
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/screens/pin/yubikey_view.dart';
import 'package:vault_approver/ui/kit/rows.dart' show SwitchRow;

import 'pin_harness.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/pin_tools/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

/// Synthetic master key MK_A of yubikey_derived.json (44 ASCII bytes).
const _masterA = 'SYNTHETIC-TEST-MASTER-KEY-A-0123456789abcdef';

const _allFields = ['00', '14', '23', '24', '25', '34', '41', '45', '46'];

final RegExp _alnum = RegExp(r'^[A-Za-z0-9]+$');
final RegExp _digits = RegExp(r'^[0-9]+$');

/// Caches the seed of [phrase] in the session the way PIN 24 does as soon
/// as a phrase validates (no passphrase).
Future<void> _cacheSeed(WidgetTester tester, ProviderContainer container,
    [String phrase = abandon12]) async {
  container.read(pinSessionProvider).seed.store(
      PinSeedCache.keyFor(phrase, ''), bip39ToSeed(phrase),
      wordCount: phrase.split(' ').length);
  await tester.pump();
}

Future<void> _useMaster(WidgetTester tester, String master) async {
  await _tap(tester, 'yk_source_master');
  await tester.pump();
  await tester.enterText(fieldById('yk_master_key'), master);
  await tester.pump();
}

Future<void> _serials(WidgetTester tester, String serials) async {
  await tester.enterText(fieldById('yk_serials'), serials);
  await settleDerivation(tester);
}

SwitchRow _switch(WidgetTester tester, String id) =>
    tester.widget<SwitchRow>(find.byWidgetPredicate(
        (w) => w is SwitchRow && w.identifier == id,
        description: 'SwitchRow#$id'));

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
}

/// Picks the Ledger charsets in their sheet.
Future<void> _charsets(WidgetTester tester, List<String> toggle) async {
  await _tap(tester, 'yk_mask');
  await tester.pumpAndSettle();
  for (final c in toggle) {
    await _tap(tester, 'yk_mask_$c');
    await tester.pump();
  }
  await tester.tap(byId('yk_mask_done'));
  await tester.pumpAndSettle();
  await settleDerivation(tester);
}

/// Shows the row (if needed) and returns the shown value (␣ → space).
Future<String> _value(WidgetTester tester, String serial, String field) async {
  final id = '${serial}_$field';
  expect(byId('yk_row_$id'), findsOneWidget, reason: id);
  if (byId('yk_sha_$id').evaluate().isEmpty) {
    await _tap(tester, 'yk_reveal_$id');
    await tester.pump();
  }
  // Shown in groups of four (one Text per group).
  final text = tester
      .widgetList<Text>(find.descendant(
          of: byId('yk_value_$id'), matching: find.byType(Text)))
      .map((t) => t.data!)
      .join();
  return text.replaceAll('␣', ' ');
}

String _sha(WidgetTester tester, String serial, String field) => tester
    .widget<Text>(find.descendant(
        of: byId('yk_sha_${serial}_$field'), matching: find.byType(Text)))
    .data!;

/// Every Semantics identifier starting with [prefix].
Finder _idsStarting(String prefix) => find.byWidgetPredicate((w) =>
    w is Semantics && (w.properties.identifier ?? '').startsWith(prefix));

void main() {
  setUp(setPinPrefs);

  testWidgets('master key: every default-length value of MK_A and MK_E',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    final fixture = _fixture('yubikey_derived.json');
    final masters = {
      for (final m in fixture['masters'] as List)
        m['id'] as String: m as Map<String, dynamic>,
    };
    for (final masterId in ['MK_A_ascii44', 'MK_E_padded']) {
      final vectors = [
        for (final v in fixture['vectors'] as List)
          if (v['kind'] == 'default_length' && v['master_id'] == masterId)
            v as Map<String, dynamic>,
      ];
      final serials = {for (final v in vectors) v['serial'] as String}.toList();
      // The file bytes as pasted text: MK_E is wrapped in whitespace that
      // the script strips, so it must give the same values.
      final pasted =
          utf8.decode(_hex(masters[masterId]!['file_bytes_hex'] as String));
      await _useMaster(tester, pasted);
      // Masked key: only "long enough", never the exact byte count.
      expect(masters[masterId]!['ikm_len'] as int, greaterThanOrEqualTo(32));
      expect(find.text(l.pinYkMasterOk(32)), findsOneWidget);
      if (_switch(tester, 'yk_otp_from_serial').value) {
        await _tap(tester, 'yk_otp_from_serial');
        await tester.pump();
      }
      await _serials(tester, serials.join(', '));
      // The context box counts the keys.
      expect(find.textContaining(l.pinYkContextKeys(serials.length)),
          findsOneWidget);
      for (final v in vectors) {
        final serial = v['serial'] as String;
        final field = v['field'] as String;
        expect(await _value(tester, serial, field), v['value'],
            reason: '$masterId $serial $field');
        expect(_sha(tester, serial, field), 'sha256_6: ${v['sha256_6']}');
      }
      // The leading-zero serial is flagged (used verbatim).
      expect(byId('yk_serials_leading_zero'), findsOneWidget);
    }
  });

  testWidgets('values are hidden by default and shown one at a time (R11)',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);
    await _useMaster(tester, _masterA);
    await _serials(tester, '12345678, 99999999');

    expect(_idsStarting('yk_sha_'), findsNothing);
    expect(find.text('••••••••'), findsNWidgets(2 * _allFields.length));
    final hidden = tester.widget<Semantics>(byId('yk_value_12345678_00'));
    expect(hidden.properties.label, l.pinYkValueHidden);

    expect(await _value(tester, '12345678', '00'), '77747579');
    expect(await _value(tester, '99999999', '41'), hasLength(16));
    // Only the last one is shown.
    expect(_idsStarting('yk_sha_'), findsOneWidget);
    expect(byId('yk_sha_99999999_41'), findsOneWidget);
    await _tap(tester, 'yk_reveal_99999999_41');
    await tester.pump();
    expect(_idsStarting('yk_sha_'), findsNothing);

    // A wipe hides everything; nothing is shown when values come back.
    expect(await _value(tester, '12345678', '14'), isNotEmpty);
    container
        .read(pinSessionProvider)
        .wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
    await tester.pump();
    expect(byId('yk_result_12345678'), findsOneWidget,
        reason: 'master-key values survive a seed-only wipe');
    expect(_idsStarting('yk_sha_'), findsNothing);
  });

  testWidgets('CSV: confirm, then byte-for-byte the script sample; cancel',
      (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    // Scenario S1: MK_A, three serials, all phases, OTP code from serial.
    await _useMaster(tester, _masterA);
    expect(_switch(tester, 'yk_otp_from_serial').value, isTrue);
    await _serials(tester, '12345678, 99999999, 0012389');
    expect(await _value(tester, '12345678', '45'), '000012345678');

    await _tap(tester, 'yk_copy_csv');
    await tester.pumpAndSettle();
    expect(find.textContaining(l.pinYkCsvConfirmBody(27)), findsOneWidget);
    await _tap(tester, 'yk_csv_cancel');
    await tester.pumpAndSettle();
    expect(channel.named('copySensitive'), isEmpty);

    await _tap(tester, 'yk_copy_csv');
    await tester.pumpAndSettle();
    await _tap(tester, 'yk_csv_confirm');
    await tester.pumpAndSettle();
    final copy = channel.named('copySensitive').single;
    final sample = File('test/pin_tools/fixtures/yubikey_export_sample.csv')
        .readAsStringSync();
    expect(copy.arguments, {'text': sample, 'ttlSeconds': 60});
    expect(find.text(l.pinCopiedTtl), findsOneWidget);
    // Under the CSV row: that the copy clears in 60 s.
    expect(
        find.descendant(
            of: byId('yk_csv'), matching: find.text(l.pinCopiedClears)),
        findsOneWidget);
    expect(l.pinYkCsvFooter, contains('Bitwarden'));
    expect(find.text(l.pinYkCsvFooter), findsOneWidget);
  });

  testWidgets('CSV is refused with a reason when a value fails the check',
      (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    // 13 digits: the OTP code from the serial is 13 characters long.
    await _useMaster(tester, _masterA);
    await _serials(tester, '1234567890123');
    expect(byId('yk_serials_otp_too_long'), findsOneWidget);
    expect(byId('yk_problem_1234567890123_45'), findsOneWidget);
    expect(find.text(l.pinYkProblemLengthExact(13, 12)), findsWidgets);
    // A value with a problem cannot be copied on its own either.
    await _tap(tester, 'yk_copy_1234567890123_45');
    await tester.pump();
    expect(channel.named('copySensitive'), isEmpty);

    await _tap(tester, 'yk_copy_csv');
    await tester.pumpAndSettle();
    // Master-key source: no Ledger charset advice, but the OTP cause; said
    // under the CSV row, no dialog.
    expect(byId('yk_csv_refused'), findsOneWidget);
    expect(find.text('${l.pinYkCsvRefusedValues} ${l.pinYkCsvRefusedOtp}'),
        findsOneWidget);
    expect(byId('yk_csv_confirm'), findsNothing);
    expect(channel.named('copySensitive'), isEmpty);

    // Fixing the input takes the refusal away.
    await _serials(tester, '12345678');
    expect(byId('yk_csv_refused'), findsNothing);
  });

  testWidgets('Ledger: seed cached by PIN 24 (abandon×11 about) vs fixture',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _cacheSeed(tester, container);
    expect(find.text(l.pinYkUsingSeed(12)), findsOneWidget);
    expect(find.text(l.pinYkSourceLedgerFooter), findsOneWidget);

    final vectors = [
      for (final v in _fixture('yubikey_ledger.json')['vectors'] as List)
        if (v['seed'] == 'abandon12') v as Map<String, dynamic>,
    ];
    Map<String, dynamic> vector(String serial, String mask) => vectors
        .firstWhere((v) => v['serial'] == serial && v['mask_name'] == mask);
    final serials = ['38715242', '17684504', '00012345', '12345678'];

    await _serials(tester, serials.join('\n'));
    for (final s in serials) {
      final v = vector(s, 'device_default');
      final pins = v['pins'] as Map<String, dynamic>;
      expect(await _value(tester, s, '00'), pins['first4_last4'], reason: s);
      expect(await _value(tester, s, '14'), v['puk']['first4_last4']);
      expect(await _value(tester, s, '23'), pins['full']);
      expect(await _value(tester, s, '24'), pins['full']);
      expect(await _value(tester, s, '34'), pins['full']);
      expect(await _value(tester, s, '45'), s.padLeft(12, '0'));
      expect(await _value(tester, s, '46'), s.padLeft(12, '0'));
      // 25 and 41 never come from Ledger: random by default.
      expect(await _value(tester, s, '25'), matches(_alnum));
      expect((await _value(tester, s, '41')).length, 32);
      expect(byId('yk_warning_${s}_24'), findsOneWidget);
      expect(find.text(l.pinYkEntries(ltrIsolate('yk-$s-pins · yk-$s-puk'))),
          findsOneWidget);
    }
    expect(byId('yk_random_warning'), findsOneWidget);
    expect(find.text(l.pinYkWarnAdminShares), findsNWidgets(4));
    expect(byId('yk_serials_leading_zero'), findsOneWidget);
    // Ledger mode: OTP codes always come from the serial.
    expect(_switch(tester, 'yk_otp_from_serial').value, isTrue);
    expect(_switch(tester, 'yk_otp_from_serial').onChanged, isNull);
    expect(find.text(l.pinYkOtpLedgerFooter), findsOneWidget);

    // Separate admin entry: 24 = the whole yk-<serial>-admin output.
    await _tap(tester, 'yk_separate_admin');
    await settleDerivation(tester);
    expect(await _value(tester, '38715242', '24'),
        vector('38715242', 'device_default')['admin']['full']);
    expect(byId('yk_warning_38715242_24'), findsNothing);
    expect(
        find.text(l.pinYkEntries(ltrIsolate(
            'yk-38715242-pins · yk-38715242-puk · yk-38715242-admin'))),
        findsOneWidget);

    // Digits only (mask 0x04).
    await _charsets(tester, ['upper', 'lower']);
    expect(byId('yk_mask_nondefault'), findsOneWidget);
    expect(await _value(tester, '17684504', '00'),
        vector('17684504', 'digits')['pins']['first4_last4']);
    expect(await _value(tester, '17684504', '14'),
        vector('17684504', 'digits')['puk']['first4_last4']);

    // Letters + digits + separators (0x3F): the 8 picked characters of
    // 38715242 contain a space → blocked, and the CSV is refused.
    await _charsets(tester, ['upper', 'lower', 'separators']);
    expect(await _value(tester, '38715242', '00'),
        vector('38715242', 'alnum_sep')['pins']['first4_last4']);
    expect(byId('yk_problem_38715242_00'), findsOneWidget);
    expect(find.text(l.pinYkLedgerProblemAscii8), findsWidgets);
    await _tap(tester, 'yk_copy_csv');
    await tester.pumpAndSettle();
    expect(
        find.text('${l.pinYkCsvRefusedValues} ${l.pinYkCsvRefusedLedgerHint}'),
        findsOneWidget);

    // No charset at all: nothing to compute until one is picked.
    await _charsets(tester, ['upper', 'lower', 'digits', 'separators']);
    expect(find.text(l.pin24CharsetNone), findsWidgets);
    expect(byId('yk_result_38715242'), findsNothing);
    await _charsets(tester, ['upper', 'lower', 'digits']);
    expect(byId('yk_mask_nondefault'), findsNothing);
    expect(byId('yk_result_38715242'), findsOneWidget);

    // Fields 25/41 from the master key instead of random.
    await _tap(tester, 'yk_rest');
    await tester.pumpAndSettle();
    await tester.tap(byId('yk_rest_master'));
    await tester.pumpAndSettle();
    expect(find.text(l.pinYkMasterMissing), findsWidgets);
    await tester.enterText(fieldById('yk_master_key'), _masterA);
    await settleDerivation(tester);
    expect(await _value(tester, '12345678', '25'), 'NeoxmBIXYfIw');
    expect(await _value(tester, '12345678', '41'), 'HlrxRBAFFsQVDViD');
    expect(await _value(tester, '12345678', '00'),
        vector('12345678', 'device_default')['pins']['first4_last4']);

    // Wiping the seed (PIN 24 or the area's banner) drops the Ledger
    // results; the serials stay and the way to PIN 24 is back.
    container
        .read(pinSessionProvider)
        .wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
    await tester.pump();
    expect(byId('yk_result_12345678'), findsNothing);
    expect(byId('yk_go_pin24'), findsOneWidget);
    expect(fieldText(tester, 'yk_serials'), isNotEmpty);
  });

  // Trace BW12 (docs/BITWARDEN.md transition): 00/23/34 may still be set by
  // hand; such a field is not derived, not shown and not in the CSV.
  testWidgets('Ledger: fields set by hand are left out, with a note',
      (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _cacheSeed(tester, container);
    await _serials(tester, '38715242');
    expect(byId('yk_row_38715242_00'), findsOneWidget);
    expect(byId('yk_hand_set_note'), findsNothing);
    expect(find.text(l.pinYkHandSetFooter), findsOneWidget);

    await _tap(tester, 'yk_hand_00');
    await settleDerivation(tester);
    expect(byId('yk_row_38715242_00'), findsNothing);
    expect(byId('yk_row_38715242_14'), findsOneWidget);
    expect(find.text(l.pinYkHandSetNote(ltrIsolate('00'))), findsOneWidget);

    await _tap(tester, 'yk_copy_csv');
    await tester.pumpAndSettle();
    await _tap(tester, 'yk_csv_confirm');
    await tester.pumpAndSettle();
    final csv = (channel.named('copySensitive').single.arguments as Map)['text']
        as String;
    expect(csv, isNot(contains('38715242,00 ')));
    expect(csv, contains('38715242,14 '));
    expect(csv, contains('38715242,23 '));
  });

  testWidgets('Ledger without a cached seed: a row leads to PIN 24',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _serials(tester, '38715242');
    expect(byId('yk_go_pin24'), findsOneWidget);
    expect(find.text(l.pinYkGoToPin24), findsOneWidget);
    expect(find.text(l.pinYkGateNoSeed), findsOneWidget);
    expect(byId('yk_result_38715242'), findsNothing);
    // No seed input in this tool.
    expect(find.byType(EditableText), findsOneWidget);

    await _tap(tester, 'yk_go_pin24');
    await tester.pumpAndSettle();
    expect(byId('yk_view'), findsNothing);
    expect(byId('pin24_seed'), findsOneWidget);
    // PIN 24 offers the way back.
    expect(container.read(pinSessionProvider).returnTo, PinTool.yubikey);
  });

  testWidgets('random: FIELDS shapes, stable, regenerate, warning, Clear',
      (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _tap(tester, 'yk_source_random');
    await tester.pump();
    expect(find.text(l.pinYkSourceRandomFooter), findsOneWidget);
    await _serials(tester, '12345678');
    expect(byId('yk_random_warning'), findsOneWidget);
    expect(find.text(l.pinYkRandomBanner), findsOneWidget);

    final first = {
      for (final f in _allFields) f: await _value(tester, '12345678', f),
    };
    expect(first['00'], matches(_digits));
    expect(first['00']!.length, 8);
    expect(first['14'], matches(_digits));
    expect(first['14']!.length, 8);
    for (final f in ['23', '24', '34']) {
      expect(first[f], matches(_alnum));
      expect(first[f]!.length, 16);
    }
    expect(first['25']!.length, 24);
    expect(first['41']!.length, 32);
    expect(first['45'], '000012345678');
    expect(first['46'], '000012345678');

    // Values stay put when something else changes.
    await _tap(tester, 'yk_phase_fido2');
    await settleDerivation(tester);
    expect(_switch(tester, 'yk_phase_fido2').value, isFalse);
    expect(byId('yk_row_12345678_34'), findsNothing);
    await _tap(tester, 'yk_phase_fido2');
    await settleDerivation(tester);
    for (final f in _allFields) {
      expect(await _value(tester, '12345678', f), first[f], reason: f);
    }

    // OTP from serial off → random lowercase hex.
    await _tap(tester, 'yk_otp_from_serial');
    await settleDerivation(tester);
    expect(find.text(l.pinYkOtpFromSerialFooter), findsOneWidget);
    expect(await _value(tester, '12345678', '45'), matches(r'^[0-9a-f]{12}$'));

    // Copy one value (hidden or not): 60 s, and it says so under the row.
    await _tap(tester, 'yk_copy_12345678_00');
    await tester.pump();
    expect(channel.named('copySensitive').single.arguments,
        {'text': first['00'], 'ttlSeconds': 60});
    expect(
        find.descendant(
            of: byId('yk_row_12345678_00'),
            matching: find.text(l.pinCopiedClears)),
        findsOneWidget);

    // Regenerate (after a confirmation) replaces them.
    await _tap(tester, 'yk_regenerate');
    await tester.pumpAndSettle();
    await _tap(tester, 'yk_regenerate_cancel');
    await tester.pumpAndSettle();
    expect(await _value(tester, '12345678', '23'), first['23']);
    await _tap(tester, 'yk_regenerate');
    await tester.pumpAndSettle();
    await _tap(tester, 'yk_regenerate_confirm');
    await tester.pumpAndSettle();
    await settleDerivation(tester);
    final second = {
      for (final f in ['23', '24', '25', '41'])
        f: await _value(tester, '12345678', f),
    };
    expect(second.entries.any((e) => e.value != first[e.key]), isTrue);

    // Clear asks first: these values exist nowhere else.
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

  testWidgets('master key: hex not decoded, byte count, clipboard, wipe',
      (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _useMaster(tester, 'short');
    expect(find.text(l.pinYkMasterShort(32)), findsWidgets);
    expect(find.text(l.pinYkMasterFooter), findsOneWidget);
    expect(find.text(l.pinYkSourceMasterFooter), findsOneWidget);
    // The masked key: no eye, nothing shows it.
    expect(
        tester.widget<EditableText>(fieldById('yk_master_key')).obscureText,
        isTrue);

    // 64 hex characters are a 64-byte key (MK_C), not 32 decoded bytes.
    const hex64 =
        '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
    await tester.enterText(fieldById('yk_master_key'), hex64);
    await tester.pump();
    expect(find.text(l.pinYkMasterOk(32)), findsOneWidget);
    // A long insert counts as a paste: the area offers to clear the
    // clipboard.
    expect(byId('pin_clear_clipboard'), findsOneWidget);
    await _tap(tester, 'pin_clear_clipboard');
    await tester.pump();
    expect(channel.named('clearClipboard'), hasLength(1));
    expect(byId('pin_clear_clipboard'), findsNothing);

    final mkC = [
      for (final v in _fixture('yubikey_derived.json')['vectors'] as List)
        if (v['master_id'] == 'MK_C_hextext' &&
            v['kind'] == 'default_length' &&
            v['serial'] == '12345678')
          v,
    ];
    await _serials(tester, '12345678');
    for (final v in mkC) {
      if (v['field'] == '45' || v['field'] == '46') continue; // from serial
      expect(
          await _value(tester, '12345678', v['field'] as String), v['value']);
    }
    // The last value of each key says which rules made it.
    expect(find.text(l.pinYkPolicyFooter), findsOneWidget);
    expect(container.read(pinSessionProvider).hasContent, isTrue);

    // A seed-only wipe (PIN 24's "Wipe seed") leaves master-key values.
    container
        .read(pinSessionProvider)
        .wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
    await settleDerivation(tester);
    expect(byId('yk_result_12345678'), findsOneWidget);
    expect(fieldText(tester, 'yk_master_key'), hex64);

    // A full wipe clears the master key, the serials and the values.
    await _value(tester, '12345678', '00');
    container.read(pinSessionProvider).wipe(reason: PinWipeReason.background);
    await tester.pump();
    expect(fieldText(tester, 'yk_master_key'), isEmpty);
    expect(fieldText(tester, 'yk_serials'), isEmpty);
    expect(byId('yk_result_12345678'), findsNothing);
    expect(byId('yk_sha_12345678_00'), findsNothing);
    expect(container.read(pinSessionProvider).hasContent, isFalse);
  });

  testWidgets('serial list: separators, duplicates, invalid tokens, Clear',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);

    await _useMaster(tester, _masterA);
    await _serials(tester, '12345678; 12345678\n99999999');
    expect(find.textContaining(l.pinYkContextKeys(2)), findsOneWidget);
    expect(find.text(l.pinYkSerialsDuplicates(ltrIsolate('12345678'))),
        findsOneWidget);
    expect(byId('yk_result_99999999'), findsOneWidget);
    expect(byId('yk_result_12345678'), findsOneWidget);

    await _serials(tester, '12345678, 12a4, ١٢٣');
    expect(find.text(l.pinYkSerialsInvalid(ltrIsolate('“12a4”, “١٢٣”'))),
        findsOneWidget);
    expect(find.text(l.pinYkGateFixSerials), findsOneWidget);
    expect(byId('yk_result_12345678'), findsNothing);

    await _serials(tester, '12345678');
    expect(byId('yk_result_12345678'), findsOneWidget);
    await _tap(tester, 'yk_clear');
    await tester.pump();
    expect(fieldText(tester, 'yk_serials'), isEmpty);
    expect(fieldText(tester, 'yk_master_key'), isEmpty);
    expect(byId('yk_result_12345678'), findsNothing);
    // With nothing left, there is nothing to clear.
    expect(find.text(l.pinYkNoSerials), findsOneWidget);
  });

  testWidgets('Learn: hardware limits, YubiKey Bio, desktop-only, the long '
      'notes', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey);
    final l = l10n(tester);
    expect(find.text(l.pinYkDesktopFooter), findsOneWidget);

    await _tap(tester, 'yk_notes');
    await tester.pumpAndSettle();
    expect(byId('yk_hw_limits'), findsOneWidget);
    expect(find.text(l.pinYkHwBytes(6, 8)), findsNWidgets(2));
    expect(find.text(l.pinYkHwChars(4, 63)), findsOneWidget);
    expect(find.text(l.pinYkHwExactHex(12)), findsNWidgets(2));
    for (final text in [
      l.pinYkHwFidoNote,
      l.pinYkBioNote,
      l.pinYkPolicyNote,
      l.pinYkDerivedNote,
      l.pinYkOtpNote,
      l.pinYkMasterHint,
      l.pinYkMasterNeverStored,
      l.pinHiddenLastCharNote,
      l.pinYkDesktopOnlyNote,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(byId('yk_notes_page_done'));
    await tester.pumpAndSettle();
    expect(byId('yk_hw_limits'), findsNothing);

    await _tap(tester, 'yk_about');
    await tester.pumpAndSettle();
    for (final text in [
      l.pinYkSummary,
      l.pinYkSourceLedgerHelp,
      l.pinYkSourceMasterHelp,
      l.pinYkSourceRandomHelp,
      l.pinYkRandomWarning,
      l.pinYkPhasesHelp,
      l.pinYkValuesHiddenNote,
      l.pinYkCopyCsvCaption,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(byId('yk_about_page_done'));
    await tester.pumpAndSettle();

    await _tap(tester, 'yk_ledger_learn');
    await tester.pumpAndSettle();
    for (final text in [
      l.pinYkLedgerRule,
      l.pinYkNeedSeed,
      l.pinYkLedgerMaskNonDefault,
      l.pinYkSeparateAdminHelp,
      l.pinYkLedgerRestHelp,
      l.pinYkHandSetHelp,
      l.pinYkOtpFromSerialLedger,
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await tester.tap(byId('yk_ledger_page_done'));
    await tester.pumpAndSettle();
  });

  testWidgets('a full wipe closes a Learn page', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester, tool: PinTool.yubikey);
    await _tap(tester, 'yk_notes');
    await tester.pumpAndSettle();
    expect(byId('yk_hw_limits'), findsOneWidget);
    container.read(pinSessionProvider).wipe(reason: PinWipeReason.inactivity);
    await tester.pumpAndSettle();
    expect(byId('yk_hw_limits'), findsNothing);
  });

  testWidgets('narrow phone (360 pt): YubiKey and Legacy lay out without '
      'overflow', (tester) async {
    setPinPrefs({PinPrefs.kShowLegacy: true});
    tester.view.physicalSize = const Size(1080, 30000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey, locale: const Locale('ru'));

    await _useMaster(tester, _masterA);
    await _serials(tester, '12345678, 1234567890123456789012');
    await _value(tester, '1234567890123456789012', '41');
    expect(tester.takeException(), isNull);
    await _tap(tester, 'yk_notes');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(byId('yk_notes_page_done'));
    await tester.pumpAndSettle();

    await openPinTool(tester, PinTool.legacyMask);
    await tester.enterText(fieldById('legacy_mask_mask'), '24681357');
    await tester.enterText(
        fieldById('legacy_mask_input'), 'ABCDEFGHIJKLMNOPQRST');
    await tester.pump();
    await _tap(tester, 'pin_result_show');
    await tester.pump();
    await _tap(tester, 'legacy_mask_reveal');
    await tester.pump();
    expect(byId('legacy_mask_walk'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RTL (ar): YubiKey and Legacy render, values stay '
      'left-to-right', (tester) async {
    setPinPrefs({PinPrefs.kShowLegacy: true});
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.yubikey, locale: const Locale('ar'));

    await _useMaster(tester, _masterA);
    await _serials(tester, '12345678');
    expect(await _value(tester, '12345678', '00'), '77747579');
    final value = find.descendant(
        of: byId('yk_value_12345678_00'), matching: find.byType(Text));
    expect(Directionality.of(tester.element(value.first)), TextDirection.ltr);
    final sha = find.descendant(
        of: byId('yk_sha_12345678_00'), matching: find.byType(Text));
    expect(Directionality.of(tester.element(sha)), TextDirection.ltr);
    // The field name sits at the start (right), the origin at the end.
    final row = byId('yk_row_12345678_24');
    final name = tester.getRect(
        find.descendant(of: row, matching: find.text('24 openpgp.admin-pin')));
    final origin = tester.getRect(find.descendant(
        of: row, matching: find.text(l10n(tester).pinYkOriginDerived)));
    expect(name.left - origin.right, greaterThanOrEqualTo(8));

    await openPinTool(tester, PinTool.legacyMask);
    expect(byId('legacy_mask_view'), findsOneWidget);
    await tester.enterText(fieldById('legacy_mask_mask'), '24681357');
    await tester.enterText(
        fieldById('legacy_mask_input'), 'ABCDEFGHIJKLMNOPQRST');
    await tester.pump();
    await _tap(tester, 'pin_result_show');
    await tester.pump();
    final output = find.descendant(
        of: byId('legacy_mask_output'), matching: find.byType(Text));
    expect(Directionality.of(tester.element(output.first)), TextDirection.ltr);
    expect(tester.takeException(), isNull);
  });

  // The C8 layout matrix (test/screens/pin/pin_text_scale_test.dart) on
  // this tool's own pages: text ×2.0 on a 320 pt phone in en/ru/ar. (The
  // area's own banners — pasted text, seed in memory — are the area's: they
  // are dismissed or kept out here.)
  for (final locale in const ['en', 'ru', 'ar']) {
    testWidgets('$locale 320 pt ×2.0: no overflow, clipping or squeeze',
        (tester) async {
      setPinPrefs({PinPrefs.kShowLegacy: true});
      tester.view.physicalSize = const Size(320, 40000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockPrivacyChannel(tester);
      Widget scaled(Widget child) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child,
            ),
          );
      var container = await pumpPin(tester,
          locale: Locale(locale),
          child: scaled(const PinTestArea(initial: PinTool.yubikey)));
      final problems = <String>[];
      Future<void> check(String state) async {
        await tester.pump();
        final e = tester.takeException();
        if (e != null) problems.add('[$state] EXCEPTION $e');
        problems.addAll(_layoutProblems(tester, state));
      }

      void quietArea() {
        container.read(pinSessionProvider).clipboardHoldsPaste.value = false;
        container.read(pinMessagesProvider.notifier).clear();
      }

      // Typed, not pasted (no clipboard banner): a few characters a time.
      Future<void> typeMaster(String text) async {
        for (var n = 7; n < text.length + 7; n += 7) {
          await tester.enterText(fieldById('yk_master_key'),
              text.substring(0, n.clamp(0, text.length)));
        }
      }

      await check('yk-empty');
      await _tap(tester, 'yk_source_master');
      await tester.pump();
      await typeMaster('abcdefghijklmnopqrst');
      await tester.enterText(fieldById('yk_serials'), '12345678, 1234567890123');
      await settleDerivation(tester);
      await check('yk-master-short');
      await typeMaster(_masterA);
      await settleDerivation(tester);
      quietArea();
      await _value(tester, '12345678', '41');
      await check('yk-values');

      await openPinTool(tester, PinTool.legacyMask);
      await tester.enterText(fieldById('legacy_mask_mask'), '55555555');
      await tester.enterText(
          fieldById('legacy_mask_input'), 'ABCDEFGHIJKLMNOPQRST');
      await tester.pump();
      quietArea();
      await _tap(tester, 'pin_result_show');
      await tester.pump();
      await _tap(tester, 'legacy_mask_reveal');
      await check('legacy-revealed');

      // Ledger values need a seed in memory, which the area announces: the
      // page alone.
      container = await pumpPin(tester,
          locale: Locale(locale), child: scaled(const YubikeyView()));
      await _tap(tester, 'yk_source_ledger');
      await _cacheSeed(tester, container);
      await tester.enterText(fieldById('yk_serials'), '38715242, 12345678');
      await settleDerivation(tester);
      await _value(tester, '38715242', '00');
      await _value(tester, '12345678', '24');
      await check('yk-ledger');
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}

/// Clipped or squeezed text in the current tree (the checks of
/// test/screens/pin/pin_text_scale_test.dart).
List<String> _layoutProblems(WidgetTester tester, String state) {
  final problems = <String>[];
  final paragraphs = <RenderParagraph>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph) paragraphs.add(o);
    o.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(Scaffold)));
  String describe(RenderParagraph rp) {
    final t = rp.text.toPlainText().replaceAll('\n', ' ');
    return t.length > 40 ? '${t.substring(0, 40)}…' : t;
  }

  for (final rp in paragraphs) {
    if (!rp.hasSize || !rp.attached) continue;
    if (rp.maxLines != null) continue;
    final natural =
        rp.getDryLayout(BoxConstraints(maxWidth: rp.constraints.maxWidth));
    if (natural.height > rp.size.height + 1 ||
        natural.width > rp.size.width + 1) {
      problems.add('[$state] CLIPPED "${describe(rp)}" '
          'natural=${natural.width.round()}x${natural.height.round()} '
          'box=${rp.size.width.round()}x${rp.size.height.round()}');
    }
    final oneLine = rp.getDryLayout(const BoxConstraints());
    if (rp.size.width < 48 &&
        oneLine.width > 4 * rp.size.width &&
        oneLine.width > 120) {
      problems.add('[$state] SQUASHED "${describe(rp)}" '
          'width=${rp.size.width.round()}');
    }
  }
  return problems;
}

List<int> _hex(String hex) => [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
