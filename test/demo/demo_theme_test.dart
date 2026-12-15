import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart' show themeModeForDemo;
import 'package:vault_approver/demo_runtime.dart';

void main() {
  group('DEMO_THEME', () {
    test('parses light/dark/system case-insensitively in a demo build', () {
      expect(demoThemeFor('light', demo: true), DemoTheme.light);
      expect(demoThemeFor(' Dark ', demo: true), DemoTheme.dark);
      expect(demoThemeFor('SYSTEM', demo: true), DemoTheme.system);
    });

    test('ignored outside a demo build and for empty/unknown values', () {
      expect(demoThemeFor('light', demo: false), isNull);
      expect(demoThemeFor('', demo: true), isNull);
      expect(demoThemeFor('sepia', demo: true), isNull);
    });

    test('maps to the ThemeMode the app starts in; none keeps the saved one',
        () {
      expect(themeModeForDemo(DemoTheme.light), ThemeMode.light);
      expect(themeModeForDemo(DemoTheme.dark), ThemeMode.dark);
      expect(themeModeForDemo(DemoTheme.system), ThemeMode.system);
      expect(themeModeForDemo(null), isNull);
    });

    test('a non-demo build has no DEMO_THEME', () {
      expect(demoTheme, isNull);
    }, skip: isDemoMode ? 'run as a demo build' : false);

    test('the define reaches demoTheme in a demo build', () {
      // flutter test --dart-define=DEMO_MODE=main --dart-define=DEMO_THEME=light
      expect(demoTheme, DemoTheme.light);
    }, skip: isDemoMode ? false : 'needs DEMO_MODE + DEMO_THEME=light');
  });
}
