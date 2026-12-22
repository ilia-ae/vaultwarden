// The medium sheet (§5.19) is the iOS medium detent: at least half the
// height a sheet may take — B07 470–874 on the iPhone, B39 290–678 on the
// cover — taller when its content needs it. Its buttons fill the content
// width below 400 (B07 x 20–382, B39 x 20–355) and stop at 340 from 400 on
// (§5.18), e.g. on the spread's half.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/overlays.dart';

import 'ui_harness.dart';

Future<void> _open(WidgetTester tester, {int lines = 0, Offset? anchor}) async {
  final context = tester.element(find.byType(HomeShell));
  showDsSheet<void>(
    context,
    anchorPoint: anchor,
    builder: (_) => DsSheetBody(
      title: 'Did someone else try to sign in?',
      message: ['You denied Chrome · macOS from 203.0.113.42.',
        for (var i = 0; i < lines; i++) 'More text line $i.'].join('\n'),
      buttons: [
        DsButton(label: "Yes, it wasn't me", onPressed: () {}),
        DsButton(label: 'No, it was me', onPressed: () {}),
      ],
      footer: 'Swiping down counts as “it was me”.',
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Rect _sheet(WidgetTester tester) => tester.getRect(find.byType(DsSheetFrame));

void main() {
  testWidgets('iPhone: half the height under the top safe area (B07)',
      (tester) async {
    final ui = await pumpShell(tester, window: phone);
    await _open(tester);
    final r = _sheet(tester);
    // 874 − 54 top inset = 820 the sheet may take; half is 410.
    expect(r.bottom, 874);
    expect(r.height, greaterThanOrEqualTo(410 - 0.5));
    expect(r.top, closeTo(464, 8), reason: 'B07 puts the top at 470');
    // The buttons fill the content width (x 20–382).
    final b = tester.getRect(find.widgetWithText(DsButton, 'No, it was me'));
    expect(b.left, 20);
    expect(b.right, 382);
    await finish(tester, ui);
  });

  testWidgets('cover: half the height, buttons fill the 375 area (B39)',
      (tester) async {
    final ui = await pumpShell(tester, window: cover);
    await _open(tester);
    final r = _sheet(tester);
    expect(r.bottom, 678);
    expect(r.height, greaterThanOrEqualTo(678 / 2 - 0.5));
    final b = tester.getRect(find.widgetWithText(DsButton, 'No, it was me'));
    expect(b.left, r.left + 20);
    expect(b.right, r.right - 20);
    expect(b.width, lessThan(400));
    await finish(tester, ui);
  });

  testWidgets('long content grows past half and still ends at the bottom',
      (tester) async {
    final ui = await pumpShell(tester, window: phone);
    await _open(tester, lines: 30);
    final r = _sheet(tester);
    expect(r.bottom, 874);
    expect(r.height, greaterThan(500));
    expect(r.top, greaterThanOrEqualTo(54), reason: 'below the top inset');
    expect(tester.takeException(), isNull);
    await finish(tester, ui);
  });

  testWidgets('spread: the right page, buttons fill its 331 (B48 ≈ 340)',
      (tester) async {
    final ui = await pumpShell(tester, window: spread);
    await _open(tester, anchor: const Offset(700, 300));
    final b = tester.getRect(find.widgetWithText(DsButton, 'No, it was me'));
    expect(b.left, greaterThanOrEqualTo(495.5), reason: 'right of the fold');
    expect(b.width, lessThanOrEqualTo(DsSheetBody.maxButtonWidth));
    expect(b.width, greaterThan(320));
    await finish(tester, ui);
  });

  testWidgets('iPad: from 400 on the buttons stop at 340 (§5.18)',
      (tester) async {
    final ui = await pumpShell(tester, window: ipadLandscape);
    await _open(tester);
    final r = _sheet(tester);
    expect(r.height, greaterThanOrEqualTo((820 - 24) / 2 - 0.5));
    final b = tester.getRect(find.widgetWithText(DsButton, 'No, it was me'));
    expect(b.width, DsSheetBody.maxButtonWidth);
    await finish(tester, ui);
  });
}
