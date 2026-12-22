import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/pin_tools/ledger_pin24.dart' show kCharsets;
import 'package:vault_approver/pin_tools/pin24_selftest.dart';
import 'package:vault_approver/screens/pin/pin24_engine.dart';
import 'package:vault_approver/screens/pin/pin24_selftest_hook.dart';
import 'package:vault_approver/screens/pin/pin24_word_cells.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/ui/kit/surface.dart' show Pressable;
import 'package:vault_approver/ui/pin/pin_kit.dart' show PinPlace;

import 'pin_harness.dart';

/// Text widgets (not the fields themselves) whose text contains [needle].
Finder visibleTextContaining(String needle) => find.byWidgetPredicate(
      (w) =>
          (w is Text && (w.data ?? '').contains(needle)) ||
          (w is RichText && w.text.toPlainText().contains(needle)),
      description: 'Text containing "$needle"',
    );


/// Picks a PIN length in the Length picker (R13).
Future<void> pickLength(WidgetTester tester, int length) async {
  await tester.tap(byId('pin24_length'));
  await tester.pumpAndSettle();
  await tester.tap(byId('pin24_len_$length'));
  await tester.pumpAndSettle();
}

/// Whether the segment [id] (Output: PIN · Password) is the selected one.
bool segmentOn(WidgetTester tester, String id) => tester
    .widget<Semantics>(find
        .descendant(
            of: byId(id),
            matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.selected != null))
        .first)
    .properties
    .selected!;

