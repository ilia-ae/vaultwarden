// An email in an RTL locale keeps its last character (1.2.0 (46) Arabic
// store captures showed "alex@example.co" in the Requests header and in
// Settings). With the real system font: the test font measures every glyph
// alike and never showed it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/rows.dart';

const _sf = '/System/Library/Fonts/SFNS.ttf';

Future<void> _loadSf() async {
  final bytes = File(_sf).readAsBytesSync();
  for (final family in [
    'Roboto',
    '.SF UI Display',
    '.SF UI Text',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
  ]) {
    await (FontLoader(family)
          ..addFont(Future.value(ByteData.sublistView(bytes))))
        .load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final hasFont = File(_sf).existsSync();
  // Loaded once, before the tests: a font load asks for a relayout frame.
  setUpAll(() async {
    if (hasFont) await _loadSf();
  });

  testWidgets('MiddleEllipsisText: the whole email on one line in RTL',
      (t) async {
    final ds = Ds.resolve(Brightness.light);
    for (final dir in TextDirection.values) {
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [ds]),
        home: Directionality(
          textDirection: dir,
          child: Center(
            child: SizedBox(
              width: 300,
              child: Row(children: [
                Flexible(
                  child: MiddleEllipsisText('alex@example.com',
                      style: ds.text.headline),
                ),
              ]),
            ),
          ),
        ),
      ));
      final p = t.renderObject<RenderParagraph>(find.descendant(
          of: find.byType(MiddleEllipsisText), matching: find.byType(RichText)));
      expect(p.text.toPlainText(), 'alex@example.com', reason: '$dir');
      expect(p.didExceedMaxLines, isFalse, reason: '$dir: nothing cut');
      expect(p.textDirection, TextDirection.ltr);
    }
  }, skip: !hasFont); // needs the macOS system font
}
