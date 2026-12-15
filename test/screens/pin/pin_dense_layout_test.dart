// The PIN tools on short viewports (owner feedback 2026-12-15, the iPhone
// Duo's outer display): the dense layout puts every step of PIN Shift — the
// PIN, the vector and the whole output row of the result — on one screen,
// and with the keyboard up the field being edited and a sticky copy of the
// result stay visible above the keyboard and its Done pill.
//
// Geometry of the folded Duo (466 × 678 pt): with the bridge the system's
// vertical bar is a ~91 pt inset on the right holding the app's side rail,
// the top bar shrinks to its 52 pt title row; without the bridge the plan's
// estimate has a 54 pt top inset and the full 100 pt top bar.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_viewport.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/glass_side_rail.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';

import 'pin_harness.dart';

typedef _Window = ({
  String name,
  Size size,
  EdgeInsets padding,
  bool rail,
});

/// The outer display with the bridge: 375 pt of content, the system's
/// vertical bar (and the side rail) on the right, no top inset.
const _outerRail = (
  name: 'Duo outer 466×678 + rail',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
  rail: true,
);

/// The outer display without the bridge (the plan's estimate).
const _outerTop = (
  name: 'Duo outer 466×678, top inset 54',
  size: Size(466, 678),
  padding: EdgeInsets.only(top: 54, bottom: 21),
  rail: false,
);

/// An 874 pt iPhone: tall enough for the roomy layout.
const _tallPhone = (
  name: '402×874',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 62, bottom: 34),
  rail: false,
);

const _keyboardHeight = 291.0;

const _duo = MethodChannel(DuoGeometryService.channelName);

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

void _setWindow(WidgetTester tester, _Window w) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
  addTearDown(tester.view.reset);
}

/// Pumps the requests screen in the app's frame (with the Duo bridge
/// reporting the vertical bar for a [_Window.rail] window) and opens the
/// PIN tab.
Future<void> _openPin(
  WidgetTester tester,
  _Window window, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) async {
  _setWindow(tester, window);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  mockPrivacyChannel(tester);
  DuoGeometryService? service;
  if (window.rail) {
    _messenger.setMockMethodCallHandler(
      _duo,
      (call) async => call.method == 'start'
          ? {
              'seq': 1,
              'hinge': 'closed',
              'division': const [],
              'occlusion': const [],
              'verticalBarEdge': 'trailing',
              'layoutDirection': 'ltr',
              'reduceTransparency': false,
              'window': [window.size.width, window.size.height],
            }
          : null,
    );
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
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode: ThemeMode.dark,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: service?.geometry, child: child!),
      home: const RequestsScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
  if (window.rail) {
    // The bridge's report really put the rail there.
    expect(find.byKey(GlassSideRail.panelKey), findsOneWidget);
  }
  await tester.tap(byId('tab_pin').first);
  await _settle(tester);
  // The saved vectors (none in the demo) are read on a real event loop.
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await _settle(tester);
  expect(byId('pin_shift_vector_loading'), findsNothing);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Shows the software keyboard for the field [id], like the platform does:
/// focus, then the view's bottom inset.
Future<void> _keyboardFor(WidgetTester tester, String id) async {
  await tester.showKeyboard(fieldById(id));
  tester.view.viewInsets = const FakeViewPadding(bottom: _keyboardHeight * 3);
  await _settle(tester);
}

Future<void> _keyboardDown(WidgetTester tester) async {
  tester.view.viewInsets = FakeViewPadding.zero;
  FocusManager.instance.primaryFocus?.unfocus();
  await _settle(tester);
}

/// Where content is visible: under the top bar, above the home indicator.
Rect _visibleArea(WidgetTester tester, _Window window) {
  final bar = tester.getRect(find.byType(GlassTopBar));
  return Rect.fromLTRB(0, bar.bottom, window.size.width,
      window.size.height - window.padding.bottom);
}

void _expectInside(WidgetTester tester, Finder finder, Rect area, String what) {
  expect(finder, findsOneWidget, reason: what);
  final rect = tester.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(area.top - 0.5),
      reason: '$what starts under the top bar ($rect, visible $area)');
  expect(rect.bottom, lessThanOrEqualTo(area.bottom + 0.5),
      reason: '$what ends on screen ($rect, visible $area)');
}