/// Whether the switch row [id] is on.
bool switchOn(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.toggled!;

/// The VoiceOver name of the eye toggle [id] ("Show …" while off).
String eyeLabel(WidgetTester tester, String id) => tester
    .widget<Pressable>(
        find.descendant(of: byId(id), matching: find.byType(Pressable)))
    .semanticLabel!;

TextField textField(WidgetTester tester, String id) => tester.widget<TextField>(
    find.descendant(of: byId(id), matching: find.byType(TextField)));

void main() {
  setUp(setPinPrefs);

  group('PIN 24 public vectors', () {
    testWidgets('abandon×11 about + "visa" → 0853, length 12 → 085388806588',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      expect(find.text(l.pin24WordsOk(12)), findsOneWidget);
      expect(byId('pin24_seed_ok'), findsOneWidget);
      expect(await revealedPin(tester), '0853');
      expect(find.text(l.pin24PlatePin(4).toUpperCase()), findsOneWidget);

      await pickLength(tester, 12);
      await settleDerivation(tester);
      expect(displayedPin(tester), '085388806588');
      expect(find.text(l.pin24PlatePin(12).toUpperCase()), findsOneWidget);
    });

    testWidgets('full password shows spaces as ␣ (abandon12 / "Visa")',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'Visa');
      expect(await revealedPin(tester), '0639');
      expect(byId('pin24_full_password'), findsNothing, reason: 'off');
      await tester.tap(byId('pin24_show_full'));
      await tester.pump();
      expect(
          find.text(withVisibleSpaces(' 063_ 937472--6_8-72')), findsOneWidget);
      expect(find.text(l.pin24FullCaptionShort(4)), findsOneWidget);
    });

    testWidgets('BIP39 passphrase "TREZOR" changes the PIN (abandon12/visa)',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);

      await enterPin24(
        tester,
        seed: abandon12,
        nickname: 'visa',
        passphrase: 'TREZOR',
      );
      expect(await revealedPin(tester), '7434');
    });

    testWidgets('Speculos seed + "gmail": PIN 7078 and official 0x07 password',
        (tester) async {
      useTallSurface(tester);
      final channel = mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: speculos24, nickname: 'gmail');
      expect(await revealedPin(tester), '7078');

      await tester.tap(byId('pin24_mode_password'));
      await settleDerivation(tester);
      expect(segmentOn(tester, 'pin24_mode_password'), isTrue);
      // A new kind of value: hidden again.
      expect(find.text(l.pinHiddenChip), findsOneWidget);
      await revealResult(tester);
      // Official LedgerHQ vector: A-Z + a-z + 0-9 (mask 0x07), 4-char groups.
      expect(outputText(tester), 'xNX8IQO4vP0ucO41J6JW');
      expect(find.text(l.pin24PlatePassword(20).toUpperCase()), findsOneWidget);
      for (final (id, on) in [
        ('pin24_cs_upper', true),
        ('pin24_cs_lower', true),
        ('pin24_cs_digits', true),
        ('pin24_cs_separators', false),
        ('pin24_cs_specials', false),
      ]) {
        expect(switchOn(tester, id), on, reason: id);
      }

      // A tap on the value copies the raw 20 characters through the privacy
      // channel; the meta says it clears in 60 s.
      expect(find.text(l.pinCopyClearsNote), findsOneWidget);
      await tester.tap(byId('pin24_output'));
      await tester.pump();
      final copy = channel.named('copySensitive').single;
      expect(
          copy.arguments, {'text': 'xNX8IQO4vP0ucO41J6JW', 'ttlSeconds': 60});
      expect(find.text(l.pinCopiedClears), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      expect(find.text(l.pinCopiedClears), findsNothing);
      expect(find.text(l.pinCopyClearsNote), findsOneWidget);

      // Copy on the plate does the same.
      await tester.tap(byId('pin_result_copy'));
      await tester.pump();
      expect(channel.named('copySensitive'), hasLength(2));
      expect(channel.named('copySensitive').last.arguments,
          {'text': 'xNX8IQO4vP0ucO41J6JW', 'ttlSeconds': 60});
      expect(find.text(l.pinCopiedClears), findsOneWidget);
    });

    testWidgets('zero padding is announced (Speculos / "svc44" / length 12)',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await pickLength(tester, 12);
      await enterPin24(tester, seed: speculos24, nickname: 'svc44');
      expect(await revealedPin(tester), '738156850000');
      expect(find.text(l.pin24PaddingWarning(10, 2)), findsOneWidget);
      expect(byId('pin24_padding_warning'), findsOneWidget);
    });
  });

  group('result plate (R11)', () {
    testWidgets('hidden by default; Show / Hide; a wipe hides it again',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      expect(find.text(l.pinHiddenChip), findsOneWidget);
      expect(displayedPin(tester), isEmpty, reason: 'no digit drawn');
      expect(outputText(tester), '••••');
      final handle = tester.ensureSemantics();
      expect(
          find.bySemanticsLabel(
              '${l.pin24PinSemantics(4)}, ${l.pinHiddenChip}'),
          findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('0 8 5 3')), findsNothing);

      await tester.tap(byId('pin_result_show'));
      await tester.pump();
      expect(displayedPin(tester), '0853');
      expect(find.text(l.pinHiddenChip), findsNothing);
      expect(find.bySemanticsLabel(RegExp('0 8 5 3')), findsOneWidget);
      handle.dispose();
      // The older id of the reveal still works.
      await tester.tap(byId('pin24_reveal_pin'));
      await tester.pump();
      expect(displayedPin(tester), isEmpty);

      await revealResult(tester);
      expect(displayedPin(tester), '0853');
      container.read(pinSessionProvider).wipe(reason: PinWipeReason.user);
      await tester.pump();
      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      expect(displayedPin(tester), isEmpty, reason: 'hidden after a wipe');
    });

    testWidgets('the plate says what is missing, in gate order',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);
      expect(find.text(l.pin24EmptyPhrase), findsOneWidget);
      expect(byId('pin_result_show'), findsNothing);
      expect(byId('pin_result_copy'), findsNothing);
      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await tester.pump();
      expect(find.text(l.pin24EmptyNickname), findsOneWidget);
      await tester.enterText(fieldById('pin24_nickname'), 'visa');
      await tester.pump();
      expect(find.text(l.pin24Deriving), findsOneWidget);
      await settleDerivation(tester);
      expect(find.text(l.pin24Deriving), findsNothing);
      expect(byId('pin_result_show'), findsOneWidget);
    });
  });

  group('gating and validation', () {
    testWidgets('three gates in order: phrase → nickname → charset',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      expect(find.text(l.pin24EmptyPhrase), findsOneWidget);
      // A nickname alone does not pass gate 1.
      await tester.enterText(fieldById('pin24_nickname'), 'visa');
      await tester.pump();
      expect(find.text(l.pin24EmptyPhrase), findsOneWidget);
      await tester.enterText(fieldById('pin24_nickname'), '');
      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await tester.pump();
      expect(find.text(l.pin24EmptyPhrase), findsNothing);
      expect(find.text(l.pin24EmptyNickname), findsOneWidget);

      await tester.enterText(fieldById('pin24_nickname'), 'visa');
      await tester.tap(byId('pin24_mode_password'));
      await tester.pump();
      for (final c in ['upper', 'lower', 'digits']) {
        await tester.tap(byId('pin24_cs_$c'));
        await tester.pump();
      }
      expect(find.text(l.pin24EmptyCharsets), findsOneWidget);
      expect(find.text(l.pin24CharsetNone), findsOneWidget);
      expect(byId('pin24_output'), findsNothing);

      // Switching to Password again restores A-Z, a-z, 0-9.
      await tester.tap(byId('pin24_mode_pin'));
      await tester.pump();
      await tester.tap(byId('pin24_mode_password'));
      await settleDerivation(tester);
      expect(find.text(l.pin24EmptyCharsets), findsNothing);
      await revealResult(tester);
      expect(outputText(tester), hasLength(20));
    });

    testWidgets('status messages: count, wordlist, checksum', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), 'abandon abandon');
      await tester.pump();
      expect(find.text(l.pin24StatusCount(2)), findsOneWidget);
      expect(find.text(ltrIsolate(l.pin24WordsCounter(2, 12))), findsOneWidget);

      await tester.enterText(
          fieldById('pin24_seed'), '${'abandon ' * 11}xyzzy');
      await tester.pump();
      expect(find.text(l.pin24StatusWordlist), findsOneWidget);
      expect(find.text(l.pin24InvalidMasked(ltrIsolate('12'))), findsOneWidget);
      expect(visibleTextContaining('xyzzy'), findsNothing);

      await tester.enterText(fieldById('pin24_seed'), 'abandon ' * 12);
      await tester.pump();
      expect(find.text(l.pin24StatusChecksum), findsOneWidget);
      expect(find.text(l.pin24EmptyPhrase), findsOneWidget);
      expect(byId('pin24_seed_ok'), findsNothing);
    });

    testWidgets('broken UTF-16: passphrase error is mapped, never echoed',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(
        tester,
        seed: abandon12,
        nickname: 'visa',
        passphrase: 'qzx\uDC00qzx',
      );
      expect(find.text(l.pin24ErrorPassphraseUtf8), findsOneWidget);
      expect(visibleTextContaining('surrogates not allowed'), findsNothing);
      expect(visibleTextContaining('codec'), findsNothing);
      expect(visibleTextContaining('qzx'), findsNothing);
      expect(byId('pin24_output'), findsNothing);
    });

    testWidgets('broken UTF-16 in the visible nickname is dropped with a hint',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'vi\uD800sa');
      expect(fieldText(tester, 'pin24_nickname'), 'visa');
      expect(find.text(l.pin24NicknameBrokenRemoved), findsOneWidget);
      expect(await revealedPin(tester), '0853');
    });

    testWidgets('mirror masks every word with a fixed width until the eye',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), 'abandon zoo xyzzy');
      await tester.pump();
      expect(find.text(PinWordCells.mask), findsNWidgets(3));
      expect(find.text('abandon'), findsNothing);
      expect(find.text('zoo'), findsNothing);
      // 3 typed words → 12 target cells; 9 empty ones show a single bullet.
      expect(find.text(PinWordCells.empty), findsNWidgets(9));

      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(l.pinWordCellSemantics(3, l.pinWordStateInvalid)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('xyzzy')), findsNothing);
      handle.dispose();
      expect(eyeLabel(tester, 'pin24_show_words'), l.pin24ShowWordsEye);

      await tester.tap(byId('pin24_show_words'));
      await tester.pump();
      expect(find.text('abandon'), findsOneWidget);
      expect(find.text('zoo'), findsOneWidget);
      expect(find.text(l.pin24InvalidRevealed(ltrIsolate('“xyzzy” (#3)'))),
          findsOneWidget);
      expect(eyeLabel(tester, 'pin24_show_words'), l.pin24HideWordsEye);
      // The eye shows the words in the cells: the field itself stays masked.
      expect(textField(tester, 'pin24_seed').obscureText, isTrue);
    });

    testWidgets('the seed field masks one dot group per word, never the words',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);

      await tester.enterText(fieldById('pin24_seed'), 'abandon, zoo-about');
      await tester.pump();
      expect(
          find.descendant(
              of: byId('pin24_seed'),
              matching: find.text('•••••  •••••  •••••')),
          findsOneWidget);
      expect(visibleTextContaining('zoo'), findsNothing);
      final field = textField(tester, 'pin24_seed');
      expect(field.obscureText, isTrue);
      expect(field.style?.color, Colors.transparent,
          reason: 'the obscured line is drawn only as the mask');
    });
  });

  group('entry helpers', () {
    testWidgets('completions only with the eye on; tap accepts',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);
      const expected = ['abandon', 'ability', 'able', 'about', 'above', 'absent'];

      await tester.enterText(fieldById('pin24_seed'), 'abandon ab');
      await tester.pump();
      expect(find.text(l.pin24PartialMasked(ltrIsolate('2'))), findsOneWidget);
      for (final w in expected) {
        expect(byId('pin24_suggest_2_$w'), findsNothing, reason: w);
      }

      await tester.tap(byId('pin24_show_words'));
      await tester.pump();
      for (final w in expected) {
        expect(byId('pin24_suggest_2_$w'), findsOneWidget, reason: w);
      }
      expect(
          find.byWidgetPredicate((w) =>
              w is Semantics &&
              (w.properties.identifier ?? '').startsWith('pin24_suggest_')),
          findsNWidgets(expected.length));

      await tester.tap(byId('pin24_suggest_2_about'));
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'abandon about ');
    });

    testWidgets('a unique 4-letter prefix is completed on a space, not before',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      expect(find.text(l.pin24AutoCompleteHint), findsOneWidget);
      await tester.enterText(fieldById('pin24_seed'), 'aba');
      await tester.pump();
      await tester.enterText(fieldById('pin24_seed'), 'aban');
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'aban', reason: 'still typing');
      await tester.enterText(fieldById('pin24_seed'), 'aban ');
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'abandon ');
    });

    // UX #1: typing each word in full, key by key, as written on the
    // recovery sheet, must give exactly the typed phrase (the old
    // auto-complete turned "abandon" into "abandon don").
    for (final (name, phrase, pin) in [
      ('abandon×11 about', abandon12, '0853'),
      ('Speculos 24 words', speculos24, null),
    ]) {
      testWidgets('typing $name key by key ends canonical', (tester) async {
        useTallSurface(tester);
        mockPrivacyChannel(tester);
        await pumpPin(tester, tool: PinTool.pin24);
        final l = l10n(tester);
        await tester.enterText(fieldById('pin24_nickname'), 'visa');
        for (final ch in phrase.split('')) {
          // A keyboard appends to whatever the field holds now.
          await tester.enterText(
              fieldById('pin24_seed'), fieldText(tester, 'pin24_seed') + ch);
        }
        await settleDerivation(tester);
        expect(fieldText(tester, 'pin24_seed'), phrase);
        final words = phrase.split(' ').length;
        expect(find.text(l.pin24WordsOk(words)), findsOneWidget);
        final handle = tester.ensureSemantics();
        expect(find.bySemanticsLabel(l.pin24StatusOk(words)), findsOneWidget);
        handle.dispose();
        if (pin != null) expect(await revealedPin(tester), pin);
        // Typed, not pasted.
        expect(byId('pin_clear_clipboard'), findsNothing);
      });
    }

    testWidgets('4 letters and a space per word are enough', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      const short =
          'aban aban aban aban aban aban aban aban aban aban aban abou ';
      for (final ch in short.split('')) {
        await tester.enterText(
            fieldById('pin24_seed'), fieldText(tester, 'pin24_seed') + ch);
      }
      expect(fieldText(tester, 'pin24_seed'), '$abandon12 ');
    });

    testWidgets('prefix words need confirmation (act → action…)',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), 'ac');
      await tester.pump();
      await tester.enterText(fieldById('pin24_seed'), 'act');
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'act');
      expect(find.text(l.pin24AmbiguousWord(1)), findsOneWidget);
      await tester.tap(byId('pin24_confirm_word'));
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), 'act ');
      expect(find.text(l.pin24AmbiguousWord(1)), findsNothing);
    });

    testWidgets('glued words (lost line breaks) can be split', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(
          fieldById('pin24_seed'), '${'abandon ' * 10}abandonabout');
      await tester.pump();
      expect(find.text(l.pin24GluedWords(ltrIsolate('11'))), findsOneWidget);
      await tester.tap(byId('pin24_split_glued'));
      await tester.pump();
      expect(find.text(l.pin24WordsOk(12)), findsOneWidget);
    });

    testWidgets('non-ASCII letters are called out', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), 'abandon abóut');
      await tester.pump();
      expect(find.text(l.pin24NonAscii), findsOneWidget);
    });

    testWidgets('after a paste the clipboard can be cleared (area banner)',
        (tester) async {
      useTallSurface(tester);
      final channel = mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await tester.pump();
      expect(find.text(l.pinPastedStillOnClipboard), findsOneWidget);
      await tester.tap(byId('pin_clear_clipboard'));
      await tester.pump();
      expect(channel.named('clearClipboard'), hasLength(1));
      expect(find.text(l.pinPastedStillOnClipboard), findsNothing);
    });

    testWidgets('nickname warnings: edge space, non-ASCII, > 19 bytes',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_nickname'), ' café');
      await tester.pump();
      expect(find.text(l.pin24NicknameWhitespace), findsOneWidget);
      expect(find.text(l.pin24NicknameNonAscii), findsOneWidget);
      await tester.enterText(fieldById('pin24_nickname'), 'a' * 20);
      await tester.pump();
      expect(find.text(l.pin24NicknameTooLong(20, 19)), findsOneWidget);
    });

    testWidgets('passphrase: edge space warned; its eye reveals it in place',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_passphrase'), ' x');
      await tester.pump();
      expect(byId('pin24_passphrase_whitespace'), findsOneWidget);
      expect(find.text(l.pin24PassphraseWhitespace), findsOneWidget);
      await tester.enterText(fieldById('pin24_passphrase'), 'TREZOR');
      await tester.pump();
      expect(byId('pin24_passphrase_whitespace'), findsNothing);

      expect(textField(tester, 'pin24_passphrase').obscureText, isTrue);
      expect(eyeLabel(tester, 'pin24_passphrase_eye'), l.pin24ShowPassphrase);
      await tester.tap(byId('pin24_passphrase_eye'));
      await tester.pump();
      expect(textField(tester, 'pin24_passphrase').obscureText, isFalse);
      expect(fieldText(tester, 'pin24_passphrase'), 'TREZOR');
      // Revealed, it still offers no copying out: Copy is consumed.
      final field = tester.element(find.descendant(
          of: byId('pin24_passphrase'), matching: find.byType(TextField)));
      expect(Actions.invoke(field, CopySelectionTextIntent.copy), isNull);

      container
          .read(pinSessionProvider)
          .wipe(scope: PinWipeScope.seed, reason: PinWipeReason.user);
      await tester.pump();
      expect(fieldText(tester, 'pin24_passphrase'), isEmpty);
      expect(textField(tester, 'pin24_passphrase').obscureText, isTrue,
          reason: 'every wipe hides it again');
    });
  });

  group('wipes and lifecycle', () {
    testWidgets('paused wipes inputs, outputs and the cached seed',
        (tester) async {
      useTallSurface(tester);
      resetLifecycleOnTearDown(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      final cache = container.read(pinSeedProvider);
      expect(cache.hasSeed, isTrue);
      await tester.tap(byId('pin24_show_words'));
      await tester.pump();
      await revealResult(tester);

      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      expect(cache.hasSeed, isFalse);

      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(fieldText(tester, 'pin24_nickname'), isEmpty);
      expect(byId('pin24_output'), findsNothing);
      expect(find.text(l.pin24EmptyPhrase), findsOneWidget);
      expect(find.text(l.pinWipedBackground), findsOneWidget);
      expect(eyeLabel(tester, 'pin24_show_words'), l.pin24ShowWordsEye,
          reason: 'the words are hidden again');
    });

    testWidgets('inactive only hides; resumed shows the same input',
        (tester) async {
      useTallSurface(tester);
      resetLifecycleOnTearDown(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      setLifecycle(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text(l.pinHiddenNotFront), findsOneWidget);
      // Offstage: nothing of the tool is painted or hit-testable.
      expect(byId('pin24_output'), findsNothing);
      expect(byId('pin24_output').hitTestable(), findsNothing);

      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(l.pinHiddenNotFront), findsNothing);
      expect(fieldText(tester, 'pin24_seed'), abandon12);
      expect(await revealedPin(tester), '0853');
    });

    testWidgets('120 s without interaction wipes everything', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      await tester.pump(const Duration(seconds: 119));
      expect(fieldText(tester, 'pin24_seed'), abandon12);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(container.read(pinSeedProvider).hasSeed, isFalse);
      expect(find.text(l.pinWipedInactivity), findsOneWidget);
    });

    testWidgets('Wipe seed keeps the nickname; Wipe everything asks first',
        (tester) async {
      useTallSurface(tester);
      final channel = mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      await tester.tap(byId('pin24_wipe_seed'));
      await tester.pump();
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(fieldText(tester, 'pin24_nickname'), 'visa');
      // The seed was pasted (one big edit), so the wipe took it off the
      // clipboard too, and says so.
      expect(find.text(l.pinWipedClipboardToo(l.pinWipedSeed)), findsOneWidget);
      expect(channel.named('clearClipboard'), hasLength(1));

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      await tester.tap(byId('pin24_wipe_all'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24WipeAllBody), findsOneWidget);
      expect(find.text(l.pin24WipeEverything), findsNWidgets(2),
          reason: 'the row and the alert action');
      await tester.tap(find.text(l.cancel));
      await tester.pumpAndSettle();
      expect(await revealedPin(tester), '0853');

      await tester.tap(byId('pin24_wipe_all'));
      await tester.pumpAndSettle();
      await tester.tap(byId('pin24_wipe_all_confirm'));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(fieldText(tester, 'pin24_nickname'), isEmpty);
      expect(byId('pin24_output'), findsNothing);
    });

    testWidgets('a seed kept from an earlier visit: banner and Wipe seed',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await settleDerivation(tester);
      final cache = container.read(pinSeedProvider);
      expect(cache.hasSeed, isTrue, reason: 'cached without a nickname');
      expect(byId('pin24_seed_kept'), findsOneWidget);
      expect(find.text(l.pin24SeedKeptShort), findsOneWidget);
      expect(byId('pin24_seed_in_memory'), findsNothing);

      // Away and back: the field is empty, the seed is still in memory.
      await openPinTool(tester, PinTool.pinShift);
      await openPinTool(tester, PinTool.pin24);
      expect(fieldText(tester, 'pin24_seed'), isEmpty);
      expect(byId('pin24_seed_kept'), findsNothing);
      expect(byId('pin24_seed_in_memory'), findsOneWidget);
      expect(find.text(l.pinSeedInMemory(12)), findsOneWidget);
      expect(byId('pin_seed_in_memory'), findsNothing,
          reason: 'the area leaves this banner to PIN 24');
      await tester.tap(byId('pin_wipe_cached_seed'));
      await tester.pump();
      expect(cache.hasSeed, isFalse);
      expect(byId('pin24_seed_in_memory'), findsNothing);
    });
  });

  group('prefs and acknowledgement', () {
    testWidgets('seed field stays locked until "I understand"', (tester) async {
      SharedPreferences.setMockInitialValues({});
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      expect(textField(tester, 'pin24_seed').enabled, isFalse);
      expect(textField(tester, 'pin24_passphrase').enabled, isFalse);
      expect(find.text(l.pin24AckRequired), findsOneWidget);
      expect(byId('pin24_ack_required'), findsOneWidget);
      // First run: "Why" is there before "I understand".
      expect(byId('pin24_why'), findsOneWidget);

      await tester.tap(byId('pin24_ack'));
      await tester.pumpAndSettle();
      expect(byId('pin24_ack'), findsNothing);
      expect(byId('pin24_ack_required'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(PinPrefs.kPin24BannerAck), isTrue);
      expect(textField(tester, 'pin24_seed').enabled, isTrue);
      // The banner itself is shown every time.
      expect(find.text(l.pin24BannerShort), findsOneWidget);
      expect(byId('pin24_why'), findsOneWidget);
    });

    testWidgets('stored length is clamped; nothing secret is stored',
        (tester) async {
      setPinPrefs({PinPrefs.kPin24Length: 99});
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      expect(await revealedPin(tester), '085388806588');

      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect(PinPrefs.allKeys, contains(key));
        final value = '${prefs.get(key)}';
        expect(value, isNot(contains('abandon')));
        expect(value, isNot(contains('visa')));
      }
    });

    testWidgets('secret fields carry the anti-leak flags', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);

      for (final id in ['pin24_seed', 'pin24_passphrase', 'pin24_nickname']) {
        final f = textField(tester, id);
        expect(f.autocorrect, isFalse, reason: id);
        expect(f.enableSuggestions, isFalse, reason: id);
        expect(f.enableIMEPersonalizedLearning, isFalse, reason: id);
        expect(f.smartDashesType, SmartDashesType.disabled, reason: id);
        expect(f.smartQuotesType, SmartQuotesType.disabled, reason: id);
        expect(f.textCapitalization, TextCapitalization.none, reason: id);
        expect(f.autofillHints, isNull, reason: id);
        expect(f.restorationId, isNull, reason: id);
        expect(f.obscureText, id != 'pin24_nickname', reason: id);
      }
      expect(textField(tester, 'pin24_nickname').keyboardType,
          TextInputType.visiblePassword);
    });

    testWidgets('digits and words stay left-to-right in Arabic',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24, locale: const Locale('ar'));

      await enterPin24(tester, seed: abandon12, nickname: 'visa');
      expect(await revealedPin(tester), '0853');
      final digits = find
          .descendant(of: byId('pin24_output'), matching: find.byType(Text))
          .first;
      expect(Directionality.of(tester.element(digits)), TextDirection.ltr);
      expect(
        Directionality.of(tester.element(find.byType(PinWordCells))),
        TextDirection.rtl,
      );
      final cell = find
          .descendant(
              of: find.byType(PinWordCells), matching: find.text(PinWordCells.mask))
          .first;
      expect(Directionality.of(tester.element(cell)), TextDirection.ltr);
      expect(tester.takeException(), isNull);
    });
  });

  group('learn, engine check, YubiKey', () {
    testWidgets('Why, threat model, about and special characters pages',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);

      await tester.tap(byId('pin24_why'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24WhyTitle), findsOneWidget);
      expect(find.text(l.pin24Banner), findsOneWidget);
      await tester.tap(byId('pin24_why_page_done'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24Banner), findsNothing);

      await tester.tap(byId('pin24_threat_model'));
      await tester.pumpAndSettle();
      expect(find.textContaining(pinClipboardPrivacyNote(l)), findsOneWidget);
      expect(find.textContaining(l.pinHiddenLastCharNote), findsOneWidget);
      expect(find.text(l.pin24ThreatStepsBody), findsOneWidget);
      await tester.tap(byId('pin24_threat_page_done'));
      await tester.pumpAndSettle();

      await tester.tap(byId('pin24_about'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24Summary), findsOneWidget);
      expect(find.text(l.pin24NicknameHelp), findsOneWidget);
      await tester.tap(byId('pin24_about_page_done'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24Summary), findsNothing);

      await tester.tap(byId('pin24_mode_password'));
      await tester.pump();
      await tester.tap(byId('pin24_charset_help'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24SpecialsBody), findsOneWidget);
      expect(find.text(kCharsets[6]), findsOneWidget);
      expect(find.text(kCharsets[7]), findsOneWidget);
      await tester.tap(byId('pin24_specials_ok'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24SpecialsBody), findsNothing);
    });

    testWidgets('a full wipe closes an open Learn page', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);
      await tester.tap(byId('pin24_threat_model'));
      await tester.pumpAndSettle();
      expect(find.text(l.pin24ThreatStepsBody), findsOneWidget);
      container.read(pinSessionProvider).wipe(reason: PinWipeReason.inactivity);
      await tester.pumpAndSettle();
      expect(find.text(l.pin24ThreatStepsBody), findsNothing);
    });

    testWidgets('Check engine replays the official vectors', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24);
      final l = l10n(tester);
      await tester.tap(byId('pin24_selftest'));
      await tester.pump();
      await tester.pump();
      expect(find.text(l.pin24SelfTestOk(kPin24OfficialVectors.length,
          kPin24OfficialVectors.length)), findsOneWidget);
    });

    testWidgets('Check engine says FAILED on a broken vector', (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      await pumpPin(tester, tool: PinTool.pin24, overrides: [
        pin24SelfTestVectorsProvider.overrideWithValue(const [
          Pin24SelfTestVector(0x07, 'gmail', 'not-the-real-output!'),
          ...kPin24OfficialVectors,
        ]),
      ]);
      final l = l10n(tester);
      await tester.tap(byId('pin24_selftest'));
      await tester.pump();
      await tester.pump();
      final total = kPin24OfficialVectors.length + 1;
      expect(find.text(l.pin24SelfTestFailed(1, total)), findsOneWidget);
      expect(find.text(l.pin24SelfTestOk(total - 1, total)), findsNothing);
    });

    testWidgets('sent from YubiKey: the seed alone, then Back to YubiKey',
        (tester) async {
      useTallSurface(tester);
      mockPrivacyChannel(tester);
      final container = await pumpPin(tester);
      final l = l10n(tester);
      // What the YubiKey tool does when it needs the seed.
      container.read(pinSessionProvider).returnTo = PinTool.yubikey;
      PinPlace.of(tester.element(byId('pin_tool_pin24')))
          .openTool(PinTool.pin24, confirm: false);
      await tester.pumpAndSettle();
      expect(byId('pin24_from_yk'), findsOneWidget);
      expect(find.text(l.pin24FromYubikeyShort), findsOneWidget);

      await tester.enterText(fieldById('pin24_seed'), abandon12);
      await settleDerivation(tester);
      expect(container.read(pinSeedProvider).hasSeed, isTrue);
      expect(byId('pin24_output'), findsNothing);

      await tester.tap(byId('pin24_back_to_yk'));
      await tester.pumpAndSettle();
      expect(byId('pin24_view'), findsNothing);
      expect(fieldById('yk_serials'), findsOneWidget);
      expect(container.read(pinSessionProvider).returnTo, isNull);
      expect(container.read(pinSeedProvider).hasSeed, isTrue);
    });
  });

  test('error codes map to fixed kinds; compute never throws', () {
    expect(pin24ErrorKind('BIP39_INVALID'), Pin24ErrorKind.bip39Invalid);
    expect(pin24ErrorKind('PASSPHRASE_NOT_UTF8'),
        Pin24ErrorKind.passphraseNotUtf8);
    expect(pin24ErrorKind('NICKNAME_NOT_UTF8'), Pin24ErrorKind.nicknameNotUtf8);
    expect(pin24ErrorKind('NICKNAME_EMPTY'), Pin24ErrorKind.nicknameEmpty);
    expect(pin24ErrorKind('BIP32_INVALID'), Pin24ErrorKind.bip32Invalid);
    for (final other in [
      'SEED_LENGTH',
      'SIZE_NOT_POSITIVE',
      'MODULO_RANGE',
      pin24UnexpectedError,
      'anything'
    ]) {
      expect(pin24ErrorKind(other), Pin24ErrorKind.generic, reason: other);
    }
    final r = pin24Compute(const Pin24Request(
      canonicalPhrase: abandon12,
      nickname: 'vi\uD800sa',
      mode: Pin24Mode.pin,
      length: 4,
      setMask: 0,
    ));
    expect(r.errorCode, 'NICKNAME_NOT_UTF8');
    expect(r.pin, isNull);
    expect(r.freshSeed, isNull);
    expect('$r', isNot(contains('visa')));
  });

  test('pin24Compute zeroes a cached seed and matches the phrase path', () {
    final fresh = pin24Compute(const Pin24Request(
      canonicalPhrase: abandon12,
      nickname: 'visa',
      mode: Pin24Mode.pin,
      length: 4,
      setMask: 0,
    ));
    expect(fresh.pin, '0853');
    final seed = fresh.freshSeed!;
    expect(seed, hasLength(64));
    final copy = Uint8List.fromList(seed);
    final cached = pin24Compute(Pin24Request(
      cachedSeed: copy,
      nickname: 'visa',
      mode: Pin24Mode.pin,
      length: 12,
      setMask: 0,
    ));
    expect(cached.pin, '085388806588');
    expect(cached.freshSeed, isNull);
    expect(copy.every((b) => b == 0), isTrue);
  });
}
