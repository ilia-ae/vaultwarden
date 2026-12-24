// The spread's two pages read level and do not repeat each other
// (DESIGN.md §13 A10, A11; owner, 2026-12-23: "лево и право форма тексты не
// на одном уровне", "положить это под No sign-in requests").
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/faces.dart';

import 'ui_harness.dart';

Rect _tileOf(WidgetTester t, String title) {
  final face = find.ancestor(
      of: find.text(title), matching: find.byType(StatusFace));
  return t.getRect(find
      .descendant(of: face, matching: find.byType(ExcludeSemantics))
      .first);
}

const ipadPortrait = UiWindow('iPad 1032×1376', Size(1032, 1376),
    EdgeInsets.only(top: 24, bottom: 20));

void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('nothing waits (text ×$scale): the faces are level; the left '
        'says the list is empty with the account, the watch line and Check '
        'now under it; the right says how (§13 A11)', (t) async {
      final ui = await pumpShell(t,
          window: spread, requests: const [], textScale: scale);
      await t.pump(const Duration(milliseconds: 100));
      final left = t.getRect(find.text(en.reqEmptyTitle));
      final right = t.getRect(find.text(en.reqHowTitle));
      expect(left.center.dx, lessThan(right.center.dx));
      expect(right.top, closeTo(left.top, 0.5));
      expect(_tileOf(t, en.reqHowTitle).top,
          closeTo(_tileOf(t, en.reqEmptyTitle).top, 0.5));
      // Said once, not on both pages.
      expect(find.text(en.reqEmptyBody), findsNothing);
      expect(find.text(en.reqListeningTitle), findsNothing);
      for (final step in [en.reqStep1, en.reqStep2, en.reqStep3]) {
        expect(find.text(step), findsOneWidget);
      }
      // Under "No sign-in requests": the account, the watch line, then the
      // Check now capsule; the header above is the title alone.
      final face = find.ancestor(
          of: find.text(en.reqEmptyTitle), matching: find.byType(StatusFace));
      final account = t.getRect(find.descendant(
          of: face, matching: find.textContaining('vault.example.com')));
      final watch = t.getRect(find.descendant(
          of: face, matching: find.textContaining('checked')));
      final check = t.getRect(
          find.descendant(of: face, matching: find.text(en.reqCheckNow)));
      expect(account.top, greaterThanOrEqualTo(left.bottom));
      expect(watch.top, greaterThanOrEqualTo(account.bottom));
      expect(check.top, greaterThan(watch.bottom));
      expect(find.text(en.reqCheckNow), findsOneWidget);
      await finish(t, ui);
    });
  }

  testWidgets('three wait: "Choose a request" starts on the line of the left '
      "page's first block (the pace banner)", (t) async {
    final ui = await pumpShell(t, window: spread, requests: [
      pendingRequest('r1'),
      pendingRequest('r2', ip: '198.51.100.7'),
      pendingRequest('r3', ip: '192.0.2.77'),
    ]);
    await t.pump(const Duration(milliseconds: 100));
    final banner = t.getRect(find.text(en.reqPaceBannerN(3)));
    final tile = _tileOf(t, en.reqChooseTitle);
    // The banner's text sits inside its box; the box starts above it.
    expect(tile.top, lessThan(banner.top));
    expect(banner.top - tile.top, lessThan(24));
    await finish(t, ui);
  });

  // Found in the iPad 13″ store captures of 1.2.0 (44): the left page's
  // title ran under the status bar, which the iPad draws across the top
  // (the Duo's inner display draws it in the strip).
  for (final w in [ipadPortrait, ipadLandscape]) {
    testWidgets('$w: the pages start under the status bar', (t) async {
      final ui = await pumpShell(t, window: w, requests: [
        pendingRequest('r1'),
        pendingRequest('r2', ip: '198.51.100.7'),
      ]);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.getRect(find.text(en.tabRequests).first).top,
          greaterThanOrEqualTo(w.padding.top + 8));
      final tile = _tileOf(t, en.reqChooseTitle);
      expect(tile.top, greaterThan(w.padding.top));
      await finish(t, ui);
    });
  }

  // Found in the 1.2.0 (46) iPad captures: on the PIN tab the right page
  // began under the status bar, with `ground` above it.
  testWidgets('iPad PIN tab: the right page is `page` up to the top edge',
      (t) async {
    final ui = await pumpShell(t,
        window: ipadPortrait, nav: const HomeNav(tab: HomeTab.pin));
    await t.pump(const Duration(milliseconds: 100));
    final g = FrameGeometry.fromContext(t.element(find.byType(HomeShell)));
    final page = Ds.resolve(Brightness.dark).colors.page;
    final probe = Offset(g.size.width * 0.75, ipadPortrait.padding.top / 2);
    final boxes = t
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((b) => t
            .getRect(find.byWidget(b))
            .contains(probe))
        .toList();
    // The topmost box under the probe is the last one painted.
    expect(boxes.last.color, page);
    await finish(t, ui);
  });

  testWidgets('phone, nothing waits: one face, with its body', (t) async {
    final ui = await pumpShell(t, window: phone, requests: const []);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text(en.reqEmptyTitle), findsOneWidget);
    expect(find.text(en.reqEmptyBody), findsOneWidget);
    expect(find.text(en.reqStep1), findsNothing);
    await finish(t, ui);
  });
}
