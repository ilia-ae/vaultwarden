// The two-pane design (plan stage 3, DUO-20…28) on the iPhone Duo's inner
// display (951 × 669 / 669 × 951) and the iPad, against the acceptance
// criteria of each row:
//
// * DUO-20/21: a selected request that disappears shows "No longer
//   pending" without buttons and never jumps to another one; the Verify
//   pane's phrase tiles (22–24 pt, text-scaled, left to right in RTL);
// * DUO-22: list | Verify side by side (mirrored in RTL), "read on top,
//   decide below" stacked — Approve under the fold only while the whole
//   phrase is in the upper pane, after it there otherwise; placeholders
//   centred in their own pane; no tappable and no text semantics node in
//   the fold band (x or y 455…495), the title off it too;
// * DUO-23: Approve/Deny ignore taps for 500 ms after a selection, tier or
//   size change, a change of the list (a request appears or goes), the
//   first frame after unlock and a move of the buttons between the panes
//   (Reduce Motion keeps the delay);
// * DUO-24: a fold/unfold keeps the selection, the scroll, the tab and the
//   PIN values, with no PinWipeReason.left;
// * DUO-25: the lock skeleton has the screen's panes;
// * DUO-26: PIN inputs and result in two panes, no overflow;
// * DUO-27: Settings opens as a side panel over the second pane, off the
//   fold;
// * DUO-28: the Verify pane comes from the seam (instant under Reduce
//   Motion); an approval ends with a check mark and a medium haptic.
//
// The compact (phone) layouts are proven unchanged by
// test/layout/compact_invariance_test.dart.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/layout/panes.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/screens/pin/pin_section.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/auth_request_card.dart';
import 'package:vault_approver/widgets/fingerprint_phrase.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';
import 'package:vault_approver/widgets/verify_pane.dart';
import 'package:vault_approver/theme/app_tokens.dart';

import 'pin/pin_harness.dart';

typedef _Window = ({String name, Size size, EdgeInsets padding});

const _inner = (
  name: 'Duo inner 951×669',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 21), // strip [R]
);
const _innerPortrait = (
  name: 'Duo inner 669×951',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 59, bottom: 21), // [I]
);
const _outer = (
  name: 'Duo outer 466×678',
  size: Size(466, 678),
  padding: EdgeInsets.only(top: 54, bottom: 21), // [I]
);
const _outerLandscape = (
  name: 'Duo outer 678×466',
  size: Size(678, 466),
  padding: EdgeInsets.only(right: 84, bottom: 21), // [R]
);
const _iPadLandscape = (
  name: 'iPad 13" 1376×1032',
  size: Size(1376, 1032),
  padding: EdgeInsets.only(top: 24, bottom: 20),
);
const _iPadPortrait = (
  name: 'iPad 13" 1032×1376',
  size: Size(1032, 1376),
  padding: EdgeInsets.only(top: 24, bottom: 20),
);

const _en = Locale('en');
const _ar = Locale('ar');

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

void _setTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _setReduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

AdaptiveLayout _layout(_Window w) => computeLayout(w.size, w.padding);

/// The pane regions of [w]: (left / top, right / bottom).
(Rect, Rect) _regions(_Window w) => paneRegions(_layout(w), w.size);

/// The fold band no control may enter (x or y 455…495 on the Duo).
Rect _band(_Window w) {
  final seam = _layout(w).seam!;
  return _layout(w).tier == LayoutTier.splitVertical
      ? Rect.fromLTRB(
          seam.center.dx - 20, 0, seam.center.dx + 20, w.size.height)
      : Rect.fromLTRB(
          0, seam.center.dy - 20, w.size.width, seam.center.dy + 20);
}

/// [region] minus the window's safe-area insets on the edges it touches:
/// where a pane's content column is centred.
Rect _paneSafe(_Window w, Rect region) => Rect.fromLTRB(
      region.left <= 0 ? w.padding.left : region.left,
      region.top <= 0 ? w.padding.top : region.top,
      region.right >= w.size.width
          ? w.size.width - w.padding.right
          : region.right,
      region.bottom >= w.size.height
          ? w.size.height - w.padding.bottom
          : region.bottom,
    );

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

final _t0 = DateTime.utc(2026, 12, 12, 12);

AuthRequest _req(String id, String device, {String? fingerprint}) =>
    AuthRequest(
      id: id,
      publicKey: 'pk',
      requestDeviceType: device,
      requestIpAddress: '203.0.113.${id.hashCode % 200}',
      creationDate: _t0.subtract(const Duration(minutes: 1)),
      fingerprint: fingerprint ?? 'ocean-mountain-river-cloud-$id',
    );

List<AuthRequest> _three() => [
      _req('a', 'macOS Browser'),
      _req('b', 'Linux Desktop'),
      _req('c', 'Windows CLI'),
    ];

/// Pending requests that never expire under the test clock; counts the
/// decisions and lets a test change the list (a request disappears).
class _Spy extends AuthRequestsNotifier {
  _Spy(this.items, {this.answer = false});

  List<AuthRequest> items;

  /// Approve/Deny remove the request and record it in History, like the
  /// real notifier.
  final bool answer;
  final approved = <String>[];
  final denied = <String>[];

  @override
  Future<List<AuthRequest>> build() async => items;

  @override
  void pause() {}

  @override
  void resume() {}

  void setItems(List<AuthRequest> next) {
    items = next;
    state = AsyncData(next);
  }

  Future<void> _answer(AuthRequest r, bool ok) async {
    if (!answer) return;
    await ref.read(historyProvider.notifier).add(HistoryEntry(
          requestId: r.id,
          deviceType: r.requestDeviceType,
          ipAddress: r.requestIpAddress,
          approved: ok,
          respondedAt: _t0,
          requestCreatedAt: r.creationDate,
        ));
    setItems([
      for (final i in items)
        if (i.id != r.id) i
    ]);
  }

  @override
  Future<void> approve(AuthRequest request) async {
    approved.add(request.id);
    await _answer(request, true);
  }

