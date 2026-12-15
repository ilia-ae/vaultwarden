// The iPhone Duo's side rail (plan DUO-31, DUO-68) and the opaque chrome of
// DUO-33, driven through a mocked DuoChannel exactly as the native side
// reports them.
//
// Outer display geometry, from the Duo simulator (2026-12-12): the window
// is the whole 466 × 678 pt display (the app's background, grain included,
// continues under the system's bar), its content 375 pt wide: the system
// puts the clock and battery into a vertical bar on the right, a ~91 pt
// safe-area inset, with no top inset. Until the bridge reports that bar
// (`verticalBarEdge`), the app must look exactly as without the bridge.
import 'dart:ui' as ui;
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/auth_request_card.dart';
import 'package:vault_approver/widgets/glass_side_rail.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';
import 'package:vault_approver/theme/app_tokens.dart';

import 'pin/pin_harness.dart';

typedef _Window = ({String name, Size size, EdgeInsets padding});

/// The outer display as the simulator shows it: 375 pt of content and the
/// system's ~91 pt vertical bar on the right, no top inset.
const _outerSim = (
  name: 'Duo outer 466×678 (375 pt + 91 pt bar)',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
);

/// The plan's earlier estimate (top inset, no bar), kept until DUO-04
/// measures the device.
const _outerEstimate = (
  name: 'Duo outer 466×678 (top inset)',
  size: Size(466, 678),
  padding: EdgeInsets.only(top: 54, bottom: 21),
);

const _outerLandscape = (
  name: 'Duo outer 678×466',
  size: Size(678, 466),
  padding: EdgeInsets.only(right: 84, bottom: 21),
);

const _innerLandscape = (
  name: 'Duo inner 951×669',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 21),
);

/// A bar the window does not leave room for (no inset): the rail takes a
/// column of its own.
const _noInset = (
  name: '375×678 without an inset',
  size: Size(375, 678),
  padding: EdgeInsets.only(bottom: 21),
);

const _duo = MethodChannel(DuoGeometryService.channelName);
const _codec = StandardMethodCodec();

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// A native report, as `DuoChannel.report` builds it.
Map<String, Object?> _report({
  int seq = 1,
  String edge = 'unspecified',
  String direction = 'ltr',
  List<Rect> cameras = const [],
  Rect? fold,
  String hinge = 'none',
  bool reduceTransparency = false,
  Size window = const Size(466, 678),
}) =>
    {
      'seq': seq,
      'hinge': hinge,
      'division': [
        if (fold != null)
          {
            'x': fold.left,
            'y': fold.top,
            'width': fold.width,
            'height': fold.height,
            'active': hinge == 'partiallyOpen',
          },
      ],
      'occlusion': [
        for (final c in cameras)
          {
            'x': c.left,
            'y': c.top,
            'width': c.width,
            'height': c.height,
            'active': true,
          },
      ],
      'verticalBarEdge': edge,
      'layoutDirection': direction,
      'reduceTransparency': reduceTransparency,
      'window': [window.width, window.height],
    };

/// A pushed `state` call from the native side.
Future<void> _push(Map<String, Object?> report) =>
    _messenger.handlePlatformMessage(DuoGeometryService.channelName,
        _codec.encodeMethodCall(MethodCall('state', report)), (_) {});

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

/// How the app gets (or does not get) Duo reports.
enum _Bridge {
  /// No bridge at all (Android, the code before DUO-29).
  none,

  /// The native side answers `start` with null (iOS < 27.1).
  noDuoApis,

  /// The native side reports [_Harness.report].
  reports,
}

/// Starts a [DuoGeometryService] on the mocked channel and pumps the
/// requests screen in the app's frame, the way the App wires them.
Future<DuoGeometryService?> _pump(
  WidgetTester tester, {
  _Bridge bridge = _Bridge.reports,
  Map<String, Object?>? report,
  Locale locale = const Locale('en'),
  ThemeMode theme = ThemeMode.dark,
}) async {
  mockPrivacyChannel(tester);
  DuoGeometryService? service;
  if (bridge != _Bridge.none) {
    _messenger.setMockMethodCallHandler(
      _duo,
      (call) async => call.method == 'start' && bridge == _Bridge.reports
          ? report ?? _report()
          : null,
    );
    addTearDown(() => _messenger.setMockMethodCallHandler(_duo, null));
    service = DuoGeometryService(supported: true);
    addTearDown(service.dispose);
    await service.start();
  }
  final geometry = service?.geometry;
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
      themeMode: theme,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: geometry, child: child!),
      home: const RequestsScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  // The background's noise texture decodes on a real event loop.
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
  return service;
}

