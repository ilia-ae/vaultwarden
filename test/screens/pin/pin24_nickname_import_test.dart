// PIN 24: nickname list import from a Ledger Passwords backup (plan C1 "after
// the merge", spec pin24-ui §2.9 + §8 slot_*, critic pin24-ui #4), in the
// "From backup" sheet of the Cover & Signal page (DESIGN.md B13). Synthetic
// JSON only; the picker is replaced by a fake that hands out bytes.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/pin_tools/ledger_pin24.dart';
import 'package:vault_approver/screens/pin/nickname_backup.dart';
import 'package:vault_approver/screens/pin/nickname_backup_picker.dart';
import 'package:vault_approver/screens/pin/pin24_engine.dart';
import 'package:vault_approver/screens/pin/pin24_view.dart'
    show pin24ChooserMaxHeight;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/ui/kit/controls.dart' show DsButton;

import 'pin_harness.dart';

/// Hands out queued results: bytes, `null` (cancelled) or an exception.
class _FakePicker {
  _FakePicker([List<Object?> results = const []]) : _results = [...results];

  final List<Object?> _results;
  int calls = 0;

  void add(Object? result) => _results.add(result);

  Future<Uint8List?> call() async {
    calls++;
    final r = _results.removeAt(0);
    if (r is Exception) throw r;
    return r as Uint8List?;
  }
}

Uint8List _json(Object value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

/// A synthetic backup covering every case the UI distinguishes.
final _backup = _json({
  'key_id': 'key-test',
  'description': 'synthetic',
  'parsed': [
    {
      'nickname': 'gmail',
      'charsets': ['UPPERCASE', 'LOWERCASE', 'NUMBERS'],
    },
    {
      'nickname': 'visa',
      'charsets': ['NUMBERS', 'MINUS', 'UNDERLINE', 'SPACE'],
    },
    {'nickname': 'no-charsets'},
    {
      'nickname': 'dash-only',
      'charsets': ['MINUS'],
    },
    {'nickname': 'twenty-bytes-long-xx'},
    {
      'nickname': 'broken',
      'charsets': ['NOPE'],
    },
  ],
});

Future<ProviderContainer> _pump(WidgetTester tester, _FakePicker picker) {
  useTallSurface(tester);
  mockPrivacyChannel(tester);
  return pumpPin(tester, tool: PinTool.pin24, overrides: [
    nicknameBackupPickerProvider.overrideWithValue(picker.call),
  ]);
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
  await tester.pump();
}

bool _sheetOpen() => byId('pin24_import_sheet').evaluate().isNotEmpty;

/// "From backup" opens the sheet (once).
Future<void> _openImport(WidgetTester tester) async {
  if (_sheetOpen()) return;
  await _tap(tester, 'pin24_import');
  await tester.pumpAndSettle();
  expect(_sheetOpen(), isTrue);
}

/// Dismisses the sheet (a tap on the scrim above it).
Future<void> _closeSheet(WidgetTester tester) async {
  if (!_sheetOpen()) return;
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
  expect(_sheetOpen(), isFalse);
}

Future<void> _import(WidgetTester tester) async {
  await _openImport(tester);
  await tester.tap(byId('pin24_import_file'));
  await tester.pump();
  await tester.pump();
}

/// Chooses entry [index] in the sheet (opening it if needed).
Future<void> _choose(WidgetTester tester, int index) async {
  await _openImport(tester);
  await tester.tap(byId('pin24_import_entry_$index'));
  await tester.pumpAndSettle();
}

/// Whether the Output segment [id] is the selected one.
bool _segmentOn(WidgetTester tester, String id) => tester
    .widget<Semantics>(find
        .descendant(
            of: byId(id),
            matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.selected != null))
        .first)
    .properties
    .selected!;

