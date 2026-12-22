import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/pin_tools/mask_pin.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/ui/kit/rows.dart' show SwitchRow;

import 'pin_harness.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/pin_tools/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

/// The PIN area with "Show legacy tools" on (Settings → PIN tools), on the
/// Legacy mask page.
Future<ProviderContainer> _openLegacy(WidgetTester tester,
    {Locale locale = const Locale('en')}) async {
  setPinPrefs({PinPrefs.kShowLegacy: true});
  return pumpPin(tester, tool: PinTool.legacyMask, locale: locale);
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
}

Future<void> _enter(WidgetTester tester, String mask, String input) async {
  await tester.enterText(fieldById('legacy_mask_mask'), mask);
  await tester.pump();
  await tester.enterText(fieldById('legacy_mask_input'), input);
  await tester.pump();
}

/// The plate's Show (hidden by default, R11).
Future<void> _show(WidgetTester tester) async {
  await _tap(tester, 'pin_result_show');
  await tester.pump();
}

/// The 8 output characters on the plate (two groups of four).
String _output(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(
        of: byId('legacy_mask_output'), matching: find.byType(Text)))
    .map((t) => t.data ?? '')
    .join();

bool _walkOn(WidgetTester tester) => tester
    .widget<SwitchRow>(find.byWidgetPredicate(
        (w) => w is SwitchRow && w.identifier == 'legacy_mask_reveal'))
    .value;

Finder _visibleText(String needle) => find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').contains(needle),
      description: 'Text containing "$needle"',
    );

