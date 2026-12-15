// The finish list's polish items (FIN-P*, the mockups the owner asked to
// finish): each group names its item. The screens run on the runtime
// demo's data in every style.
import 'package:vault_approver/widgets/glass_side_rail.dart';
import 'package:vault_approver/widgets/verify_pane.dart';
import 'package:vault_approver/widgets/device_icon.dart';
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
import 'package:vault_approver/widgets/fingerprint_phrase.dart';
import 'package:vault_approver/screens/pin/pin_viewport.dart'
    show PinResultStrip;
import 'package:vault_approver/widgets/glass_top_bar.dart';
import 'package:vault_approver/glass.dart' show ContentCard;
import 'package:vault_approver/screens/pin/pin_widgets.dart'
    show PinCard, PinDigitCells, PinSwitchRow;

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

  group('FIN-P1 Console: the PIN as one bordered line', () {
    for (final style in AppStyle.values) {
      testWidgets('${style.name}: PIN Shift result and its strip',
          (tester) async {
        _setWindow(tester, _phone);
        await _pumpScreen(tester, style);
        await _tapId(tester, 'tab_pin');
        await tester.enterText(fieldById('pin_shift_pin'), '12345678');
        await tester.enterText(fieldById('pin_shift_vector'), '31415926');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        final output = byId('pin_shift_output');
        expect(output, findsOneWidget);
        final line = find.descendant(
            of: output, matching: find.byKey(PinDigitCells.lineKey));
        if (style == AppStyle.console) {
          expect(line, findsOneWidget);
          final text = tester.widget<Text>(
              find.descendant(of: line, matching: find.byType(Text)));
          expect(text.data, matches(RegExp(r'^\d{4} \d{4}$')));
        } else {
          expect(line, findsNothing, reason: 'a cell per digit');
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('the sticky strip (PIN Shift, PIN 24) too', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.dark, style: AppStyle.console),
        home: Scaffold(
          body: PinResultStrip(
            label: 'PIN',
            child:
                PinDigitCells(value: '24680246', cellWidth: 34, cellHeight: 40),
          ),
        ),
      ));
      expect(find.byKey(PinDigitCells.lineKey), findsOneWidget);
      expect(find.text('2468 0246'), findsOneWidget);
    });
  });

  group('FIN-P2 the mockups\' copy', () {
    for (final style in AppStyle.values) {
      for (final window in [_phone, _inner]) {
        testWidgets('${style.name} ${window.name}: the list title',
            (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, style);
          final l = _l(tester);
          final title = byId('text_list_title');
          expect(title, findsOneWidget);
          final url = Uri.parse(demoSession().serverUrl);
          expect(find.descendant(of: title, matching: find.text(url.host)),
              findsOneWidget);
          final waiting = find.descendant(
              of: title, matching: find.textContaining(RegExp(r'\d')));
          expect(waiting, findsWidgets);
          expect(
              tester
                  .widgetList<Text>(waiting)
                  .map((t) => t.data)
                  .contains(l.listWaiting(demoPendingRequests().length)),
              isTrue);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    for (final style in AppStyle.values) {
      testWidgets(
          '${style.name} 951×669: the Verify pane asks only in '
          'Daylight', (tester) async {
        _setWindow(tester, _inner);
        await _pumpScreen(tester, style);
        final l = _l(tester);
        final asks = style == AppStyle.daylight;
        expect(
            byId('text_verify_question'), asks ? findsOneWidget : findsNothing);
        expect(
            find.text(l.verifyIsThisYou), asks ? findsOneWidget : findsNothing);
        expect(
            find.text(l.verifySameWords), asks ? findsOneWidget : findsNothing);
        String label(String id) => tester
            .widget<Text>(find
                .descendant(of: byId(id).first, matching: find.byType(Text))
                .first)
            .data!;
        expect(label('btn_approve'), asks ? l.approveYes : l.approve);
        expect(label('btn_deny'), asks ? l.denyNo : l.deny);
        await tester.pumpWidget(const SizedBox());
      });
    }

    test('five locales say it', () {
      for (final locale in const [
        Locale('en'),
        Locale('ru'),
        Locale('ar'),
        Locale('zh'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      ]) {
        final l = lookupAppLocalizations(locale);
        for (final s in [
          l.listWaiting(1),
          l.listWaiting(3),
          l.verifyIsThisYou,
          l.verifySameWords,
          l.approveYes,
          l.denyNo,
        ]) {
          expect(s.trim(), isNotEmpty, reason: '$locale');
        }
        expect(l.listWaiting(3), contains('3'), reason: '$locale');
        if (locale.languageCode != 'en') {
          expect(l.verifyIsThisYou,
              isNot(lookupAppLocalizations(const Locale('en')).verifyIsThisYou),
              reason: '$locale is translated');
        }
      }
    });
  });

  group('FIN-P3 Daylight inverse result cards', () {
    for (final (brightness, surface) in [
      (Brightness.dark, const Color(0xFFE9E6E1)),
      (Brightness.light, const Color(0xFF121318)),
    ]) {
      testWidgets(
          '${brightness.name} page: ${surface.toARGB32().toRadixString(16)}',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(brightness, style: AppStyle.daylight),
          home: const Scaffold(
            body: PinCard(
                result: true, title: 'Result', children: [Text('0853')]),
          ),
        ));
        final card = tester.widget<ContentCard>(find.byType(ContentCard));
        final inner = AppTokens.of(tester.element(find.text('0853')));
        expect(inner.palette.card, surface);
        expect(card, isNotNull);
        // The painted surface.
        final painted = find.descendant(
            of: find.byType(ContentCard),
            matching: find.byWidgetPredicate((w) =>
                (w is DecoratedBox &&
                    w.decoration is ShapeDecoration &&
                    (w.decoration as ShapeDecoration).color == surface) ||
                (w is Container &&
                    w.decoration is ShapeDecoration &&
                    (w.decoration! as ShapeDecoration).color == surface) ||
                (w is Container &&
                    w.decoration is BoxDecoration &&
                    (w.decoration! as BoxDecoration).color == surface)));
        expect(painted, findsWidgets);
      });
    }
  });

  group('FIN-P4 the selected request', () {
    for (final style in AppStyle.values) {
      testWidgets('${style.name} 951×669', (tester) async {
        _setWindow(tester, _inner);
        await _pumpScreen(tester, style);
        final row = byId('request_row_0');
        final cs = Theme.of(tester.element(row)).colorScheme;
        final icon = tester.widget<DeviceIcon>(
            find.descendant(of: row, matching: find.byType(DeviceIcon)));
        if (style == AppStyle.console) {
          // A bar along the start edge, the tile untouched.
          final bar = tester
              .widgetList<Container>(
                  find.descendant(of: row, matching: find.byType(Container)))
              .where((c) => c.foregroundDecoration is BoxDecoration);
          expect(bar, isNotEmpty);
          expect(icon.tint, isNull);
        } else {
          // An accent frame and an accent tile.
          final frames = tester
              .widgetList<Container>(
                  find.descendant(of: row, matching: find.byType(Container)))
              .map((c) => c.decoration)
              .whereType<ShapeDecoration>()
              .map((d) => d.shape)
              .whereType<OutlinedBorder>()
              .where((b) => b.side.color == cs.primary);
          expect(frames, isNotEmpty, reason: 'accent frame');
          expect(icon.tint, cs.primary);
          // The Verify pane's own tile stays plain.
          final pane = tester.widget<DeviceIcon>(find.descendant(
              of: find.byType(VerifyPane), matching: find.byType(DeviceIcon)));
          expect(pane.tint, isNull);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('FIN-P5 the rail\'s active tab', () {
    for (final style in AppStyle.values) {
      testWidgets(style.name, (tester) async {
        tester.view.physicalSize = const Size(951, 669) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final controller = TabController(length: 2, vsync: const TestVSync());
        addTearDown(controller.dispose);
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: _en,
          theme: appTheme(Brightness.light, style: style),
          home: Scaffold(
            body: Stack(children: [
              Positioned.fill(
                child: GlassSideRail(
                  rail: const SideRail(
                    edge: RailEdge.right,
                    column: Rect.fromLTWH(867, 0, 84, 669),
                    top: 60,
                    inSystemBar: true,
                  ),
                  controller: controller,
                  tabs: const [
                    SideRailItem(
                        icon: Icons.shield_outlined,
                        label: 'Vault',
                        identifier: 'tab_vault'),
                    SideRailItem(
                        icon: Icons.dialpad,
                        label: 'PIN',
                        identifier: 'tab_pin'),
                  ],
                ),
              ),
            ]),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 500));
        final t = tokensFor(style, Brightness.light);
        Color? mark(int i) {
          final f = find.byKey(GlassSideRail.activeMarkKey(i));
          if (f.evaluate().isEmpty) return null;
          return (tester.widget<DecoratedBox>(f).decoration as ShapeDecoration)
              .color;
        }

        switch (style) {
          case AppStyle.nightGlass:
            expect(mark(0), isNull, reason: 'the underline, as before');
          case AppStyle.console:
            expect(mark(0), t.palette.surfaceRaised);
            expect(mark(1)!.a, 0);
          case AppStyle.daylight:
            expect(mark(0), t.palette.pillSelected);
            expect(mark(1)!.a, 0);
        }
      });
    }
  });

  group('FIN-P6 folded PIN: the result framed, a link to the notes', () {
    const outer = (
      name: '466×678',
      size: Size(466, 678),
      padding: EdgeInsets.only(right: 91, bottom: 21),
    );
    for (final style in AppStyle.values) {
      testWidgets('${style.name} folded 466×678', (tester) async {
        _setWindow(tester, outer);
        await _pumpScreen(tester, style);
        await _tapId(tester, 'tab_pin');
        final l = _l(tester);
        // The result card: framed in the accent in Night Glass only.
        final result = find.ancestor(
            of: byId('pin_shift_output'), matching: find.byType(ContentCard));
        final card = tester.widget<ContentCard>(result.first);
        final cs = Theme.of(tester.element(result.first)).colorScheme;
        if (style == AppStyle.nightGlass) {
          expect(card.borderColor, cs.primary.withValues(alpha: 0.35));
        } else {
          expect(card.borderColor, isNull);
        }
        // The link, and where it goes.
        final link = byId('pin_shift_more');
        expect(link, findsOneWidget);
        expect(
            find.descendant(of: link, matching: find.text(l.pinShiftMoreLink)),
            findsOneWidget);
        await tester.ensureVisible(link);
        await tester.pump();
        await tester
            .tap(find.descendant(of: link, matching: find.byType(TextButton)));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final settings =
            tester.getRect(find.text('4 · ${l.pinShiftSectionSettings}'));
        expect(settings.top, lessThan(outer.size.height / 2),
            reason: 'scrolled to the settings card');
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('a tall phone (not dense): neither', (tester) async {
      _setWindow(tester, _phone);
      await _pumpScreen(tester, AppStyle.nightGlass);
      await _tapId(tester, 'tab_pin');
      expect(byId('pin_shift_more'), findsNothing);
      final card = tester.widget<ContentCard>(find
          .ancestor(
              of: byId('pin_shift_output'), matching: find.byType(ContentCard))
          .first);
      expect(card.borderColor, isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('FIN-P7 History on two panes: nothing to approve beside it', () {
    for (final style in AppStyle.values) {
      for (final window in [_inner, _innerPortrait]) {
        testWidgets('${style.name} ${window.name}', (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, style);
          expect(byId('btn_approve'), findsWidgets);
          await _tapId(tester, 'tab_history');
          expect(byId('verify_history_placeholder'), findsOneWidget);
          expect(byId('btn_approve'), findsNothing);
          expect(byId('btn_deny'), findsNothing);
          expect(find.byType(VerifyPane), findsNothing);
          // Back on Pending: the request again.
          await _tapId(tester, 'tab_pending');
          expect(byId('verify_history_placeholder'), findsNothing);
          expect(byId('btn_approve'), findsWidgets);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-P8 the Settings panel header: a hairline once scrolled', () {
    for (final style in AppStyle.values) {
      testWidgets(style.name, (tester) async {
        _setWindow(tester, _inner);
        await _pumpScreen(tester, style);
        await _tapId(tester, 'btn_open_settings');
        Color rule() => (tester
                .widget<DecoratedBox>(find.byKey(settingsHeaderKey))
                .decoration as BoxDecoration)
            .border!
            .bottom
            .color;
        expect(rule().a, 0, reason: 'at the top: no line');
        await tester.drag(
            find.descendant(
                of: byId('settings_panel'), matching: find.byType(Scrollable)),
            const Offset(0, -200));
        await tester.pump();
        expect(
            rule(),
            AppTokens.of(tester.element(byId('settings_panel')))
                .palette
                .panelHairline);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('FIN-P9 Console details', () {
    for (final style in AppStyle.values) {
      testWidgets('${style.name}: switches on iOS', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.dark, style: style)
              .copyWith(platform: TargetPlatform.iOS),
          home: Scaffold(
            body: PinSwitchRow(
              identifier: 'x',
              label: 'Switch',
              value: true,
              onChanged: (_) {},
            ),
          ),
        ));
        final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
        final cs = tokensFor(style, Brightness.dark).colorScheme;
        if (style == AppStyle.console) {
          expect(tile.activeTrackColor, cs.onSurface,
              reason: 'ink, not the iOS green');
        } else {
          expect(tile.activeTrackColor, isNull, reason: 'the system switch');
        }
      });
    }

    testWidgets('402×874 ×2: the mono title grows at most 1.6×, untracked',
        (tester) async {
      _setWindow(tester, _phone, scale: 2);
      await _pumpScreen(tester, AppStyle.console);
      final l = _l(tester);
      final paragraph = tester.renderObject<RenderParagraph>(find
          .descendant(
              of: find.byType(GlassTopBar),
              matching: find.byWidgetPredicate((w) =>
                  w is RichText &&
                  w.text.toPlainText() == l.authRequestsTitle.toUpperCase()))
          .first);
      expect(paragraph.textScaler.scale(10), moreOrLessEquals(16));
      final t = tokensFor(AppStyle.console, Brightness.dark);
      expect(paragraph.text.style!.letterSpacing, isNot(t.text.labelTracking));
      await tester.pumpWidget(const SizedBox());
    });

    // (The unfolded Duo: with the test font, a glyph 1 em wide, a phone's
    // title slot cannot hold the words at any size the tabs have; the
    // real-font previews check the phone.)
    for (final window in [_inner]) {
      testWidgets(
          '${window.name} ×2: the mono title is never smaller than '
          'the tabs', (tester) async {
        _setWindow(tester, window, scale: 2);
        await _pumpScreen(tester, AppStyle.console);
        final l = _l(tester);
        double rendered(Finder text) {
          final rich = find.descendant(
              of: text, matching: find.byType(RichText), matchRoot: true);
          final paragraph = tester.renderObject<RenderParagraph>(rich.first);
          final shown = tester.getRect(rich.first);
          final style = paragraph.text.style!;
          // Font size on screen: the style's, scaled by the text scaler and
          // by any FittedBox around it.
          return paragraph.textScaler.scale(style.fontSize!) *
              shown.height /
              paragraph.size.height;
        }

        final title = find.descendant(
            of: find.byType(GlassTopBar),
            matching: find.text(l.authRequestsTitle.toUpperCase()));
        final tab = find.descendant(
            of: byId('tab_vault'),
            matching: find.text(l.vaultTab.toUpperCase()));
        expect(rendered(title), greaterThanOrEqualTo(rendered(tab) - 0.01));
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final style in AppStyle.values) {
      for (final window in [_phone, _inner]) {
        testWidgets('${style.name} ${window.name}: History', (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, style);
          await _tapId(tester, 'tab_history');
          final table = style == AppStyle.console;
          expect(byId('history_table_header'),
              table ? findsOneWidget : findsNothing);
          expect(find.byType(HistoryTableRow),
              table ? findsWidgets : findsNothing);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  group('FIN-P10 Daylight phrase: balanced lines, never a lone word', () {
    test('the split', () {
      final words = 'ocean mountain river cloud fox'.split(' ');
      String lines(Set<int> b) => [
            for (var i = 0; i < words.length; i++)
              (i > 0 ? (b.contains(i) ? '|' : ' ') : '') + words[i],
          ].join();
      // Room for all: one line.
      expect(balancedLines(words, (_) => true), isEmpty);
      // Room for three words a line: 3 + 2.
      expect(lines(balancedLines(words, (l) => l.split(' ').length <= 3)),
          'ocean mountain river|cloud fox');
      // Room for 14 letters: 2 + 3 when 3 + 2 does not fit.
      expect(lines(balancedLines(words, (l) => l.length <= 15)),
          'ocean mountain|river cloud fox');
      // Room for two: 2 + 1 + 2, the last line never alone.
      expect(lines(balancedLines(words, (l) => l.split(' ').length <= 2)),
          'ocean mountain|river|cloud fox');
    });

    for (final (width, scale) in [(300.0, 1.0), (420.0, 1.0), (420.0, 2.0)]) {
      testWidgets('$width pt ×$scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light, style: AppStyle.daylight),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: const FingerprintPhrase.hero(
                    phrase: 'ocean-mountain-river-cloud-fox', fontSize: 20),
              ),
            ),
          ),
        ));
        final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
            of: find.byKey(FingerprintPhrase.tileKey(0)),
            matching: find.byType(RichText),
            matchRoot: true));
        final text = paragraph.text.toPlainText();
        final painter = TextPainter(
          text: paragraph.text,
          textDirection: TextDirection.ltr,
          textScaler: paragraph.textScaler,
        )..layout(maxWidth: paragraph.size.width);
        addTearDown(painter.dispose);
        final lines = painter.computeLineMetrics();
        // One line, or a word a line (no two words fit side by side with
        // the test font): nothing to balance.
        if (lines.length == 1 || lines.length == 5) return;
        // The forced lines are the lines (none wraps again) …
        expect(lines, hasLength(text.split('\n').length));
        // … and the last one holds more than one word.
        expect(text.split('\n').last.split(' ').length, greaterThan(1));
      });
    }
  });
}
