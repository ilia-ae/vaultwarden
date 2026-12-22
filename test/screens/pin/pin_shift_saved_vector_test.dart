// PIN Shift: several named vectors (P4) — saved in the app (encrypted with
// the account key, never shown again), chosen in the "Saved vectors" sheet;
// experimental vectors read from the Bitwarden vault (P5, switched on in
// Settings → PIN tools).
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/crypto_service.dart';
import 'package:vault_approver/services/encrypted_shift_vector_store.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/shift_vectors.dart';
import 'package:vault_approver/ui/kit/surface.dart' show Pressable;

import 'pin_harness.dart';

/// An in-memory store that counts loads and can fail on demand.
class _Store implements ShiftVectorStore {
  _Store([List<ShiftVector> initial = const []]) : _vectors = List.of(initial);

  List<ShiftVector> _vectors;
  int loads = 0;
  int discards = 0;
  ShiftVectorFailure? failLoad;
  bool failSave = false;

  List<ShiftVector> get saved => List.unmodifiable(_vectors);

  @override
  Future<List<ShiftVector>> load() async {
    loads++;
    final f = failLoad;
    if (f != null) throw ShiftVectorException(f);
    return List.of(_vectors);
  }

  @override
  Future<void> save(List<ShiftVector> vectors) async {
    if (failSave) {
      throw const ShiftVectorException(ShiftVectorFailure.unavailable);
    }
    _vectors = List.of(vectors);
  }

  @override
  Future<void> discard() async {
    discards++;
    failLoad = null;
    _vectors = [];
  }
}

class _Source implements ShiftVectorSource {
  _Source(this.vectors);

  List<ShiftVector> vectors;
  int fetches = 0;
  bool fail = false;

  @override
  Future<List<ShiftVector>> fetch() async {
    fetches++;
    if (fail) throw Exception('network');
    return List.of(vectors);
  }
}

const _ledger1 = ShiftVector(id: 'l1', name: 'Ledger 1', vector: '11111111');
const _ledger2 = ShiftVector(id: 'l2', name: 'Ledger 2', vector: '123456');
const _vaultStax = ShiftVector(
    id: 'vault:c1', name: 'Ledger Stax', vector: '90817263', fromVault: true);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  ShiftVectorStore? store,
  ShiftVectorSource? source,
}) async {
  final container = await pumpPin(tester, tool: PinTool.pinShift, overrides: [
    shiftVectorStoreProvider.overrideWithValue(store),
    shiftVectorSourceProvider.overrideWithValue(source),
  ]);
  await tester.pump();
  await tester.pump();
  return container;
}

Future<Map<String, Object>> _prefs() async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)!};
}

/// Every Text under [id], joined with spaces.
String _texts(WidgetTester tester, String id) => tester
    .widgetList<Text>(
        find.descendant(of: byId(id), matching: find.byType(Text)))
    .map((t) => t.data ?? '')
    .join(' ');

/// The length on the "Length" row ("8 digits").
int _length(WidgetTester tester) =>
    int.parse(RegExp(r'\d+').firstMatch(_texts(tester, 'pin_shift_len'))![0]!);

/// Digits shown under [id].
String _digits(WidgetTester tester, String id) =>
    _texts(tester, id).replaceAll(RegExp(r'[^0-9]'), '');

/// The plate's digits, after "Show" if the result is hidden.
Future<String> _output(WidgetTester tester) async {
  final l = l10n(tester);
  final show = find.descendant(
      of: byId('pin_result_show'), matching: find.text(l.pinShow));
  if (show.evaluate().isNotEmpty) {
    await tester.tap(byId('pin_result_show'));
    await tester.pump();
  }
  return _digits(tester, 'pin_shift_output');
}

bool _obscured(WidgetTester tester, String id) =>
    tester.widget<EditableText>(fieldById(id)).obscureText;

bool _selected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.selected ?? false;

/// Whether the row or button under [id] can be used.
bool _enabled(WidgetTester tester, String id) {
  final p = tester.widget<Pressable>(
      find.descendant(of: byId(id), matching: find.byType(Pressable)).first);
  return p.enabled && p.onTap != null;
}

/// Taps [id] and lets sheets and alerts come and go.
Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.tap(byId(id));
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String id, String text) async {
  await tester.ensureVisible(byId(id));
  await tester.enterText(fieldById(id), text);
  await tester.pump();
}