Future<void> _tapId(WidgetTester tester, String id) async {
  await tester.tap(byId(id).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Unmounts the tree inside the test (the PIN session's timers end with it).
Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

Finder get _panel => find.byKey(GlassSideRail.panelKey);

Rect _rect(WidgetTester tester, Finder f) => tester.getRect(f);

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

// --- The "nothing changed" proof: same signature as the compact baseline
// test (test/layout/compact_invariance_test.dart), compared run to run.

bool _paints(RenderObject o) {
  final type = o.runtimeType.toString();
  return o is RenderParagraph ||
      o is RenderDecoratedBox ||
      o is RenderPhysicalModel ||
      o is RenderPhysicalShape ||
      o is RenderCustomPaint ||
      o is RenderImage ||
      o is RenderEditable ||
      o is RenderClipRect ||
      o is RenderClipRRect ||
      o is RenderClipPath ||
      o is RenderBackdropFilter ||
      o is RenderOpacity ||
      type.contains('Glass') ||
      type.contains('Liquid');
}

String _signature(WidgetTester tester) {
  final lines = <String>[];
  void visit(RenderObject o) {
    if (o is RenderBox && o.hasSize && _paints(o)) {
      final a = o.localToGlobal(Offset.zero);
      final b = o.localToGlobal(o.size.bottomRight(Offset.zero));
      final text = o is RenderParagraph ? ' "${o.text.toPlainText()}"' : '';
      final type = o.runtimeType.toString().replaceAll(RegExp(r'<.*>'), '');
      lines.add('$type ${a.dx.toStringAsFixed(2)},${a.dy.toStringAsFixed(2)} '
          '${b.dx.toStringAsFixed(2)},${b.dy.toStringAsFixed(2)}$text');
    }
    o.visitChildren(visit);
  }

  for (final view in tester.binding.renderViews) {
    visit(view);
  }
  return lines.join('\n');
}

Future<String> _pixels(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  // Cheap and stable: a digest of every 7th byte plus the length.
  var hash = 0x811c9dc5;
  for (var i = 0; i < bytes!.length; i += 7) {
    hash = ((hash ^ bytes[i]) * 0x01000193) & 0xffffffff;
  }
  return '${bytes.length}:${hash.toRadixString(16)}';
}

/// Layout signature (and pixels, where the screen does not depend on the
/// wall clock) of the requests screen on its [tab] after [bridge] started.
Future<(String, String?)> _record(
  WidgetTester tester,
  _Bridge bridge,
  String? open, {
  Map<String, Object?>? report,
}) async {
  await _pump(tester, bridge: bridge, report: report);
  if (open != null) await _tapId(tester, open);
  await tester.pump(const Duration(milliseconds: 500));
  final layout = _signature(tester);
  // The Verify pane of the two-pane tiers shows the selected request's
  // countdown on every tab: pixels only where nothing ticks.
  final clockFree = open != null &&
      AdaptiveScope.of(tester.element(find.byType(RequestsScreen))).isCompact;
  final pixels = clockFree ? await _pixels(tester) : null;
  await _unmount(tester);
  return (layout, pixels);
}

void main() {
  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  group('until the bridge reports a vertical bar, nothing changes', () {
    for (final window in const [_outerSim, _outerEstimate, _innerLandscape]) {
      for (final (scene, open) in const [
        ('pending', null),
        ('history', 'tab_history'),
        ('pin', 'tab_pin'),
      ]) {
        testWidgets('${window.name}, $scene', (tester) async {
          _setWindow(tester, window);
          final (layout, pixels) = await _record(tester, _Bridge.none, open);
          // iOS below 27.1: the native side answers null.
          final old = await _record(tester, _Bridge.noDuoApis, open);
          expect(old.$1, layout);
          expect(old.$2, pixels);
          // iOS 27.1+, no vertical bar (every other iPhone, the Duo's inner
          // portrait): a report, but `verticalBarEdge` unspecified.
          final noBar = await _record(tester, _Bridge.reports, open,
              report: _report(window: window.size));
          expect(noBar.$1, layout);
          expect(noBar.$2, pixels);
        });
      }
    }

    testWidgets('no rail, the top bar keeps its tabs and actions',
        (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report());
      expect(_panel, findsNothing);
      expect(find.byType(GlassSideRail), findsNothing);
      expect(find.byKey(GlassTopBar.underlineKey), findsOneWidget);
      for (final id in ['tab_vault', 'tab_pin', 'btn_open_settings']) {
        expect(byId(id), findsOneWidget, reason: id);
      }
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('DUO-31: the rail on the reported vertical bar', () {
    testWidgets(
        'outer display: in the 91 pt bar, below the status; the content '
        'keeps its 375 pt', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report(edge: 'trailing'));
      final card = _rect(tester, find.text('Approve').first);
      final panel = _rect(tester, _panel);
      // In the system's strip, 6 pt inside it.
      expect(panel.left, 375 + GlassSideRail.margin);
      expect(panel.right, 466 - GlassSideRail.margin);
      // Under the camera/Island estimate and the vertical clock and battery.
      expect(panel.top,
          kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
      expect(panel.bottom, lessThanOrEqualTo(678 - 21));
      // The top bar is a title row: no tab row, no actions.
      expect(find.byKey(GlassTopBar.underlineKey), findsNothing);
      final bar = _rect(tester, find.byType(GlassTopBar));
      expect(bar.height, GlassTopBar.toolbarHeight);
      expect(panel.top, greaterThan(bar.bottom));
      // Every id once, on the rail.
      for (final id in [
        'btn_refresh',
        'tab_vault',
        'tab_pin',
        'btn_open_settings',
      ]) {
        expect(byId(id), findsOneWidget, reason: id);
        expect(find.descendant(of: _panel, matching: byId(id)), findsOneWidget,
            reason: id);
      }
      // The request's buttons have not moved sideways: the content is the
      // same 375 pt column as without the rail.
      await _unmount(tester);
      await _pump(tester, report: _report());
      expect(_rect(tester, find.text('Approve').first).left, card.left);
      expect(_rect(tester, find.text('Approve').first).right, card.right);
      await _unmount(tester);
    });

    testWidgets(
        'HIG: icon and label each; Refresh, then the tabs, then Settings',
        (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report(edge: 'trailing'));
      double y(String id) => _rect(tester, byId(id)).center.dy;
      expect(y('btn_refresh'), lessThan(y('tab_vault')));
      expect(y('tab_vault'), lessThan(y('tab_pin')));
      expect(y('tab_pin'), lessThan(y('btn_open_settings')));
      final l = AppLocalizations.of(tester.element(_panel))!;
      for (final (id, icon, label) in [
        ('btn_refresh', Icons.refresh, l.railRefresh),
        ('tab_vault', Icons.shield_outlined, l.vaultTab),
        ('tab_pin', Icons.dialpad, l.pinTab),
        ('btn_open_settings', Icons.settings, l.settings),
      ]) {
        expect(find.descendant(of: byId(id), matching: find.byIcon(icon)),
            findsOneWidget,
            reason: id);
        expect(find.descendant(of: byId(id), matching: find.text(label)),
            findsOneWidget,
            reason: id);
        // ≥ 48 pt targets.
        final cell = _rect(tester, byId(id));
        expect(cell.height, greaterThanOrEqualTo(48), reason: '$id $cell');
        expect(cell.width, greaterThanOrEqualTo(48), reason: '$id $cell');
      }
      // Semantics: a tab bar's tabs, the selected one marked.
      final vault = tester.getSemantics(byId('tab_vault'));
      expect(vault.flagsCollection.isSelected, Tristate.isTrue);
      await _unmount(tester);
    });

    testWidgets('the rail drives the tabs and opens Settings', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report(edge: 'trailing'));
      final l = AppLocalizations.of(tester.element(_panel))!;
      expect(find.text(l.authRequestsTitle), findsOneWidget);
      await _tapId(tester, 'tab_pin');
      expect(find.text(l.pinTitle), findsOneWidget);
      expect(tester.getSemantics(byId('tab_pin')).flagsCollection.isSelected,
          Tristate.isTrue);
      // Refresh stays in place, dimmed: the tabs do not jump.
      final refresh = tester.getSemantics(byId('btn_refresh'));
      expect(refresh.flagsCollection.isEnabled, Tristate.isFalse);
      await _tapId(tester, 'tab_vault');
      expect(find.text(l.authRequestsTitle), findsOneWidget);
      await _tapId(tester, 'btn_open_settings');
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets(
        'device edge, not the app locale: Arabic keeps it on the right; a '
        'right-to-left system puts "leading" on the right', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester,
          report: _report(edge: 'trailing'), locale: const Locale('ar'));
      expect(_rect(tester, _panel).right, 466 - GlassSideRail.margin);
      await _unmount(tester);

      await _pump(tester,
          report: _report(edge: 'leading', direction: 'rtl'),
          locale: const Locale('en'));
      expect(_rect(tester, _panel).right, 466 - GlassSideRail.margin);
      await _unmount(tester);
    });

    testWidgets('a left bar (right-to-left system, trailing): the left edge',
        (tester) async {
      _setWindow(tester, (
        name: 'left bar',
        size: const Size(466, 678),
        padding: const EdgeInsets.only(left: 91, bottom: 21),
      ));
      await _pump(tester, report: _report(edge: 'trailing', direction: 'rtl'));
      final panel = _rect(tester, _panel);
      expect(panel.left, GlassSideRail.margin);
      expect(panel.right, 91 - GlassSideRail.margin);
      await _unmount(tester);
    });

    testWidgets('below the reported camera, never under it', (tester) async {
      _setWindow(tester, _outerSim);
      const camera = Rect.fromLTWH(395, 8, 50, 62);
      await _pump(tester,
          report: _report(edge: 'trailing', cameras: const [camera]));
      final panel = _rect(tester, _panel);
      expect(panel.overlaps(camera), isFalse);
      expect(panel.top, camera.bottom + kVerticalStatusExtent + kSideRailGap);
      await _unmount(tester);
    });

    testWidgets(
        'no inset for the bar: a column of its own, the content narrower, '
        'below the title bar', (tester) async {
      _setWindow(tester, _noInset);
      await _pump(tester,
          report: _report(edge: 'trailing', window: _noInset.size));
      final panel = _rect(tester, _panel);
      expect(panel.right, 375 - GlassSideRail.margin);
      expect(panel.left, 375 - kSideRailMinWidth + GlassSideRail.margin);
      final bar = _rect(tester, find.byType(GlassTopBar));
      expect(panel.top, greaterThanOrEqualTo(bar.bottom));
      final approve = _rect(tester, find.text('Approve').first);
      expect(approve.right, lessThanOrEqualTo(375 - kSideRailMinWidth));
      await _unmount(tester);
    });

    testWidgets('inner display in landscape: rail in the strip, panes clear',
        (tester) async {
      _setWindow(tester, _innerLandscape);
      await _pump(tester,
          report: _report(
            edge: 'trailing',
            window: _innerLandscape.size,
            fold: const Rect.fromLTWH(455.5, 0, 40, 669),
            hinge: 'fullyOpen',
          ));
      final panel = _rect(tester, _panel);
      expect(panel.left, 951 - 84 + GlassSideRail.margin);
      for (final id in ['btn_approve', 'btn_deny']) {
        final f = byId(id);
        if (f.evaluate().isEmpty) continue;
        expect(_rect(tester, f.first).overlaps(panel), isFalse, reason: id);
      }
      await _unmount(tester);
    });
  });

  group('DUO-68: the rail and the refresh offset follow the Island', () {
    testWidgets(
        'a growing Island (camera region) moves the rail down; a wider bar '
        'widens it', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester,
          report: _report(
              edge: 'trailing',
              cameras: const [Rect.fromLTWH(395, 8, 50, 52)]));
      expect(_rect(tester, _panel).top, 60 + 72 + 8);

      // A Live Activity: the Island grows along the bar…
      await _push(_report(
          seq: 2,
          edge: 'trailing',
          cameras: const [Rect.fromLTWH(390, 8, 60, 92)]));
      await tester.pump();
      expect(_rect(tester, _panel).top, 100 + 72 + 8);

      // …and the bar widens (84 → 94 pt reported): the rail follows the
      // new inset.
      tester.view.padding =
          const FakeViewPadding(right: 94 * 3.0, bottom: 21 * 3.0);
      await tester.pump();
      final panel = _rect(tester, _panel);
      expect(panel.left, 466 - 94 + GlassSideRail.margin);
      expect(panel.right, 466 - GlassSideRail.margin);
      await _unmount(tester);
    });

    testWidgets(
        'the pull-to-refresh indicator sits under the (shorter) bar and '
        'clear of the rail', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report());
      double offset() => tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator).first)
          .edgeOffset;
      expect(offset(),
          GlassTopBar.toolbarHeight + GlassTopBar.tabsHeight); // no top inset
      await _push(_report(seq: 2, edge: 'trailing'));
      await tester.pump();
      expect(offset(), GlassTopBar.toolbarHeight);

      // Pull: the indicator shows under the bar, not under the rail.
      final gesture = await tester.startGesture(const Offset(180, 300));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 25));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final spinner = find.byType(RefreshProgressIndicator);
      expect(spinner, findsOneWidget);
      final r = _rect(tester, spinner);
      expect(r.top, greaterThanOrEqualTo(GlassTopBar.toolbarHeight));
      expect(r.overlaps(_rect(tester, _panel)), isFalse);
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      await _unmount(tester);
    });
  });

  group('overflow menu', () {
    testWidgets(
        'outer landscape at text ×2: Refresh and Settings go to "More"; the '
        'tabs stay; the ids keep working', (tester) async {
      _setWindow(tester, _outerLandscape);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester,
          report: _report(edge: 'trailing', window: _outerLandscape.size));
      final panel = _rect(tester, _panel);
      expect(panel.bottom, lessThanOrEqualTo(466 - 21));
      expect(find.descendant(of: _panel, matching: byId('tab_vault')),
          findsOneWidget);
      expect(find.descendant(of: _panel, matching: byId('tab_pin')),
          findsOneWidget);
      expect(byId(GlassSideRail.moreId), findsOneWidget);
      expect(byId('btn_open_settings'), findsNothing);
      expect(byId('btn_refresh'), findsNothing);
      // "More" is last.
      expect(_rect(tester, byId(GlassSideRail.moreId)).top,
          greaterThan(_rect(tester, byId('tab_pin')).top));

      await _tapId(tester, GlassSideRail.moreId);
      expect(byId('btn_refresh'), findsOneWidget);
      expect(byId('btn_open_settings'), findsOneWidget);
      // Menu order = rail order: Refresh before Settings.
      expect(_rect(tester, byId('btn_refresh')).top,
          lessThan(_rect(tester, byId('btn_open_settings')).top));
      await _tapId(tester, 'btn_open_settings');
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('outer landscape at text ×1: everything fits, no "More"',
        (tester) async {
      _setWindow(tester, _outerLandscape);
      await _pump(tester,
          report: _report(edge: 'trailing', window: _outerLandscape.size));
      expect(byId(GlassSideRail.moreId), findsNothing);
      expect(byId('btn_open_settings'), findsOneWidget);
      await _unmount(tester);
    });

    // The rail sits over the scaffold, which the keyboard does not resize
    // for it: the PIN tab's number fields must not hide the tabs.
    testWidgets(
        'a raised keyboard: the rail ends above it, what no longer fits '
        'goes to "More", the tabs stay reachable', (tester) async {
      _setWindow(tester, _outerLandscape);
      await _pump(tester,
          report: _report(edge: 'trailing', window: _outerLandscape.size));
      await _tapId(tester, 'tab_pin');
      await _tapId(tester, 'pin_tool_shift');
      await tester.showKeyboard(fieldById('pin_shift_pin'));
      final l = AppLocalizations.of(tester.element(_panel))!;

      bool hittable(Finder f) {
        final target = tester.renderObject(f);
        return tester
            .hitTestOnBinding(tester.getCenter(f))
            .path
            .any((entry) => entry.target == target);
      }

      for (final keyboard in const [160.0, 200.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
        await tester.pump();
        final panel = _rect(tester, _panel);
        expect(panel.bottom, lessThanOrEqualTo(466 - keyboard),
            reason: 'keyboard $keyboard');
        // Still under the vertical status.
        expect(panel.top,
            kVerticalIslandEstimate + kVerticalStatusExtent + kSideRailGap);
        expect(byId('btn_open_settings'), findsNothing,
            reason: 'Settings moved into "More"');
        expect(find.descendant(of: _panel, matching: byId('tab_vault')),
            findsOneWidget);
        expect(hittable(byId('tab_vault')), isTrue, reason: '$keyboard');
      }

      // 160 pt: both tabs are on the rail, above the keyboard.
      tester.view.viewInsets = const FakeViewPadding(bottom: 160 * 3);
      await tester.pump();
      final panel = _rect(tester, _panel);
      for (final id in ['tab_vault', 'tab_pin']) {
        final cell = _rect(tester, byId(id));
        expect(cell.bottom, lessThanOrEqualTo(panel.bottom), reason: id);
        expect(hittable(byId(id)), isTrue, reason: id);
      }
      // The tabs work with the keyboard up.
      await _tapId(tester, 'tab_vault');
      expect(find.text(l.authRequestsTitle), findsOneWidget);

      // The keyboard goes: everything is back on the rail.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(byId(GlassSideRail.moreId), findsNothing);
      expect(byId('btn_open_settings'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('no overflow with the rail', () {
    for (final window in const [
      _outerSim,
      _outerLandscape,
      _innerLandscape,
      _noInset,
    ]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        for (final locale in const [Locale('en'), Locale('ar')]) {
          testWidgets('${window.name}, text ×$scale, ${locale.languageCode}',
              (tester) async {
            _setWindow(tester, window);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue);
            final where = <String, List<String>>{};
            for (final (scene, open) in const [
              ('pending', null),
              ('history', 'tab_history'),
              ('pin', 'tab_pin'),
            ]) {
              final overflows = await _overflowsDuring(() async {
                await _pump(tester,
                    report: _report(edge: 'trailing', window: window.size),
                    locale: locale);
                if (open != null) await _tapId(tester, open);
                await tester.pump(const Duration(milliseconds: 500));
              });
              // No exception: beside the rail the History cards' rows flex,
              // so not even the phone-wide column's known overflow at large
              // text (test/screens/duo_layout_test.dart) is left.
              if (overflows.isNotEmpty) where[scene] = overflows;
              await _unmount(tester);
            }
            expect(where, isEmpty);
          });
        }
      }
    }
  });

  // DUO-32: a measured fold is the no-control band exactly (UIKit's frame
  // includes the margins it wants free), flat or half-open alike.
  group('DUO-32: the exact fold', () {
    for (final hinge in ['partiallyOpen', 'fullyOpen']) {
      testWidgets('inner landscape, $hinge: tabs and buttons off the frame',
          (tester) async {
        const window = (
          name: 'inner landscape, no bar',
          size: Size(951, 669),
          padding: EdgeInsets.only(top: 24, bottom: 21),
        );
        _setWindow(tester, window);
        const fold = Rect.fromLTRB(445.5, 0, 505.5, 669);
        await _pump(tester,
            report: _report(window: window.size, fold: fold, hinge: hinge));
        final vault = _rect(tester, byId('tab_vault'));
        final pin = _rect(tester, byId('tab_pin'));
        // The tabs sit over the list pane, which ends at the fold's frame.
        expect(pin.right, lessThanOrEqualTo(445.5));
        expect((vault.left + pin.right) / 2, moreOrLessEquals(445.5 / 2));
        for (final f in [
          find.text('Approve'),
          find.text('Deny'),
          byId('tab_pending'),
          byId('tab_history'),
        ]) {
          expect(f, findsWidgets);
          for (var i = 0; i < f.evaluate().length; i++) {
            expect(tester.getRect(f.at(i)).overlaps(fold), isFalse,
                reason: '$f');
          }
        }
        await _unmount(tester);
      });
    }
  });

  group('DUO-33: Reduce Transparency, Increase Contrast', () {
    bool glassIn(WidgetTester tester, Finder f) => find
        .descendant(of: f, matching: find.byType(GlassContainer))
        .evaluate()
        .isNotEmpty;

    Color solidColorIn(WidgetTester tester, Finder f) {
      final box = tester.widget<DecoratedBox>(find
          .descendant(
              of: f,
              matching: find.byWidgetPredicate((w) =>
                  w is DecoratedBox &&
                  w.decoration is ShapeDecoration &&
                  (w.decoration as ShapeDecoration).color != null))
          .first);
      return (box.decoration as ShapeDecoration).color!;
    }

    /// The 1 pt Increase Contrast edge [ChromeSurface] paints over a
    /// surface under [f]: a bar's bottom line or a rounded panel's outline.
    BorderSide? edgeIn(WidgetTester tester, Finder f) {
      final boxes = find.descendant(
          of: f,
          matching: find.byWidgetPredicate((w) =>
              w is DecoratedBox &&
              w.position == DecorationPosition.foreground &&
              w.decoration is ShapeDecoration));
      if (boxes.evaluate().isEmpty) return null;
      final shape = (tester.widget<DecoratedBox>(boxes.first).decoration
              as ShapeDecoration)
          .shape;
      return switch (shape) {
        Border(:final bottom) => bottom,
        OutlinedBorder(:final side) => side,
        _ => null,
      };
    }

    void contrast(WidgetTester tester) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }

    /// The trust frames of the pending request cards.
    List<Color> trustFrames(WidgetTester tester) => [
          for (final card in tester.widgetList<ContentCard>(find.descendant(
              of: find.byType(AuthRequestCard),
              matching: find.byType(ContentCard))))
            card.borderColor!,
        ];

    testWidgets('glass by default', (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report(edge: 'trailing'));
      expect(glassIn(tester, find.byType(GlassTopBar)), isTrue);
      expect(glassIn(tester, _panel), isTrue);
      expect(edgeIn(tester, find.byType(GlassTopBar)), isNull);
      // The trust frame is toned down.
      final frames = trustFrames(tester);
      expect(frames, isNotEmpty);
      for (final c in frames) {
        expect(c.a, lessThan(1));
      }
      await _unmount(tester);
    });

    testWidgets('the rail is a named navigation container for VoiceOver',
        (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester, report: _report(edge: 'trailing'));
      final l = AppLocalizations.of(tester.element(_panel))!;
      final node = tester.getSemantics(
          find.descendant(of: _panel, matching: find.byType(ChromeSurface)));
      expect(node.label, l.railNavigation);
      expect(
          find.descendant(of: _panel, matching: byId('tab_vault')), findsOne);
      await _unmount(tester);
    });

    testWidgets('Reduce Transparency: the keyboard Done pill is opaque',
        (tester) async {
      _setWindow(tester, _outerEstimate);
      for (final reduce in [false, true]) {
        await _pump(tester, report: _report(reduceTransparency: reduce));
        await _tapId(tester, 'tab_pin');
        await _tapId(tester, 'pin_tool_shift');
        await tester.showKeyboard(fieldById('pin_shift_pin'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
        await tester.pump();
        final pill = byId('btn_keyboard_done');
        expect(pill, findsOneWidget);
        expect(glassIn(tester, pill), !reduce, reason: 'reduce: $reduce');
        if (reduce) expect(solidColorIn(tester, pill).a, 1);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
        await _unmount(tester);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
        'Reduce Transparency: the Settings panel of the two-pane tiers is '
        'opaque', (tester) async {
      const window = (
        name: 'inner landscape, no bar',
        size: Size(951, 669),
        padding: EdgeInsets.only(right: 84, bottom: 21),
      );
      _setWindow(tester, window);
      for (final reduce in [false, true]) {
        await _pump(tester,
            report: _report(window: window.size, reduceTransparency: reduce));
        await _tapId(tester, 'btn_open_settings');
        final panel = byId('settings_panel');
        expect(panel, findsOneWidget);
        expect(glassIn(tester, panel), !reduce, reason: 'reduce: $reduce');
        if (reduce) expect(solidColorIn(tester, panel).a, 1);
        await _unmount(tester);
      }
    });

    testWidgets('Reduce Transparency (bridge): opaque bar and rail',
        (tester) async {
      _setWindow(tester, _outerSim);
      await _pump(tester,
          report: _report(edge: 'trailing', reduceTransparency: true));
      expect(glassIn(tester, find.byType(GlassTopBar)), isFalse);
      expect(glassIn(tester, _panel), isFalse);
      expect(solidColorIn(tester, find.byType(GlassTopBar)).a, 1);
      expect(solidColorIn(tester, _panel).a, 1);
      expect(
          solidColorIn(tester, _panel),
          solidChromeColor(
              tokensFor(AppStyle.nightGlass, Brightness.dark).chrome.barGlass));
      // Reduce Transparency alone draws no contrast edge.
      expect(edgeIn(tester, find.byType(GlassTopBar)), isNull);
      expect(edgeIn(tester, _panel), isNull);

      // Switched off again in Settings: glass returns, live.
      await _push(_report(seq: 2, edge: 'trailing'));
      await tester.pump();
      expect(glassIn(tester, _panel), isTrue);
      await _unmount(tester);
    });

    testWidgets('Reduce Transparency without a bar: the top bar is opaque',
        (tester) async {
      _setWindow(tester, _outerEstimate);
      await _pump(tester, report: _report(reduceTransparency: true));
      expect(_panel, findsNothing);
      expect(glassIn(tester, find.byType(GlassTopBar)), isFalse);
      // The settings sheet too.
      await _tapId(tester, 'btn_open_settings');
      expect(glassIn(tester, find.byType(DraggableScrollableSheet)), isFalse);
      await _unmount(tester);
    });

    testWidgets(
        'Increase Contrast: opaque chrome with an edge, stronger muted '
        'labels, full-strength trust frames', (tester) async {
      _setWindow(tester, _outerSim);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _pump(tester, report: _report(edge: 'trailing'));
      expect(glassIn(tester, find.byType(GlassTopBar)), isFalse);
      expect(glassIn(tester, _panel), isFalse);
      final context = tester.element(_panel);
      expect(mutedLabelAlpha(context), 0.85);
      // The inactive PIN tab's label on the rail.
      final pin = tester.widget<Text>(find.descendant(
          of: byId('tab_pin'),
          matching: find.text(AppLocalizations.of(context)!.pinTab)));
      expect(pin.style!.color!.a, closeTo(0.85, 0.01));
      // A 1 pt edge where the chrome meets the content: the bar's bottom
      // line, the rail's outline.
      final cs = Theme.of(context).colorScheme;
      final barEdge = edgeIn(tester, find.byType(GlassTopBar));
      expect(barEdge, isNotNull);
      final chrome = AppTokens.of(context).chrome;
      expect(barEdge!.color, chromeEdgeColor(cs, chrome));
      expect(barEdge.width, 1);
      final railEdge = edgeIn(tester, _panel);
      expect(railEdge, isNotNull);
      expect(railEdge!.color, chromeEdgeColor(cs, chrome));
      expect(railEdge.width, 1);
      // The trust frames at full strength.
      final frames = trustFrames(tester);
      expect(frames, isNotEmpty);
      for (final c in frames) {
        expect(c.a, 1);
      }
      await _unmount(tester);
    });

    testWidgets('Increase Contrast without a rail: stronger muted top-bar tabs',
        (tester) async {
      _setWindow(tester, _outerEstimate);
      contrast(tester);
      await _pump(tester, report: _report());
      expect(_panel, findsNothing);
      final l = AppLocalizations.of(tester.element(find.byType(GlassTopBar)))!;
      final pin = tester.widget<Text>(find.descendant(
          of: find.byType(GlassTopBar), matching: find.text(l.pinTab)));
      expect(pin.style!.color!.a, closeTo(0.85, 0.01));
      await _unmount(tester);

      // And without Increase Contrast: the usual muted alpha.
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await _pump(tester, report: _report());
      final plain = tester.widget<Text>(find.descendant(
          of: find.byType(GlassTopBar), matching: find.text(l.pinTab)));
      expect(plain.style!.color!.a, lessThan(0.8));
      await _unmount(tester);
    });

    for (final brightness in Brightness.values) {
      testWidgets('Increase Contrast: a visible card edge (${brightness.name})',
          (tester) async {
        Future<double> edgeAlpha() async {
          await tester.pumpWidget(MaterialApp(
            theme: appTheme(brightness),
            home: const Scaffold(
              body: ContentCard(child: SizedBox(width: 100, height: 40)),
            ),
          ));
          final box = tester.widget<DecoratedBox>(find
              .descendant(
                  of: find.byType(ContentCard),
                  matching: find.byType(DecoratedBox))
              .first);
          final shape = (box.decoration as ShapeDecoration).shape
              as RoundedSuperellipseBorder;
          return shape.side.color.a;
        }

        final dark = brightness == Brightness.dark;
        expect(await edgeAlpha(), closeTo(dark ? 0.10 : 0.05, 0.005));
        contrast(tester);
        // Light: 60 %, ≥ 3:1 on the scene (FIN-P11; it was 35 %).
        expect(await edgeAlpha(), closeTo(dark ? 0.40 : 0.60, 0.005));
      });
    }
  });
}
