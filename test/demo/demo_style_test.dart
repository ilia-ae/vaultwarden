// DEMO_STYLE (plan STY-03): store screenshots in a given style without
// touching the saved one. Same contract as DEMO_THEME.
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/theme/app_style.dart';

void main() {
  group('DEMO_STYLE', () {
    test('parses every style case-insensitively in a demo build', () {
      expect(demoStyleFor('nightGlass', demo: true), AppStyle.nightGlass);
      expect(demoStyleFor(' NIGHTGLASS ', demo: true), AppStyle.nightGlass);
      expect(demoStyleFor('console', demo: true), AppStyle.console);
      expect(demoStyleFor('Daylight', demo: true), AppStyle.daylight);
    });

    test('ignored outside a demo build and for empty/unknown values', () {
      expect(demoStyleFor('console', demo: false), isNull);
      expect(demoStyleFor('', demo: true), isNull);
      expect(demoStyleFor('night glass', demo: true), isNull);
      expect(demoStyleFor('neon', demo: true), isNull);
    });

    test('a non-demo build has no DEMO_STYLE', () {
      expect(demoStyle, isNull);
    }, skip: isDemoMode ? 'run as a demo build' : false);

    test('the define reaches demoStyle in a demo build', () {
      // flutter test --dart-define=DEMO_MODE=main --dart-define=DEMO_STYLE=console
      expect(demoStyle, AppStyle.console);
    }, skip: isDemoMode ? false : 'needs DEMO_MODE + DEMO_STYLE=console');
  });
}
