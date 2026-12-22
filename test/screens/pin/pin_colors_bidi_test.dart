// Contrast (UX #7) and bidi (UX #6) checks for the PIN tab.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/theme/ds.dart';

/// WCAG 2.x contrast ratio of two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Left edge of the glyph at [index] as laid out in [painter].
double glyphLeft(TextPainter painter, int index) => painter
    .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1))
    .first
    .left;

TextPainter layoutRtl(String text) => TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontSize: 14)),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: 2000);

void main() {
  group('UX #7: PIN text colours meet WCAG AA (4.5:1)', () {
    // What the PIN pages draw: notices (success / caution / danger text,
    // label2 captions and placeholders) on ground and page, field text on
    // its field fill, caution/danger text on their washes (banners).
    for (final MapEntry(key: name, value: c) in dsColorSets.entries) {
      test(name, () {
        final pairs = <String, (Color, Color)>{
          for (final (bg, fill) in [
            ('ground', c.ground),
            ('page', c.page),
          ]) ...{
            'label2 on $bg': (c.label2, fill),
            'success on $bg': (c.success, fill),
            'caution on $bg': (c.caution, fill),
            'danger on $bg': (c.danger, fill),
          },
          'label2 on field': (c.label2, c.field),
          'label2 on control': (c.label2, c.control),
          'label on control': (c.label, c.control),
          'caution on cautionWash': (c.caution, c.cautionWash),
          'danger on dangerWash': (c.danger, c.dangerWash),
          'success on successWash': (c.success, c.successWash),
        };
        for (final MapEntry(key: what, value: (fg, bg)) in pairs.entries) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5),
              reason: '$name: $what');
        }
      });
    }
  });

  group('UX #6: maths keeps its order in Arabic', () {
    const sentence = 'فضاء المفاتيح: ';

    test('without an isolate the formula is reversed (the bug)', () {
      const text = '${sentence}10^4 = 10,000، وهي';
      final p = layoutRtl(text);
      const one = sentence.length; // "1" of "10^4"
      const four = sentence.length + 3; // "4" of "10^4"
      expect(glyphLeft(p, one), greaterThan(glyphLeft(p, four)));
    });

    test('ltrIsolate keeps 10^4 left-to-right', () {
      final text = '$sentence${ltrIsolate('10^4 = 10,000')}، وهي';
      final p = layoutRtl(text);
      const one = sentence.length + 1; // after U+2066
      const caret = one + 2; // "^"
      const four = one + 3;
      expect(glyphLeft(p, one), lessThan(glyphLeft(p, caret)));
      expect(glyphLeft(p, caret), lessThan(glyphLeft(p, four)));
    });

    test('the Arabic strings mark their formulas left-to-right', () async {
      final l = await AppLocalizations.delegate.load(const Locale('ar'));
      final cases = <String, String>{
        l.pinShiftThreatBody(4): '10^4',
        l.pinLegacyAboutBody: '9^8',
        l.pinShiftPaperExampleEncodeNote: '4 + 9 = 13',
        l.pinYkOtpFromSerialHelp: '38715242 → 000038715242',
      };
      for (final MapEntry(key: text, value: formula) in cases.entries) {
        final at = text.indexOf(formula);
        expect(at, greaterThan(0), reason: formula);
        expect(text[at - 1], '\u200e', reason: 'LRM before $formula');
        final p = layoutRtl(text);
        // The first character of the formula is drawn left of its last one.
        expect(
            glyphLeft(p, at), lessThan(glyphLeft(p, at + formula.length - 1)),
            reason: formula);
      }
      // No isolate controls in the ARB (the analyzer rejects them in the
      // generated code); the code adds them with ltrIsolate.
      expect(l.pinShiftThreatBody(4), isNot(contains('\u2066')));
    });
  });
}
