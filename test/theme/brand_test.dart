// Stage 5 (plan DUO-34…38): the explicit system-blue accent and its
// measured contrast, the type scale, the brand icon sources and the Setup
// screen's restyle.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/theme/app_colors.dart';
import 'package:vault_approver/theme/type_scale.dart';
import 'package:vault_approver/widgets/brand_mark.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';
import 'package:vault_approver/widgets/fingerprint_phrase.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';

import '../providers/provider_fakes.dart';
import '../screens/pin/pin_harness.dart' show byId;
import '../screens/screen_harness.dart';

/// WCAG 2.x contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final la = lum(a), lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('DUO-34: system blue accent', () {
    test('primary is #007AFF / #0A84FF with a white label', () {
      final light = appTheme(Brightness.light).colorScheme;
      final dark = appTheme(Brightness.dark).colorScheme;
      expect(light.primary, const Color(0xFF007AFF));
      expect(dark.primary, const Color(0xFF0A84FF));
      expect(light.onPrimary, Colors.white);
      expect(dark.onPrimary, Colors.white);
    });

    test('only the accent pair changed: neutrals keep the old seed tones', () {
      for (final b in Brightness.values) {
        final old = ColorScheme.fromSeed(seedColor: Colors.blue, brightness: b);
        final now = appTheme(b).colorScheme;
        expect(now.surface, old.surface);
        expect(now.onSurface, old.onSurface);
        expect(now.onSurfaceVariant, old.onSurfaceVariant);
        expect(now.outlineVariant, old.outlineVariant);
        expect(now.surfaceContainerHighest, old.surfaceContainerHighest);
        expect(now.error, old.error);
      }
    });

    test('measured contrast matches the documented exception', () {
      // Default: below 4.5:1, documented in app_colors.dart.
      expect(_contrast(Colors.white, kAccentLight), closeTo(4.02, 0.01));
      expect(_contrast(Colors.white, kAccentDark), closeTo(3.65, 0.01));
      // Increase Contrast: 4.5:1 met with room to spare.
      for (final b in Brightness.values) {
        final cs = appTheme(b, highContrast: true).colorScheme;
        expect(_contrast(cs.onPrimary, cs.primary), greaterThan(7));
      }
    });

    testWidgets('MaterialApp picks the Increase Contrast theme',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      late ColorScheme cs;
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light),
        highContrastTheme: appTheme(Brightness.light, highContrast: true),
        home: Builder(builder: (context) {
          cs = Theme.of(context).colorScheme;
          return const SizedBox();
        }),
      ));
      expect(cs.primary, kAccentHighContrastLight);
    });

    test('accent rule: Material defaults that would be blue are neutral', () {
      for (final b in Brightness.values) {
        final theme = appTheme(b);
        final cs = theme.colorScheme;
        const none = <WidgetState>{};
        expect(theme.textButtonTheme.style!.foregroundColor!.resolve(none),
            cs.onSurface);
        expect(theme.outlinedButtonTheme.style!.foregroundColor!.resolve(none),
            cs.onSurface);
        expect(theme.filledButtonTheme.style!.backgroundColor!.resolve(none),
            cs.onSurface);
        expect(theme.filledButtonTheme.style!.foregroundColor!.resolve(none),
            cs.surface);
        expect(theme.progressIndicatorTheme.color, cs.onSurfaceVariant);
        expect(
            (theme.inputDecorationTheme.focusedBorder as OutlineInputBorder)
                .borderSide
                .color,
            cs.onSurface);
        // Dialog text buttons clear 4.5:1 on the dialog surface (the blue
        // was 3.28:1 light, 3.95:1 dark).
        expect(
            _contrast(cs.onSurface, cs.surfaceContainerHigh), greaterThan(4.5));
      }
    });

    test('accent rule: only the tab underline, the rail and Approve use it',
        () {
      final uses = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (RegExp(r'(colorScheme|\bcs)\.primary\b').hasMatch(lines[i])) {
            uses.add(f.path.split(Platform.pathSeparator).last);
          }
        }
      }
      expect(uses..sort(), [
        'auth_request_card.dart',
        'glass_side_rail.dart',
        'glass_top_bar.dart',
        // The folded PIN result's frame (Night Glass, mockup A, FIN-P6).
        'pin_widgets.dart',
        // The underline variant's active-tab indicator (Console, STY-05).
        'segmented_tabs.dart',
        // The selected request's tile (mockups A and C, FIN-P4).
        'verify_pane.dart',
      ]);
    });
  });

  group('DUO-35: type scale', () {
    test('the iOS sizes, Caption 2 as the floor', () {
      expect(TypeScale.largeTitle, 34);
      expect(TypeScale.title1, 28);
      expect(TypeScale.title2, 22);
      expect(TypeScale.headline, 17);
      expect(TypeScale.subhead, 15);
      expect(TypeScale.footnote, 13);
      expect(TypeScale.caption2, 11);
    });

    testWidgets('the phrase chips keep the phrase order in Arabic',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          // As in the request card: a start-aligned column.
          child: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: double.infinity),
                FingerprintPhrase(phrase: 'a-b-c-d-e'),
              ],
            ),
          ),
        ),
      ));
      final xs = [
        for (final w in ['a', 'b', 'c', 'd', 'e'])
          tester.getTopLeft(find.text(w)).dx,
      ];
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]), reason: 'word $i');
      }
      // Still on the start (right) side of a right-to-left layout.
      expect(tester.getTopRight(find.text('e')).dx, greaterThan(780));
    });

    testWidgets('the phrase chips use Footnote', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: FingerprintPhrase(phrase: 'a-b-c-d-e')),
      ));
      final text = tester.widget<Text>(find.text('a'));
      expect(text.style?.fontSize, TypeScale.footnote);
    });

    test('no 9/11/12 pt literals left where the plan listed them', () {
      for (final (path, literal) in [
        ('lib/widgets/fingerprint_phrase.dart', 'fontSize: 12'),
        ('lib/screens/requests_screen.dart', 'fontSize: 11'),
        ('lib/screens/pin/legacy_mask_view.dart', 'fontSize: 9'),
      ]) {
        expect(File(path).readAsStringSync(), isNot(contains(literal)),
            reason: path);
      }
    });
  });

  group('DUO-36: brand icon sources', () {
    test('master SVG: full bleed, no baked corner radius', () {
      final svg =
          File('assets/icon/vault_approver_1024.svg').readAsStringSync();
      expect(svg, contains('viewBox="0 0 1024 1024"'));
      expect(svg, isNot(contains('rx=')));
      expect(svg, isNot(contains('<text')), reason: 'letters are paths');
    });

    test('Icon Composer document: blue fill, dark variant, two glass layers',
        () {
      final doc = jsonDecode(
              File('assets/icon/AppIcon.icon/icon.json').readAsStringSync())
          as Map<String, dynamic>;
      final fills = doc['fill-specializations'] as List;
      expect(fills.map((f) => (f as Map)['appearance']), [null, 'dark']);
      final groups = doc['groups'] as List;
      final images = [
        for (final g in groups)
          for (final l in (g as Map)['layers'] as List)
            (l as Map)['image-name'],
      ];
      expect(images, ['monogram.svg', 'shield.svg']);
      for (final name in images) {
        expect(
            File('assets/icon/AppIcon.icon/Assets/$name').existsSync(), isTrue);
      }
    });

    test('the Icon Composer document is in the app target (Resources)', () {
      final pbx = File('ios/VaultApprover.xcodeproj/project.pbxproj')
          .readAsStringSync();
      expect(
          pbx,
          contains('lastKnownFileType = folder.iconcomposer.icon; '
              'name = AppIcon.icon; path = ../assets/icon/AppIcon.icon; '
              'sourceTree = SOURCE_ROOT;'));
      expect(pbx, contains('/* AppIcon.icon in Resources */,'));
      // Its name is the app icon the asset compiler looks for.
      expect(
          RegExp('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;')
              .allMatches(pbx)
              .length,
          3);
    });

    test('generated files are up to date (scripts/brand_icon.py --check)',
        () async {
      final python = Platform.isMacOS || Platform.isLinux ? 'python3' : null;
      if (python == null) return;
      final r = await Process.run(python, ['scripts/brand_icon.py', '--check']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });
  });

  group('DUO-37: launch colour', () {
    // The app opens dark unless the user chose Light, whatever the system
    // appearance: the launch screen is the dark scene in both appearances.
    test('iOS: one colour, #0A0A0F, no light variant', () {
      final doc = jsonDecode(
          File('ios/VaultApprover/Assets.xcassets/LaunchBackground.colorset/'
                  'Contents.json')
              .readAsStringSync()) as Map<String, dynamic>;
      final colors = doc['colors'] as List;
      expect(colors, hasLength(1));
      final c = (colors.single as Map)['color'] as Map;
      expect(c['components'], {
        'alpha': '1.000',
        'blue': '0x0F',
        'green': '0x0A',
        'red': '0x0A',
      });
      expect(
          File('ios/VaultApprover/Base.lproj/LaunchScreen.storyboard')
              .readAsStringSync(),
          isNot(contains('0.96078431372549022')));
    });

    test('Android and the splash config: #0A0A0F in light and dark', () {
      for (final f in [
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        expect(
            File(f).readAsStringSync(),
            contains('<item name="android:windowSplashScreenBackground">'
                '#0A0A0F</item>'),
            reason: f);
      }
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('#F5F5F7')));
    });
  });

  group('DUO-38: Setup restyle', () {
    testWidgets('glass top bar, brand mark, fields in content cards',
        (tester) async {
      tester.view.physicalSize = const Size(402 * 3, 874 * 3);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 62 * 3, bottom: 34 * 3);
      addTearDown(tester.view.reset);
      PackageInfo.setMockInitialValues(
        appName: 'Vault Approver',
        packageName: 'com.vaultapprover.app',
        version: '1.2.0',
        buildNumber: '41',
        buildSignature: '',
      );
      final h = await Harness.create(overrides: [
        biometricServiceProvider.overrideWithValue(FakeBiometrics()),
        clientCertServiceProvider.overrideWithValue(FakeClientCertService()),
        certificateFilePickerProvider.overrideWithValue(FakePicker(null).call),
      ]);
      await tester.pumpWidget(testApp(h.container, const SetupScreen()));
      await tester.pump();
      await tester.pump();

      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(GlassTopBar), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsNothing);
      expect(find.byType(BrandMark), findsOneWidget);
      // The language and theme controls stay, on the bar.
      for (final id in ['btn_language', 'btn_theme']) {
        expect(
            find.descendant(of: find.byType(GlassTopBar), matching: byId(id)),
            findsOneWidget,
            reason: id);
      }
      // Every form field sits on an opaque content card.
      final fields = find.byType(TextFormField);
      expect(fields, findsWidgets);
      for (var i = 0; i < fields.evaluate().length; i++) {
        expect(
            find.ancestor(of: fields.at(i), matching: find.byType(ContentCard)),
            findsOneWidget);
      }
      expect(find.text(en().accountSection), findsOneWidget);
      expect(find.text(en().serverSection), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      h.dispose();
    });
  });
}