void main() {
  setUp(setPinPrefs);

  testWidgets('hidden unless "Show legacy tools" is on; marked legacy',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await pumpPin(tester);
    final l = l10n(tester);

    expect(byId('pin_tool_legacy'), findsNothing);
    expect(byId('legacy_mask_view'), findsNothing);

    // Settings → PIN tools → "Show legacy tools".
    container.read(pinShowLegacyProvider.notifier).state = true;
    await tester.pump();
    expect(byId('pin_tool_legacy'), findsOneWidget);
    await openPinTool(tester, PinTool.legacyMask);
    expect(byId('legacy_mask_view'), findsOneWidget);
    expect(find.text(l.pinToolLegacy), findsOneWidget);
    expect(byId('legacy_mask_banner'), findsOneWidget);
    expect(find.text(l.pinLegacyBannerShort), findsOneWidget);

    // The long legacy note and the script that was not ported: on "How it
    // works"; strength and limits on their own page.
    await _tap(tester, 'legacy_mask_how');
    await tester.pumpAndSettle();
    for (final text in [
      l.pinLegacyBanner,
      l.pinLegacyHow,
      l.pinLegacyMaskHelp,
      l.pinLegacyInputHelp,
      l.pinLegacyOutputCaption,
      l.pinLegacyRevealHelp,
      l.pinLegacyNotPorted,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(byId('legacy_mask_how_page_done'));
    await tester.pumpAndSettle();
    await _tap(tester, 'legacy_mask_about');
    await tester.pumpAndSettle();
    expect(find.text(l.pinLegacyAboutBody), findsOneWidget);
    await tester.tap(byId('legacy_mask_about_page_done'));
    await tester.pumpAndSettle();

    // Turned off again: the tool is gone (the list shows).
    container.read(pinShowLegacyProvider.notifier).state = false;
    await tester.pump();
    expect(byId('legacy_mask_view'), findsNothing);
    expect(byId('pin_tool_legacy'), findsNothing);
  });

  testWidgets('every public vector (pass_pin.json)', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _openLegacy(tester);
    final l = l10n(tester);

    final vectors = _fixture('pass_pin.json')['vectors'] as List;
    expect(vectors, hasLength(51));
    var shown = false;
    for (final v in vectors) {
      final mask = v['mask'] as String;
      await _enter(tester, mask, v['input'] as String);
      if (!shown) {
        // Hidden until Show; it stays shown while the inputs change.
        expect(_output(tester), '••••••••');
        expect(find.text(l.pinHiddenChip), findsOneWidget);
        await _show(tester);
        shown = true;
      }
      expect(_output(tester), v['expected'], reason: v['id'] as String);
      expect(find.text(l.pinLegacyOutputLength(8)), findsOneWidget);
      final revisits = (v['revisit_steps_0based'] as List).length;
      expect(
        find.text(l.pinLegacyRevisitWarning(revisits)),
        revisits == 0 ? findsNothing : findsOneWidget,
        reason: v['id'] as String,
      );
    }
  });

  testWidgets(
      'the walk is shown on request; revisits are warned (also runs summing '
      'to 60)', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _openLegacy(tester);
    final l = l10n(tester);

    await _enter(tester, '24681357', 'ABCDEFGHIJKLMNOPQRST');
    await _show(tester);
    expect(_output(tester), 'BFLTADIP');
    // Letters in, letters out: said under the string.
    expect(byId('legacy_mask_not_numeric'), findsOneWidget);
    expect(byId('legacy_mask_positions'), findsNothing);
    expect(byId('legacy_mask_revisit_warning'), findsNothing);
    expect(_walkOn(tester), isFalse);
    await _tap(tester, 'legacy_mask_reveal');
    await tester.pump();
    expect(_walkOn(tester), isTrue);
    expect(
        find.text(l.pinLegacyVisited(ltrIsolate('2, 6, 12, 20, 1, 4, 9, 16'))),
        findsOneWidget);
    expect(byId('legacy_mask_walk'), findsOneWidget);

    await _enter(tester, '55555555', 'ABCDEFGHIJKLMNOPQRST');
    expect(_output(tester), 'EJOT0000');
    expect(find.text(l.pinLegacyRevisitWarning(4)), findsOneWidget);
    expect(find.text(l.pinLegacyRevisitSteps(ltrIsolate('5, 6, 7, 8'))),
        findsOneWidget);

    // Steps 2..8 of 19999996 sum to 60 at the last step (critic #3).
    await _enter(tester, '19999996', 'ABCDEFGHIJKLMNOPQRST');
    expect(_output(tester), 'AJSHQFO0');
    expect(find.text(l.pinLegacyRevisitWarning(1)), findsOneWidget);
    expect(find.text(l.pinLegacyRevisitSteps(ltrIsolate('8'))), findsOneWidget);

    // Without the walk only the count is shown.
    await _tap(tester, 'legacy_mask_reveal');
    await tester.pump();
    expect(find.text(l.pinLegacyRevisitWarning(1)), findsOneWidget);
    expect(byId('legacy_mask_revisit_steps'), findsNothing);
    expect(byId('legacy_mask_positions'), findsNothing);
    expect(byId('legacy_mask_walk'), findsNothing);

    // Digits in, digits out: no note.
    await _enter(tester, '24681357', '12345678901234567890');
    expect(byId('legacy_mask_not_numeric'), findsNothing);
  });

  testWidgets('MaskPinException codes → localized text, no input echoed',
      (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _openLegacy(tester);
    final l = l10n(tester);
    const twenty = 'ABCDEFGHIJKLMNOPQRST';

    expect(find.text(l.pinLegacyPlateEmpty), findsOneWidget);
    expect(find.text(l.pinLegacyMaskFooter), findsOneWidget);
    expect(find.text(l.pinLegacyInputFooter), findsOneWidget);

    await _enter(tester, '1234567', twenty);
    expect(find.text(l.pinLegacyErrMaskFormat), findsNothing);
    expect(byId('legacy_mask_incomplete'), findsOneWidget);
    expect(find.text(l.pinLegacyPlateEmpty), findsOneWidget);
    expect(find.text('7 / 8'), findsOneWidget);

    await _enter(tester, '123456789', twenty);
    expect(find.text(l.pinLegacyErrMaskFormat), findsOneWidget);
    expect(find.text(l.pinLegacyPlateFix), findsOneWidget);
    expect(byId('legacy_mask_output'), findsNothing);

    await _enter(tester, 'Ж2345678', twenty);
    expect(find.text(l.pinLegacyErrMaskFormat), findsOneWidget);
    expect(_visibleText('Ж'), findsNothing);

    await _enter(tester, '12345670', twenty);
    expect(find.text(l.pinLegacyErrMaskValueRange(8)), findsOneWidget);
    // The script's 1–20 range cannot be typed: say that 0 is the problem.
    expect(find.text(l.pinLegacyMaskZeroHint), findsOneWidget);
    expect(l.pinLegacyMaskHelp, contains('1–9'));
    expect(l.pinLegacyMaskFooter, contains('1–9'));

    // ASCII only, on purpose: Arabic-Indic digits get a hint.
    await _enter(tester, '٢٤٦٨١٣٥٧', twenty);
    expect(find.text(l.pinLegacyErrMaskFormat), findsOneWidget);
    expect(find.text(l.pinLegacyMaskAsciiOnly), findsOneWidget);

    // Input length counts code points and ignores whitespace.
    await _enter(tester, '24681357', 'ABC DEF');
    expect(find.text('6 / 20'), findsOneWidget);
    expect(find.text(l.pinLegacyPlateEmpty), findsOneWidget);
    await _enter(tester, '24681357', '${twenty}U');
    expect(find.text('21 / 20'), findsOneWidget);
    expect(find.text(l.pinLegacyErrInputLength), findsOneWidget);
    // Ten emoji are 20 UTF-16 units but only 10 characters.
    await _enter(tester, '24681357', '😀' * 10);
    expect(find.text('10 / 20'), findsOneWidget);
    await _enter(tester, '24681357', twenty);
    expect(find.text('20 / 20'), findsOneWidget);
    expect(find.text('8 / 8'), findsOneWidget);
  });

  testWidgets('Russian messages are the original Python texts', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _openLegacy(tester, locale: const Locale('ru'));

    await _enter(tester, '123456789', 'ABCDEFGHIJKLMNOPQRST');
    expect(find.text(const MaskPinException.maskFormat().messageRu),
        findsOneWidget);
    await _enter(tester, '12345670', 'ABCDEFGHIJKLMNOPQRST');
    expect(find.text(MaskPinException.maskValueRange(8).messageRu),
        findsOneWidget);
    await _enter(tester, '24681357', 'ABCDEFGHIJKLMNOPQRSTU');
    expect(find.text(const MaskPinException.inputLength().messageRu),
        findsOneWidget);
  });

  testWidgets('wipe and "Wipe everything" empty both fields and hide '
      'everything', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    final container = await _openLegacy(tester);
    final l = l10n(tester);

    await _enter(tester, '24681357', 'ABCDEFGHIJKLMNOPQRST');
    await _tap(tester, 'legacy_mask_mask_eye');
    await _tap(tester, 'legacy_mask_reveal');
    await tester.pump();
    await _show(tester);
    expect(
        tester.widget<EditableText>(fieldById('legacy_mask_mask')).obscureText,
        isFalse);
    expect(_output(tester), 'BFLTADIP');
    expect(container.read(pinSessionProvider).hasContent, isTrue);

    container.read(pinSessionProvider).wipe(reason: PinWipeReason.inactivity);
    await tester.pump();
    expect(fieldText(tester, 'legacy_mask_mask'), isEmpty);
    expect(fieldText(tester, 'legacy_mask_input'), isEmpty);
    expect(
        tester.widget<EditableText>(fieldById('legacy_mask_mask')).obscureText,
        isTrue);
    expect(byId('legacy_mask_positions'), findsNothing);
    expect(_walkOn(tester), isFalse);
    expect(container.read(pinSessionProvider).hasContent, isFalse);

    // Everything hidden again when values come back.
    await _enter(tester, '24681357', 'ABCDEFGHIJKLMNOPQRST');
    expect(_output(tester), '••••••••');
    expect(find.text(l.pinHiddenChip), findsOneWidget);

    await _tap(tester, 'legacy_mask_clear');
    await tester.pump();
    expect(find.text(l.pinLegacyWipeAll), findsOneWidget);
    expect(fieldText(tester, 'legacy_mask_mask'), isEmpty);
    expect(fieldText(tester, 'legacy_mask_input'), isEmpty);
    expect(container.read(pinSessionProvider).hasContent, isFalse);
  });

  testWidgets('the output is read aloud only while shown', (tester) async {
    useTallSurface(tester);
    mockPrivacyChannel(tester);
    await _openLegacy(tester);
    final l = l10n(tester);
    final handle = tester.ensureSemantics();

    await _enter(tester, '24681357', 'ABCDEFGHIJKLMNOPQRST');
    expect(
        find.bySemanticsLabel(
            l.pinSecretHiddenSemantics(l.pinLegacyPlateCaption, 8)),
        findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('B F L T')), findsNothing);
    await _show(tester);
    expect(
        find.bySemanticsLabel(l.pinLegacyOutputSemantics('B F L T A D I P')),
        findsOneWidget);
    handle.dispose();
  });
}