/// Opens "Saved vectors" (the row under the vector).
Future<void> _openSaved(WidgetTester tester) => _tap(tester, 'pin_shift_saved');

/// Closes the open sheet as a swipe or a scrim tap would.
Future<void> _dismiss(WidgetTester tester) async {
  await tester.tapAt(const Offset(500, 10));
  await tester.pumpAndSettle();
}

/// Chooses [id] in the sheet (which closes it).
Future<void> _pick(WidgetTester tester, String id) async {
  await _openSaved(tester);
  await _tap(tester, id);
}

/// Whether [id] is the chosen row (looked up in the sheet).
Future<bool> _isChosen(WidgetTester tester, String id) async {
  await _openSaved(tester);
  final chosen = _selected(tester, id);
  await _dismiss(tester);
  return chosen;
}

/// Types [vector] by hand, saves it from the sheet under [name].
Future<void> _saveByHand(
    WidgetTester tester, String name, String vector) async {
  await _enter(tester, 'pin_shift_vector', vector);
  await _openSaved(tester);
  await _tap(tester, 'pin_shift_save_typed');
  await _enter(tester, 'pin_shift_name', name);
  await _tap(tester, 'pin_shift_vector_save');
}

/// Every run of 3+ consecutive digits of [vector], plain and spaced.
List<String> _spellings(String vector) => [
      for (var len = 3; len <= vector.length; len++)
        for (var i = 0; i + len <= vector.length; i++) ...[
          vector.substring(i, i + len),
          vector.substring(i, i + len).split('').join(' '),
        ],
    ];

/// Fails if any widget text or semantics spells [vector].
void _expectNowhere(WidgetTester tester, String vector) {
  final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
  expect(nodes, isNotEmpty);
  final spoken = [
    for (final n in nodes)
      for (final s in [
        n.getSemanticsData().label,
        n.getSemanticsData().value,
        n.getSemanticsData().hint,
        n.getSemanticsData().tooltip,
      ])
        if (s.isNotEmpty) s,
  ];
  for (final s in _spellings(vector)) {
    expect(find.textContaining(s, findRichText: true), findsNothing,
        reason: 'text "$s"');
    expect(spoken.where((t) => t.contains(s)), isEmpty,
        reason: 'semantics "$s"');
  }
}