  @override
  Future<void> deny(AuthRequest request) async {
    denied.add(request.id);
    await _answer(request, false);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Locale locale = _en,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  mockPrivacyChannel(tester);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      // The Settings panel reads and writes the settings.
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      requestClockProvider.overrideWithValue(() => _t0),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode: ThemeMode.dark,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) => AppFrame(child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  if (!settle) return;
  await tester.pump(const Duration(milliseconds: 100));
  // Past the reveal and the decision guard.
  await tester.pump(const Duration(milliseconds: 600));
}

Future<_Spy> _pumpScreen(
  WidgetTester tester, {
  List<AuthRequest>? requests,
  Locale locale = _en,
  bool answer = false,
  bool settle = true,
}) async {
  final spy = _Spy(requests ?? _three(), answer: answer);
  await _pump(tester, const RequestsScreen(),
      locale: locale,
      overrides: [authRequestsProvider.overrideWith(() => spy)],
      settle: settle);
  return spy;
}

Future<void> _tapId(WidgetTester tester, String id, {bool wait = true}) async {
  // Scroll only when needed: ensureVisible aligns the target with the top
  // of its scroll view, which lies under the glass bar.
  if (byId(id).first.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(byId(id).first);
    await tester.pump();
  }
  await tester.tap(byId(id).first);
  await tester.pump();
  if (!wait) return;
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

/// A control by its Maestro id (the `Semantics` widget that carries it).
Finder _sem(String id) => byId(id);

/// The device name the Verify pane shows (its 22 pt title).
String? _verifyDevice(WidgetTester tester) {
  for (final id in ['verify_pane', 'verify_gone']) {
    final pane = byId(id);
    if (pane.evaluate().isEmpty) continue;
    final texts = find.descendant(of: pane, matching: find.byType(Text));
    for (final e in texts.evaluate()) {
      final t = e.widget as Text;
      if (t.style?.fontSize == 22) return t.data;
    }
  }
  return null;
}

/// Every visible semantics node with a tap action — or, with [text], every
/// leaf node that reads a label — whose rect (window pt) overlaps [band]. A
/// modal route's dismiss barrier (the whole window, the "Dismiss" action
/// behind a panel) is not a control on the fold.
List<String> _tappablesIn(WidgetTester tester, Rect band, String dismiss,
    {bool text = false}) {
  final hits = <String>[];
  final view = tester.binding.renderViews.first;
  final dpr = tester.view.devicePixelRatio;
  final root = view.owner!.semanticsOwner!.rootSemanticsNode!;
  void visit(SemanticsNode node, Matrix4 parent) {
    final transform = node.transform == null
        ? parent
        : (parent.clone()..multiply(node.transform!));
    final data = node.getSemanticsData();
    final wanted = text
        ? node.childrenCount == 0 && data.label.trim().isNotEmpty
        : data.hasAction(SemanticsAction.tap);
    if (!data.flagsCollection.isHidden && wanted) {
      var rect = node.rect;
      final clip = node.parentPaintClipRect;
      if (clip != null) rect = rect.intersect(clip);
      if (!rect.isEmpty) {
        final r = MatrixUtils.transformRect(transform, rect);
        final pt = Rect.fromLTRB(
            r.left / dpr, r.top / dpr, r.right / dpr, r.bottom / dpr);
        final barrier = data.label == dismiss &&
            pt == Offset.zero & tester.view.physicalSize / dpr;
        if (pt.overlaps(band) && !barrier) {
          hits.add('"${data.label}" ${data.identifier} $pt');
        }
      }
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  visit(root, Matrix4.identity());
  return hits;
}

/// Stacked layout (669 × 951): whether the selected request — every phrase
/// tile of [phrase] and the address frame — is inside the upper pane's
/// viewport. Checks the rule that goes with it: Approve and Deny sit in the
/// lower pane only when it is, and otherwise come after the phrase in the
/// upper pane, with nothing in the lower one.
bool _readFitsAbove(WidgetTester tester, String phrase) {
  final (top, bottom) = _regions(_innerPortrait);
  final viewport = tester.getRect(find
      .ancestor(of: byId('verify_pane'), matching: find.byType(Scrollable))
      .first);
  final tiles = [
    for (var i = 0; i < phrase.split('-').length; i++)
      tester.getRect(find.byKey(FingerprintPhrase.tileKey(i))),
  ];
  final ip = tester.getRect(find.byKey(const ValueKey('verify_ip_frame')));
  bool inside(Rect r) =>
      r.top >= viewport.top - 0.01 && r.bottom <= viewport.bottom + 0.01;
  final fits = tiles.every(inside) && inside(ip);
  Finder inPane(int index, String id) => find.descendant(
      of: find.byWidgetPredicate((w) => w is SplitPane && w.index == index),
      matching: byId(id));
  for (final id in ['btn_approve', 'btn_deny']) {
    if (fits) {
      expect(inPane(1, id), findsOneWidget, reason: '$id under the fold');
      expect(tester.getRect(byId(id)).top, greaterThanOrEqualTo(bottom.top));
    } else {
      expect(inPane(1, id), findsNothing,
          reason: '$id must not be live under a phrase not fully shown');
      expect(inPane(0, id), findsOneWidget, reason: '$id after the phrase');
      expect(tester.getRect(byId(id)).top,
          greaterThan(math.max(tiles.last.bottom, ip.bottom)));
    }
  }
  expect(top.contains(viewport.center), isTrue);
  return fits;
}

void main() {
  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  // Every two-pane state at every size of the acceptance list, text ×1.0,
  // ×1.5 and ×2.0, English and Arabic (the screens' base scenes run in
  // duo_layout_test.dart too).
  group('no overflow: Verify states, Settings panel, every PIN tool', () {
    for (final window in [
      _inner,
      _innerPortrait,
      _outer,
      _outerLandscape,
      _iPadLandscape,
      _iPadPortrait,
    ]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        for (final locale in const [_en, _ar]) {
          testWidgets('${window.name}, text ×$scale, ${locale.languageCode}',
              (tester) async {
            _setWindow(tester, window);
            _setTextScale(tester, scale);
            final where = <String, List<String>>{};
            Future<void> scene(
                String name, Future<void> Function() body) async {
              final overflows = await _overflowsDuring(body);
              if (overflows.isNotEmpty) where[name] = overflows;
            }

            late _Spy spy;
            await scene('verify', () async {
              spy = await _pumpScreen(tester, locale: locale);
            });
            await scene('vanished', () async {
              spy.setItems(spy.items.skip(1).toList());
              await tester.pump(const Duration(milliseconds: 700));
            });
            await scene('settings', () async {
              await _tapId(tester, 'btn_open_settings');
              await tester.tapAt(const Offset(4, 4));
              await tester.pump(const Duration(milliseconds: 700));
            });
            await scene('pin tools', () async {
              await _tapId(tester, 'tab_pin');
              for (final tool in ['shift', 'pin24', 'yubikey']) {
                await _tapId(tester, 'pin_tool_$tool');
              }
            });
            expect(where, isEmpty);
            await _unmount(tester);
          });
        }
      }
    }
  });

  group('DUO-22: list and Verify panes', () {
    for (final (window, locale) in [
      (_inner, _en),
      (_inner, _ar),
      (_iPadLandscape, _en),
      (_iPadPortrait, _ar),
    ]) {
      testWidgets(
          '${window.name} ${locale.languageCode}: side by side, '
          'list on the reading start', (tester) async {
        _setWindow(tester, window);
        await _pumpScreen(tester, locale: locale);
        final (left, right) = _regions(window);
        final rtl = locale == _ar;
        final listSide = rtl ? right : left;
        final verifySide = rtl ? left : right;
        expect(find.byType(AuthRequestCard), findsNothing);
        expect(find.byType(RequestRow), findsNWidgets(3));
        for (final e in find.byType(RequestRow).evaluate()) {
          final r = tester.getRect(find.byWidget(e.widget));
          expect(listSide.contains(r.center), isTrue, reason: '$r');
        }
        final verify = tester.getRect(byId('verify_pane'));
        expect(verifySide.contains(verify.center), isTrue);
        // One decision pair, in the Verify pane, for the first request.
        expect(_sem('btn_approve'), findsOneWidget);
        expect(
            verifySide.contains(tester.getCenter(_sem('btn_approve'))), isTrue);
        expect(_verifyDevice(tester), 'macOS Browser');
        await _unmount(tester);
      });
    }

    for (final locale in const [_en, _ar]) {
      testWidgets(
          '669×951 ${locale.languageCode}: read on top, decide below '
          '(not mirrored)', (tester) async {
        _setWindow(tester, _innerPortrait);
        await _pumpScreen(tester, locale: locale);
        final (top, bottom) = _regions(_innerPortrait);
        // The Verify card (with the phrase) is read above the fold: in the
        // top pane, whose own scroll view ends there.
        final verify = tester.getRect(byId('verify_pane'));
        expect(top.contains(verify.topCenter), isTrue);
        final viewport = tester.getRect(find
            .ancestor(
                of: byId('verify_pane'), matching: find.byType(Scrollable))
            .first);
        expect(viewport.bottom, lessThanOrEqualTo(top.bottom + 0.01));
        // All of it: every tile and the address frame inside that viewport
        // (only then are the buttons below the fold).
        expect(_readFitsAbove(tester, 'ocean-mountain-river-cloud-a'), isTrue);
        // Deny and Approve right under it, then the queue.
        final approve = tester.getRect(_sem('btn_approve'));
        final deny = tester.getRect(_sem('btn_deny'));
        expect(approve.top, greaterThanOrEqualTo(bottom.top));
        expect(deny.top, greaterThanOrEqualTo(bottom.top));
        final firstRow = tester.getRect(find.byType(RequestRow).first);
        expect(firstRow.top, greaterThan(approve.bottom));
        expect(bottom.contains(firstRow.center), isTrue);
        await _unmount(tester);
      });
    }

    // "Read on top, decide below" holds only while the whole request is
    // read on top: with long words or large text the buttons follow the
    // phrase in the upper pane instead of waiting, live, under the fold.
    for (final scale in const [1.0, 1.5, 2.0]) {
      for (final phrase in const [
        'ocean-mountain-river-cloud-a',
        'vertebrae-overreact-scrambled-shoplift-unclip',
      ]) {
        for (final locale in const [_en, _ar]) {
          testWidgets(
              '669×951 text ×$scale ${locale.languageCode} "$phrase": no '
              'Approve under a phrase not fully shown', (tester) async {
            _setWindow(tester, _innerPortrait);
            _setTextScale(tester, scale);
            final spy = await _pumpScreen(tester, locale: locale, requests: [
              _req('a', 'macOS Browser', fingerprint: phrase),
              _req('b', 'Linux Desktop'),
            ]);
            final fits = _readFitsAbove(tester, phrase);
            if (scale == 1.0 && phrase.length < 30) {
              expect(fits, isTrue, reason: 'a short phrase fits at ×1.0');
            }
            if (scale == 2.0) {
              expect(fits, isFalse, reason: 'nothing that tall fits');
            }
            // Either way Approve works (scrolled to, after the phrase).
            await _tapId(tester, 'btn_approve');
            expect(spy.approved, ['a']);
            await _unmount(tester);
          });
        }
      }
    }

    // The title is centred over the list's pane, not across the fold; the
    // lock skeleton's title bar sits where it does.
    for (final locale in const [_en, _ar]) {
      testWidgets('951×669 ${locale.languageCode}: the title off the fold',
          (tester) async {
        _setWindow(tester, _inner);
        final band = _band(_inner);
        final (left, right) = _regions(_inner);
        final listSide = locale == _ar ? right : left;
        await _pump(
            tester, const UnlockShell(locked: true, child: LockSkeleton()),
            locale: locale);
        final skeleton = tester.getRect(find.byKey(LockSkeleton.titleKey));
        await _unmount(tester);
        await _pumpScreen(tester, locale: locale);
        final l =
            AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;
        Rect title(String text) => tester.getRect(find.descendant(
            of: find.byType(GlassTopBar), matching: find.text(text)));
        final vault = title(l.authRequestsTitle);
        await _tapId(tester, 'tab_pin');
        final pin = title(l.pinTitle);
        for (final (name, r) in [
          ('skeleton', skeleton),
          ('vault', vault),
          ('pin', pin),
        ]) {
          expect(r.overlaps(band), isFalse, reason: '$name title $r');
          expect(listSide.contains(r.center), isTrue, reason: '$name $r');
        }
        expect((skeleton.center.dx - vault.center.dx).abs(), lessThan(1),
            reason: 'the skeleton puts its title where the bar does');
        await _unmount(tester);
      });
    }

    // The fold band: no control there, in any state of the screen.
    for (final window in [_inner, _innerPortrait]) {
      for (final locale in const [_en, _ar]) {
        testWidgets(
            '${window.name} ${locale.languageCode}: no tappable node on the '
            'fold', (tester) async {
          _setWindow(tester, window);
          final semantics = tester.ensureSemantics();
          final band = _band(window);
          final spy = await _pumpScreen(tester, locale: locale);
          final where = <String, List<String>>{};
          void check(String scene) {
            final dismiss = MaterialLocalizations.of(
                    tester.element(find.byType(RequestsScreen)))
                .modalBarrierDismissLabel;
            final hits = [
              ..._tappablesIn(tester, band, dismiss),
              ..._tappablesIn(tester, band, dismiss, text: true),
            ];
            if (hits.isNotEmpty) where[scene] = hits;
          }

          check('pending');
          // A vanished selection.
          spy.setItems(spy.items.skip(1).toList());
          await tester.pump(const Duration(milliseconds: 700));
          check('vanished');
          await _tapId(tester, 'tab_history');
          check('history');
          await _tapId(tester, 'tab_pin');
          for (final tool in ['shift', 'pin24', 'yubikey']) {
            await _tapId(tester, 'pin_tool_$tool');
            check('pin $tool');
          }
          await _tapId(tester, 'btn_open_settings');
          check('settings');
          expect(where, isEmpty);
          semantics.dispose();
          await _unmount(tester);
        });
      }
    }

    for (final (window, locale) in [
      (_inner, _en),
      (_inner, _ar),
      (_innerPortrait, _en)
    ]) {
      testWidgets(
          '${window.name} ${locale.languageCode}: placeholders centre in '
          'their own pane', (tester) async {
        _setWindow(tester, window);
        await _pumpScreen(tester, requests: const [], locale: locale);
        final l = lookupAppLocalizations(locale);
        final (first, second) = _regions(window);
        final stacked = _layout(window).tier == LayoutTier.splitHorizontal;
        final rtl = locale == _ar && !stacked;
        final listPane =
            _paneSafe(window, stacked ? second : (rtl ? second : first));
        final verifyPane =
            _paneSafe(window, stacked ? first : (rtl ? first : second));
        final empty = tester.getRect(find.text(l.noPendingRequests));
        expect(empty.center.dx, moreOrLessEquals(listPane.center.dx));
        expect(listPane.contains(empty.center), isTrue);
        final quiet = tester.getRect(find.text(l.verifyPaneEmpty));
        expect(quiet.center.dx, moreOrLessEquals(verifyPane.center.dx));
        expect(verifyPane.contains(quiet.center), isTrue);
        await _unmount(tester);
      });
    }

    testWidgets('iPad 1376×1032: each pane keeps the ≤ 560 pt column',
        (tester) async {
      _setWindow(tester, _iPadLandscape);
      await _pumpScreen(tester);
      final (left, _) = _regions(_iPadLandscape);
      final pane = _paneSafe(_iPadLandscape, left);
      expect(pane.width, greaterThan(kContentMaxWidth));
      final row = tester.getRect(find
          .descendant(
              of: find.byType(RequestRow).first,
              matching: find.byWidgetPredicate(
                  (w) => w is DecoratedBox && w.decoration is ShapeDecoration))
          .first);
      expect(row.width, moreOrLessEquals(kContentMaxWidth - 40));
      expect(row.center.dx, moreOrLessEquals(pane.center.dx));
      await _unmount(tester);
    });
  });

  group('DUO-20/21: selection and the Verify pane', () {
    for (final window in [_inner, _innerPortrait]) {
      testWidgets(
          '${window.name}: a vanished request shows no buttons and the '
          'selection does not jump', (tester) async {
        _setWindow(tester, window);
        final l = lookupAppLocalizations(_en);
        final spy = await _pumpScreen(tester);
        await _tapId(tester, 'request_row_1');
        expect(_verifyDevice(tester), 'Linux Desktop');
        expect(_sem('btn_approve'), findsOneWidget);

        spy.setItems([spy.items[0], spy.items[2]]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text(l.requestNoLongerPending), findsOneWidget);
        expect(byId('verify_gone'), findsOneWidget);
        expect(_verifyDevice(tester), 'Linux Desktop');
        expect(_sem('btn_approve'), findsNothing);
        expect(_sem('btn_deny'), findsNothing);
        // Still nothing selected in the list, nothing else in Verify.
        final rows = tester.widgetList<RequestRow>(find.byType(RequestRow));
        expect(rows.where((r) => r.selected), isEmpty);

        // A new request arrives: still no jump.
        spy.setItems([...spy.items, _req('d', 'iPad Safari')]);
        await tester.pump(const Duration(milliseconds: 700));
        expect(byId('verify_gone'), findsOneWidget);
        expect(_sem('btn_approve'), findsNothing);

        // The user picks another one: buttons are back.
        await _tapId(tester, 'request_row_1');
        expect(_verifyDevice(tester), 'Windows CLI');
        expect(_sem('btn_approve'), findsOneWidget);
        await _unmount(tester);
      });
    }

    testWidgets('answered here: "No longer pending" says how', (tester) async {
      _setWindow(tester, _inner);
      final l = lookupAppLocalizations(_en);
      await _pumpScreen(tester, answer: true);
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text(l.requestNoLongerPending), findsOneWidget);
      expect(
          find.descendant(
              of: byId('verify_gone'), matching: find.text(l.approved)),
          findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsWidgets);
      expect(_sem('btn_approve'), findsNothing);
      await _unmount(tester);
    });

    // Night Glass (STY-04): numbered 23 pt tiles on the pane; a row may
    // shrink its words (all alike) before it takes fewer tiles.
    for (final (window, locale, scale, size) in [
      (_inner, _en, 2.0, 23.0),
      (_inner, _ar, 2.0, 23.0),
      // Stacked: the denser 22 pt tiles that fit above the fold.
      (_innerPortrait, _en, 1.0, 22.0),
      (_iPadLandscape, _ar, 1.5, 23.0),
    ]) {
      testWidgets(
          '${window.name} ${locale.languageCode} ×$scale: five opaque '
          '$size pt tiles, scaled, left to right', (tester) async {
        _setWindow(tester, window);
        _setTextScale(tester, scale);
        final overflows = await _overflowsDuring(() async {
          await _pumpScreen(tester, locale: locale);
        });
        expect(overflows, isEmpty);
        final tiles = [
          for (var i = 0; i < 5; i++) find.byKey(FingerprintPhrase.tileKey(i))
        ];
        final sizes = <double>{};
        for (final t in tiles) {
          expect(t, findsOneWidget);
          final text = tester.widget<Text>(
              find.descendant(of: t, matching: find.byType(Text)));
          // The tile's number, then its word.
          final word = (text.textSpan! as TextSpan).children!.last as TextSpan;
          expect(word.style!.fontSize, lessThanOrEqualTo(size));
          expect(word.style!.fontSize, greaterThanOrEqualTo(size * 0.55));
          expect(word.style!.fontFamily, 'monospace');
          sizes.add(word.style!.fontSize!);
          final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: t, matching: find.byType(RichText)));
          expect(paragraph.textScaler.scale(10), moreOrLessEquals(10 * scale));
          final box =
              tester.widget<Container>(t).decoration! as ShapeDecoration;
          expect(box.color!.a, 1.0, reason: 'opaque, never glass');
        }
        expect(sizes, hasLength(1), reason: 'every word the same size');
        // Stacked, the visible "Fingerprint phrase:" label gives way to the
        // tiles; it is still what VoiceOver reads first.
        final l =
            AppLocalizations.of(tester.element(find.byType(RequestsScreen)))!;
        final stacked = _layout(window).tier == LayoutTier.splitHorizontal;
        expect(
            tester
                .widget<Semantics>(byId('fingerprint_phrase'))
                .properties
                .label,
            stacked ? l.fingerprintLabel : isNull);
        final eyebrow = AppTokens.of(tester.element(find.byType(VerifyPane)))
            .text
            .eyebrowText(l.fingerprintLabel);
        expect(find.text(eyebrow), stacked ? findsNothing : findsOne);
        // Reading order is the phrase's: left to right, even in Arabic.
        final first = tester.getRect(tiles[0]);
        final second = tester.getRect(tiles[1]);
        expect(second.left > first.left || second.top >= first.bottom, isTrue);
        await _unmount(tester);
      });
    }

    testWidgets('phones keep the full cards (no rows, no Verify pane)',
        (tester) async {
      for (final window in [_outer, _outerLandscape]) {
        _setWindow(tester, window);
        await _pumpScreen(tester);
        expect(find.byType(AuthRequestCard), findsWidgets);
        expect(find.byType(RequestRow), findsNothing);
        expect(find.byType(VerifyPane), findsNothing);
        expect(find.byType(SplitPanes), findsNothing);
        await _unmount(tester);
      }
    });
  });

