// Menus and panels on the iPhone Duo, driven through the real requests
// screen in the app's frame with the native bridge mocked exactly as the
// device reports it (owner feedback on the TestFlight alpha: "a bug entering
// the menu on the unfolded display").
//
// Device geometry (TestFlight 1.2.0 (41), real iPhone Duo): inner display
// 669 × 951 pt in portrait, 951 × 669 in landscape; the bridge reports the
// fold (40 pt at the centre line) and, in landscape, a vertical system bar
// of ~84 pt on one edge. Outer display 466 × 678 with a ~91 pt bar on the
// right.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/layout/panes.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/pin_tools/pin_shift.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/glass_side_rail.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';
import 'package:vault_approver/widgets/verify_pane.dart';
import 'package:vault_approver/theme/app_tokens.dart';

import 'pin/pin_harness.dart';

/// A window and what the bridge reports for it.
typedef _Scene = ({
  String name,
  Size size,
  EdgeInsets padding,
  _Bridge bridge,
  String edge,
  Rect? fold,
});

enum _Bridge { none, reports }

const _landscapeFold = Rect.fromLTWH(455.5, 0, 40, 669);
const _portraitFold = Rect.fromLTWH(0, 455.5, 669, 40);

const List<_Scene> _scenes = [
  (
    name: '951×669 no bridge',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    bridge: _Bridge.none,
    edge: 'unspecified',
    fold: null,
  ),
  (
    name: '951×669 fold, flat',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    bridge: _Bridge.reports,
    edge: 'unspecified',
    fold: _landscapeFold,
  ),
  (
    name: '951×669 fold + bar trailing',
    size: Size(951, 669),
    padding: EdgeInsets.only(right: 84, bottom: 21),
    bridge: _Bridge.reports,
    edge: 'trailing',
    fold: _landscapeFold,
  ),
  (
    name: '951×669 fold + bar leading',
    size: Size(951, 669),
    padding: EdgeInsets.only(left: 84, bottom: 21),
    bridge: _Bridge.reports,
    edge: 'leading',
    fold: _landscapeFold,
  ),
  (
    name: '669×951 no bridge',
    size: Size(669, 951),
    padding: EdgeInsets.only(top: 59, bottom: 21),
    bridge: _Bridge.none,
    edge: 'unspecified',
    fold: null,
  ),
  (
    name: '669×951 fold, flat',
    size: Size(669, 951),
    padding: EdgeInsets.only(top: 59, bottom: 21),
    bridge: _Bridge.reports,
    edge: 'unspecified',
    fold: _portraitFold,
  ),
  (
    name: '466×678 bar trailing',
    size: Size(466, 678),
    padding: EdgeInsets.only(right: 91, bottom: 21),
    bridge: _Bridge.reports,
    edge: 'trailing',
    fold: null,
  ),
];

const _duo = MethodChannel(DuoGeometryService.channelName);
const _codec = StandardMethodCodec();

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Map<String, Object?> _report(_Scene s, {int seq = 1}) => {
      'seq': seq,
      'hinge': s.fold == null ? 'none' : 'fullyOpen',
      'division': [
        if (s.fold case final fold?)
          {
            'x': fold.left,
            'y': fold.top,
            'width': fold.width,
            'height': fold.height,
            'active': false,
          },
      ],
      'occlusion': const [],
      'verticalBarEdge': s.edge,
      'layoutDirection': 'ltr',
      'reduceTransparency': false,
      'window': [s.size.width, s.size.height],
    };

/// A pushed `state` call from the native side.
Future<void> _push(Map<String, Object?> report) =>
    _messenger.handlePlatformMessage(DuoGeometryService.channelName,
        _codec.encodeMethodCall(MethodCall('state', report)), (_) {});

void _setWindow(WidgetTester tester, _Scene s) {
  tester.view.physicalSize = s.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: s.padding.left * 3,
    top: s.padding.top * 3,
    right: s.padding.right * 3,
    bottom: s.padding.bottom * 3,
  );
  addTearDown(tester.view.reset);
}

