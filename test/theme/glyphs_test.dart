import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/glyphs.dart';

void main() {
  group('SvgPathParser', () {
    test('absolute, relative, smooth and arc commands land where SVG does', () {
      final line = SvgPathParser.parse('M2 3h4v5H2z');
      expect(line.getBounds(), const Rect.fromLTRB(2, 3, 6, 8));

      final rel = SvgPathParser.parse('M15 5l-7 7 7 7');
      expect(rel.getBounds(), const Rect.fromLTRB(8, 5, 15, 19));

      // Half circle of radius 4 from (8,10) to (16,10), sweeping up.
      final arc = SvgPathParser.parse('M8 10a4 4 0 0 1 8 0');
      final b = arc.getBounds();
      expect(b.left, closeTo(8, 0.01));
      expect(b.right, closeTo(16, 0.01));
      expect(b.top, closeTo(6, 0.05));

      // Smooth cubic: the eye outline is symmetric about x = 12.
      final eye = SvgPathParser.parse(
          'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z');
      final e = eye.getBounds();
      expect(e.left, closeTo(2.5, 0.01));
      expect(e.right, closeTo(21.5, 0.01));
      expect((e.top + e.bottom) / 2, closeTo(12, 0.3));
    });

    test('compact numbers (".6", "-.6", "1.5-1.5") tokenize', () {
      final p = SvgPathParser.parse('M12 8c0 2-.6 3.8-1.6 5.3');
      expect(p.getBounds().isEmpty, isFalse);
    });
  });

  testWidgets('every glyph paints at chip, row, button and tab sizes',
      (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(children: [
        for (final g in AppGlyph.values)
          for (final s in const [13.0, 20.0, 24.0])
            Glyph(g, size: s, color: const Color(0xFFFFFFFF), filled: true),
      ]),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byType(Glyph), findsNWidgets(AppGlyph.values.length * 3));
  });

  testWidgets('directional glyphs mirror in RTL, others do not', (tester) async {
    Future<int> flips(AppGlyph g) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.rtl,
        child: Center(child: Glyph(g)),
      ));
      return find
          .descendant(of: find.byType(Glyph), matching: find.byType(Transform))
          .evaluate()
          .length;
    }

    expect(await flips(AppGlyph.chevronBackward), 1);
    expect(await flips(AppGlyph.shieldCheck), 0);
  });

  testWidgets('decorative by default, labelled when asked', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Column(children: [
        Glyph(AppGlyph.lock),
        Glyph(AppGlyph.touchid, semanticLabel: 'Touch ID'),
      ]),
    ));
    expect(find.bySemanticsLabel('Touch ID'), findsOneWidget);
    handle.dispose();
  });
}