  group('DUO-23: Approve/Deny ignore taps for 500 ms', () {
    for (final reduce in [false, true]) {
      testWidgets(
          'after selecting another request'
          '${reduce ? ' (Reduce Motion keeps the delay)' : ''}',
          (tester) async {
        _setWindow(tester, _inner);
        if (reduce) _setReduceMotion(tester);
        final spy = await _pumpScreen(tester);
        await tester.tap(_sem('request_row_1'));
        await tester.pump();
        await tester.tap(_sem('btn_approve'));
        await tester.tap(_sem('btn_deny'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(_sem('btn_approve'));
        await tester.pump();
        expect(spy.approved, isEmpty);
        expect(spy.denied, isEmpty);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(_sem('btn_approve'));
        await tester.pump();
        expect(spy.approved, ['b']);
        await _unmount(tester);
      });
    }

    testWidgets('after a tier change (unfold) and a size change',
        (tester) async {
      _setWindow(tester, _outer);
      final spy = await _pumpScreen(tester, requests: [_req('a', 'Mac')]);
      // Unfold: compact → two panes.
      _setWindow(tester, _inner);
      await tester.pump();
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      // A Split View resize within the same tier.
      _setWindow(tester, _iPadLandscape);
      await tester.pump();
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, ['a']);
      await _unmount(tester);
    });

    testWidgets('on a phone: after a rotation', (tester) async {
      const portrait = (
        name: '402×874',
        size: Size(402, 874),
        padding: EdgeInsets.only(top: 62, bottom: 34),
      );
      const landscape = (
        name: '874×402',
        size: Size(874, 402),
        padding: EdgeInsets.only(left: 62, right: 62, bottom: 21),
      );
      _setWindow(tester, portrait);
      final spy = await _pumpScreen(tester, requests: [_req('a', 'Mac')]);
      _setWindow(tester, landscape);
      await tester.pump();
      await tester.ensureVisible(_sem('btn_deny'));
      await tester.tap(_sem('btn_deny'), warnIfMissed: false);
      await tester.pump();
      expect(spy.denied, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_deny'));
      await tester.pump();
      expect(spy.denied, ['a']);
      await _unmount(tester);
    });

    for (final window in [_inner, _innerPortrait]) {
      testWidgets(
          '${window.name}: on the first frame after unlock (list already '
          'loaded)', (tester) async {
        _setWindow(tester, window);
        // The provider keeps its list across a lock: the screen's first
        // build already has it while the Verify pane is still fading in.
        final spy = _Spy([_req('a', 'Mac')]);
        final unlocked = ValueNotifier(false);
        addTearDown(unlocked.dispose);
        await _pump(
          tester,
          ValueListenableBuilder<bool>(
            valueListenable: unlocked,
            builder: (context, open, _) => open
                ? const RequestsScreen()
                : Consumer(builder: (context, ref, _) {
                    ref.watch(authRequestsProvider);
                    return const SizedBox();
                  }),
          ),
          overrides: [authRequestsProvider.overrideWith(() => spy)],
        );
        unlocked.value = true;
        await tester.pump();
        await tester.tap(_sem('btn_approve'), warnIfMissed: false);
        await tester.pump();
        expect(spy.approved, isEmpty);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(_sem('btn_approve'));
        await tester.pump();
        expect(spy.approved, ['a']);
        await _unmount(tester);
      });
    }

    testWidgets('on a phone: a new card where another request just went',
        (tester) async {
      _setWindow(tester, _outer);
      final spy = await _pumpScreen(tester, requests: [_req('a', 'Mac')]);
      spy.setItems([]);
      await tester.pump();
      spy.setItems([_req('b', 'Linux')]);
      await tester.pump();
      await tester.tap(_sem('btn_approve'), warnIfMissed: false);
      await tester.pump();
      expect(spy.approved, isEmpty, reason: 'b was never looked at');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, ['b']);
      await _unmount(tester);
    });

    testWidgets('on a phone: the first card after the spinner', (tester) async {
      _setWindow(tester, _outer);
      // Loading → data (likewise error → data: a card where Retry was).
      final spy = await _pumpScreen(tester,
          requests: [_req('a', 'Mac')], settle: false);
      await tester.pump();
      expect(_sem('btn_approve'), findsOneWidget);
      await tester.tap(_sem('btn_approve'), warnIfMissed: false);
      await tester.pump();
      expect(spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, ['a']);
      await _unmount(tester);
    });

    testWidgets('669×951: after the buttons moved to the upper pane',
        (tester) async {
      _setWindow(tester, _innerPortrait);
      final spy = await _pumpScreen(tester, requests: [_req('a', 'Mac')]);
      expect(_readFitsAbove(tester, 'ocean-mountain-river-cloud-a'), isTrue);
      // Larger text: the request no longer fits above the fold, so the
      // buttons follow the phrase — and wait again.
      _setTextScale(tester, 2.0);
      await tester.pump();
      await tester.pump();
      expect(_readFitsAbove(tester, 'ocean-mountain-river-cloud-a'), isFalse);
      await tester.ensureVisible(_sem('btn_approve'));
      await tester.pump();
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      expect(spy.approved, ['a']);
      await _unmount(tester);
    });

    testWidgets('a card reused for another request', (tester) async {
      var approvals = 0;
      Widget card(AuthRequest r) => MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AuthRequestCard(
                request: r,
                clock: () => _t0,
                onApprove: () => approvals++,
                onDeny: () {},
              ),
            ),
          );
      await tester.pumpWidget(card(_req('a', 'Mac')));
      await tester.tap(_sem('btn_approve'));
      expect(approvals, 1, reason: 'a card on screen is armed');
      await tester.pumpWidget(card(_req('b', 'Linux')));
      await tester.tap(_sem('btn_approve'));
      expect(approvals, 1, reason: 'the request under the finger changed');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(_sem('btn_approve'));
      expect(approvals, 2);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('DUO-24: continuity across fold and unfold', () {
    testWidgets('selection, tab, view and scroll survive', (tester) async {
      _setWindow(tester, _inner);
      final entries = [
        for (var i = 0; i < 30; i++)
          HistoryEntry(
            requestId: 'h$i',
            deviceType: 'Device $i',
            ipAddress: '198.51.100.$i',
            approved: i.isEven,
            respondedAt: _t0.subtract(Duration(minutes: i)),
            requestCreatedAt: _t0.subtract(Duration(minutes: i + 1)),
          ),
      ];
      final spy = _Spy(_three());
      await _pump(tester, const RequestsScreen(), overrides: [
        authRequestsProvider.overrideWith(() => spy),
        historyProvider
            .overrideWith((ref) => HistoryNotifier.inMemory(entries)),
      ]);
      await _tapId(tester, 'request_row_2');
      expect(_verifyDevice(tester), 'Windows CLI');

      await _tapId(tester, 'tab_history');
      final history = find.byKey(const PageStorageKey<String>('vault_history'));
      await tester.drag(history, const Offset(0, -300));
      await tester.pumpAndSettle();
      double offset() => tester
          .state<ScrollableState>(find
              .descendant(of: history, matching: find.byType(Scrollable))
              .first)
          .position
          .pixels;
      final before = offset();
      expect(before, greaterThan(100));

      for (final window in [_outer, _innerPortrait, _inner]) {
        _setWindow(tester, window);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(history, findsOneWidget, reason: 'History stays open');
        expect(offset(), moreOrLessEquals(before), reason: window.name);
      }
      // Back to the top of History, where its picker is.
      await tester.drag(history, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await _tapId(tester, 'tab_pending');
      expect(_verifyDevice(tester), 'Windows CLI');
      expect(tester.widget<RequestRow>(find.byType(RequestRow).at(2)).selected,
          isTrue);

      // The PIN tab stays the PIN tab.
      await _tapId(tester, 'tab_pin');
      _setWindow(tester, _outer);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(PinSection), findsOneWidget);
      _setWindow(tester, _inner);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(PinSection), findsOneWidget);
      await _unmount(tester);
    });

    for (final from in [_inner, _innerPortrait]) {
      testWidgets(
          'PIN values survive ${from.name} ↔ outer, no PinWipeReason.left',
          (tester) async {
        _setWindow(tester, from);
        final log = <PinWipeReason>[];
        await _pumpScreen(tester);
        await _tapId(tester, 'tab_pin');
        final container =
            ProviderScope.containerOf(tester.element(find.byType(PinSection)));
        final session = container.read(pinSessionProvider);
        void onWipe() {
          final e = session.wipes.value;
          if (e != null) log.add(e.reason);
        }

        session.wipes.addListener(onWipe);
        addTearDown(() => session.wipes.removeListener(onWipe));
        await tester.enterText(fieldById('pin_shift_pin'), '1234');
        await tester.pump();
        for (final window in [_outer, from, _outerLandscape, from]) {
          _setWindow(tester, window);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          expect(fieldText(tester, 'pin_shift_pin'), '1234',
              reason: window.name);
          expect(pinTabVisible.value, isTrue);
        }
        expect(log, isNot(contains(PinWipeReason.left)));
        expect(log, isEmpty);
        await _unmount(tester);
      });
    }
  });

  group('DUO-25: the lock skeleton has the screen\'s panes', () {
    for (final (window, locale) in [
      (_inner, _en),
      (_inner, _ar),
      (_innerPortrait, _en),
      (_iPadLandscape, _en),
      (_outer, _en),
    ]) {
      testWidgets('${window.name} ${locale.languageCode}', (tester) async {
        _setWindow(tester, window);
        List<Rect> panes() => [
              for (final e in find.byType(SplitPane).evaluate())
                tester.getRect(find.byWidget(e.widget)),
            ];
        await _pump(
            tester, const UnlockShell(locked: true, child: LockSkeleton()),
            locale: locale);
        final skeletonPanes = panes();
        final skeletonVerify = find.byKey(LockSkeleton.verifyKey);
        final verifyAt = skeletonVerify.evaluate().isEmpty
            ? null
            : tester.getRect(skeletonVerify).center;
        await _unmount(tester);

        await _pumpScreen(tester, locale: locale);
        final screenPanes = panes();
        expect(skeletonPanes, screenPanes);
        if (_layout(window).isCompact) {
          expect(screenPanes, isEmpty);
          expect(verifyAt, isNull);
        } else {
          final verify = tester.getRect(byId('verify_pane'));
          final pane = screenPanes.firstWhere((p) => p.contains(verify.center));
          expect(pane.contains(verifyAt!), isTrue,
              reason: 'Verify silhouette in the Verify pane');
        }
        await _unmount(tester);
      });
    }
  });

  group('DUO-26: PIN inputs and result in two panes', () {
    for (final (window, locale) in [
      (_inner, _en),
      (_inner, _ar),
      (_innerPortrait, _en),
    ]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets(
            '${window.name} ${locale.languageCode} ×$scale: every tool, no '
            'overflow', (tester) async {
          _setWindow(tester, window);
          _setTextScale(tester, scale);
          final (first, second) = _regions(window);
          final stacked = _layout(window).tier == LayoutTier.splitHorizontal;
          final rtl = locale == _ar && !stacked;
          final inputsSide = rtl ? second : first;
          final resultSide = rtl ? first : second;
          final overflows = await _overflowsDuring(() async {
            await _pumpScreen(tester, locale: locale);
            await _tapId(tester, 'tab_pin');
            for (final tool in ['shift', 'pin24', 'yubikey']) {
              await _tapId(tester, 'pin_tool_$tool');
              final inputs = tester.getRect(byId('pin_inputs'));
              final results = tester.getRect(byId('pin_results'));
              expect(inputsSide.contains(inputs.center), isTrue, reason: tool);
              expect(resultSide.contains(results.center), isTrue, reason: tool);
              // The result pane holds the tool's result card.
              expect(
                  find.descendant(
                      of: byId('pin_results'), matching: find.byType(PinCard)),
                  findsWidgets,
                  reason: tool);
              // The picker sits over the inputs.
              expect(
                  inputsSide.contains(tester.getCenter(byId('pin_tool_$tool'))),
                  isTrue);
              // Supporting cards fill the result pane under the result, so
              // it is not left mostly empty (owner feedback 2026-12-15).
              expect(
                  find
                      .descendant(
                          of: byId('pin_results'),
                          matching: find.byType(PinCard))
                      .evaluate()
                      .length,
                  greaterThan(1),
                  reason: tool);
              if (tool == 'shift') {
                expect(
                    find.descendant(
                        of: byId('pin_results'),
                        matching: byId('pin_shift_encode')),
                    findsOneWidget,
                    reason: 'PIN Shift settings live under the result');
              }
            }
          });
          expect(overflows, isEmpty);
          await _unmount(tester);
        });
      }
    }
  });

  group('DUO-27: Settings as a side panel over the second pane', () {
    for (final (window, locale) in [
      (_inner, _en),
      (_inner, _ar),
      (_innerPortrait, _en),
      (_iPadPortrait, _en),
    ]) {
      testWidgets('${window.name} ${locale.languageCode}', (tester) async {
        _setWindow(tester, window);
        await _pumpScreen(tester, locale: locale);
        await _tapId(tester, 'btn_open_settings');
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        final panel = tester.getRect(byId('settings_panel'));
        final (first, second) = _regions(window);
        final side =
            _layout(window).tier == LayoutTier.splitVertical && locale == _ar
                ? first
                : second;
        expect(side.contains(panel.topLeft), isTrue, reason: '$panel');
        expect(side.contains(panel.bottomRight), isTrue, reason: '$panel');
        expect(panel.overlaps(_band(window)), isFalse);
        await _tapId(tester, 'btn_close_settings');
        expect(byId('settings_panel'), findsNothing);
        await _unmount(tester);
      });
    }

    testWidgets('phones keep the bottom sheet', (tester) async {
      _setWindow(tester, _outer);
      await _pumpScreen(tester);
      await _tapId(tester, 'btn_open_settings');
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(byId('settings_panel'), findsNothing);
      await _unmount(tester);
    });
  });

  group('DUO-28: motion', () {
    double opacity(WidgetTester tester) => tester
        .widget<Opacity>(find
            .descendant(
                of: find.byType(SeamReveal), matching: find.byType(Opacity))
            .first)
        .opacity;
    Offset shift(WidgetTester tester) {
      final v = tester
          .widget<Transform>(find
              .descendant(
                  of: find.byType(SeamReveal), matching: find.byType(Transform))
              .first)
          .transform
          .getTranslation();
      return Offset(v.x, v.y);
    }

    for (final (window, locale, towards) in [
      (_inner, _en, -1.0),
      (_inner, _ar, 1.0),
    ]) {
      testWidgets(
          'Verify comes from the seam (${window.name} '
          '${locale.languageCode})', (tester) async {
        _setWindow(tester, window);
        await _pumpScreen(tester, locale: locale, settle: false);
        await tester.pump();
        expect(opacity(tester), lessThan(1));
        expect(shift(tester).dx.sign, towards);
        expect(shift(tester).dx.abs(), lessThanOrEqualTo(SeamReveal.distance));
        await tester.pump(SeamReveal.duration);
        await tester.pump();
        expect(opacity(tester), 1);
        // Another selection plays it again.
        await tester.tap(_sem('request_row_1'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(opacity(tester), lessThan(1));
        await tester.pump(SeamReveal.duration);
        await _unmount(tester);
      });
    }

    testWidgets('Reduce Motion: instant', (tester) async {
      _setWindow(tester, _innerPortrait);
      _setReduceMotion(tester);
      await _pumpScreen(tester, settle: false);
      await tester.pump();
      expect(opacity(tester), 1);
      expect(shift(tester), Offset.zero);
      await _unmount(tester);
    });

    testWidgets('approval: medium haptic, then the check mark', (tester) async {
      _setWindow(tester, _inner);
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _pumpScreen(tester, answer: true);
      await tester.tap(_sem('btn_approve'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(haptics, contains('HapticFeedbackType.mediumImpact'));
      expect(
          find.descendant(
              of: byId('verify_gone'),
              matching: find.byIcon(Icons.check_circle)),
          findsOneWidget);
      await _unmount(tester);
    });
  });

  // Stage 5 polish: the Verify card uses the pane's height (the buttons in
  // the thumb zone at its foot), the list rows show their time left at the
  // trailing edge, and the top bar's title and tabs share the list pane's
  // axis.
  group('stage 5: Verify fills its pane, rows end with their time left', () {
    for (final locale in [_en, _ar]) {
      for (final window in [_inner, _iPadLandscape]) {
        testWidgets(
            '${window.name} ${locale.languageCode}: buttons at the '
            "pane's foot, off the fold", (tester) async {
          _setWindow(tester, window);
          await _pumpScreen(tester, locale: locale);
          final rtl = locale == _ar;
          final (first, second) = _regions(window);
          final pane = _paneSafe(window, rtl ? first : second);
          // The demo '+' floats over the list pane (FIN-V9), never over
          // the Verify pane: nothing to keep clear at its foot.
          const fab = 0.0;
          final approve = tester.getRect(_sem('btn_approve'));
          final deny = tester.getRect(_sem('btn_deny'));
          final phrase = tester.getRect(byId('fingerprint_phrase'));
          // Night Glass draws the request on the pane (STY-04): scroll
          // padding 16 and the pane inset under the buttons — and under
          // them what Approve asks for, 10 pt below.
          final bottom = pane.bottom - fab - 16 - VerifyPane.paneInset.bottom;
          final caption = byId('text_approve_caption');
          final captionBlock = caption.evaluate().isEmpty
              ? 0.0
              : tester.getRect(caption).height + 10;
          final foot = bottom - captionBlock;
          // Whether the request fits its pane (else it scrolls, buttons
          // after the phrase).
          final scrolls = tester
                  .state<ScrollableState>(find
                      .descendant(
                          of: find.byType(VerifyPane),
                          matching: find.byType(Scrollable))
                      .first)
                  .position
                  .maxScrollExtent >
              0;
          if (!scrolls && phrase.bottom + 24 + approve.height <= foot) {
            if (caption.evaluate().isNotEmpty) {
              expect(tester.getRect(caption).bottom,
                  moreOrLessEquals(bottom, epsilon: 0.5));
            }
            expect(approve.bottom, moreOrLessEquals(foot, epsilon: 0.5));
            expect(phrase.bottom, lessThan(approve.top - 20));
          } else {
            // Taller than the pane: the card scrolls, buttons after the
            // phrase.
            expect(approve.top, greaterThan(phrase.bottom));
          }
          expect(deny.bottom, moreOrLessEquals(approve.bottom, epsilon: 1));
          final band = _band(window);
          expect(approve.overlaps(band), isFalse);
          expect(deny.overlaps(band), isFalse);
          await _unmount(tester);
        });
      }

      testWidgets(
          'inner landscape ${locale.languageCode}: a row ends with its '
          'time in mono', (tester) async {
        _setWindow(tester, _inner);
        await _pumpScreen(tester, locale: locale);
        final row = tester.getRect(_sem('request_row_0'));
        final finder = find
            .descendant(
                of: _sem('request_row_0'),
                matching: find.byKey(const ValueKey('request_row_time')))
            .first;
        final time = tester.getRect(finder);
        expect(tester.widget<Text>(finder).data, '4:00');
        expect(tester.widget<Text>(finder).style!.fontFamily, 'monospace');
        if (locale == _ar) {
          // Mirrored: at the left end.
          expect(time.left - row.left, lessThan(40));
        } else {
          expect(row.right - time.right, lessThan(40));
        }
        await _unmount(tester);
      });
    }

    testWidgets('inner landscape: title and tabs centred over the list pane',
        (tester) async {
      _setWindow(tester, _inner);
      await _pumpScreen(tester);
      final list = _paneSafe(_inner, _regions(_inner).$1);
      final title = tester.getRect(find.text('Login requests'));
      final vault = tester.getRect(byId('tab_vault'));
      final pin = tester.getRect(byId('tab_pin'));
      expect(title.center.dx, moreOrLessEquals(list.center.dx, epsilon: 1));
      expect((vault.left + pin.right) / 2,
          moreOrLessEquals(list.center.dx, epsilon: 1));
      await _unmount(tester);
    });
  });
}