Future<void> _pump(
  WidgetTester tester,
  _Scene s, {
  Locale locale = const Locale('en'),
  Widget home = const RequestsScreen(),
  List<Override> overrides = const [],
  ThemeMode themeMode = ThemeMode.dark,
  bool reduceTransparency = false,
}) async {
  _setWindow(tester, s);
  mockPrivacyChannel(tester);
  DuoGeometryService? service;
  if (s.bridge == _Bridge.reports) {
    _messenger.setMockMethodCallHandler(
        _duo,
        (call) async => call.method == 'start'
            ? {..._report(s), 'reduceTransparency': reduceTransparency}
            : null);
    addTearDown(() => _messenger.setMockMethodCallHandler(_duo, null));
    service = DuoGeometryService(supported: true);
    addTearDown(service.dispose);
    await service.start();
  }
  final settings = SettingsService(await SharedPreferences.getInstance());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(settings),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      duoGeometryServiceProvider
          .overrideWithValue(service ?? DuoGeometryService(supported: false)),
      ...overrides,
    ],
    // The app's language follows Settings › Language, as in App.
    child: Consumer(
        builder: (context, ref, _) => MaterialApp(
              debugShowCheckedModeBanner: false,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: ref.watch(localeProvider) ?? locale,
              themeMode: themeMode,
              theme: appTheme(Brightness.light),
              darkTheme: appTheme(Brightness.dark),
              builder: (context, child) =>
                  AppFrame(duoGeometry: service?.geometry, child: child!),
              home: home,
            )),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

Finder get _panel => byId('settings_panel');
Finder get _rail => find.byKey(GlassSideRail.panelKey);

AdaptiveLayout _layout(WidgetTester tester) =>
    AdaptiveScope.of(tester.element(find.byType(RequestsScreen)));

/// Opens Settings the way a user does: the top bar's ⚙, or the rail's
/// Settings (through "More" when it went there).
Future<void> _openSettings(WidgetTester tester) async {
  final buttons = byId('btn_open_settings').hitTestable();
  if (buttons.evaluate().isNotEmpty) {
    await tester.tap(buttons.first);
  } else {
    await tester.tap(byId(GlassSideRail.moreId).hitTestable().first);
    await _settle(tester);
    await tester.tap(byId('btn_open_settings').hitTestable().first);
  }
  await _settle(tester);
}

/// The panel is on screen, usable, inside the safe area, clear of the fold
/// and of the rail, on the second pane's side.
void _expectPanel(WidgetTester tester, _Scene s, {bool rtl = false}) {
  expect(_panel, findsOneWidget);
  final panel = tester.getRect(_panel);
  final layout = _layout(tester);
  final safe = layout.contentPadding.deflateRect(Offset.zero & s.size);
  expect(panel.width, greaterThanOrEqualTo(280), reason: '$panel');
  expect(panel.height, greaterThanOrEqualTo(280), reason: '$panel');
  expect(safe.inflate(0.01).contains(panel.topLeft), isTrue,
      reason: '$panel in $safe');
  expect(safe.inflate(0.01).contains(panel.bottomRight), isTrue,
      reason: '$panel in $safe');
  if (layout.isSplit) {
    final (start, end) = seamBand(layout);
    final band = layout.tier == LayoutTier.splitVertical
        ? Rect.fromLTRB(start, 0, end, s.size.height)
        : Rect.fromLTRB(0, start, s.size.width, end);
    expect(panel.overlaps(band), isFalse, reason: '$panel vs fold $band');
    final (first, second) = paneRegions(layout, s.size);
    final side =
        layout.tier == LayoutTier.splitVertical && rtl ? first : second;
    expect(side.inflate(0.01).contains(panel.center), isTrue,
        reason: '$panel on $side');
  }
  if (_rail.evaluate().isNotEmpty) {
    expect(panel.overlaps(tester.getRect(_rail)), isFalse,
        reason: 'under the rail');
  }
  // It is painted: inside the box of the Stack that places it (a Stack
  // clips what it positions outside itself, so a panel there is invisible).
  final stack = find.ancestor(of: _panel, matching: find.byType(Stack)).first;
  expect(tester.getRect(stack).inflate(0.01).contains(panel.topLeft), isTrue,
      reason: '$panel outside its page ${tester.getRect(stack)}');
  expect(
      tester.getRect(stack).inflate(0.01).contains(panel.bottomRight), isTrue,
      reason: '$panel outside its page ${tester.getRect(stack)}');
  // It takes its own taps (not the barrier behind it), and its controls
  // answer them.
  final hit = tester.hitTestOnBinding(panel.center);
  final panelBox = tester.renderObject(_panel);
  expect(hit.path.any((e) => identical(e.target, panelBox)), isTrue,
      reason: 'a tap on the panel does not reach it');
  expect(byId('btn_close_settings').hitTestable(), findsOneWidget);
}

