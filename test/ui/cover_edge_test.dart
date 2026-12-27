// List edges (1.2.0 (46) store captures, Settings and PIN Shift): on the
// Duo cover a list that runs past the bottom inset fades out in a soft edge
// instead of ending in a cut row, never over Verify's dock; on the iPhone
// no row peeks out beside or below the floating tab bar.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/surface.dart';

import 'ui_harness.dart';

void main() {
  testWidgets('cover Settings: the list fades out above the bottom inset',
      (t) async {
    final ui = await pumpShell(t,
        window: cover, nav: const HomeNav(tab: HomeTab.settings));
    await t.pump(const Duration(milliseconds: 100));
    final edge = find.byType(ScrollEdge);
    expect(edge, findsOneWidget);
    final r = t.getRect(edge);
    expect(r.height, DsSize.coverEdge);
    expect(r.width, greaterThan(300));
    expect(r.bottom, cover.size.height - cover.padding.bottom);
    await finish(t, ui);
  });

  testWidgets('cover Verify: no fade over the dock', (t) async {
    final ui = await pumpShell(t, window: cover, requests: [
      pendingRequest('r1'),
    ]);
    await t.tap(byId('request_row_0').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    expect(find.byType(ScrollEdge), findsNothing);
    await finish(t, ui);
  });

  testWidgets('iPhone Settings: a backdrop behind the tab bar to the bottom',
      (t) async {
    final ui = await pumpShell(t,
        window: phone, nav: const HomeNav(tab: HomeTab.settings));
    await t.pump(const Duration(milliseconds: 100));
    final ds = Ds.resolve(Brightness.dark);
    final backdrop = find.descendant(
        of: find.ancestor(
            of: find.byType(ScrollEdge), matching: find.byType(Column)),
        matching: find.byWidgetPredicate((w) =>
            w is ColoredBox && w.color == ds.scrollEdge(ds.colors.ground)));
    expect(backdrop, findsOneWidget);
    final r = t.getRect(backdrop);
    expect(r.bottom, phone.size.height);
    expect(r.height, 96);
    // The whole width: centred with no width of its own it drew nothing.
    expect(r.width, phone.size.width);
    expect(t.getRect(find.byType(ScrollEdge)).width, phone.size.width);
    await finish(t, ui);
  });
}