/// Whether the charset switch row [id] is on.
bool _switchOn(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.toggled!;

/// Every visible string, to check that no file content leaks.
Iterable<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');

/// Reveals the plate (R11: hidden by default).
Future<void> _reveal(WidgetTester tester) async {
  final show = find.descendant(
      of: byId('pin_result_show'), matching: find.text(l10n(tester).pinShow));
  if (show.evaluate().isEmpty) return;
  await tester.tap(byId('pin_result_show'));
  await tester.pump();
}

void main() {
  setUp(setPinPrefs);

  testWidgets('import before the seed, choose an entry, derive (Speculos)',
      (tester) async {
    final picker = _FakePicker([_backup]);
    final container = await _pump(tester, picker);
    final l = l10n(tester);

    await _import(tester);
    expect(picker.calls, 1);
    expect(find.text(l.pin24ImportLoaded(5)), findsOneWidget);
    expect(find.text(l.pin24ImportSkipped(1)), findsOneWidget);
    expect(container.read(pinSessionProvider).nicknameBackup!.entries,
        hasLength(5));

    // The sheet lists every usable entry with its charsets.
    expect(find.text(l.pin24ImportSheetTitle), findsOneWidget);
    Finder inSheet(Finder f) =>
        find.descendant(of: byId('pin24_import_sheet'), matching: f);
    for (final nick in ['gmail', 'visa', 'no-charsets', 'dash-only']) {
      expect(inSheet(find.text(nick)), findsOneWidget, reason: nick);
    }
    expect(inSheet(find.text(ltrIsolate('MINUS (-)'))), findsOneWidget);
    expect(inSheet(find.text(ltrIsolate('A-Z + a-z + 0-9'))), findsOneWidget);
    await tester.tap(byId('pin24_import_entry_0'));
    await tester.pumpAndSettle();
    expect(_sheetOpen(), isFalse, reason: 'choosing closes the sheet');

    // gmail: A-Z + a-z + 0-9 → Password mode with those toggles.
    expect(fieldText(tester, 'pin24_nickname'), 'gmail');
    expect(_segmentOn(tester, 'pin24_mode_password'), isTrue);
    expect(_switchOn(tester, 'pin24_cs_upper'), isTrue);
    expect(_switchOn(tester, 'pin24_cs_lower'), isTrue);
    expect(_switchOn(tester, 'pin24_cs_digits'), isTrue);
    expect(_switchOn(tester, 'pin24_cs_separators'), isFalse);
    expect(_switchOn(tester, 'pin24_cs_specials'), isFalse);

    // The list stays usable once the seed is in (no picker involved).
    await tester.enterText(fieldById('pin24_seed'), speculos24);
    await settleDerivation(tester);
    await _reveal(tester);
    // Official LedgerHQ vector, mask 0x07.
    expect(outputText(tester), 'xNX8IQO4vP0ucO41J6JW');

    // visa: numbers + separators → PIN mode.
    await _choose(tester, 1);
    await settleDerivation(tester);
    expect(fieldText(tester, 'pin24_nickname'), 'visa');
    expect(_segmentOn(tester, 'pin24_mode_pin'), isTrue);
    await _reveal(tester);
    expect(displayedPin(tester), isNotEmpty);
    expect(picker.calls, 1);
  });

  testWidgets('import is disabled once a seed is typed or cached',
      (tester) async {
    final picker = _FakePicker([_backup]);
    await _pump(tester, picker);
    final l = l10n(tester);
    DsButton importButton() => tester.widget<DsButton>(find.ancestor(
        of: byId('pin24_import_file'), matching: find.byType(DsButton)));

    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsNothing);
    expect(importButton().onPressed, isNotNull);
    await _closeSheet(tester);

    await tester.enterText(fieldById('pin24_seed'), 'aban');
    await tester.pump();
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsOneWidget);
    expect(find.text(l.pin24ImportBlocked), findsOneWidget);
    expect(importButton().onPressed, isNull);
    await tester.tap(byId('pin24_import_file'), warnIfMissed: false);
    await tester.pump();
    expect(picker.calls, 0);
    await _closeSheet(tester);

    await tester.enterText(fieldById('pin24_seed'), '');
    await tester.pump();
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsNothing);
    await _closeSheet(tester);

    // A passphrase alone blocks it too.
    await tester.enterText(fieldById('pin24_passphrase'), 'TREZOR');
    await tester.pump();
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsOneWidget);
    await _closeSheet(tester);
    await tester.enterText(fieldById('pin24_passphrase'), '');
    await tester.pump();
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsNothing);
    await _closeSheet(tester);

    // A seed cached for the section (field empty again after a tool
    // switch) still blocks it.
    await tester.enterText(fieldById('pin24_seed'), abandon12);
    await settleDerivation(tester);
    await openPinTool(tester, PinTool.yubikey);
    await openPinTool(tester, PinTool.pin24);
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsOneWidget);
    expect(picker.calls, 0);
    await _closeSheet(tester);

    // Wiping the seed makes it available again.
    await _tap(tester, 'pin_wipe_cached_seed');
    await tester.pumpAndSettle();
    await _openImport(tester);
    expect(byId('pin24_import_blocked'), findsNothing);
    await tester.tap(byId('pin24_import_file'));
    await tester.pump();
    expect(picker.calls, 1);
  });

  testWidgets('a typed nickname is replaced only after confirmation',
      (tester) async {
    await _pump(tester, _FakePicker([_backup]));
    final l = l10n(tester);
    await _import(tester);
    await _closeSheet(tester);

    await tester.enterText(fieldById('pin24_nickname'), 'typed');
    await tester.pump();
    await _choose(tester, 0);
    expect(find.text(l.pin24ImportReplaceTitle), findsOneWidget);
    await tester.tap(byId('pin24_import_replace_cancel'));
    await tester.pumpAndSettle();
    expect(fieldText(tester, 'pin24_nickname'), 'typed');
    expect(_segmentOn(tester, 'pin24_mode_pin'), isTrue, reason: 'unchanged');

    await _choose(tester, 0);
    await tester.tap(byId('pin24_import_replace_confirm'));
    await tester.pumpAndSettle();
    expect(fieldText(tester, 'pin24_nickname'), 'gmail');
    expect(_segmentOn(tester, 'pin24_mode_password'), isTrue);

    // Same nickname again: nothing to overwrite, no question.
    await _choose(tester, 0);
    expect(find.text(l.pin24ImportReplaceTitle), findsNothing);
    expect(fieldText(tester, 'pin24_nickname'), 'gmail');

    // A nickname that came from the list is replaced without a question...
    await _choose(tester, 1);
    expect(find.text(l.pin24ImportReplaceTitle), findsNothing);
    expect(fieldText(tester, 'pin24_nickname'), 'visa');
    // ...but once edited it is the user's again.
    await tester.enterText(fieldById('pin24_nickname'), 'visa2');
    await tester.pump();
    await _choose(tester, 0);
    expect(find.text(l.pin24ImportReplaceTitle), findsOneWidget);
    await tester.tap(byId('pin24_import_replace_cancel'));
    await tester.pumpAndSettle();
    expect(fieldText(tester, 'pin24_nickname'), 'visa2');
  });

  testWidgets('missing charsets → ALL_SETS: all five toggles on',
      (tester) async {
    await _pump(tester, _FakePicker([_backup]));
    await _import(tester);
    await _choose(tester, 2);
    expect(fieldText(tester, 'pin24_nickname'), 'no-charsets');
    expect(_segmentOn(tester, 'pin24_mode_password'), isTrue);
    for (final c in Pin24Charset.values) {
      expect(_switchOn(tester, 'pin24_cs_${c.name}'), isTrue, reason: c.name);
    }
    expect(byId('pin24_raw_mask'), findsNothing);
  });

  testWidgets('MINUS-only → raw mask with the exact sets and a warning',
      (tester) async {
    await _pump(tester, _FakePicker([_backup]));
    final l = l10n(tester);
    await _import(tester);
    await _choose(tester, 3);
    await tester.enterText(fieldById('pin24_seed'), abandon12);
    await settleDerivation(tester);

    expect(byId('pin24_raw_mask'), findsOneWidget);
    expect(find.text(l.pin24ImportRawMask(ltrIsolate('MINUS (-) · 0x08'))),
        findsOneWidget);
    expect(byId('pin24_cs_upper'), findsNothing, reason: 'toggles hidden');
    // Derived with exactly mask 0x08 (the core, not the toggles).
    final expected = derivePassword(
      bip39Seed: bip39ToSeed(abandon12),
      nickname: 'dash-only',
      setMask: kMinus,
    );
    await _reveal(tester);
    expect(outputText(tester), withVisibleSpaces(expected));
    expect(expected, matches(RegExp(r'^-{20}$')));

    // Back to the toggles: the device defaults of the toggles apply.
    await _tap(tester, 'pin24_raw_mask_exit');
    await settleDerivation(tester);
    expect(byId('pin24_raw_mask'), findsNothing);
    expect(byId('pin24_cs_upper'), findsOneWidget);
    await _reveal(tester);
    expect(outputText(tester), isNot(withVisibleSpaces(expected)));
  });

  testWidgets('a nickname over 19 bytes keeps its soft warning',
      (tester) async {
    await _pump(tester, _FakePicker([_backup]));
    final l = l10n(tester);
    await _import(tester);
    await _choose(tester, 4);
    expect(fieldText(tester, 'pin24_nickname'), 'twenty-bytes-long-xx');
    expect(find.text(l.pin24NicknameTooLong(20, kLedgerMaxNicknameBytes)),
        findsOneWidget);
  });

  testWidgets('read errors show fixed text and never the file content',
      (tester) async {
    final picker = _FakePicker([
      Uint8List.fromList(utf8.encode('{"parsed": [{"nickname": "LEAKME"')),
      _json({'parsed': []}),
      const NicknameBackupException(NicknameBackupError.tooLarge),
      Uint8List(kNicknameBackupMaxBytes + 1),
      Exception('picker exploded: /private/LEAKME.json'),
      null, // cancelled
    ]);
    await _pump(tester, picker);
    final l = l10n(tester);

    Future<void> expectError(String text) async {
      await _import(tester);
      expect(byId('pin24_import_error'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      expect(_texts(tester).where((t) => t.contains('LEAKME')), isEmpty);
      expect(byId('pin24_import_loaded'), findsNothing);
    }

    await expectError(l.pin24ImportErrorRead);
    await expectError(l.pin24ImportErrorEmpty);
    await expectError(l.pin24ImportErrorTooLarge);
    await expectError(l.pin24ImportErrorTooLarge);
    await expectError(l.pin24ImportErrorRead);

    // Cancelling clears the old error and loads nothing.
    await _import(tester);
    expect(byId('pin24_import_error'), findsNothing);
    expect(byId('pin24_import_loaded'), findsNothing);
    expect(picker.calls, 6);
  });

  testWidgets(
      'the list lives in the section: kept across tools, wiped by '
      'Wipe everything, Forget list', (tester) async {
    final picker = _FakePicker([_backup, _backup]);
    final container = await _pump(tester, picker);
    final l = l10n(tester);
    await _import(tester);
    await _choose(tester, 3); // raw mask
    expect(byId('pin24_raw_mask'), findsOneWidget);

    await openPinTool(tester, PinTool.pinShift);
    await openPinTool(tester, PinTool.pin24);
    await _openImport(tester);
    expect(find.text(l.pin24ImportLoaded(5)), findsOneWidget);
    await _closeSheet(tester);

    // Wipe everything: the list and its raw mask go too.
    await _tap(tester, 'pin24_wipe_all');
    await tester.pumpAndSettle();
    await tester.tap(byId('pin24_wipe_all_confirm'));
    await tester.pumpAndSettle();
    expect(container.read(pinSessionProvider).nicknameBackup, isNull);
    expect(byId('pin24_import_loaded'), findsNothing);
    expect(byId('pin24_raw_mask'), findsNothing);

    // Forget list (in the sheet, which stays open for another import).
    await _import(tester);
    expect(byId('pin24_import_loaded'), findsOneWidget);
    await tester.tap(byId('pin24_import_forget'));
    await tester.pump();
    expect(container.read(pinSessionProvider).nicknameBackup, isNull);
    expect(byId('pin24_import_file'), findsOneWidget);
  });

  testWidgets('a background wipe drops the list and closes the sheet',
      (tester) async {
    resetLifecycleOnTearDown(tester);
    final container = await _pump(tester, _FakePicker([_backup]));
    await _import(tester);
    expect(container.read(pinSessionProvider).nicknameBackup, isNotNull);
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(container.read(pinSessionProvider).nicknameBackup, isNull);
    expect(_sheetOpen(), isFalse);
  });

  testWidgets('678×466: at least three entries visible, no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(678, 466);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    mockPrivacyChannel(tester);
    final backup = _json({
      'parsed': [
        for (final n in ['gmail', 'visa', 'bank', 'mail', 'shop'])
          {
            'nickname': n,
            'charsets': ['UPPERCASE', 'LOWERCASE', 'NUMBERS'],
          },
      ],
    });
    await pumpPin(tester, tool: PinTool.pin24, overrides: [
      nicknameBackupPickerProvider.overrideWithValue(() async => backup),
    ]);
    await _import(tester);
    final list = tester.getRect(find.descendant(
        of: byId('pin24_import_sheet'), matching: find.byType(ListView)));
    expect(list.height,
        lessThanOrEqualTo(pin24ChooserMaxHeight(const Size(678, 466))));
    var visible = 0;
    for (var i = 0; i < 5; i++) {
      final entry = byId('pin24_import_entry_$i');
      if (entry.evaluate().isEmpty) continue;
      final r = tester.getRect(entry);
      if (r.top >= list.top - 0.01 && r.bottom <= list.bottom + 0.01) {
        visible++;
      }
    }
    expect(visible, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });
}
