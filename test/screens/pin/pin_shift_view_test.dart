// PIN Shift on "Cover & Signal" (DESIGN.md §9 B12): the plate, the
// fields, Options (direction, Length picker, "Show base PIN and vector")
// and the Learn pages; vectors and texts from test/pin_tools/fixtures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart' show ltrIsolate;

import 'pin_harness.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/pin_tools/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

/// Opens the tab on PIN Shift's page.
Future<void> _pumpShift(WidgetTester tester) async {
  await pumpPin(tester, tool: PinTool.pinShift);
  expect(byId('pin_shift_view'), findsOneWidget);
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

/// Taps [id] and lets sheets and alerts come and go.
Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.tap(byId(id));
  await tester.pumpAndSettle();
}

/// Closes the open sheet as a swipe or a scrim tap would (null).
Future<void> _dismiss(WidgetTester tester) async {
  await tester.tapAt(const Offset(500, 10));
  await tester.pumpAndSettle();
}

/// Picks [length] in the Length picker (R13: value row → checkmark list).
Future<void> _setLength(WidgetTester tester, int length) async {
  if (_length(tester) == length) return;
  await _tap(tester, 'pin_shift_len');
  await _tap(tester, 'pin_shift_len_$length');
}

Future<void> _enter(WidgetTester tester, String pin, String vector) async {
  await tester.enterText(fieldById('pin_shift_pin'), pin);
  await tester.pump();
  await tester.enterText(fieldById('pin_shift_vector'), vector);
  await tester.pump();
}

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

/// Any Text widget (not the fields) whose text contains [needle].
Finder _visibleText(String needle) => find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').contains(needle),
      description: 'Text containing "$needle"',
    );

bool _obscured(WidgetTester tester, String id) =>
    tester.widget<EditableText>(fieldById(id)).obscureText;

bool _selected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.selected ?? false;

bool _switchOn(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.toggled ?? false;

/// The round-trip status: its chip text and what VoiceOver reads.
void _expectRoundTrip(WidgetTester tester, String spoken) {
  final l = l10n(tester);
  expect(
      find.descendant(
          of: byId('pin_shift_roundtrip'),
          matching: find.text(l.pinShiftRoundTripChip)),
      findsOneWidget);
  expect(tester.widget<Semantics>(byId('pin_shift_roundtrip')).properties.label,
      spoken);
}

/// The placeholder ("8 digits") of the field [id].
Finder _hint(String id, String text) =>
    find.descendant(of: byId(id), matching: find.text(text));

/// Top edge of [finder]'s first match.
double _top(WidgetTester tester, Finder finder) =>
    tester.getRect(finder.first).top;

/// What the device keeps: every stored key and value.
Future<Map<String, Object>> _stored() async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)!};
}

/// Tears the tree down and pumps a new one (a new ProviderScope) on the
/// preferences the device kept, as after an app restart.
Future<void> _restart(WidgetTester tester) async {
  final kept = await _stored();
  await tester.pumpWidget(const SizedBox());
  SharedPreferences.setMockInitialValues(kept);
  await _pumpShift(tester);
}

