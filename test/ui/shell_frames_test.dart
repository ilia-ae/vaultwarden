// Shell details of the Duo frames that the boards fix (DESIGN.md §4.2,
// §4.4, §5.20, B51): the Stand's page / ground split at the fold line, the
// all-clear read zone's watch line, and the cover strip's item labels.
// Plus the geometry the boards do not draw: a camera at the bottom of the
// cover's bar in landscape (G4) and a division wider than the 40 pt band
// on the spread (G11).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/nav.dart';

import 'ui_harness.dart';

/// Every [ColoredBox] of [color] the shell paints, as window rects.
List<Rect> _fills(WidgetTester tester, Color color) => [
      for (final e in find
          .descendant(
              of: find.byType(HomeShell), matching: find.byType(ColoredBox))
          .evaluate())
        if ((e.widget as ColoredBox).color == color)
          tester.getRect(find.byWidget(e.widget).first),
    ];

void main() {
  group('Stand: page above the fold line, ground below (§4.4)', () {
    for (final w in [stand, desk]) {
      testWidgets('$w: Requests', (tester) async {
        final ui = await pumpShell(tester, window: w, requests: [
          pendingRequest('r1'),
          pendingRequest('r2', ip: '192.0.2.50'),
        ]);
        final ds = Ds.of(tester.element(find.byType(HomeShell)));
        final line = w.geometry!.fold!.center.dy;
        // The page runs from the top edge to the fold line: the band's
        // upper half is page too (B49 / B50).
        expect(
            _fills(tester, ds.colors.page).any((r) =>
                r.top == 0 && r.width == w.size.width && r.bottom == line),
            isTrue);
        // No full-width page fill reaches below the line (boxes on the
        // decide zone's ground are their own).
        for (final r in _fills(tester, ds.colors.page)) {
          if (r.width < w.size.width) continue;
          expect(r.bottom, lessThanOrEqualTo(line + 0.01), reason: '$r');
        }
        await finish(tester, ui);
      });
    }

    testWidgets('Settings stays on ground (§4.4: Settings boards use ground)',
        (tester) async {
      final ui = await pumpShell(tester,
          window: stand, nav: const HomeNav(tab: HomeTab.settings));
      final ds = Ds.of(tester.element(find.byType(HomeShell)));
      final line = stand.geometry!.fold!.center.dy;
      expect(
          _fills(tester, ds.colors.page)
              .where((r) => r.top == 0 && r.bottom == line),
          isEmpty);
      await finish(tester, ui);
    });
  });

  testWidgets(
      'B51: "Check now" ends the watch line at the content edge; the weekly '
      'line follows 4 below it; the control keeps 44', (tester) async {
    final ui =
        await pumpShell(tester, window: stand, requests: const [], history: [
      answered('h1', ago: const Duration(minutes: 5)),
      answered('h2', approved: false, ago: const Duration(hours: 2)),
    ]);
    final check = tester.getRect(byId('btn_refresh'));
    expect(check.height, greaterThanOrEqualTo(44));
    // §4.4: content x 24–645.
    expect(check.right, moreOrLessEquals(645, epsilon: 0.5));
    final watch = tester.getRect(find.textContaining('Listening'));
    // The control is centred on the line.
    expect(check.center.dy, moreOrLessEquals(watch.center.dy, epsilon: 1));
    expect(watch.right, lessThanOrEqualTo(check.left));
    final weekly = tester.getRect(find.textContaining('Last 7 days'));
    expect(weekly.top - watch.bottom, moreOrLessEquals(3, epsilon: 1.5));
    expect(weekly.left, 24);
    // All of it in the read zone, clear of the band.
    expect(weekly.bottom, lessThan(455.5));
    expect(check.bottom, lessThan(455.5));
    expect(tester.takeException(), isNull);
    await finish(tester, ui);
  });

  // §13 A8 (owner, 2026-12-22): symbols only in the strip, like the
  // system's apps on the Duo; each item's name is what VoiceOver says.
  testWidgets('cover strip: items show their symbol only, VoiceOver names them',
      (tester) async {
    final handle = tester.ensureSemantics();
    final ui = await pumpShell(tester,
        window: cover,
        nav: const HomeNav(requests: [RequestsRoot(), HistoryPage()]));
    expect(find.byType(StripItem), findsNWidgets(2)); // Back, More
    for (final item in find.byType(StripItem).evaluate()) {
      final w = item.widget as StripItem;
      expect(
          find.descendant(of: find.byWidget(w), matching: find.byType(Text)),
          findsNothing,
          reason: w.label);
      final r = tester.getRect(find.byWidget(w));
      expect(r.left, greaterThanOrEqualTo(375), reason: w.label);
      expect(r.right, lessThanOrEqualTo(466), reason: w.label);
      if (w.identifier != null) {
        expect(tester.getSemantics(byId(w.identifier!)).label,
            w.semanticLabel ?? w.label);
      }
    }
    handle.dispose();
    await finish(tester, ui);
  });

  // G4: closed in landscape the bar follows the camera (Apple), so with
  // the camera edge down the camera is at the bottom of the bar (portrait
  // x 394.5–446.5, y 10–62, §4.2, turned). Back, More and the tab capsule
  // stay in the window and off the camera.
  testWidgets(
      'cover landscape, the camera at the bottom of the bar: Back, More and '
      'the tabs stay in the window, off the camera', (tester) async {
    const camera = Rect.fromLTWH(610, 394.5, 52, 52);
    const w = UiWindow(
      'cover landscape 678×466, camera low',
      Size(678, 466),
      EdgeInsets.only(right: 84, bottom: 21),
      DuoGeometry(
          verticalBarEdge: VerticalBarEdge.trailing,
          hinge: HingeStatus.closed,
          occlusion: [camera]),
    );
    final ui = await pumpShell(tester,
        window: w,
        nav: const HomeNav(requests: [RequestsRoot(), HistoryPage()]));
    final screen = Offset.zero & w.size;
    final items = [
      for (final e in find.byType(StripItem).evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ];
    expect(items, hasLength(2)); // Back, More
    expect(tester.getRect(byId('btn_back')), items.first);
    final tabs = tester.getRect(find.byType(StripTabs));
    for (final r in [...items, tabs]) {
      expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight),
          isTrue,
          reason: '$r in the window');
      expect(r.overlaps(camera), isFalse, reason: '$r off the camera');
      expect(r.left, greaterThanOrEqualTo(594), reason: '$r in the strip');
    }
    // The capsule ends 4 above the strip's end (8 above the camera), under
    // the top lane.
    expect(tabs.bottom, camera.top - kSideRailGap - 4);
    expect(tabs.top, greaterThanOrEqualTo(items.last.bottom));
    expect(tester.takeException(), isNull);
    await finish(tester, ui);
  });

  // G11 (device-only: the half-open division width is unmeasured, §11): a
  // division wider than the 40 pt band. The right page's content starts 16
  // from it (x 511 at the 40 pt band, §3.5), the left page's ends 20 before
  // it; the 40 pt band itself is unchanged.
  testWidgets('spread, a 100 pt division: both pages keep off it',
      (tester) async {
    const wide = UiWindow(
      'spread 951×669, 100 pt division',
      Size(951, 669),
      EdgeInsets.only(right: 84, bottom: 20),
      DuoGeometry(
        fold: Rect.fromLTRB(425.5, 0, 525.5, 669),
        verticalBarEdge: VerticalBarEdge.trailing,
        hinge: HingeStatus.halfOpen,
      ),
    );
    for (final (w, start, end) in [
      (spread, 511.5, 435.5),
      (wide, 541.5, 405.5),
    ]) {
      final ui = await pumpShell(tester, window: w);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 600));
      for (final id in ['text_verify_question', 'btn_deny']) {
        expect(tester.getRect(byId(id)).left,
            moreOrLessEquals(start, epsilon: 0.01),
            reason: '$w $id');
      }
      expect(tester.getRect(byId('btn_approve')).left,
          greaterThanOrEqualTo(start),
          reason: '$w');
      expect(tester.getRect(byId('request_row_0')).right,
          lessThanOrEqualTo(end + 0.01),
          reason: '$w');
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    }
  });
}
