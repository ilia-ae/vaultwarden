// The new shell end to end, once per frame: it builds, opens a request and
// approves it the long way (type the word, wait out the guard, biometric).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';

import 'ui_harness.dart';

void main() {
  for (final w in [...allWindows, ipadLandscape]) {
    testWidgets('$w: three waiting requests lay out, nothing is selected',
        (tester) async {
      final ui = await pumpShell(tester, window: w, requests: [
        pendingRequest('a'),
        pendingRequest('b', ip: '192.0.2.50'),
        pendingRequest('c', ip: '198.51.100.18'),
      ]);
      expect(tester.takeException(), isNull);
      expect(byId('request_row_0'), findsOneWidget);
      expect(byId('request_row_2'), findsOneWidget);
      // R9 / §8.1: with 2+ pending nothing is picked for the user.
      expect(find.byType(VerifyView), findsNothing);
      expect(ui.nav.top, const RequestsRoot());
      await finish(tester, ui);
    });

    testWidgets('$w: open, type the word, approve', (tester) async {
      final ui = await pumpShell(tester, window: w, words: {'r1': 3});
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(VerifyView), findsOneWidget);
      expect(ui.nav.top, const VerifyPage('r1'));

      // A new IP: Approve is locked until word 3 is typed.
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);

      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump();
      // The guard re-arms after the match (500 ms): a tap inside it is lost.
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, [en.approveBiometricReason]);
      expect(ui.spy.approved, ['r1']);
      // The band says so (the spread's list shows the new history row too).
      expect(
          find.descendant(
              of: find.byType(SignalBand), matching: find.text(en.bandApproved)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }
}