void main() {
  setUp(() {
    setPinPrefs();
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('no store wired: no saved vectors, no Save, the tool works',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await pumpPin(tester, tool: PinTool.pinShift);
    expect(byId('pin_shift_vector'), findsOneWidget);
    expect(byId('pin_shift_saved'), findsNothing);
    expect(byId('pin_shift_pick_manual'), findsNothing);
    expect(byId('pin_shift_save_typed'), findsNothing);
    expect(byId('pin_shift_vault_read'), findsNothing);
    await tester.enterText(fieldById('pin_shift_pin'), '12345678');
    await tester.enterText(fieldById('pin_shift_vector'), '11111111');
    await tester.pump();
    expect(await _output(tester), '23456789');
  });

  testWidgets(
      'save by hand under a name: chosen at once, masked, the result is '
      'named; only the PIN is typed from then on', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store();
    final container = await _pump(tester, store: store);
    final l = l10n(tester);

    // Nothing saved: "None"; the sheet has no chooser yet and "Save the
    // typed vector" waits for a whole vector.
    expect(_texts(tester, 'pin_shift_saved'), contains(l.pinShiftSavedNone));
    await _openSaved(tester);
    expect(byId('pin_shift_pick_manual'), findsNothing);
    expect(_enabled(tester, 'pin_shift_save_typed'), isFalse);
    await _dismiss(tester);
    await _enter(tester, 'pin_shift_vector', '1111');
    await _openSaved(tester);
    expect(_enabled(tester, 'pin_shift_save_typed'), isFalse);
    await _dismiss(tester);
    await _enter(tester, 'pin_shift_vector', '11111111');
    await _openSaved(tester);
    expect(_enabled(tester, 'pin_shift_save_typed'), isTrue);

    // The form (one sheet at a time): a name (focused), the typed vector
    // kept and revealable.
    await _tap(tester, 'pin_shift_save_typed');
    expect(byId('pin_shift_saved_sheet'), findsNothing);
    expect(find.text(l.pinShiftFormNew), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(fieldById('pin_shift_name'))
            .focusNode
            .hasFocus,
        isTrue);
    expect(fieldText(tester, 'pin_shift_form_vector'), '11111111');
    expect(_enabled(tester, 'pin_shift_vector_save'), isFalse,
        reason: 'no name yet');
    await _tap(tester, 'pin_shift_form_vector_eye');
    expect(_obscured(tester, 'pin_shift_form_vector'), isFalse);
    await _enter(tester, 'pin_shift_name', '  Ledger   1 ');
    expect(_enabled(tester, 'pin_shift_vector_save'), isTrue);
    await _tap(tester, 'pin_shift_vector_save');
    expect(find.text(l.pinShiftVectorSavedSnack), findsOneWidget);
    expect(byId('pin_shift_form'), findsNothing);

    final saved = store.saved.single;
    expect(saved.name, 'Ledger 1', reason: 'normalized');
    expect(saved.vector, '11111111');
    expect((await _prefs())[PinPrefs.kShiftSelected], saved.id);
    for (final v in (await _prefs()).values) {
      expect('$v', isNot(contains('11111111')));
      expect('$v', isNot(contains('Ledger')));
    }

    // Chosen: a masked line (name and length, no field, no eye); the
    // result is named; the PIN alone is asked for.
    expect(find.text(l.pinShiftSavedLine('Ledger 1', l.pinShiftDigitsCount(8))),
        findsOneWidget);
    expect(byId('pin_shift_vector_saved'), findsOneWidget);
    expect(byId('pin_shift_vector'), findsNothing);
    expect(byId('pin_shift_vector_eye'), findsNothing);
    expect(find.text(l.pinShiftSectionResultFor('Ledger 1').toUpperCase()),
        findsOneWidget);
    expect(find.text(l.pinShiftEmptyBaseSaved), findsOneWidget);
    expect(find.text(l.pinShiftShowPinOnly), findsOneWidget);
    expect(_texts(tester, 'pin_shift_saved'), contains('1'));
    expect(container.read(pinSessionProvider).hasContent, isFalse,
        reason: 'the typed vector and the name left their fields');

    // The sheet: a row per vector, "Type by hand", Add, Edit and Delete.
    await _openSaved(tester);
    expect(_selected(tester, 'pin_shift_pick_0'), isTrue);
    expect(byId('pin_shift_pick_manual'), findsOneWidget);
    expect(byId('pin_shift_add'), findsOneWidget);
    expect(byId('pin_shift_vector_edit'), findsOneWidget);
    expect(byId('pin_shift_vector_delete'), findsOneWidget);
    expect(byId('pin_shift_save_typed'), findsNothing);
    await _dismiss(tester);

    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(await _output(tester), '23456789');
    await _tap(tester, 'pin_shift_decode');
    await _enter(tester, 'pin_shift_pin', '23456789');
    expect(await _output(tester), '12345678');
  });

  testWidgets(
      'several vectors: one tap switches the result for the same PIN, the '
      'length follows the vector, the choice is remembered', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store([_ledger1, _ledger2]);
    await _pump(tester, store: store);
    final l = l10n(tester);

    // First visit: the first saved vector; it sets the length.
    expect(await _isChosen(tester, 'pin_shift_pick_0'), isTrue);
    expect(_length(tester), 8);
    expect(byId('pin_shift_len_locked'), findsOneWidget);
    expect(_enabled(tester, 'pin_shift_len'), isFalse);
    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(await _output(tester), '23456789');

    await _pick(tester, 'pin_shift_pick_1');
    expect(await _isChosen(tester, 'pin_shift_pick_1'), isTrue);
    expect(_length(tester), 6);
    expect(find.text(l.pinShiftSectionResultFor('Ledger 2').toUpperCase()),
        findsOneWidget);
    await _enter(tester, 'pin_shift_pin', '123456');
    expect(await _output(tester), '246802');
    expect((await _prefs())[PinPrefs.kShiftSelected], 'l2');

    // "Type by hand": the field again; length unlocked.
    await _pick(tester, 'pin_shift_pick_manual');
    expect(byId('pin_shift_vector'), findsOneWidget);
    expect(byId('pin_shift_len_locked'), findsNothing);
    expect(_enabled(tester, 'pin_shift_len'), isTrue);
    expect(find.text(l.pinShiftSectionResult.toUpperCase()), findsOneWidget);
    expect((await _prefs())[PinPrefs.kShiftSelected], PinPrefs.shiftManual);

    // A new ProviderScope (app restart): "Type by hand" is remembered.
    final prefs = await _prefs();
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues(prefs);
    await _pump(tester, store: store);
    expect(await _isChosen(tester, 'pin_shift_pick_manual'), isTrue);
    await _pick(tester, 'pin_shift_pick_1');
    final prefs2 = await _prefs();
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues(prefs2);
    await _pump(tester, store: store);
    expect(await _isChosen(tester, 'pin_shift_pick_1'), isTrue);
  });

  testWidgets(
      'Add with Generate: random digits of the chosen length, shown once with '
      'a warning; names must be unique', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store([_ledger1]);
    await _pump(tester, store: store);
    final l = l10n(tester);

    await _openSaved(tester);
    await _tap(tester, 'pin_shift_add');
    expect(find.text(l.pinShiftFormNew), findsOneWidget);
    // The form picks its own length (the page's is set by "Ledger 1"),
    // from a list pushed inside the sheet.
    expect(_texts(tester, 'pin_shift_form_len'),
        contains(l.pinShiftDigitsCount(8)));
    await _tap(tester, 'pin_shift_form_len');
    expect(byId('pin_shift_name'), findsNothing);
    expect(_selected(tester, 'pin_shift_form_len_8'), isTrue);
    await _tap(tester, 'pin_shift_form_len_6');
    expect(_texts(tester, 'pin_shift_form_len'),
        contains(l.pinShiftDigitsCount(6)));
    await _tap(tester, 'pin_shift_generate');
    final generated = fieldText(tester, 'pin_shift_form_vector');
    expect(generated, matches(RegExp(r'^[0-9]{6}$')));
    expect(_obscured(tester, 'pin_shift_form_vector'), isFalse);
    expect(find.text(l.pinShiftGeneratedShort), findsOneWidget);

    // Duplicate (any case / spacing): error, Save off.
    await _enter(tester, 'pin_shift_name', ' ledger  1');
    expect(find.text(l.pinShiftNameTaken), findsOneWidget);
    expect(_enabled(tester, 'pin_shift_vector_save'), isFalse);
    // Names are capped.
    await _enter(tester, 'pin_shift_name', 'x' * 60);
    expect(
        fieldText(tester, 'pin_shift_name').length, kMaxShiftVectorNameLength);
    await _enter(tester, 'pin_shift_name', 'Ledger 2');
    expect(find.text(l.pinShiftNameTaken), findsNothing);
    await _tap(tester, 'pin_shift_vector_save');

    expect(store.saved.map((v) => v.name), ['Ledger 1', 'Ledger 2']);
    expect(store.saved.last.vector, generated);
    expect(_length(tester), 6);
    expect(await _isChosen(tester, 'pin_shift_pick_1'), isTrue);
    expect(find.text(l.pinShiftGeneratedShort), findsNothing);
    final handle = tester.ensureSemantics();
    _expectNowhere(tester, generated);
    handle.dispose();
  });

  testWidgets(
      'a saved vector is never shown: "Show base PIN" shows only the PIN, '
      'masked breakdown, no digits in any text or semantics', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final handle = tester.ensureSemantics();
    await _pump(tester,
        store: _Store([
          const ShiftVector(id: 'x', name: 'Ledger 1', vector: '90817263')
        ]));
    final l = l10n(tester);
    expect(find.bySemanticsLabel(l.pinShiftVectorNamedSemantics('Ledger 1', 8)),
        findsOneWidget);
    _expectNowhere(tester, '90817263');

    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(await _output(tester), '02152831');
    await _tap(tester, 'pin_shift_reveal');
    expect(_obscured(tester, 'pin_shift_pin'), isFalse);
    await _tap(tester, 'pin_shift_breakdown');
    expect(_digits(tester, 'pin_shift_input_row'), '12345678');
    expect(_digits(tester, 'pin_shift_vector_row'), isEmpty);
    expect(byId('pin_shift_weak_zero'), findsNothing);
    _expectNowhere(tester, '90817263');
    await _tap(tester, 'pin_shift_breakdown_page_done');
    // Its sheet and its Edit form never show it either.
    await _openSaved(tester);
    _expectNowhere(tester, '90817263');
    await _tap(tester, 'pin_shift_vector_edit');
    expect(fieldText(tester, 'pin_shift_form_vector'), isEmpty);
    _expectNowhere(tester, '90817263');
    handle.dispose();
  });

  testWidgets(
      'Edit: rename only keeps the vector; a new vector replaces it; Cancel '
      'and a swipe go back', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store([_ledger1, _ledger2]);
    final container = await _pump(tester, store: store);
    final l = l10n(tester);
    await _enter(tester, 'pin_shift_pin', '12345678');

    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_edit');
    expect(find.text(l.pinShiftFormEdit('Ledger 1')), findsOneWidget);
    expect(fieldText(tester, 'pin_shift_name'), 'Ledger 1');
    expect(fieldText(tester, 'pin_shift_form_vector'), isEmpty,
        reason: 'the saved vector is never put back in a field');
    expect(find.text(l.pinShiftVectorKeepHelp), findsOneWidget);
    expect(_enabled(tester, 'pin_shift_vector_save'), isTrue);

    // Cancel: back to the chosen vector, nothing written.
    await _tap(tester, 'pin_shift_vector_cancel');
    expect(byId('pin_shift_form'), findsNothing);
    expect(byId('pin_shift_vector_saved'), findsOneWidget);
    expect(store.saved, [_ledger1, _ledger2]);
    // Swiped away (a scrim tap): the same, and the name leaves memory.
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_edit');
    await _enter(tester, 'pin_shift_name', 'Draft');
    await _dismiss(tester);
    expect(byId('pin_shift_form'), findsNothing);
    expect(store.saved, [_ledger1, _ledger2]);
    container.read(pinSessionProvider);
    await _enter(tester, 'pin_shift_pin', '');
    expect(container.read(pinSessionProvider).hasContent, isFalse);

    // Rename only.
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_edit');
    await _enter(tester, 'pin_shift_name', 'Ledger Nano');
    await _tap(tester, 'pin_shift_vector_save');
    expect(find.text(l.pinShiftVectorUpdatedSnack), findsOneWidget);
    expect(store.saved.first.name, 'Ledger Nano');
    expect(store.saved.first.vector, '11111111');
    expect(store.saved.first.id, 'l1');
    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(await _output(tester), '23456789');

    // A new vector (another length is allowed).
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_edit');
    await _tap(tester, 'pin_shift_form_len');
    await _tap(tester, 'pin_shift_form_len_4');
    await _enter(tester, 'pin_shift_form_vector', '3719');
    await _tap(tester, 'pin_shift_vector_save');
    expect(store.saved.first.vector, '3719');
    expect(_length(tester), 4);
    await _enter(tester, 'pin_shift_pin', '1234');
    expect(await _output(tester), '4943');
  });

  testWidgets('Delete asks first (named); then the next vector or by hand',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store([_ledger1, _ledger2]);
    await _pump(tester, store: store);
    final l = l10n(tester);

    // One sheet or alert at a time: the sheet closes, the alert asks.
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_delete');
    expect(byId('pin_shift_saved_sheet'), findsNothing);
    expect(find.text(l.pinShiftVectorDeleteNamedTitle('Ledger 1')),
        findsOneWidget);
    await _tap(tester, 'pin_shift_vector_delete_cancel');
    expect(store.saved, hasLength(2));

    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_delete');
    await _tap(tester, 'pin_shift_vector_delete_confirm');
    expect(store.saved, [_ledger2]);
    expect(find.text(l.pinShiftVectorDeletedSnack), findsOneWidget);
    expect(_length(tester), 6);
    expect(await _isChosen(tester, 'pin_shift_pick_0'), isTrue);

    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_delete');
    await _tap(tester, 'pin_shift_vector_delete_confirm');
    expect(store.saved, isEmpty);
    expect(byId('pin_shift_vector'), findsOneWidget);
    expect(byId('pin_shift_len_locked'), findsNothing);
    await _openSaved(tester);
    expect(byId('pin_shift_pick_manual'), findsNothing,
        reason: 'nothing left to choose');
    await _dismiss(tester);
  });

  testWidgets(
      'wipes drop the digits and an open form, not the saved vectors; read '
      'again once on the next PIN', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    resetLifecycleOnTearDown(tester);
    final store = _Store([_ledger1]);
    final container = await _pump(tester, store: store);
    expect(store.loads, 1);
    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(await _output(tester), '23456789');

    container.read(pinSessionProvider).wipe(reason: PinWipeReason.user);
    await tester.pump();
    expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
    expect(byId('pin_shift_vector_saved'), findsOneWidget);
    expect(store.loads, 1);
    await _enter(tester, 'pin_shift_pin', '1234567');
    await _enter(tester, 'pin_shift_pin', '12345678');
    expect(store.loads, 2, reason: 'once per wipe, not per keystroke');
    expect(await _output(tester), '23456789');

    // An open form goes with a wipe (background), its sheet too.
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_add');
    await _enter(tester, 'pin_shift_name', 'Draft');
    await _enter(tester, 'pin_shift_form_vector', '5555');
    expect(container.read(pinSessionProvider).hasContent, isTrue);
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(byId('pin_shift_form'), findsNothing);
    expect(byId('pin_shift_name'), findsNothing);
    expect(byId('pin_shift_vector_saved'), findsOneWidget);
    expect(container.read(pinSessionProvider).hasContent, isFalse);
    expect(store.saved, [_ledger1]);
  });

  testWidgets(
      'an unreadable keychain: Retry; typing by hand still works, no Save',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store([_ledger1])..failLoad = ShiftVectorFailure.unavailable;
    await _pump(tester, store: store);
    final l = l10n(tester);

    // Never "nothing saved": the row says so, the sheet says why.
    expect(_texts(tester, 'pin_shift_saved'),
        contains(l.pinShiftSavedUnavailable));
    await _enter(tester, 'pin_shift_pin', '12345678');
    await _enter(tester, 'pin_shift_vector', '11111111');
    expect(await _output(tester), '23456789');

    await _openSaved(tester);
    expect(find.text(l.pinShiftVectorReadError), findsOneWidget);
    expect(byId('pin_shift_save_typed'), findsNothing);
    expect(byId('pin_shift_add'), findsNothing);
    await _tap(tester, 'pin_shift_vector_retry');
    expect(find.text(l.pinShiftVectorReadError), findsOneWidget);
    store.failLoad = null;
    await _tap(tester, 'pin_shift_vector_retry');
    expect(find.text(l.pinShiftVectorReadError), findsNothing);
    expect(_selected(tester, 'pin_shift_pick_0'), isTrue);
    await _dismiss(tester);
    expect(_texts(tester, 'pin_shift_saved'), contains('1'));
  });

  for (final failure in [
    ShiftVectorFailure.otherAccount,
    ShiftVectorFailure.corrupt
  ]) {
    testWidgets('saved with another key / damaged ($failure): delete them',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final store = _Store([_ledger1])..failLoad = failure;
      await _pump(tester, store: store);
      final l = l10n(tester);

      expect(_texts(tester, 'pin_shift_saved'),
          contains(l.pinShiftSavedUnavailable));
      await _openSaved(tester);
      expect(
          find.text(failure == ShiftVectorFailure.corrupt
              ? l.pinShiftVectorsCorrupt
              : l.pinShiftVectorsOtherAccount),
          findsOneWidget);
      expect(byId('pin_shift_save_typed'), findsNothing);
      await _tap(tester, 'pin_shift_vectors_discard');
      expect(byId('pin_shift_saved_sheet'), findsNothing);
      expect(find.text(l.pinShiftVectorsDiscardTitle), findsOneWidget);
      await _tap(tester, 'pin_shift_vectors_discard_confirm');
      expect(store.discards, 1);
      await _openSaved(tester);
      expect(byId('pin_shift_vectors_foreign'), findsNothing);
      await _dismiss(tester);
      // New ones can be saved again.
      await _saveByHand(tester, 'Ledger 9', '99999999');
      expect(store.saved.single.name, 'Ledger 9');
    });
  }

  testWidgets('a failed save keeps the form and says so', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final store = _Store()..failSave = true;
    await _pump(tester, store: store);
    final l = l10n(tester);
    await _saveByHand(tester, 'Ledger 1', '11111111');
    expect(find.text(l.pinShiftVectorSaveError), findsOneWidget);
    expect(byId('pin_shift_name'), findsOneWidget);
    expect(fieldText(tester, 'pin_shift_name'), 'Ledger 1');
    expect(store.saved, isEmpty);
    // Saved on the next try.
    store.failSave = false;
    await _tap(tester, 'pin_shift_vector_save');
    expect(store.saved.single.name, 'Ledger 1');
  });

  testWidgets('full: no Add, no Save, a note', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final many = [
      for (var i = 0; i < kMaxShiftVectors; i++)
        ShiftVector(id: 'v$i', name: 'V $i', vector: '1234'),
    ];
    await _pump(tester, store: _Store(many));
    final l = l10n(tester);
    await _openSaved(tester);
    expect(byId('pin_shift_add'), findsNothing);
    expect(find.text(l.pinShiftVectorsFull(kMaxShiftVectors)), findsOneWidget);
    await _tap(tester, 'pin_shift_pick_manual');
    await _openSaved(tester);
    expect(byId('pin_shift_save_typed'), findsNothing);
    await _dismiss(tester);
  });

  testWidgets('"How saving works" is a Learn page from the sheet',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pump(tester, store: _Store());
    final l = l10n(tester);
    await _openSaved(tester);
    await _tap(tester, 'pin_shift_vector_save_info');
    expect(byId('pin_shift_saved_sheet'), findsNothing);
    expect(find.text(l.pinShiftVectorSaveHelp), findsOneWidget);
    expect(find.text(l.pinShiftVectorSavedHelp), findsOneWidget);
    await _tap(tester, 'pin_shift_vector_save_help_done');
    expect(find.text(l.pinShiftVectorSaveHelp), findsNothing);
  });

  group('experimental: vectors from the Bitwarden vault (P5)', () {
    testWidgets('off by default: no vault rows, nothing fetched',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final source = _Source([_vaultStax]);
      await _pump(tester, store: _Store([_ledger1]), source: source);
      await tester.pump();
      // The switch lives in Settings → PIN tools now.
      expect(byId('pin_shift_vault_read'), findsNothing);
      await _openSaved(tester);
      expect(byId('pin_shift_pick_vault_0'), findsNothing);
      expect(source.fetches, 0);
    });

    testWidgets(
        'on: vault rows under their source, masked, "Save on this device"; '
        'off again drops them on the next visit', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final handle = tester.ensureSemantics();
      setPinPrefs({PinPrefs.kShiftVaultRead: true});
      final store = _Store([_ledger1]);
      final source = _Source([_vaultStax]);
      final container = await _pump(tester, store: store, source: source);
      final l = l10n(tester);

      expect(source.fetches, 1);
      await _openSaved(tester);
      expect(find.text(l.pinShiftVaultSection.toUpperCase()), findsOneWidget);
      expect(byId('pin_shift_pick_vault_0'), findsOneWidget);
      expect(find.text(l.pinShiftVaultEntryHelp), findsOneWidget);
      await _tap(tester, 'pin_shift_pick_vault_0');
      expect(byId('pin_shift_vector_vault'), findsOneWidget);
      expect(
          find.text(
              l.pinShiftVaultLine('Ledger Stax', l.pinShiftDigitsCount(8))),
          findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp(
              RegExp.escape(l.pinShiftVaultChipSemantics('Ledger Stax')))),
          findsOneWidget);
      await _openSaved(tester);
      expect(byId('pin_shift_vector_edit'), findsNothing);
      await _dismiss(tester);
      await _enter(tester, 'pin_shift_pin', '12345678');
      expect(await _output(tester), '02152831');
      _expectNowhere(tester, '90817263');

      await _openSaved(tester);
      await _tap(tester, 'pin_shift_vector_keep');
      expect(store.saved.map((v) => (v.name, v.vector, v.fromVault)), [
        ('Ledger 1', '11111111', false),
        ('Ledger Stax', '90817263', false),
      ]);
      expect(find.text(l.pinShiftVectorSavedSnack), findsOneWidget);
      expect(await _isChosen(tester, 'pin_shift_pick_1'), isTrue);

      // Switched off in Settings → PIN tools (another tab: the PIN tools
      // are wiped on the way): the vault rows are gone, a vault choice
      // falls back to the first saved vector.
      await _pick(tester, 'pin_shift_pick_vault_0');
      await container.read(pinPrefsProvider).value!.setPinShiftVaultRead(false);
      container.read(pinSessionProvider).wipe(reason: PinWipeReason.left);
      await tester.pumpAndSettle();
      await _openSaved(tester);
      expect(byId('pin_shift_pick_vault_0'), findsNothing);
      expect(_selected(tester, 'pin_shift_pick_0'), isTrue);
      await _dismiss(tester);
      handle.dispose();
    });

    testWidgets('error with Retry; empty vault says so', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      setPinPrefs({PinPrefs.kShiftVaultRead: true});
      final source = _Source([])..fail = true;
      await _pump(tester, store: _Store(), source: source);
      final l = l10n(tester);
      await _openSaved(tester);
      expect(find.text(l.pinShiftVaultError), findsOneWidget);
      source.fail = false;
      await _tap(tester, 'pin_shift_vault_retry');
      expect(find.text(l.pinShiftVaultEmpty), findsOneWidget);
    });

    testWidgets('a remembered vault choice is restored once the vault answers',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      setPinPrefs({
        PinPrefs.kShiftVaultRead: true,
        PinPrefs.kShiftSelected: 'vault:c1',
      });
      await _pump(tester,
          store: _Store([_ledger1]), source: _Source([_vaultStax]));
      await tester.pump();
      expect(byId('pin_shift_vector_vault'), findsOneWidget);
      expect(await _isChosen(tester, 'pin_shift_pick_vault_0'), isTrue);
    });
  });

  group('with the real encrypted store over the device keychain', () {
    final crypto = CryptoService(runKdfInIsolate: false);
    final key = Uint8List.fromList(List.generate(64, (i) => i * 7 % 256));
    final otherKey = Uint8List.fromList(List.generate(64, (i) => i * 11 % 256));

    EncryptedShiftVectorStore storeFor(Uint8List key) =>
        EncryptedShiftVectorStore(
          storage: SecureStorageService(),
          crypto: crypto,
          userKey: () => key,
        );

    Future<Map<String, String>> keychain() => const FlutterSecureStorage(
          aOptions: SecureStorageService.androidOptions,
          iOptions: SecureStorageService.iosOptions,
        ).readAll();

    testWidgets(
        'saved through the UI as one encrypted item; same account reopens it, '
        'another account cannot', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await _pump(tester, store: storeFor(key));
      await _saveByHand(tester, 'Ledger 1', '11111111');

      final items = await keychain();
      expect(items.keys, [SecureStorageService.keyPinShiftVectors]);
      final blob = items.values.single;
      expect(blob, startsWith('2.'));
      expect(blob, isNot(contains('11111111')));
      expect(blob, isNot(contains('Ledger')));

      final prefs = await _prefs();
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues(prefs);
      await _pump(tester, store: storeFor(key));
      expect(await _isChosen(tester, 'pin_shift_pick_0'), isTrue);
      await _enter(tester, 'pin_shift_pin', '12345678');
      expect(await _output(tester), '23456789');

      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues(prefs);
      await _pump(tester, store: storeFor(otherKey));
      await _openSaved(tester);
      expect(byId('pin_shift_vectors_foreign'), findsOneWidget);
      expect(byId('pin_shift_pick_0'), findsNothing);
      await _dismiss(tester);
    });

    testWidgets('the 1.1.0 single vector shows up as "PIN Shift", chosen',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues(
          {SecureStorageService.keyPinShiftVector: '90817263'});
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await _pump(tester, store: storeFor(key));
      final l = l10n(tester);
      expect(await _isChosen(tester, 'pin_shift_pick_0'), isTrue);
      expect(
          find.text(l.pinShiftSavedLine('PIN Shift', l.pinShiftDigitsCount(8))),
          findsOneWidget);
      await _enter(tester, 'pin_shift_pin', '12345678');
      expect(await _output(tester), '02152831');
      expect(
          (await keychain())
              .containsKey(SecureStorageService.keyPinShiftVector),
          isFalse);
    });
  });

  testWidgets('large text (2.0) and Arabic: the sheets do not overflow',
      (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    mockPrivacyChannel(tester);
    setPinPrefs({PinPrefs.kShiftVaultRead: true});
    await pumpPin(tester,
        tool: PinTool.pinShift,
        locale: const Locale('ar'),
        overrides: [
          shiftVectorStoreProvider.overrideWithValue(_Store([_ledger1])),
          shiftVectorSourceProvider.overrideWithValue(_Source([_vaultStax])),
        ]);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _openSaved(tester);
    expect(tester.takeException(), isNull);
    await _tap(tester, 'pin_shift_vector_edit');
    expect(tester.takeException(), isNull);
    await _tap(tester, 'pin_shift_form_len');
    expect(tester.takeException(), isNull);
  });
}