void main() {
  setUp(setPinPrefs);

  testWidgets(
      'encode 12345678 + 11111111 = 23456789 and 1234 + 3719 = 4943, '
      'decode back, round-trip status, no copy', (tester) async {
    useTallSurface(tester);
    final channel = mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    // Direction-dependent block titles (shown upper-cased).
    expect(find.text('1 · ${l.pinShiftFieldBase}'.toUpperCase()),
        findsOneWidget);

    // The default length: 8. The result is hidden until Show (R11).
    await _enter(tester, '12345678', '11111111');
    expect(_digits(tester, 'pin_shift_output'), isEmpty);
    _expectRoundTrip(tester, l.pinShiftRoundTripOk);
    expect(await _output(tester), '23456789');
    expect(find.text(l.pinShiftMetaEncode(l.pinShiftDigitsCount(8))),
        findsOneWidget);

    // The source page's 4-digit worked example.
    await _setLength(tester, 4);
    await _enter(tester, '1234', '3719');
    expect(await _output(tester), '4943');
    _expectRoundTrip(tester, l.pinShiftRoundTripOk);
    // The inputs stay hidden; the breakdown rows are not built.
    expect(_obscured(tester, 'pin_shift_pin'), isTrue);
    expect(_obscured(tester, 'pin_shift_vector'), isTrue);
    expect(byId('pin_shift_input_row'), findsNothing);
    expect(byId('pin_shift_vector_row'), findsNothing);

    await _tap(tester, 'pin_shift_decode');
    expect(find.text('1 · ${l.pinShiftFieldDerived}'.toUpperCase()),
        findsOneWidget);
    expect(find.text(l.pinShiftShowBothDecode), findsOneWidget);
    await tester.enterText(fieldById('pin_shift_pin'), '4943');
    await tester.pump();
    expect(await _output(tester), '1234');
    _expectRoundTrip(tester, l.pinShiftRoundTripOkDecode);
    expect(find.text(l.pinShiftMetaDecode(l.pinShiftDigitsCount(4))),
        findsOneWidget);

    // No copy: no Copy button, and tapping the digits never reaches the
    // clipboard.
    expect(byId('pin_result_copy'), findsNothing);
    await tester.tap(byId('pin_shift_output'), warnIfMissed: false);
    await tester.pump();
    expect(channel.named('copySensitive'), isEmpty);
  });

  testWidgets('every public vector up to 16 digits (pin_shift.json)',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    final vectors = [
      for (final v in _fixture('pin_shift.json')['vectors'] as List)
        if ((v['length'] as int) <= 16) v as Map<String, dynamic>,
    ];
    expect(vectors.length, greaterThan(70));
    var decode = false;
    for (final v in vectors) {
      final wantDecode = v['decode'] as bool;
      if (wantDecode != decode) {
        await _tap(tester, wantDecode ? 'pin_shift_decode' : 'pin_shift_encode');
        decode = wantDecode;
      }
      await _setLength(tester, v['length'] as int);
      await _enter(tester, v['pin'] as String, v['shift'] as String);
      expect(await _output(tester), v['expected'], reason: v['id'] as String);
      _expectRoundTrip(
          tester, decode ? l.pinShiftRoundTripOkDecode : l.pinShiftRoundTripOk);
    }
  });

  testWidgets('10^N keyspace note matches pin_shift_ui.json for 1–16',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);

    final texts =
        _fixture('pin_shift_ui.json')['keyspace_text'] as Map<String, dynamic>;
    for (var n = 1; n <= 16; n++) {
      await _setLength(tester, n);
      await _tap(tester, 'pin_shift_threat');
      expect(
          find.descendant(
              of: byId('pin_shift_keyspace'),
              matching: _visibleText(texts['$n'] as String)),
          findsOneWidget,
          reason: 'length $n');
      await _tap(tester, 'pin_shift_threat_page_done');
    }
    // The picker offers exactly 1…16.
    await _tap(tester, 'pin_shift_len');
    expect(byId('pin_shift_len_16'), findsOneWidget);
    expect(byId('pin_shift_len_1'), findsOneWidget);
    expect(byId('pin_shift_len_17'), findsNothing);
    expect(byId('pin_shift_len_0'), findsNothing);
    expect(_selected(tester, 'pin_shift_len_16'), isTrue);
    await _tap(tester, 'pin_shift_len_4');
    expect(_length(tester), 4);
  });

  testWidgets(
      'Show base PIN and vector: the breakdown rows and the per-digit table',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    for (final table
        in _fixture('pin_shift_ui.json')['per_digit_tables'] as List) {
      final decode = table['decode'] as bool;
      await _tap(tester, decode ? 'pin_shift_decode' : 'pin_shift_encode');
      await _setLength(tester, (table['pin'] as String).length);
      await _enter(tester, table['pin'] as String, table['shift'] as String);
      if (!_switchOn(tester, 'pin_shift_reveal')) {
        await _tap(tester, 'pin_shift_reveal');
      }
      // The switch shows both fields.
      expect(_obscured(tester, 'pin_shift_pin'), isFalse);
      expect(_obscured(tester, 'pin_shift_vector'), isFalse);
      await _tap(tester, 'pin_shift_breakdown');
      expect(_digits(tester, 'pin_shift_input_row'), table['pin']);
      expect(_digits(tester, 'pin_shift_vector_row'), table['shift']);
      expect(
          find.text(l.pinShiftRowVector(decode ? '−' : '+')), findsOneWidget);
      for (final row in table['rows'] as List) {
        expect(find.text(row['formula'] as String), findsWidgets,
            reason: '${table['pin']} ${row['formula']}');
      }
      await _tap(tester, 'pin_shift_breakdown_page_done');
    }

    // Off: the breakdown masks the digits (the switch is on the page too).
    await _tap(tester, 'pin_shift_encode');
    await _tap(tester, 'pin_shift_reveal');
    await _tap(tester, 'pin_shift_breakdown');
    expect(byId('pin_shift_input_row'), findsNothing);
    final cells = tester
        .widgetList<Text>(find.descendant(
            of: byId('pin_shift_breakdown_table'),
            matching: find.byType(Text)))
        .map((t) => t.data!)
        .toList();
    final n = _length(tester);
    expect(cells.length, 5 * (n + 1));
    for (var r = 1; r <= n; r++) {
      // Position, then nothing but masks (the result is hidden too).
      expect(cells.sublist(5 * r, 5 * r + 5),
          ['$r', '•', '•', '(• + •) mod 10', '•']);
    }
    await _tap(tester, 'pin_shift_breakdown_reveal');
    expect(byId('pin_shift_input_row'), findsOneWidget);
    await _tap(tester, 'pin_shift_breakdown_page_done');
    expect(_switchOn(tester, 'pin_shift_reveal'), isTrue);
  });

  testWidgets('errors report positions only; no silent truncation',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    // The default length (8).
    await _enter(tester, '12Ж45678', '37193719');
    expect(find.text(l.pinShiftPinNonDigit(ltrIsolate('3'))), findsOneWidget);
    expect(find.text(l.pinShiftFixFields), findsOneWidget);
    expect(byId('pin_shift_fix_errors'), findsOneWidget);
    expect(_visibleText('Ж'), findsNothing);
    expect(byId('pin_shift_output'), findsNothing);

    await _enter(tester, '12345678', '37Жz3719');
    expect(find.text(l.pinShiftVectorNonDigit(ltrIsolate('3, 4'))),
        findsOneWidget);
    expect(_visibleText('Ж'), findsNothing);

    // Too long: an error at once, never cut.
    await _enter(tester, '123456789', '37193719');
    expect(find.text(l.pinShiftPinLengthWarning(9, 8)), findsOneWidget);
    expect(fieldText(tester, 'pin_shift_pin'), '123456789');
    expect(find.text(l.pinShiftFixFields), findsOneWidget);

    // Too short (the old default, 4): not while it is being typed (B53),
    // then an error; never padded.
    await _enter(tester, '12345678', '3719');
    expect(find.text(l.pinShiftVectorLengthWarning(4, 8)), findsNothing);
    expect(byId('pin_shift_output'), findsOneWidget, reason: 'updates as typed');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.text(l.pinShiftVectorLengthWarning(4, 8)), findsOneWidget);
    expect(fieldText(tester, 'pin_shift_vector'), '3719');
    expect(find.text(l.pinShiftFixFields), findsOneWidget);

    // Arabic-Indic and fullwidth digits are normalized: 12345678 + 37193719.
    await _enter(tester, '١٢٣٤٥٦٧٨', '３７１９３７１９');
    expect(await _output(tester), '49438387');
    _expectRoundTrip(tester, l.pinShiftRoundTripOk);
  });

  testWidgets('weak vectors: all zeros, equal to the base, all fives',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    // The notices describe the hidden inputs: only while both are shown.
    await _enter(tester, '12345678', '00000000');
    expect(byId('pin_shift_weak_zero'), findsNothing);
    await _tap(tester, 'pin_shift_reveal');
    expect(byId('pin_shift_weak_zero'), findsOneWidget);
    expect(byId('pin_shift_weak_equal'), findsNothing);
    // Under the vector, above "Saved vectors" / the options.
    expect(_top(tester, byId('pin_shift_weak_zero')),
        greaterThan(_top(tester, byId('pin_shift_vector'))));
    expect(_top(tester, byId('pin_shift_weak_zero')),
        lessThan(_top(tester, byId('pin_shift_encode'))));

    await _enter(tester, '12345678', '12345678');
    expect(byId('pin_shift_weak_equal'), findsOneWidget);
    expect(byId('pin_shift_weak_zero'), findsNothing);

    await _enter(tester, '12345678', '55555555');
    expect(byId('pin_shift_weak_fives'), findsOneWidget);

    // One eye off: not both shown any more.
    await _tap(tester, 'pin_shift_vector_eye');
    expect(byId('pin_shift_weak_fives'), findsNothing);
    await _tap(tester, 'pin_shift_vector_eye');

    // Decode: the base is the output. 24680246 − 12345678 = 12345678.
    await _tap(tester, 'pin_shift_decode');
    await _enter(tester, '24680246', '12345678');
    expect(await _output(tester), '12345678');
    expect(byId('pin_shift_weak_equal'), findsOneWidget);

    await _enter(tester, '12345678', '37193719');
    expect(byId('pin_shift_weak_zero'), findsNothing);
    expect(byId('pin_shift_weak_equal'), findsNothing);
    expect(byId('pin_shift_weak_fives'), findsNothing);
  });

  testWidgets('eyes, the switch, Show and inputs reset on wipe and background',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    resetLifecycleOnTearDown(tester);
    final container = await pumpPin(tester, tool: PinTool.pinShift);

    await _enter(tester, '12345678', '37193719');
    expect(_obscured(tester, 'pin_shift_pin'), isTrue);
    expect(_obscured(tester, 'pin_shift_vector'), isTrue);
    expect(_switchOn(tester, 'pin_shift_reveal'), isFalse);
    // One at a time (R11): the PIN's eye shows only the PIN.
    await _tap(tester, 'pin_shift_pin_eye');
    expect(_obscured(tester, 'pin_shift_pin'), isFalse);
    expect(_obscured(tester, 'pin_shift_vector'), isTrue);
    expect(_switchOn(tester, 'pin_shift_reveal'), isFalse);
    // Both shown is the switch.
    await _tap(tester, 'pin_shift_vector_eye');
    expect(_switchOn(tester, 'pin_shift_reveal'), isTrue);
    expect(await _output(tester), '49438387');
    await _tap(tester, 'pin_shift_breakdown');
    expect(byId('pin_shift_input_row'), findsOneWidget);
    await _tap(tester, 'pin_shift_breakdown_page_done');
    expect(container.read(pinSessionProvider).hasContent, isTrue);

    // A seed-only wipe (PIN 24) leaves PIN Shift alone.
    container
        .read(pinSessionProvider)
        .wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
    await tester.pump();
    expect(fieldText(tester, 'pin_shift_pin'), '12345678');

    // A sheet open over the values goes with a full wipe.
    await _tap(tester, 'pin_shift_breakdown');
    container.read(pinSessionProvider).wipe(reason: PinWipeReason.user);
    await tester.pumpAndSettle();
    expect(byId('pin_shift_breakdown_page'), findsNothing);
    expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
    expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
    expect(_obscured(tester, 'pin_shift_pin'), isTrue);
    expect(_obscured(tester, 'pin_shift_vector'), isTrue);
    expect(_switchOn(tester, 'pin_shift_reveal'), isFalse);
    expect(container.read(pinSessionProvider).hasContent, isFalse);
    // Show is off again: typed values come back hidden.
    await _enter(tester, '12345678', '37193719');
    expect(_digits(tester, 'pin_shift_output'), isEmpty);
    expect(find.text(l10n(tester).pinShow), findsOneWidget);

    // Background wipes too.
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump();
    setLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(fieldText(tester, 'pin_shift_pin'), isEmpty);

    // The header's Wipe (the tool's old Clear).
    await _enter(tester, '12345678', '37193719');
    await _tap(tester, 'pin_wipe');
    expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
    expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
  });

  testWidgets('paper walkthrough and threat model are always available',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    await _tap(tester, 'pin_shift_paper');
    final paper = _fixture('pin_shift_ui.json')['paper_walkthrough_md']
        as Map<String, dynamic>;
    // The worked-example rows of the source page, without its comments.
    for (final line in [
      '  base:   1 2 3 4',
      '+ vec:    3 7 1 9',
      '  raw:    4 9 4 13',
      '  mod10:  4 9 4 3',
      '  raw:    1 2 3 -6',
      '  mod10:  1 2 3 4',
    ]) {
      expect(paper['4_encode'] as String, contains(line));
      expect(_visibleText(line), findsWidgets, reason: line);
    }
    // The template follows the length and the direction: 8 by default.
    expect(_visibleText('+ vec:   _ _ _ _ _ _ _ _\n'), findsOneWidget);
    expect(find.text(l.pinShiftPaperRules(l.pinShiftDirectionEncode)),
        findsOneWidget);
    expect(find.text(l.pinShiftEncodeHelp), findsOneWidget);
    await _tap(tester, 'pin_shift_paper_page_done');

    await _setLength(tester, 4);
    await _tap(tester, 'pin_shift_paper');
    expect(_visibleText('+ vec:   _ _ _ _\n'), findsOneWidget);
    await _tap(tester, 'pin_shift_paper_page_done');

    await _setLength(tester, 8);
    await _tap(tester, 'pin_shift_decode');
    await _tap(tester, 'pin_shift_paper');
    expect(_visibleText('− vec:   _ _ _ _ _ _ _ _'), findsOneWidget);
    expect(find.text(l.pinShiftPaperRules(l.pinShiftDirectionDecode)),
        findsOneWidget);
    expect(find.text(l.pinShiftDecodeHelp), findsOneWidget);
    expect(find.text(l.pinShiftNoCopyNote), findsOneWidget);
    await _tap(tester, 'pin_shift_paper_page_done');

    await _tap(tester, 'pin_shift_threat');
    // The body plus the note on the briefly shown last character.
    expect(
        find.text('${l.pinShiftThreatBody(8)}\n• ${l.pinHiddenLastCharNote}'),
        findsOneWidget);
    expect(find.text(l.pinShiftDontUseBody), findsOneWidget);
    expect(
        find.descendant(
            of: byId('pin_shift_not_cipher'),
            matching: find.text(l.pinShiftNotCipher)),
        findsOneWidget);
    expect(byId('pin_shift_keyspace'), findsOneWidget);
    await _tap(tester, 'pin_shift_threat_page_done');
    expect(byId('pin_shift_threat_page'), findsNothing);
  });

  testWidgets('first run: 8 digits for the PIN and the vector', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    expect(kPinShiftDefaultLength, 8);
    expect(_length(tester), 8);
    await _tap(tester, 'pin_shift_len');
    expect(_selected(tester, 'pin_shift_len_8'), isTrue);
    expect(_selected(tester, 'pin_shift_len_4'), isFalse);
    expect(find.text(l.pinShiftLengthMustMatch), findsOneWidget);
    await _dismiss(tester);
    expect(_hint('pin_shift_pin', l.pinShiftDigitsCount(8)), findsOneWidget);
    expect(_hint('pin_shift_vector', l.pinShiftDigitsCount(8)), findsOneWidget);
    // The empty plate: what to enter, hidden by default.
    expect(find.text(l.pinShiftEmptyBase), findsOneWidget);
    expect(find.text(l.pinHiddenChip), findsOneWidget);
    expect(find.text(l.pinUpdatesAsYouType), findsOneWidget);
    expect(byId('pin_result_show'), findsNothing);
    await _tap(tester, 'pin_shift_threat');
    expect(_visibleText('10^8 = 100,000,000'), findsOneWidget);
    await _tap(tester, 'pin_shift_threat_page_done');
    // Nothing is written until the user picks a length.
    expect(await _stored(), isNot(contains(PinPrefs.kShiftLength)));
  });

  testWidgets(
      'the chosen length stays on the device: other tool and back, a new '
      'ProviderScope; the values do not', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    await _setLength(tester, 6);
    expect(_length(tester), 6);
    expect(_hint('pin_shift_pin', l.pinShiftDigitsCount(6)), findsOneWidget);
    await _enter(tester, '123456', '111111');
    await _tap(tester, 'pin_shift_reveal');
    expect(await _output(tester), '234567');
    expect((await _stored())[PinPrefs.kShiftLength], 6);

    // Another tool and back (title menu; the switch alert wipes): the tool
    // is rebuilt on the stored length, the values and reveals are gone.
    await openPinTool(tester, PinTool.yubikey);
    expect(byId('pin_shift_view'), findsNothing);
    await openPinTool(tester, PinTool.pinShift);
    expect(_length(tester), 6);
    expect(fieldText(tester, 'pin_shift_pin'), isEmpty);
    expect(fieldText(tester, 'pin_shift_vector'), isEmpty);
    expect(_switchOn(tester, 'pin_shift_reveal'), isFalse);
    expect(find.text(l.pinShiftEmptyBase), findsOneWidget);

    // The picker's choice is remembered too.
    await _setLength(tester, 7);
    expect((await _stored())[PinPrefs.kShiftLength], 7);
    await _setLength(tester, 6);

    // A new ProviderScope on what the device kept (an app restart).
    await _restart(tester);
    expect(_length(tester), 6);
    expect(_hint('pin_shift_pin', l.pinShiftDigitsCount(6)), findsOneWidget);
    expect(_hint('pin_shift_vector', l.pinShiftDigitsCount(6)), findsOneWidget);

    // Only the length is kept: no PIN, vector or reveal state.
    final stored = await _stored();
    for (final entry in stored.entries) {
      expect(PinPrefs.allKeys, contains(entry.key));
      expect('${entry.value}', isNot(contains('123456')));
      expect('${entry.value}', isNot(contains('111111')));
      expect('${entry.value}', isNot(contains('234567')));
    }
    expect(stored.keys.where((k) => k.startsWith('pin.shift.')),
        [PinPrefs.kShiftLength]);
  });

  for (final (Object stored, int expected) in [
    (99, 16),
    (17, 16),
    (0, 1),
    (-3, 1),
    ('6', 8),
    (true, 8),
  ]) {
    testWidgets(
        'a stored length of $stored (${stored.runtimeType}) opens on '
        '$expected', (tester) async {
      setPinPrefs({PinPrefs.kShiftLength: stored});
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await _pumpShift(tester);
      final l = l10n(tester);
      expect(_length(tester), expected);
      expect(_hint('pin_shift_pin', l.pinShiftDigitsCount(expected)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('PinPrefs: PIN Shift length clamped into 1…16, 8 when missing',
      () async {
    for (final (Object? stored, int expected) in [
      (null, 8),
      (1, 1),
      (6, 6),
      (16, 16),
      (99, 16),
      (0, 1),
      (-1, 1),
      ('12', 8),
      (1.5, 8),
    ]) {
      SharedPreferences.setMockInitialValues(
          {if (stored != null) PinPrefs.kShiftLength: stored});
      final prefs = PinPrefs(await SharedPreferences.getInstance());
      expect(prefs.pinShiftLength, expected, reason: '$stored');
    }
    SharedPreferences.setMockInitialValues({});
    final raw = await SharedPreferences.getInstance();
    final prefs = PinPrefs(raw);
    await prefs.setPinShiftLength(40);
    expect(raw.getInt(PinPrefs.kShiftLength), 16);
    await prefs.setPinShiftLength(0);
    expect(raw.getInt(PinPrefs.kShiftLength), 1);
  });

  testWidgets(
      'top to bottom (B12): plate, 1 · Base PIN, 2 · Shift vector, '
      '3 · Options, Learn', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _pumpShift(tester);
    final l = l10n(tester);

    // The block headers are numbered in screen order (shown upper-cased).
    final titles = [
      '1 · ${l.pinShiftFieldBase}',
      '2 · ${l.pinShiftSectionVector}',
      '3 · ${l.pinSectionOptions}',
      l.pinSectionLearn,
    ].map((t) => t.toUpperCase()).toList();
    expect(titles, ['1 · BASE PIN', '2 · SHIFT VECTOR', '3 · OPTIONS', 'LEARN']);
    final titleTops = [for (final t in titles) _top(tester, find.text(t))];
    expect(titleTops, orderedEquals([...titleTops]..sort()));

    // Empty state: the plate first, then the fields, Options and Learn.
    final empty = [
      byId('pin_shift_output'),
      byId('pin_shift_pin'),
      byId('pin_shift_vector'),
      byId('pin_shift_encode'),
      byId('pin_shift_len'),
      byId('pin_shift_reveal'),
      byId('pin_shift_breakdown'),
      byId('pin_shift_paper'),
      byId('pin_shift_threat'),
    ];
    final emptyTops = [for (final f in empty) _top(tester, f)];
    expect(emptyTops, orderedEquals([...emptyTops]..sort()),
        reason: '$emptyTops');
    // Nothing but the area's notices above the plate.
    expect(_top(tester, byId('pin_shift_output')),
        lessThan(_top(tester, find.text(titles.first))));

    // A result: its round trip on the plate, above the fields.
    await _enter(tester, '12345678', '00000000');
    expect(_top(tester, byId('pin_shift_roundtrip')),
        lessThan(_top(tester, byId('pin_shift_pin'))));

    // Errors are on the fields and the plate says so above them.
    await _enter(tester, '1234567x', '00000000');
    expect(_top(tester, byId('pin_shift_fix_errors')),
        lessThan(_top(tester, byId('pin_shift_pin'))));

    // Direction-dependent labels follow the segments below them.
    await _tap(tester, 'pin_shift_decode');
    expect(find.text('1 · ${l.pinShiftFieldDerived}'.toUpperCase()),
        findsOneWidget);
    expect(find.text(l.pinShiftShowBothDecode), findsOneWidget);
    await tester.enterText(fieldById('pin_shift_pin'), '');
    await tester.enterText(fieldById('pin_shift_vector'), '');
    await tester.pump();
    expect(find.text(l.pinShiftEmptyDerived), findsOneWidget);
  });

  testWidgets('large text (2.0) and Arabic: no overflow, digits stay LTR',
      (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    mockPrivacyChannel(tester);
    await pumpPin(tester,
        tool: PinTool.pinShift, locale: const Locale('ar'));
    await _enter(tester, '12345678', '37193719');
    await tester.ensureVisible(byId('pin_result_show'));
    await tester.tap(byId('pin_result_show'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final cells = find.descendant(
        of: byId('pin_shift_output'), matching: find.byType(Directionality));
    expect(tester.widget<Directionality>(cells.first).textDirection,
        TextDirection.ltr);
    expect(_digits(tester, 'pin_shift_output'), '49438387');
    for (final id in [
      'pin_shift_reveal',
      'pin_shift_breakdown',
      'pin_shift_threat'
    ]) {
      await tester.ensureVisible(byId(id));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: id);
    }
    await tester.ensureVisible(byId('pin_shift_paper'));
    await tester.tap(byId('pin_shift_paper'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
