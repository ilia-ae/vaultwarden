// The finish list's visual, accessibility and RTL items (FIN-V*): each
// group names its item. The screens run on the runtime demo's data in
// every style.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/theme/app_tokens.dart';

import '../screens/pin/pin_harness.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'dart:math' as math;
import 'package:vault_approver/widgets/fingerprint_phrase.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:vault_approver/widgets/glass_top_bar.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/widgets/option_pills.dart';
import 'package:vault_approver/theme/console.dart' show kAppMonoFamily;
import 'package:vault_approver/screens/pin/pin_widgets.dart'
    show PinWarningChip;
import '../screens/screen_harness.dart'
    show FakeBiometrics, FakeClientCertService;

typedef _Window = ({String name, Size size, EdgeInsets padding});

const _phone = (
  name: '402×874',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 62, bottom: 34),
);
const _inner = (
  name: '951×669',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 21),
);
const _innerPortrait = (
  name: '669×951',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 59, bottom: 21),
);

const _en = Locale('en');
const _ar = Locale('ar');

void _setWindow(WidgetTester tester, _Window w, {double scale = 1}) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The requests screen in [style] with the runtime demo's data.
Future<void> _pumpScreen(
  WidgetTester tester,
  AppStyle style, {
  Locale locale = _en,
  Brightness brightness = Brightness.dark,
  bool highContrast = false,
  List<Override> overrides = const [],
  Widget home = const RequestsScreen(),
}) async {
  mockPrivacyChannel(tester);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      theme: appTheme(Brightness.light, style: style),
      darkTheme: appTheme(Brightness.dark, style: style),
      highContrastTheme:
          appTheme(Brightness.light, style: style, highContrast: highContrast),
      highContrastDarkTheme:
          appTheme(Brightness.dark, style: style, highContrast: highContrast),
      builder: (context, child) => AppFrame(child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _tapId(WidgetTester tester, String id) async {
  if (byId(id).first.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(byId(id).first);
    await tester.pump();
  }
  await tester.tap(byId(id).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

AppLocalizations _l(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    setPinPrefs();
    demoRuntime.value = true;
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.0.5',
      buildNumber: '35',
      buildSignature: '',
    );
  });
  tearDown(() => demoRuntime.value = false);

  group('FIN-V1 a SnackBar on two panes stays in the list pane', () {
    for (final style in AppStyle.values) {
      for (final (window, locale) in [
        (_inner, _en),
        (_inner, _ar),
        (_innerPortrait, _en),
        (_phone, _en),
      ]) {
        testWidgets('${style.name} ${window.name} ${locale.languageCode}',
            (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, style, locale: locale);
          final context = tester.element(find.byType(RequestsScreen));
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(_l(tester).approveBiometricLockedOut)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          final bar = tester.getRect(find.descendant(
              of: find.byType(SnackBar), matching: find.byType(Material)));
          final layout = AdaptiveScope.of(context);
          if (layout.isCompact) {
            // One pane: the bar spans the window, 16 pt from its sides.
            expect(bar.width, greaterThan(window.size.width - 2 * 16 - 1));
          } else {
            // The list's pane: the start one side by side (mirrored in
            // RTL), the lower one stacked (Verify reads on top).
            final sideBySide = layout.tier == LayoutTier.splitVertical;
            final rtl = locale == _ar;
            final index = sideBySide ? (rtl ? 1 : 0) : 1;
            final list = layout.panes[index];
            final verify = layout.panes[1 - index];
            expect(list.inflate(0.5).contains(bar.topLeft), isTrue,
                reason: '$bar in the list pane $list');
            expect(list.inflate(0.5).contains(bar.bottomRight), isTrue,
                reason: '$bar in the list pane $list');
            expect(bar.overlaps(verify), isFalse);
            expect(bar.overlaps(layout.seam!), isFalse);
          }
          ScaffoldMessenger.of(context).removeCurrentSnackBar();
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-V2 dialogs follow the style', () {
    test('flat styles: the overlay corner, the card surface, the edge', () {
      for (final brightness in Brightness.values) {
        final ng = appTheme(brightness);
        expect(ng.dialogTheme.shape, isNull,
            reason: "Night Glass keeps Material's dialogs");
        for (final style in [AppStyle.console, AppStyle.daylight]) {
          final t = tokensFor(style, brightness);
          final dialog = appTheme(brightness, style: style).dialogTheme;
          final shape = dialog.shape! as OutlinedBorder;
          expect(shape, t.shapes.rounded(t.shapes.overlay, side: shape.side));
          expect(dialog.backgroundColor, t.palette.cardOpaque);
          final edge = t.chrome.flatEdge;
          expect(shape.side,
              edge == null ? BorderSide.none : BorderSide(color: edge));
        }
      }
      expect(tokensFor(AppStyle.console, Brightness.dark).shapes.overlay, 6);
    });

    testWidgets('Console: a shown dialog is square-ish', (tester) async {
      _setWindow(tester, _phone);
      await _pumpScreen(tester, AppStyle.console);
      final context = tester.element(find.byType(RequestsScreen));
      showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('x')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final material = tester.widget<Material>(find
          .descendant(
              of: find.byType(AlertDialog), matching: find.byType(Material))
          .first);
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(6));
      expect(material.color,
          tokensFor(AppStyle.console, Brightness.dark).palette.cardOpaque);
      Navigator.of(context).pop();
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-V3/V11 Daylight fields: filled, the label inside', () {
    test('borders: an underline in the box, an edge under Increase Contrast',
        () {
      for (final brightness in Brightness.values) {
        for (final hc in [false, true]) {
          final t = tokensFor(AppStyle.daylight, brightness, highContrast: hc);
          final input =
              appTheme(brightness, style: AppStyle.daylight, highContrast: hc)
                  .inputDecorationTheme;
          final radius = BorderRadius.circular(t.shapes.control);
          expect(input.filled, isTrue);
          expect(input.fillColor, t.palette.fieldFill);
          final enabled = input.enabledBorder! as UnderlineInputBorder;
          expect(enabled.borderRadius, radius);
          expect(
              enabled.borderSide,
              hc
                  ? BorderSide(color: t.palette.hairlineHighContrast)
                  : BorderSide.none);
          final focused = input.focusedBorder! as UnderlineInputBorder;
          expect(focused.borderRadius, radius);
          expect(focused.borderSide.width, 2);
          expect(focused.borderSide.color, t.colorScheme.onSurface);
        }
      }
      // The other styles keep outlined fields.
      for (final style in [AppStyle.nightGlass, AppStyle.console]) {
        final input =
            appTheme(Brightness.dark, style: style).inputDecorationTheme;
        expect(input.filled, isNot(true));
        expect(input.focusedBorder, isA<OutlineInputBorder>());
      }
    });

    testWidgets('a focused field keeps its floating label inside the box',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light, style: AppStyle.daylight),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(40),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(labelText: 'Server URL'),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final box = tester.getRect(find.byType(InputDecorator));
      final label = tester.getRect(find.text('Server URL'));
      expect(label.top, greaterThanOrEqualTo(box.top),
          reason: 'not on the box edge (outlined) but in it');
    });
  });

  group('FIN-V5 the address in the trust frame sits next to its icon', () {
    for (final style in AppStyle.values) {
      for (final locale in [_en, _ar]) {
        testWidgets('${style.name} ${locale.languageCode}', (tester) async {
          _setWindow(tester, _inner);
          await _pumpScreen(tester, style, locale: locale);
          final frame = find.byKey(const ValueKey('verify_ip_frame'));
          final icon = tester.getRect(
              find.descendant(of: frame, matching: find.byType(Icon)).first);
          final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(
                  of: frame,
                  matching: find.byWidgetPredicate((w) =>
                      w is RichText &&
                      RegExp(r'\d+\.\d+\.').hasMatch(w.text.toPlainText()))));
          final boxes = paragraph.getBoxesForSelection(TextSelection(
              baseOffset: 0,
              extentOffset: paragraph.text.toPlainText().length));
          final origin = paragraph.localToGlobal(Offset.zero);
          final left = origin.dx + boxes.map((b) => b.left).reduce(math.min);
          final right = origin.dx + boxes.map((b) => b.right).reduce(math.max);
          final gap = locale == _ar ? icon.left - right : left - icon.right;
          expect(gap, inInclusiveRange(0, 12),
              reason: 'icon $icon, address $left…$right');
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-V6 Console phrase list: numbers in a start column', () {
    for (final locale in [_en, _ar]) {
      for (final window in [_inner, _phone]) {
        testWidgets('${window.name} ${locale.languageCode}', (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, AppStyle.console, locale: locale);
          final numbers = [
            for (var i = 0; i < 5; i++)
              tester.getRect(find.byKey(FingerprintPhrase.numberKey(i)).first),
          ];
          for (var i = 0; i < 5; i++) {
            // The row that holds this number (chips elsewhere share the
            // tile keys).
            final rowFinder = find.ancestor(
                of: find.byKey(FingerprintPhrase.numberKey(i)).first,
                matching: find.byKey(FingerprintPhrase.tileKey(i)));
            final row = tester.getRect(rowFinder);
            final number = numbers[i];
            final word = tester.getRect(find
                .descendant(of: rowFinder, matching: find.byType(Expanded))
                .first);
            // One column: the same place and width in every row …
            expect(number.left, moreOrLessEquals(numbers.first.left));
            expect(number.width, moreOrLessEquals(numbers.first.width));
            // … at the row's start, the word right after it, in either
            // language (the phrase reads left to right, like the other
            // screen's).
            expect(number.left, moreOrLessEquals(row.left));
            expect(word.left, greaterThanOrEqualTo(number.right));
            final paragraph = tester.renderObject<RenderParagraph>(find
                .descendant(of: rowFinder, matching: find.byType(RichText))
                .last);
            final glyphs = paragraph.getBoxesForSelection(TextSelection(
                baseOffset: 0,
                extentOffset: paragraph.text.toPlainText().length));
            final wordStart = paragraph.localToGlobal(Offset.zero).dx +
                glyphs.map((b) => b.left).reduce(math.min);
            expect(wordStart - number.right, lessThan(12));
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-V7 capital labels are read as written', () {
    testWidgets('Console 951×669', (tester) async {
      final handle = tester.ensureSemantics();
      _setWindow(tester, _inner);
      await _pumpScreen(tester, AppStyle.console);
      final l = _l(tester);
      String label(String id) => tester.getSemantics(byId(id).first).label;
      // Tabs (top bar, Vault's picker): their names, not capitals.
      expect(label('tab_vault'), contains(l.vaultTab));
      expect(label('tab_vault'), isNot(contains(l.vaultTab.toUpperCase())));
      expect(label('tab_pending'), startsWith(l.pendingTab));
      // The table's column titles are skipped; the id stays.
      final header = tester.getSemantics(byId('request_table_header'));
      expect(header.childrenCount, 0);
      expect(header.label, isEmpty);
      // Every text node: no label set in capitals that the text was not.
      final upper = <String>[];
      void visit(SemanticsNode node) {
        final text = node.label;
        if (text.length > 3 &&
            text == text.toUpperCase() &&
            text.toLowerCase() != text) {
          upper.add(text);
        }
        node.visitChildren((c) {
          visit(c);
          return true;
        });
      }

      void expectNoCapitals() {
        upper.clear();
        visit(tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
        // (Addresses, codes and the like are not words.)
        expect(upper.where((s) => RegExp('[A-Z]{4,}').hasMatch(s)), isEmpty,
            reason: upper.join(' | '));
      }

      expectNoCapitals();
      // The Settings panel: section captions, option pills.
      await _tapId(tester, 'btn_open_settings');
      expectNoCapitals();
      // The PIN tab.
      Navigator.of(tester.element(find.byType(RequestsScreen))).maybePop();
      await tester.pump(const Duration(milliseconds: 700));
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-V9 the demo "+" floats over the list, never over Verify', () {
    for (final style in AppStyle.values) {
      for (final (window, locale) in [
        (_inner, _en),
        (_inner, _ar),
        (_innerPortrait, _en),
      ]) {
        testWidgets('${style.name} ${window.name} ${locale.languageCode}',
            (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, style, locale: locale);
          final fab = tester.getRect(byId('btn_add_demo'));
          final layout =
              AdaptiveScope.of(tester.element(find.byType(RequestsScreen)));
          final index = listPaneIndex(layout,
              Directionality.of(tester.element(find.byType(RequestsScreen))));
          final list = layout.panes[index];
          expect(list.inflate(0.5).contains(fab.topLeft), isTrue,
              reason: '$fab in the list pane $list');
          expect(list.inflate(0.5).contains(fab.bottomRight), isTrue,
              reason: '$fab in the list pane $list');
          for (final id in ['btn_approve', 'btn_deny']) {
            for (final e in byId(id).evaluate()) {
              final r = tester.getRect(find.byWidget(e.widget));
              expect(r.overlaps(fab), isFalse, reason: '$id $r under $fab');
            }
          }
          if (layout.tier == LayoutTier.splitVertical) {
            expect(fab.overlaps(layout.panes[1 - index]), isFalse);
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('a phone keeps it at the end of the bottom edge',
        (tester) async {
      _setWindow(tester, _phone);
      await _pumpScreen(tester, AppStyle.nightGlass);
      final fab = tester.getRect(byId('btn_add_demo'));
      expect(fab.right, moreOrLessEquals(402 - 16, epsilon: 1));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-V16 screen readers meet the top bar before the content', () {
    for (final style in AppStyle.values) {
      for (final window in [_phone, _inner, _innerPortrait]) {
        testWidgets('${style.name} ${window.name}', (tester) async {
          final handle = tester.ensureSemantics();
          _setWindow(tester, window);
          await _pumpScreen(tester, style);
          final order = [
            for (final n in tester.semantics.simulatedAccessibilityTraversal())
              n.getSemanticsData().identifier
          ];
          int at(String id) {
            final i = order.indexOf(id);
            expect(i, isNonNegative, reason: '$id in the traversal $order');
            return i;
          }

          final bar = [at('tab_vault'), at('tab_pin')].reduce(math.max);
          // The Vault picker and the first request come after all of it.
          expect(at('tab_pending'), greaterThan(bar));
          expect(at('btn_deny'), greaterThan(bar));
          handle.dispose();
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-V10 Bold Text never makes a title lighter', () {
    test('no title weight above the w700 Bold Text sets', () {
      for (final style in AppStyle.values) {
        final text = tokensFor(style, Brightness.light).text;
        expect(text.bold.value, lessThanOrEqualTo(FontWeight.w700.value),
            reason: '${style.name} bold (the Verify title)');
        expect(
            text.barTitleWeight.value, lessThanOrEqualTo(FontWeight.w700.value),
            reason: '${style.name} bar title');
      }
    });

    testWidgets('Daylight: the bar title with Bold Text on', (tester) async {
      _setWindow(tester, _phone);
      FontWeight titleWeight() {
        final l = _l(tester);
        final paragraph = tester.renderObject<RenderParagraph>(find
            .descendant(
                of: find.byType(GlassTopBar),
                matching: find.text(l.authRequestsTitle))
            .first);
        return paragraph.text.style!.fontWeight!;
      }

      await _pumpScreen(tester, AppStyle.daylight);
      final plain = titleWeight();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(boldText: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pump();
      expect(titleWeight().value, greaterThanOrEqualTo(plain.value));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-V12 Console Setup: section captions as labels', () {
    testWidgets('mono capitals, read as written', (tester) async {
      _setWindow(tester, _phone);
      await _pumpScreen(tester, AppStyle.console,
          home: const SetupScreen(),
          overrides: [
            biometricServiceProvider.overrideWithValue(FakeBiometrics()),
            clientCertServiceProvider
                .overrideWithValue(FakeClientCertService()),
          ]);
      final l = AppLocalizations.of(tester.element(find.byType(SetupScreen)))!;
      for (final caption in [l.serverSection, l.accountSection]) {
        final shown = caption.toUpperCase();
        final text = find.text(shown);
        expect(text, findsOneWidget, reason: caption);
        expect(find.ancestor(of: text, matching: find.byType(SectionHeader)),
            findsOneWidget);
        expect(tester.widget<Text>(text).style!.fontFamily, kAppMonoFamily);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-V13/V14 Daylight warnings: amber, a rounded chip', () {
    test('amber, apart from the red of errors', () {
      final light = tokensFor(AppStyle.daylight, Brightness.light).palette;
      expect(light.pinWarning, const Color(0xFFB45309));
      expect(light.pinWarningText, const Color(0xFF92400E));
      for (final brightness in Brightness.values) {
        final p = tokensFor(AppStyle.daylight, brightness).palette;
        final warning = HSVColor.fromColor(p.pinWarning).hue;
        final danger = HSVColor.fromColor(p.danger).hue;
        expect((warning - danger).abs(), greaterThan(20),
            reason: '${brightness.name}: warning hue $warning, danger $danger');
      }
    });

    for (final style in AppStyle.values) {
      testWidgets('${style.name}: the chip', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light, style: style),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 220,
                child: PinWarningChip(
                    'Screenshots are allowed in this build, take care'),
              ),
            ),
          ),
        ));
        final box = tester.widget<Container>(find
            .descendant(
                of: find.byType(PinWarningChip),
                matching: find.byType(Container))
            .first);
        final shape = (box.decoration! as ShapeDecoration).shape;
        final icon = tester.getRect(find.byType(Icon));
        final text = tester.getRect(find.byType(RichText).last);
        if (style == AppStyle.daylight) {
          final t = tokensFor(style, Brightness.light);
          expect(shape, isNot(isA<StadiumBorder>()));
          expect(
              shape,
              t.shapes.rounded(t.shapes.control,
                  side: (shape as OutlinedBorder).side));
          // The icon by the first line, not the middle of the block.
          expect((icon.top - text.top).abs(), lessThan(4));
        } else {
          // The other styles keep their capsule, icon centred.
          expect(icon.center.dy, moreOrLessEquals(text.center.dy, epsilon: 1));
        }
      });
    }
  });

  group('FIN-V15 Night Glass phrase chips fall back to a mono face', () {
    testWidgets('the chips carry the mono fallbacks', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.dark),
        home: const Scaffold(
          body: FingerprintPhrase(phrase: 'alpha-bravo-charlie-delta-echo'),
        ),
      ));
      final t = tokensFor(AppStyle.nightGlass, Brightness.dark);
      final style = tester.widget<Text>(find.text('alpha')).style!;
      expect(style.fontFamily, t.text.mono);
      expect(style.fontFamilyFallback, t.text.monoFallback);
    });
  });
}