void main() {
  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  group('Settings opens where it should, and closes', () {
    for (final s in _scenes) {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        testWidgets('${s.name}, ${locale.languageCode}', (tester) async {
          await _pump(tester, s, locale: locale);
          await _openSettings(tester);
          if (_layout(tester).isCompact) {
            expect(find.byType(DraggableScrollableSheet), findsOneWidget);
          } else {
            _expectPanel(tester, s, rtl: locale.languageCode == 'ar');
            // Close button.
            await tester.tap(byId('btn_close_settings').hitTestable().first);
            await _settle(tester);
            expect(_panel, findsNothing);
            // Reopen, close with Escape.
            await _openSettings(tester);
            _expectPanel(tester, s, rtl: locale.languageCode == 'ar');
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester);
            expect(_panel, findsNothing);
            // Reopen, close with the scrim (the first pane).
            await _openSettings(tester);
            final panel = tester.getRect(_panel);
            final layout = _layout(tester);
            final (first, second) = paneRegions(layout, s.size);
            final away = layout.tier == LayoutTier.splitVertical &&
                    locale.languageCode == 'ar'
                ? second
                : first;
            expect(away.overlaps(panel), isFalse);
            await tester.tapAt(away.center);
            await _settle(tester);
            expect(_panel, findsNothing);
            // Reopen, back (system back / swipe).
            await _openSettings(tester);
            await tester.binding.handlePopRoute();
            await _settle(tester);
            expect(_panel, findsNothing);
          }
          expect(tester.takeException(), isNull);
          await _unmount(tester);
        });
      }
    }
  });
  group('while Settings is open', () {
    final land = _scenes[2]; // 951×669 fold + bar trailing
    final port = _scenes[5]; // 669×951 fold
    final outer = _scenes[6]; // 466×678 bar trailing

    testWidgets('rotate, then fold: it follows the window and still closes',
        (tester) async {
      await _pump(tester, land);
      await _openSettings(tester);
      _expectPanel(tester, land);

      _setWindow(tester, port);
      await _push(_report(port, seq: 2));
      await _settle(tester);
      _expectPanel(tester, port);

      _setWindow(tester, outer);
      await _push(_report(outer, seq: 3));
      await _settle(tester);
      expect(_panel, findsOneWidget);
      final panel = tester.getRect(_panel);
      final safe =
          _layout(tester).contentPadding.deflateRect(Offset.zero & outer.size);
      expect(safe.inflate(0.01).contains(panel.topLeft), isTrue,
          reason: '$panel in $safe');
      expect(safe.inflate(0.01).contains(panel.bottomRight), isTrue,
          reason: '$panel in $safe');
      expect(panel.overlaps(tester.getRect(_rail)), isFalse);
      await tester.tap(byId('btn_close_settings').hitTestable().first);
      await _settle(tester);
      expect(_panel, findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('switching to Arabic moves it to the leading pane',
        (tester) async {
      await _pump(tester, land);
      await _openSettings(tester);
      final arabic = find.text('العربية');
      await tester.ensureVisible(arabic);
      await tester.pump();
      await tester.tap(arabic);
      await _settle(tester);
      _expectPanel(tester, land, rtl: true);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('a selected request and the decision guard survive it',
        (tester) async {
      await _pump(tester, land);
      await tester.tap(byId('btn_add_demo'));
      await _settle(tester);
      await tester.tap(byId('request_row_1'));
      // Within the 500 ms guard.
      await tester.pump(const Duration(milliseconds: 100));
      await _openSettings(tester);
      _expectPanel(tester, land);
      final (first, _) = paneRegions(_layout(tester), land.size);
      await tester.tapAt(first.center);
      await _settle(tester);
      expect(_panel, findsNothing);
      final rows = tester.widgetList<RequestRow>(find.byType(RequestRow));
      expect([for (final r in rows) r.selected], [false, true]);
      expect(byId('btn_approve').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('rail "More" menu', () {
    for (final s in [_scenes[2], _scenes[3], _scenes[6]]) {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        testWidgets('${s.name}, keyboard up, ${locale.languageCode}',
            (tester) async {
          await _pump(tester, s, locale: locale);
          // A raised keyboard (PIN fields) shortens the rail: Settings
          // moves into "More".
          tester.view.viewInsets = const FakeViewPadding(bottom: 330 * 3.0);
          await _settle(tester);
          final more = byId(GlassSideRail.moreId).hitTestable();
          expect(more, findsOneWidget);
          await tester.tap(more);
          await _settle(tester);
          final item = byId('btn_open_settings').hitTestable();
          expect(item, findsOneWidget);
          final menu = tester.getRect(find.byType(PopupMenuItem<int>).first);
          final layout = _layout(tester);
          final safe = layout.padding.deflateRect(Offset.zero & s.size);
          expect(safe.inflate(0.01).contains(menu.topLeft), isTrue,
              reason: '$menu in $safe');
          expect(safe.inflate(0.01).contains(menu.bottomRight), isTrue,
              reason: '$menu in $safe');
          if (layout.isSplit) {
            final (start, end) = seamBand(layout);
            expect(menu.right <= start || menu.left >= end, isTrue,
                reason: '$menu across the fold');
          }
          // Escape closes the menu, nothing else.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester);
          expect(find.byType(PopupMenuItem<int>), findsNothing);
          // Reopen and choose Settings.
          await tester.tap(more);
          await _settle(tester);
          await tester.tap(byId('btn_open_settings').hitTestable().first);
          await _settle(tester);
          expect(find.byType(PopupMenuItem<int>), findsNothing);
          expect(
              _panel.evaluate().length +
                  find.byType(DraggableScrollableSheet).evaluate().length,
              1);
          tester.view.resetViewInsets();
          await _settle(tester);
          if (layout.isSplit) {
            _expectPanel(tester, s, rtl: locale.languageCode == 'ar');
          }
          expect(tester.takeException(), isNull);
          await _unmount(tester);
        });
      }
    }
  });

  group('lock screen: Unlock off the fold', () {
    for (final s in [_scenes[1], _scenes[2], _scenes[5], _scenes[6]]) {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        testWidgets('${s.name}, ${locale.languageCode}', (tester) async {
          await _pump(tester, s,
              locale: locale,
              home: const UnlockShell(locked: true, child: LockSkeleton()));
          await _settle(tester);
          // Unlock, or Log out where the key is gone (the demo has none).
          final button = byId('btn_unlock').evaluate().isNotEmpty
              ? byId('btn_unlock')
              : byId('btn_lock_logout');
          final unlock = tester.getRect(button);
          // The status line under the icon (Locked / key missing).
          final label = tester.getRect(find
              .descendant(
                  of: find.byType(UnlockShell), matching: find.byType(Text))
              .first);
          final layout =
              AdaptiveScope.of(tester.element(find.byType(UnlockShell)));
          final safe = layout.contentPadding.deflateRect(Offset.zero & s.size);
          for (final r in [unlock, label]) {
            expect(safe.inflate(0.01).contains(r.topLeft), isTrue);
            expect(safe.inflate(0.01).contains(r.bottomRight), isTrue);
          }
          if (layout.isSplit) {
            final (start, end) = seamBand(layout);
            final vertical = layout.tier == LayoutTier.splitVertical;
            for (final r in [unlock, label]) {
              final a = vertical ? r.left : r.top;
              final b = vertical ? r.right : r.bottom;
              expect(b <= start || a >= end, isTrue,
                  reason: '$r on the fold $start…$end');
            }
            // On the decision side: Verify's (trailing) pane, the lower one
            // stacked.
            final (first, second) = paneRegions(layout, s.size);
            final side =
                vertical && locale.languageCode == 'ar' ? first : second;
            expect(side.contains(unlock.center), isTrue);
          } else {
            expect(unlock.center.dx, moreOrLessEquals(s.size.width / 2));
          }
          expect(button.hitTestable(), findsOneWidget);
          await _unmount(tester);
        });
      }
    }
  });

  group('empty Vault side by side', () {
    for (final s in [_scenes[0], _scenes[2], _scenes[3]]) {
      for (final demo in [true, false]) {
        testWidgets(
            '${s.name}${demo ? ', demo (+ button)' : ''}: both '
            'placeholders on one centre line', (tester) async {
          demoRuntime.value = demo;
          await _pump(tester, s, overrides: [
            authRequestsProvider.overrideWith(() => _NoRequests()),
          ]);
          await _settle(tester);
          final list = tester.getRect(find
              .ancestor(
                  of: find.byIcon(Icons.check_circle_outline),
                  matching: find.byType(Column))
              .first);
          final verify = tester.getRect(find
              .ancestor(
                  of: find.byIcon(Icons.fingerprint),
                  matching: find.byType(Column))
              .first);
          expect(verify.center.dy, moreOrLessEquals(list.center.dy, epsilon: 1),
              reason: 'list $list, verify $verify');
          await _unmount(tester);
        });
      }
    }
  });
  group('Settings panel is opaque', () {
    // Owner feedback: the glass let the blue Approve button behind the panel
    // read through as a blurred blob (at "Lock timeout", worst in light).
    final land = _scenes[2]; // 951×669 fold + bar trailing
    final port = _scenes[5]; // 669×951 fold
    for (final s in [land, port]) {
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final solid in const [false, true]) {
          final name = '${s.name}, ${mode.name}'
              '${solid ? ', Reduce Transparency' : ''}';
          testWidgets(name, (tester) async {
            await _pump(tester, s, themeMode: mode, reduceTransparency: solid);
            await _openSettings(tester);
            _expectPanel(tester, s);
            final backing = find.descendant(
                of: _panel, matching: find.byKey(settingsPanelBackingKey));
            expect(backing, findsOneWidget);
            // It fills the whole panel.
            expect(tester.getRect(backing), tester.getRect(_panel));
            final decoration = tester.widget<DecoratedBox>(backing).decoration;
            final color = (decoration as ShapeDecoration).color!;
            expect(color.a, greaterThanOrEqualTo(0.94), reason: '$color');
            // The theme's own panel tint, not a foreign colour.
            final brightness =
                mode == ThemeMode.light ? Brightness.light : Brightness.dark;
            expect(
                color.withValues(alpha: 1),
                solidChromeColor(tokensFor(AppStyle.nightGlass, brightness)
                    .chrome
                    .overlayGlass));
            expect(_layout(tester).reduceTransparency, solid);
            if (solid) {
              // Reduce Transparency: the surface under it is fully opaque.
              final surface = find.ancestor(
                  of: backing,
                  matching: find.byWidgetPredicate((w) =>
                      w is DecoratedBox &&
                      w.decoration is ShapeDecoration &&
                      (w.decoration as ShapeDecoration).color?.a == 1));
              expect(surface, findsOneWidget);
            }
            expect(tester.takeException(), isNull);
            await _unmount(tester);
          });
        }
      }
    }
  });
  group('DEMO_TAB (screenshot builds)', () {
    test('only in a compile-time demo build, only known names', () {
      expect(demoStartTabFor('settings', demo: true), DemoStartTab.settings);
      expect(demoStartTabFor(' PIN ', demo: true), DemoStartTab.pin);
      expect(demoStartTabFor('history', demo: true), DemoStartTab.history);
      expect(demoStartTabFor('vault', demo: true), DemoStartTab.vault);
      expect(demoStartTabFor('', demo: true), isNull);
      expect(demoStartTabFor('nope', demo: true), isNull);
      expect(demoStartTabFor('settings', demo: false), isNull);
      // This test run is no demo build.
      expect(demoStartTab, isNull);
    });

    for (final s in [_scenes[2], _scenes[5], _scenes[6]]) {
      for (final tab in DemoStartTab.values) {
        testWidgets('${s.name}: ${tab.name}', (tester) async {
          await _pump(tester, s, overrides: [
            demoStartTabProvider.overrideWith((ref) => tab),
          ]);
          await _settle(tester);
          final l =
              AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;
          final compact = _layout(tester).isCompact;
          final settingsOpen =
              (compact ? find.byType(DraggableScrollableSheet) : _panel)
                  .evaluate()
                  .isNotEmpty;
          expect(settingsOpen, tab == DemoStartTab.settings);
          if (tab == DemoStartTab.settings && !compact) _expectPanel(tester, s);
          expect(find.text(l.pinTitle).evaluate().isNotEmpty,
              tab == DemoStartTab.pin);
          expect(
              find.text(l.noHistoryYet).evaluate().isNotEmpty ||
                  find.textContaining('apple-sand').evaluate().isNotEmpty,
              tab == DemoStartTab.history);
          // Taken once.
          final container = ProviderScope.containerOf(
              tester.element(find.byType(RequestsScreen)));
          expect(container.read(demoStartTabProvider), isNull);
          expect(tester.takeException(), isNull);
          await _unmount(tester);
        });
      }
    }

    // DEMO_TAB=pin + DEMO_PIN=fill: the filled PIN Shift tool with its
    // result, without any typing.
    for (final s in [_scenes[2], _scenes[5], _scenes[6]]) {
      testWidgets('${s.name}: pin + DEMO_PIN=fill', (tester) async {
        await _pump(tester, s, overrides: [
          demoStartTabProvider.overrideWith((ref) => DemoStartTab.pin),
          pinDemoFillProvider.overrideWithValue(true),
        ]);
        await _settle(tester);
        expect(byId('pin_shift_view'), findsOneWidget);
        final digits = tester
            .widgetList<Text>(find.descendant(
                of: byId('pin_shift_output'), matching: find.byType(Text)))
            .map((t) => t.data ?? '')
            .join()
            .replaceAll(RegExp(r'[^0-9]'), '');
        expect(digits, shiftPin(kDemoShiftPin, kDemoShiftVector));
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      });
    }
  });
}

class _NoRequests extends AuthRequestsNotifier {
  @override
  Future<List<AuthRequest>> build() async => const [];

  @override
  void pause() {}

  @override
  void resume() {}
}
