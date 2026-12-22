// The PIN tab's privacy cover (finish list FIN-S4, DESIGN.md §8.3): while
// the screen is captured or the app is inactive, the cover hides the PIN
// tools completely — an opaque fill of the surface it covers in Dark and
// Light, with and without Increase Contrast, never a tint the PIN shows
// through. The header (no values) stays, so the user can still leave.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/theme/ds.dart';

import 'pin_harness.dart';

void main() {
  setUp(setPinPrefs);

  test('every ground and page colour is opaque (the cover paints them)', () {
    for (final c in dsColorSets.values) {
      expect(c.ground.a, 1.0);
      expect(c.page.a, 1.0);
    }
  });

  for (final brightness in Brightness.values) {
    for (final hc in [false, true]) {
      testWidgets('${brightness.name} hc=$hc: the cover is opaque',
          (tester) async {
        useTallSurface(tester);
        mockPrivacyChannel(tester);
        final ds = Ds.resolve(brightness, highContrast: hc);
        await pumpPin(
          tester,
          tool: PinTool.pin24,
          child: Theme(
            data: ThemeData(brightness: brightness, extensions: [ds]),
            child: const PinTestArea(initial: PinTool.pin24),
          ),
        );
        // A derived PIN on screen, then a recording starts.
        await enterPin24(tester, seed: abandon12, nickname: 'visa');
        await revealResult(tester);
        await sendPrivacyEvent(tester, true);
        final cover = byId('pin_privacy_cover');
        expect(cover, findsOneWidget);
        final fill = tester.widget<ColoredBox>(find
            .descendant(of: cover, matching: find.byType(ColoredBox))
            .first);
        expect(fill.color.a, 1.0);
        expect(fill.color, ds.colors.ground);
        expect(byId('pin24_output'), findsNothing);
        expect(find.text('0853'), findsNothing);
        // It covers everything under the header.
        final area = tester.getRect(find.byType(PinTestArea));
        final rect = tester.getRect(cover);
        expect(rect.bottom, area.bottom);
        expect(rect.width, area.width);
        expect(tester.getRect(byId('btn_back')).bottom,
            lessThanOrEqualTo(rect.top));
        await sendPrivacyEvent(tester, false);
      });
    }
  }
}
