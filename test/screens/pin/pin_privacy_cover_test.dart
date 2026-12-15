// The PIN tab's privacy cover (finish list FIN-S4): while the screen is
// captured or the app is inactive, the cover hides the PIN tools
// completely — an opaque fill in every style, brightness and contrast,
// never a tint the PIN shows through.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/screens/pin/pin_section.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/theme/app_theme.dart';
import 'package:vault_approver/theme/app_tokens.dart';

import 'pin_harness.dart';

void main() {
  setUp(setPinPrefs);

  test('every scene base is opaque (the cover paints it)', () {
    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        for (final hc in [false, true]) {
          final base =
              tokensFor(style, brightness, highContrast: hc).palette.sceneBase;
          expect(base.a, 1.0,
              reason: '${style.name} ${brightness.name} hc=$hc');
        }
      }
    }
  });

  for (final style in AppStyle.values) {
    for (final brightness in Brightness.values) {
      testWidgets('${style.name} ${brightness.name}: the cover is opaque',
          (tester) async {
        useTallSurface(tester);
        mockPrivacyChannel(tester);
        await pumpPin(
          tester,
          tool: PinTool.pin24,
          child: Theme(
            data: appTheme(brightness, style: style),
            child: const PinSection(),
          ),
        );
        // A derived PIN on screen, then a recording starts.
        await enterPin24(tester, seed: abandon12, nickname: 'visa');
        await sendPrivacyEvent(tester, true);
        final cover = byId('pin_privacy_cover');
        expect(cover, findsOneWidget);
        final fill = tester.widget<ColoredBox>(find
            .descendant(of: cover, matching: find.byType(ColoredBox))
            .first);
        expect(fill.color.a, 1.0);
        expect(fill.color, tokensFor(style, brightness).palette.sceneBase);
        // It covers the whole tab.
        expect(tester.getSize(cover), tester.getSize(find.byType(PinSection)));
        await sendPrivacyEvent(tester, false);
      });
    }
  }
}