double _scrolled(WidgetTester tester) =>
    tester.state<ScrollableState>(_list).position.pixels;

/// Collects layout overflows instead of failing at the first one.
Future<List<String>> _overflowsDuring(Future<void> Function() body) async {
  final overflows = <String>[];
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      overflows.add(text.split('\n').first);
    } else {
      reportError!(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = reportError;
  }
  return overflows;
}

final _strip = byId(PinStickyResult.stripId);

/// The PIN section's own scroll view (around the tool).
final _list = find
    .ancestor(of: byId('pin_shift_view'), matching: find.byType(Scrollable))
    .first;
final _done = byId('btn_keyboard_done');

void main() {
  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  test('dense below 640 pt of content height, measured without the keyboard',
      () {
    // Duo outer display with the rail: 678 − 52 (title row) − 21.
    expect(
        PinViewportHost.isDense(const Size(466, 678),
            const EdgeInsets.only(top: 52), const EdgeInsets.only(bottom: 21)),
        isTrue);
    // iPhone 17 Pro (874 pt): 874 − 162 − 34 = 678.
    expect(
        PinViewportHost.isDense(const Size(402, 874),
            const EdgeInsets.only(top: 162), const EdgeInsets.only(bottom: 34)),
        isFalse);
    // The keyboard takes the padding, not the view padding: no switch.
    expect(
        PinViewportHost.isDense(const Size(402, 874),
            const EdgeInsets.only(top: 162), const EdgeInsets.only(bottom: 34)),
        PinViewportHost.isDense(
            const Size(402, 874),
            const EdgeInsets.only(top: 162, bottom: 34),
            const EdgeInsets.only(bottom: 34)));
  });

  for (final window in const [_outerRail, _outerTop]) {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      final tag = '${window.name}, ${locale.languageCode}';

      testWidgets(
          '$tag: PIN, vector and the whole output row fit without scrolling',
          (tester) async {
        await _openPin(tester, window, locale: locale);
        final l = l10n(tester);
        final area = _visibleArea(tester, window);

        void expectAllSteps(String state) {
          expect(_scrolled(tester), 0, reason: state);
          for (final (i, title) in [
            l.pinShiftSectionPin,
            l.pinShiftSectionVector,
            l.pinShiftSectionResult,
          ].indexed) {
            _expectInside(tester, find.text('${i + 1} · $title'), area,
                '$state: step ${i + 1} header');
          }
          _expectInside(
              tester, byId('pin_shift_output'), area, '$state: output row');
          // Nothing pinned while the result is in view.
          expect(_strip, findsNothing, reason: state);
        }

        expectAllSteps('empty');
        // The long save explanation is behind ⓘ, not in the flow.
        expect(find.text(l.pinShiftVectorSaveHelp), findsNothing);
        expect(byId('pin_shift_vector_save_info'), findsOneWidget);

        await tester.enterText(fieldById('pin_shift_pin'), '12345678');
        await tester.enterText(fieldById('pin_shift_vector'), '31415926');
        await _keyboardDown(tester);
        // Typing scrolled the fields into view; back to the top.
        tester.state<ScrollableState>(_list).position.jumpTo(0);
        await _settle(tester);
        expectAllSteps('derived');
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets(
          '$tag: keyboard up on the vector: the field and a sticky result '
          'above the keyboard and its Done pill', (tester) async {
        await _openPin(tester, window, locale: locale);
        await tester.enterText(fieldById('pin_shift_pin'), '12345678');
        await _keyboardFor(tester, 'pin_shift_vector');
        await tester.enterText(fieldById('pin_shift_vector'), '31415926');
        await _settle(tester);

        final keyboardTop = window.size.height - _keyboardHeight;
        final bar = tester.getRect(find.byType(GlassTopBar));
        expect(_done, findsOneWidget);
        final pill = tester.getRect(_done);
        expect(_strip, findsOneWidget,
            reason: 'the output row is under the keyboard');
        final strip = tester.getRect(_strip);
        final field = tester.getRect(byId('pin_shift_vector'));

        expect(strip.bottom, lessThanOrEqualTo(keyboardTop));
        expect(strip.top, greaterThanOrEqualTo(bar.bottom));
        expect(strip.overlaps(pill), isFalse,
            reason: 'strip $strip, Done pill $pill');
        expect(pill.bottom, lessThanOrEqualTo(keyboardTop));
        expect(field.top, greaterThanOrEqualTo(bar.bottom - 0.5),
            reason: 'the field is under the top bar: $field');
        expect(field.bottom, lessThanOrEqualTo(strip.top + 0.5),
            reason: 'field $field, strip $strip');
        expect(field.bottom, lessThanOrEqualTo(pill.top + 0.5),
            reason: 'field $field, Done pill $pill');
        // The strip holds the derived digits (1234 5678 + 3141 5926 =
        // 4375 0594), within the cards' column.
        expect(find.descendant(of: _strip, matching: find.text('7')),
            findsOneWidget);
        final field0 = tester.getRect(byId('pin_shift_vector'));
        expect(strip.left, greaterThanOrEqualTo(field0.left - 16.5));
        expect(strip.right, lessThanOrEqualTo(field0.right + 16.5));

        // A tap on it brings the full result into view; then it goes.
        await tester.tap(_strip);
        await _settle(tester);
        final output = tester.getRect(byId('pin_shift_output'));
        expect(output.top, greaterThanOrEqualTo(bar.bottom - 0.5));
        expect(output.bottom, lessThanOrEqualTo(keyboardTop));
        expect(_strip, findsNothing);

        await _keyboardDown(tester);
        await tester.pumpWidget(const SizedBox());
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('${window.name} ×$scale: no overflow, keyboard up or down',
          (tester) async {
        final overflows = await _overflowsDuring(() async {
          await _openPin(tester, window, textScale: scale);
          await tester.enterText(fieldById('pin_shift_pin'), '12345678');
          await _keyboardFor(tester, 'pin_shift_vector');
          await tester.enterText(fieldById('pin_shift_vector'), '3141592');
          await _settle(tester);
          await tester.enterText(fieldById('pin_shift_vector'), '31415926');
          await _settle(tester);
          await _keyboardDown(tester);
          for (final tool in const ['pin_tool_pin24', 'pin_tool_yubikey']) {
            await tester.tap(byId(tool));
            await _settle(tester);
            // Switching away asks before dropping typed values.
            if (byId('pin_tool_switch_confirm').evaluate().isNotEmpty) {
              await tester.tap(byId('pin_tool_switch_confirm'));
              await _settle(tester);
            }
          }
          await tester.pumpWidget(const SizedBox());
        });
        expect(overflows, isEmpty);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }

  testWidgets('dense: ⓘ explains saving in a dialog', (tester) async {
    await _openPin(tester, _outerRail);
    final l = l10n(tester);
    await tester.tap(byId('pin_shift_vector_save_info'));
    await _settle(tester);
    expect(find.text(l.pinShiftVectorSaveHelp), findsOneWidget);
    await tester.tap(byId('pin_shift_vector_save_info_ok'));
    await _settle(tester);
    expect(find.text(l.pinShiftVectorSaveHelp), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tall phone keeps the roomy layout', (tester) async {
    await _openPin(tester, _tallPhone);
    final l = l10n(tester);
    expect(find.text(l.pinShiftVectorSaveHelp), findsOneWidget);
    expect(byId('pin_shift_vector_save_info'), findsNothing);
    expect(find.text(l.pinShiftFieldBaseHelp(8)), findsOneWidget);
    expect(find.text(l.pinShiftDigitsCount(8)), findsNothing);
    expect(_strip, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dense, scrolled past the result: the strip pins it',
      (tester) async {
    await _openPin(tester, _outerRail);
    expect(_strip, findsNothing);
    await tester.drag(_list, const Offset(0, -700));
    await _settle(tester);
    expect(tester.getRect(byId('pin_shift_output')).bottom,
        lessThan(tester.getRect(find.byType(GlassTopBar)).bottom));
    expect(_strip, findsOneWidget);
    final strip = tester.getRect(_strip);
    expect(strip.bottom, lessThanOrEqualTo(678 - 21));
    await tester.pumpWidget(const SizedBox());
  });
}
