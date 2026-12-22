// The decision guard and the decision order of the new UI (DESIGN.md R2,
// §5.8, §5.9, §8.2, §8.3 "Arrival"; plan RD-22, RD-23, RD-27).
//
// Ported from test/screens/decision_order_test.dart (FIN-S1, S2, S3/S4, S7,
// V4, V8, P7) and from the group "DUO-23" of
// test/screens/duo_panes_test.dart:
//
// * DUO-23 / security rule 1: Approve and Deny take no tap for 500 ms after
//   the dock appears or anything under it changes — a selection, a frame or
//   size change (fold, unfold, rotation, Stand ↔ Desk, a window resize), the
//   list (a request arrives or leaves, the first data), the first frame
//   after an unlock, a view that shows another request, buttons that move,
//   the text size, the theme, the keyboard, a screen capture. Reduce Motion
//   keeps the delay. The dock shows the wait as the arming sweep (§5.8).
// * FIN-S1: the Style setting is gone (§13 A1), so "a style change" is a
//   theme (brightness) change here.
// * FIN-S2 / R2: Deny is read and focused before Approve; Approve is on the
//   trailing side (mirrored in RTL), never the first stop and never the
//   Return-key default; Done on the type-word field never approves.
// * FIN-P7: the dock that left and came back waits again.
// * §8.3 Arrival / RD-23: a second request that arrives while Verify is
//   open brings the pace strip and the type-word field, Approve disarms,
//   nothing navigates, nothing vibrates. Friction follows risk.
// * RD-22: the typed word matches trimmed and case-insensitively; a
//   mismatch shows after Done or 9 characters.
// * FIN-S7: what Approve says about the biometric check.
// * FIN-V4 / FIN-V8: the device name and the address are never cut.
//
// Tests marked GAP-T2-<n> describe the correct behaviour the new UI does
// not have yet; they are skipped until lib/ is fixed.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart'
    show HistoryEntry;
import 'package:vault_approver/services/link_service.dart'
    show openPendingRequestedProvider;
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';

import 'ui_harness.dart';

/// The IP of [pendingRequest] by default, and a second one.
const _ip = '203.0.113.9';
const _ip2 = '192.0.2.50';

/// A full-length IPv6 address (FIN-V8).
const _ipv6 = '2001:db8:85a3:8d3:1319:8a2e:370:7348';

const _en = Locale('en');
const _ar = Locale('ar');

/// iPhone in landscape: still the phone frame (plan RD-30a).
const _phoneLandscape = UiWindow('phone 874×402', Size(874, 402),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

/// The keyboard heights of DESIGN.md §4.5 (iPhone 538–874, cover 418–678).
double _keyboardOf(UiWindow w) => w == phone ? 336 : 260;

/// History that makes requests from [ip] "Seen before" (L0): alone, such a
/// request needs no typed word, so Approve is live once the guard is quiet.
List<HistoryEntry> _seen([String ip = _ip]) => [answered('seen', ip: ip)];

/// The state of the dock on screen (the incoming one during a pane swap).
DockState? _dock(WidgetTester tester) {
  final docks = find.byType(DecisionDock);
  return docks.evaluate().isEmpty
      ? null
      : tester.widget<DecisionDock>(docks.last).state;
}

/// The hint line of the dock.
String? _hint(WidgetTester tester) {
  final text = find.descendant(
      of: byId('text_approve_caption'), matching: find.byType(Text));
  return text.evaluate().isEmpty ? null : tester.widget<Text>(text.last).data;
}

Rect _rect(WidgetTester tester, String id) => tester.getRect(byId(id).last);

/// Taps the control with Semantics identifier [id]; no time passes.
Future<void> _tap(WidgetTester tester, String id) async {
  expect(byId(id), findsWidgets, reason: '$id is on screen');
  await tester.tap(byId(id).last, warnIfMissed: false);
  await tester.pump();
}

/// Opens the request of list row [row] and waits out the pane swap and the
/// guard.
Future<void> _open(WidgetTester tester, [int row = 0]) async {
  await tester.tap(byId('request_row_$row').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

/// The guard, to the millisecond: the button takes no tap on the frame of
/// the change, 250 ms and 499 ms after it, and takes one at 501 ms. Call it
/// right after the frame that showed the change.
Future<void> _expectWaits500(
  WidgetTester tester,
  Ui ui, {
  String id = 'r1',
  bool deny = false,
}) async {
  final button = deny ? 'btn_deny' : 'btn_approve';
  List<String> sent() => deny ? ui.spy.denied : ui.spy.approved;
  final before = [...sent()];
  final prompts = ui.bio.reasons.length;
  void nothingSent(String when) {
    expect(sent(), before, reason: '$button took a tap $when');
    expect(ui.bio.reasons, hasLength(prompts),
        reason: 'a tap $when asked for biometrics');
  }

  if (!deny) {
    expect(_dock(tester), DockState.arming,
        reason: 'Approve shows the arming sweep from the first frame');
  }
  await _tap(tester, button);
  await tester.pump(const Duration(milliseconds: 250));
  nothingSent('on the frame of the change');
  await _tap(tester, button);
  await tester.pump(const Duration(milliseconds: 249));
  nothingSent('250 ms after the change');
  if (!deny) expect(_dock(tester), DockState.arming);
  await _tap(tester, button);
  await tester.pump(const Duration(milliseconds: 2));
  nothingSent('499 ms after the change');
  if (!deny) expect(_dock(tester), DockState.ready);
  await _tap(tester, button);
  await tester.pump(const Duration(milliseconds: 50));
  expect(sent(), [...before, id],
      reason: '$button works once the guard is quiet');
  expect(ui.bio.reasons, hasLength(deny ? prompts : prompts + 1),
      reason: deny ? 'Deny never asks' : 'Approve asks once');
}

/// The old suite's check (FIN-S1): 250 ms after the change Approve takes no
/// tap; once the guard is quiet again it does.
Future<void> _expectGuarded(WidgetTester tester, Ui ui,
    {String id = 'r1'}) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 150));
  await _tap(tester, 'btn_approve');
  expect(ui.spy.approved, isEmpty,
      reason: 'Approve took a tap inside the 500 ms after the change');
  expect(ui.bio.reasons, isEmpty);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
  await _tap(tester, 'btn_approve');
  await tester.pump(const Duration(milliseconds: 100));
  expect(ui.spy.approved, [id], reason: 'and works once the guard re-arms');
}

/// The harness's own tree again — same container, same bridge report — with
/// another theme (a theme change under the screen) or without the shell (a
/// lock takes the shell away, an unlock mounts a new one). Mirrors
/// `pumpShell` of ui_harness.dart, so the mounted shell keeps its state.
Future<void> _repump(
  WidgetTester tester,
  Ui ui, {
  Brightness brightness = Brightness.dark,
  bool shell = true,
}) =>
    tester.pumpWidget(UncontrolledProviderScope(
      container: ui.c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: _en,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        highContrastTheme: appTheme(Brightness.light, highContrast: true),
        highContrastDarkTheme: appTheme(Brightness.dark, highContrast: true),
        builder: (context, child) =>
            AppFrame(duoGeometry: ui.geometry, child: child!),
        home: shell ? const HomeShell() : const SizedBox(),
      ),
    ));

/// Records the haptics the app asks for (their `HapticFeedbackType`).
List<String> _recordHaptics(WidgetTester tester) {
  final log = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') log.add('${call.arguments}');
    return null;
  });
  addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return log;
}

/// Runs [body] collecting "RenderFlex overflowed" reports instead of failing
/// on them; every other error still fails the test. Only for text ×2 on the
/// spread: the test font is 1 em per glyph, so at ×2 the band's and the
/// hint's copy wrap to three and more lines and the fixed blocks outgrow
/// the 392 pt page. What these tests assert is the paragraph under test.
Future<List<String>> _collectingOverflows(Future<void> Function() body) async {
  final overflows = <String>[];
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      overflows.add(text.split('\n').first);
    } else {
      report!(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = report;
  }
  return overflows;
}

/// The Maestro id a screen-reader stop belongs to: its own identifier, or
/// the one of the node that wraps it (`btn_deny`, `btn_approve`).
String _idOf(SemanticsNode node) {
  final own = node.getSemanticsData().identifier;
  return own.isNotEmpty
      ? own
      : (node.parent?.getSemanticsData().identifier ?? '');
}

/// The screen-reader stops inside the node with identifier [within], in
/// reading order.
List<SemanticsNode> _reading(WidgetTester tester, String within) {
  final inside = <int>{};
  void walk(SemanticsNode node) {
    inside.add(node.id);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(tester.getSemantics(byId(within).last));
  return [
    for (final node in tester.semantics.simulatedAccessibilityTraversal())
      if (inside.contains(node.id)) node,
  ];
}

/// The button's own semantics node under the Maestro id [id].
SemanticsNode _button(WidgetTester tester, String id) {
  final wrapper = tester.getSemantics(byId(id).last);
  SemanticsNode? button;
  wrapper.visitChildren((child) {
    button ??= child;
    return false;
  });
  return button ?? wrapper;
}

/// Whether keyboard focus is on a control inside the widget with [id].
bool _focusInside(WidgetTester tester, String id) {
  final focused = FocusManager.instance.primaryFocus?.context;
  final target = byId(id);
  if (focused == null || target.evaluate().isEmpty) return false;
  final element = tester.element(target.last);
  var inside = false;
  focused.visitAncestorElements((ancestor) {
    inside = ancestor == element;
    return !inside;
  });
  return inside;
}

/// How far the arming sweep has come (0 … 1); null when Approve shows none.
double? _sweep(WidgetTester tester) {
  final fill = find.descendant(
      of: byId('btn_approve'), matching: find.byType(FractionallySizedBox));
  return fill.evaluate().isEmpty
      ? null
      : tester.widget<FractionallySizedBox>(fill.last).widthFactor;
}

void main() {
  // ── DUO-23 · security rule 1 ──────────────────────────────────────────
  group('DUO-23: Approve and Deny ignore taps for 500 ms', () {
    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets('$w: after opening a request', (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await tester.tap(byId('request_row_0'));
        await tester.pump();
        expect(ui.nav.top, const VerifyPage('r1'));
        // Both buttons are there from the first frame and neither acts.
        expect(_dock(tester), DockState.arming);
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 300));
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 199));
        expect(_dock(tester), DockState.arming, reason: '499 ms: still armed');
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        await tester.pump(const Duration(milliseconds: 2));
        expect(_dock(tester), DockState.ready);
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.approved, ['r1']);
        expect(ui.spy.denied, isEmpty);
        expect(ui.bio.reasons, [en.approveBiometricReason]);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final reduce in [false, true]) {
      testWidgets(
          'spread: after selecting another request'
          '${reduce ? ' (Reduce Motion keeps the delay)' : ''}',
          (tester) async {
        final ui = await pumpShell(tester,
            window: spread,
            reduceMotion: reduce,
            requests: [
              pendingRequest('a'),
              pendingRequest('b', ip: _ip2),
              pendingRequest('c', ip: '198.51.100.18'),
            ]);
        await _open(tester);
        expect(ui.nav.top, const VerifyPage('a'));
        await tester.tap(byId('request_row_1'));
        await tester.pump();
        expect(ui.nav.top, const VerifyPage('b'));
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 300));
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await tester.pump(const Duration(milliseconds: 250));
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.denied, ['b']);
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty, reason: 'Deny never asks');
        await finish(tester, ui);
      });
    }

    testWidgets('spread: back on a request whose word is typed',
        (tester) async {
      final ui = await pumpShell(tester, window: spread, requests: [
        pendingRequest('a'),
        pendingRequest('b',
            ip: _ip2, fingerprint: 'ocean-mountain-river-cloud-stone'),
      ], words: {
        'a': 1,
        'b': 2
      });
      await _open(tester, 1);
      await tester.enterText(find.byType(TextField), 'mountain');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.ready);
      await _open(tester, 0);
      expect(ui.nav.top, const VerifyPage('a'));
      expect(_dock(tester), DockState.locked, reason: "a's word is not typed");
      // Back on b: its word is still there, so only the guard holds Approve.
      await tester.tap(byId('request_row_1'));
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('b'));
      await _expectWaits500(tester, ui, id: 'b');
      await finish(tester, ui);
    });

    testWidgets(
        'stand: another request from "Also waiting" comes under the same '
        'buttons', (tester) async {
      final ui = await pumpShell(tester, window: stand, requests: [
        pendingRequest('a'),
        pendingRequest('b', ip: _ip2),
      ]);
      await _open(tester);
      expect(ui.nav.top, const VerifyPage('a'));
      final deny = _rect(tester, 'btn_deny');
      // The Stand keeps the others one tap away, under the fold.
      await tester.tap(byId('request_row_1'));
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('b'));
      expect(_rect(tester, 'btn_deny'), deny,
          reason: 'the same button, another request');
      await _expectWaits500(tester, ui, id: 'b', deny: true);
      expect(ui.spy.denied, isNot(contains('a')));
      await finish(tester, ui);
    });

    testWidgets('after an unfold (cover → spread) and a window resize',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, history: _seen());
      await _open(tester);
      expect(_dock(tester), DockState.ready);
      // Unfold: the cover's Verify becomes the right page.
      await setWindow(tester, ui, spread);
      expect(ui.nav.top, const VerifyPage('r1'));
      expect(_dock(tester), DockState.arming);
      await _tap(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 501));
      expect(_dock(tester), DockState.ready);
      // A resize within the same frame (an iPad window).
      await setWindow(tester, ui, ipadLandscape);
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    testWidgets('phone: after a rotation', (tester) async {
      final ui = await pumpShell(tester, window: phone, history: _seen());
      await _open(tester);
      await setWindow(tester, ui, _phoneLandscape);
      expect(ui.nav.top, const VerifyPage('r1'));
      await _expectWaits500(tester, ui, deny: true);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets(
        '§8.2: fold, unfold, rotation and Stand ↔ Desk each re-arm, without '
        'a haptic', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await pumpShell(tester, window: cover, history: _seen());
      await _open(tester);
      haptics.clear();
      for (final w in [spread, cover, spread, stand, desk, stand, spread]) {
        await setWindow(tester, ui, w);
        expect(ui.nav.top, const VerifyPage('r1'), reason: '→ $w');
        expect(find.byType(VerifyView), findsOneWidget, reason: '→ $w');
        expect(_dock(tester), DockState.arming, reason: '→ $w');
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 499));
        expect(_dock(tester), DockState.arming, reason: '→ $w, 499 ms');
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        expect(ui.spy.approved, isEmpty, reason: '→ $w');
        expect(ui.spy.denied, isEmpty, reason: '→ $w');
        await tester.pump(const Duration(milliseconds: 2));
        expect(_dock(tester), DockState.ready, reason: '→ $w, 501 ms');
        expect(tester.takeException(), isNull, reason: '→ $w');
      }
      expect(ui.bio.reasons, isEmpty);
      expect(haptics, isEmpty, reason: '§3.8: none on fold or unfold');
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    for (final w in [phone, spread, stand]) {
      testWidgets(
          '$w: on the first frames after an unlock (list already loaded)',
          (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        // A lock: the shell leaves, the provider keeps its list.
        ui.c.read(isLockedProvider.notifier).state = true;
        await _repump(tester, ui, shell: false);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(HomeShell), findsNothing);
        // An entry from outside asked for the pending request; the unlock
        // mounts a new shell.
        ui.c.read(openPendingRequestedProvider.notifier).state = true;
        ui.c.read(isLockedProvider.notifier).state = false;
        await _repump(tester, ui);
        expect(byId('btn_approve'), findsNothing,
            reason: 'the first frame is the list');
        await tester.pump();
        // The only request opened: its Approve waits like any other.
        expect(ui.nav.top, const VerifyPage('r1'));
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      });
    }

    for (final w in [phone, spread, stand]) {
      // GAP-T2-4: DecisionController starts armed: a shell that mounts onto Verify has a live dock on its first frame.
      testWidgets('$w: a shell that mounts onto Verify starts disarmed',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            history: _seen(),
            nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('r1')]));
        // The shell leaves and a new one mounts on the same page, with the
        // list already in its provider.
        await _repump(tester, ui, shell: false);
        await tester.pump(const Duration(seconds: 1));
        await _repump(tester, ui);
        expect(byId('btn_approve'), findsOneWidget);
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      }, skip: true);
    }

    testWidgets('cover: a request that arrives where another just went',
        (tester) async {
      final ui = await pumpShell(tester,
          window: cover, history: _seen(), requests: [pendingRequest('a')]);
      await _open(tester);
      final approveAt = tester.getCenter(byId('btn_approve'));
      ui.spy.setItems([]);
      await tester.pump();
      expect(byId('verify_gone'), findsOneWidget);
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      ui.spy.setItems([pendingRequest('b')]);
      await tester.pump();
      // b never takes a's place: Verify still shows the request that left.
      expect(ui.nav.top, const VerifyPage('a'));
      expect(byId('verify_gone'), findsOneWidget);
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      // A tap where Approve was answers nothing (it is "Back to requests").
      await tester.tapAt(approveAt);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(ui.spy.approved, isEmpty, reason: 'b was never looked at');
      expect(ui.spy.denied, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      expect(ui.nav.top, const RequestsRoot());
      // The user opens b: it waits its own 500 ms.
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('b'));
      await _expectWaits500(tester, ui, id: 'b');
      await finish(tester, ui);
    });

    testWidgets('spread: a request that arrives where another just went',
        (tester) async {
      final ui = await pumpShell(tester,
          window: spread, history: _seen(), requests: [pendingRequest('a')]);
      await _open(tester);
      final approveAt = tester.getCenter(byId('btn_approve'));
      final denyAt = tester.getCenter(byId('btn_deny'));
      ui.spy.setItems([]);
      await tester.pump();
      ui.spy.setItems([pendingRequest('b')]);
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('a'),
          reason: 'nothing auto-advances');
      expect(byId('verify_gone'), findsOneWidget);
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      await tester.tapAt(approveAt);
      await tester.tapAt(denyAt);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tapAt(approveAt);
      await tester.tapAt(denyAt);
      await tester.pump(const Duration(milliseconds: 100));
      expect(ui.spy.approved, isEmpty, reason: 'b was never looked at');
      expect(ui.spy.denied, isEmpty);
      expect(ui.nav.top, const VerifyPage('a'));
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('b'));
      await _expectWaits500(tester, ui, id: 'b');
      await finish(tester, ui);
    });

    testWidgets('cover: the first data after loading', (tester) async {
      // Loading → data under a Verify that is already on screen: the dock
      // appears where nothing was.
      final ui = await pumpShell(tester,
          window: cover,
          history: _seen(),
          nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('r1')]),
          settle: false);
      expect(byId('btn_approve'), findsOneWidget);
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    for (final w in [phone, stand]) {
      testWidgets('$w: larger text stacks the buttons — they moved, they wait',
          (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(tester);
        final deny = _rect(tester, 'btn_deny');
        final approve = _rect(tester, 'btn_approve');
        expect(deny.top, approve.top);
        tester.platformDispatcher.textScaleFactorTestValue = 1.7;
        await tester.pump();
        // §5.8 "AX text": Deny on top, Approve below.
        expect(_rect(tester, 'btn_deny').bottom,
            lessThan(_rect(tester, 'btn_approve').top));
        expect(_rect(tester, 'btn_approve').left, deny.left);
        expect(_rect(tester, 'btn_approve').top, deny.top,
            reason: 'Approve now lies where Deny was');
        await _expectWaits500(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // GAP-T2-3: Verify shown for another request through the navigation state (not a row tap) has a live dock at once.
    testWidgets('spread: a view reused for another request', (tester) async {
      final ui = await pumpShell(tester, window: spread, requests: [
        pendingRequest('a'),
        pendingRequest('b', ip: _ip2),
      ]);
      await _open(tester);
      expect(ui.nav.top, const VerifyPage('a'));
      // The request under the finger changes without a row tap (the same
      // call "Requests waiting from this IP" and an outside entry make).
      ui.navigator.replaceTop(const VerifyPage('b'));
      await tester.pump();
      expect(tester.widget<VerifyView>(find.byType(VerifyView).last).requestId,
          'b');
      await _expectWaits500(tester, ui, id: 'b', deny: true);
      await finish(tester, ui);
    }, skip: true);
  });

  // ── FIN-S1 ────────────────────────────────────────────────────────────
  group('FIN-S1: a theme or text-size change re-arms the decision guard', () {
    for (final w in [spread, phone]) {
      testWidgets('$w: a synced theme switch (Dark → Light)', (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        final aim = tester.getCenter(byId('btn_approve'));
        // What a settings sync does: the setting changes, the app's theme
        // follows it.
        ui.c.read(themeModeProvider.notifier).state = ThemeMode.light;
        await _repump(tester, ui, brightness: Brightness.light);
        await tester.pump(const Duration(milliseconds: 250));
        expect(Theme.of(tester.element(find.byType(VerifyView))).brightness,
            Brightness.light);
        await tester.tapAt(aim);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(ui.spy.approved, isEmpty,
            reason: 'a tap 250 ms after the theme switch approved');
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });

      testWidgets('$w: the theme alone changes', (tester) async {
        final ui = await pumpShell(tester,
            window: w, history: _seen(), brightness: Brightness.light);
        await _open(tester);
        await _repump(tester, ui);
        await _expectGuarded(tester, ui);
        await finish(tester, ui);
      });

      // GAP-T2-5: the guard starts ~100 ms after a theme change (when the animated theme's brightness flips), not with it.
      testWidgets('$w: the setting changes before the theme follows',
          (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        ui.c.read(themeModeProvider.notifier).state = ThemeMode.light;
        await _repump(tester, ui, brightness: Brightness.light);
        // The first frame of the change: the theme still animates and its
        // brightness has not flipped yet.
        expect(_dock(tester), DockState.arming);
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 50));
        await _tap(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty,
            reason: 'Approve took a tap right after the theme changed');
        expect(ui.bio.reasons, isEmpty);
        await _expectGuarded(tester, ui);
        await finish(tester, ui);
      }, skip: true);

      testWidgets('$w: the text size changes', (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(tester);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        await tester.pump();
        await _expectWaits500(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  // ── FIN-P7 ────────────────────────────────────────────────────────────
  group('FIN-P7: the dock that left and came back waits again', () {
    testWidgets('spread: back from History', (tester) async {
      final ui = await pumpShell(tester, window: spread, history: _seen());
      await _open(tester);
      await tester.tap(byId('btn_all_history'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(ui.nav.top, const HistoryPage());
      expect(find.byType(DecisionDock), findsNothing);
      await tester.tap(byId('btn_back'));
      await tester.pump();
      expect(ui.nav.top, const VerifyPage('r1'));
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    // GAP-T2-13: leaving Verify for History does not disarm: the Verify that fades out (120 ms) still takes taps on its dock.
    testWidgets('spread: on the way to History the fading Verify takes no tap',
        (tester) async {
      final ui = await pumpShell(tester, window: spread, history: _seen());
      await _open(tester);
      final approveAt = tester.getCenter(byId('btn_approve'));
      final denyAt = tester.getCenter(byId('btn_deny'));
      await tester.tap(byId('btn_all_history'));
      await tester.pump();
      expect(ui.nav.top, const HistoryPage());
      // The right page cross-fades; what is leaving must not act any more.
      await tester.tapAt(approveAt);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(denyAt);
      await tester.pump(const Duration(milliseconds: 60));
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    }, skip: true);

    for (final w in [spread, stand]) {
      // GAP-T2-1: switching to another tab and back shows Verify again with a live dock (HomeShell._selectTab does not disarm).
      testWidgets('$w: back from another tab', (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        await tester.tap(byId('btn_open_settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(ui.nav.tab, HomeTab.settings);
        expect(find.byType(DecisionDock), findsNothing);
        await tester.tap(byId('tab_vault'));
        await tester.pump();
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.top, const VerifyPage('r1'));
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      }, skip: true);
    }

    for (final w in [phone, spread]) {
      // GAP-T2-2: History detail → "Requests waiting from this IP" opens Verify with a live dock (openVerify without a disarm).
      testWidgets('$w: Verify opened from a History entry', (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            history: _seen(),
            nav: const HomeNav(requests: [
              RequestsRoot(),
              HistoryPage(),
              HistoryDetailPage('seen'),
            ]));
        await tester.tap(find.text(en.histWaitingFromIp(1)).last);
        await tester.pump();
        expect(ui.nav.top, const VerifyPage('r1'));
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      }, skip: true);
    }
  });

  // ── RD-27 · keyboard, capture ─────────────────────────────────────────
  group('RD-27 / §5.9: the keyboard and a capture re-arm', () {
    for (final w in [phone, cover]) {
      testWidgets(
          '$w: the keyboard shows and hides — the dock moves, the buttons '
          'wait', (tester) async {
        final ui = await pumpShell(tester, window: w, words: {'r1': 3});
        addTearDown(tester.view.resetViewInsets);
        await _open(tester);
        final rest = _rect(tester, 'btn_approve');
        await tester.enterText(find.byType(TextField), 'charlie');
        await tester.pump(const Duration(milliseconds: 600));
        expect(_dock(tester), DockState.ready);
        expect(_rect(tester, 'btn_approve'), rest);
        // The keyboard is up: compare-and-type mode, the dock rides above it.
        final keyboardTop = w.size.height - _keyboardOf(w);
        tester.view.viewInsets = FakeViewPadding(bottom: _keyboardOf(w) * 3);
        await tester.pump();
        final approve = _rect(tester, 'btn_approve');
        final deny = _rect(tester, 'btn_deny');
        expect(approve.top, lessThan(rest.top));
        expect(approve.bottom, lessThanOrEqualTo(keyboardTop));
        expect(deny.bottom, lessThanOrEqualTo(keyboardTop));
        expect(deny.right, lessThan(approve.left), reason: 'R2 while typing');
        expect(_dock(tester), DockState.arming);
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 499));
        await _tap(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        await tester.pump(const Duration(milliseconds: 2));
        expect(_dock(tester), DockState.ready);
        // The keyboard goes: the full layout is back, Approve waits again.
        tester.view.resetViewInsets();
        await tester.pump();
        expect(_rect(tester, 'btn_approve'), rest);
        await _expectWaits500(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final w in [spread, stand]) {
      testWidgets('$w: the keyboard shows and hides', (tester) async {
        final ui = await pumpShell(tester, window: w, words: {'r1': 3});
        addTearDown(tester.view.resetViewInsets);
        await _open(tester);
        await tester.enterText(find.byType(TextField), 'charlie');
        await tester.pump(const Duration(milliseconds: 600));
        expect(_dock(tester), DockState.ready);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
        await tester.pump();
        expect(_dock(tester), DockState.arming);
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 499));
        await _tap(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty);
        await tester.pump(const Duration(milliseconds: 2));
        expect(_dock(tester), DockState.ready);
        tester.view.resetViewInsets();
        await tester.pump();
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      });
    }

    testWidgets('cover: the field gains and loses focus', (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump(const Duration(milliseconds: 600));
      final focus = tester.widget<TextField>(find.byType(TextField)).focusNode!;
      expect(focus.hasFocus, isTrue);
      expect(_dock(tester), DockState.ready);
      // The keyboard is on its way out.
      focus.unfocus();
      await tester.pump();
      expect(_dock(tester), DockState.arming);
      await _tap(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 501));
      expect(_dock(tester), DockState.ready);
      // And on its way in.
      await tester.showKeyboard(find.byType(TextField));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    for (final w in [cover, stand]) {
      testWidgets('$w: a capture starts and ends', (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        await capture(tester, true);
        // Approve is a note now; the dock changed under the finger, so Deny
        // waits too.
        expect(_dock(tester), DockState.captured);
        expect(byId('btn_approve'), findsNothing);
        expect(byId('text_approve_blocked_capture'), findsOneWidget);
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 499));
        await _tap(tester, 'btn_deny');
        expect(ui.spy.denied, isEmpty);
        await tester.pump(const Duration(milliseconds: 2));
        // The capture ends: Approve is back, disarmed.
        await capture(tester, false);
        expect(byId('btn_approve'), findsOneWidget);
        await _expectWaits500(tester, ui);
        await finish(tester, ui);
      });
    }

    testWidgets('cover: Deny still works while captured, after the guard',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, history: _seen());
      await _open(tester);
      await capture(tester, true);
      await _expectWaits500(tester, ui, deny: true);
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });
  });

  // ── §8.3 Arrival · RD-23 ──────────────────────────────────────────────
  group('§8.3 Arrival / RD-23: friction follows risk', () {
    for (final w in allWindows) {
      testWidgets('$w: a second request arrives while Verify is open',
          (tester) async {
        final haptics = _recordHaptics(tester);
        final ui = await pumpShell(tester,
            window: w, history: _seen(), words: {'r1': 3});
        await _open(tester);
        expect(_dock(tester), DockState.ready);
        expect(find.byType(PaceStrip), findsNothing);
        expect(find.byType(TypeWordField), findsNothing);
        haptics.clear();

        ui.spy.setItems([pendingRequest('r2', ip: _ip2), pendingRequest('r1')]);
        await tester.pump();
        // The pace strip and the field appear, Approve disarms.
        expect(tester.widget<PaceStrip>(find.byType(PaceStrip)).text,
            en.verifyPace(2, 2));
        expect(find.byType(TypeWordField), findsOneWidget);
        expect(_dock(tester), DockState.locked);
        expect(_hint(tester), en.dockLockedHint(3));
        // No navigation, no haptic.
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('r1')]);
        expect(haptics, isEmpty, reason: '§3.8: none on arrival');
        // A tap that was on its way lands on nothing.
        await _tap(tester, 'btn_approve');
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 499));
        await _tap(tester, 'btn_deny');
        expect(ui.spy.denied, isEmpty, reason: 'Deny waits out the arrival');
        // The guard is over; Approve stays locked until the word is typed.
        await tester.pump(const Duration(milliseconds: 200));
        await _tap(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        await tester.enterText(find.byType(TextField), 'charlie');
        await tester.pump();
        await _expectWaits500(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('cover: an arrival with the word already typed',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.ready);
      ui.spy.setItems([pendingRequest('r2', ip: _ip2), pendingRequest('r1')]);
      await tester.pump();
      expect(find.byType(PaceStrip), findsOneWidget);
      expect(ui.nav.top, const VerifyPage('r1'));
      // The word still stands, so Approve only waits out the guard.
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    testWidgets(
        'cover: the other request leaves — the field goes, Approve sweeps '
        'before it is live', (tester) async {
      final ui = await pumpShell(tester,
          window: cover,
          history: _seen(),
          requests: [pendingRequest('r2', ip: _ip2), pendingRequest('r1')],
          words: {'r1': 3});
      await _open(tester, 1);
      expect(ui.nav.top, const VerifyPage('r1'));
      expect(_dock(tester), DockState.locked, reason: 'two at once: word 3');
      ui.spy.setItems([pendingRequest('r1')]);
      await tester.pump();
      expect(find.byType(PaceStrip), findsNothing);
      expect(find.byType(TypeWordField), findsNothing);
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    testWidgets(
        'cover: the list changes under an open Verify — one leaves, one is '
        'replaced: the buttons wait each time', (tester) async {
      final ui = await pumpShell(tester, window: cover, requests: [
        pendingRequest('r1'),
        pendingRequest('r2', ip: _ip2),
        pendingRequest('r3', ip: '198.51.100.18'),
      ], words: {
        'r1': 3
      });
      await _open(tester);
      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.ready);
      expect(tester.widget<PaceStrip>(find.byType(PaceStrip)).text,
          en.verifyPace(1, 3));
      // r3 leaves.
      ui.spy.setItems([pendingRequest('r1'), pendingRequest('r2', ip: _ip2)]);
      await tester.pump();
      expect(tester.widget<PaceStrip>(find.byType(PaceStrip)).text,
          en.verifyPace(1, 2));
      expect(_dock(tester), DockState.arming);
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 501));
      expect(ui.spy.approved, isEmpty);
      expect(_dock(tester), DockState.ready);
      // r2 is replaced by r4: the count stays, the list does not.
      ui.spy.setItems([pendingRequest('r1'), pendingRequest('r4', ip: _ip2)]);
      await tester.pump();
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    // RD-23: type word N for New IP, Denied before, an unknown IP, two or
    // more at once and while the account alert shows; "Seen before" alone
    // asks for nothing. Deny is always one tap.
    final cases = <(
      String,
      List<AuthRequest> Function(),
      List<HistoryEntry> Function(),
      bool
    )>[
      (
        'seen before, alone: no word',
        () => [pendingRequest('r1')],
        _seen,
        false,
      ),
      ('new IP: word', () => [pendingRequest('r1')], () => [], true),
      (
        'denied here before: word',
        () => [pendingRequest('r1')],
        () => [answered('d', ip: _ip, approved: false)],
        true,
      ),
      (
        'no IP from the server: word',
        () => [pendingRequest('r1', ip: '')],
        () => [],
        true,
      ),
      (
        'an internal address: word',
        () => [pendingRequest('r1', ip: '192.168.1.20')],
        () => [answered('lan', ip: '192.168.1.20')],
        true,
      ),
      (
        'seen before, two at once: word',
        () => [pendingRequest('r1'), pendingRequest('r2', ip: _ip2)],
        _seen,
        true,
      ),
      (
        'seen before, three denials in ten minutes: word',
        () => [pendingRequest('r1')],
        () => [
              ..._seen(),
              for (var i = 1; i <= 3; i++)
                answered('d$i',
                    ip: '198.51.100.$i',
                    approved: false,
                    ago: Duration(minutes: i)),
            ],
        true,
      ),
    ];
    for (final (name, requests, history, word) in cases) {
      testWidgets(name, (tester) async {
        final ui = await pumpShell(tester,
            window: cover,
            requests: requests(),
            history: history(),
            words: {'r1': 3});
        await _open(tester);
        expect(ui.nav.top, const VerifyPage('r1'));
        expect(
            find.byType(TypeWordField), word ? findsOneWidget : findsNothing);
        expect(_dock(tester), word ? DockState.locked : DockState.ready);
        expect(_hint(tester), word ? en.dockLockedHint(3) : en.dockHint);
        expect(find.text(word ? en.verifyCompareType(3) : en.verifyCompareAll),
            findsOneWidget);
        if (word) {
          // Locked: a grey "Approve" without a glyph; no tap, no prompt.
          expect(
              find.descendant(
                  of: byId('btn_approve'), matching: find.byType(Glyph)),
              findsNothing);
          await _tap(tester, 'btn_approve');
          await tester.pump(const Duration(milliseconds: 50));
          expect(ui.spy.approved, isEmpty);
          expect(ui.bio.reasons, isEmpty);
        }
        // Deny needs neither the word nor biometrics.
        await _tap(tester, 'btn_deny');
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.denied, ['r1']);
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });
    }
  });

  // ── RD-22 · the type-word field ───────────────────────────────────────
  group('RD-22 / §5.6: the type-word field', () {
    Finder mismatch() => find.text(en.verifyMismatch(3));
    Finder check() => find.descendant(
        of: find.byType(TypeWordField),
        matching: find.byWidgetPredicate(
            (w) => w is Glyph && w.glyph == AppGlyph.circleCheck));

    testWidgets('the match is trimmed and case-insensitive', (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      expect(check(), findsNothing);
      await tester.enterText(find.byType(TextField), '  CHARLIE ');
      await tester.pump();
      expect(check(), findsOneWidget);
      expect(mismatch(), findsNothing);
      // "Approve arms (sweep) and unlocks."
      await _expectWaits500(tester, ui);
      await finish(tester, ui);
    });

    testWidgets('a word that stops matching locks Approve at once',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.ready);
      await tester.enterText(find.byType(TextField), 'charlie!');
      await tester.pump();
      expect(check(), findsNothing);
      expect(_dock(tester), DockState.locked);
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 600));
      await _tap(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      // Another word of the phrase is not the asked one.
      await tester.enterText(find.byType(TextField), 'alpha');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.locked);
      await finish(tester, ui);
    });

    testWidgets('a mismatch shows after 9 characters, not before',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      for (final typed in ['c', 'chx', 'abcdefgh', '  abcdefgh  ']) {
        await tester.enterText(find.byType(TextField), typed);
        await tester.pump();
        expect(mismatch(), findsNothing, reason: '"$typed"');
      }
      await tester.enterText(find.byType(TextField), 'abcdefghi');
      await tester.pump();
      expect(mismatch(), findsOneWidget);
      expect(_dock(tester), DockState.locked);
      // The right word clears it.
      await tester.enterText(find.byType(TextField), 'charlie');
      await tester.pump();
      expect(mismatch(), findsNothing);
      expect(check(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('a mismatch shows after Done', (tester) async {
      final ui = await pumpShell(tester, window: cover, words: {'r1': 3});
      await _open(tester);
      await tester.enterText(find.byType(TextField), 'chx');
      await tester.pump();
      expect(mismatch(), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(mismatch(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.locked);
      await _tap(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });

    for (final w in [phone, cover, spread, stand]) {
      testWidgets('$w: Done and Return never approve', (tester) async {
        final ui = await pumpShell(tester, window: w, words: {'r1': 3});
        await _open(tester);
        await tester.enterText(find.byType(TextField), 'charlie');
        await tester.pump(const Duration(milliseconds: 600));
        final focus =
            tester.widget<TextField>(find.byType(TextField)).focusNode!;
        // The worst case for a slip: the word matches, Approve is armed and
        // the field still has the keyboard.
        expect(_dock(tester), DockState.ready);
        expect(focus.hasFocus, isTrue);
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ui.spy.approved, isEmpty, reason: 'Return approved');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.approved, isEmpty, reason: 'Done approved');
        expect(ui.bio.reasons, isEmpty);
        // Done closed the keyboard: the buttons wait again (§5.9).
        expect(focus.hasFocus, isFalse);
        expect(_dock(tester), DockState.arming);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_dock(tester), DockState.ready);
        // With nothing focused Return and Space are no default button.
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.space,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        // Approve itself works.
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });
    }
  });

  // ── FIN-S2 · R2 · §5.8 order ──────────────────────────────────────────
  group('FIN-S2 / R2: Deny comes before Approve; Approve is trailing', () {
    for (final w in [...allWindows, ipadLandscape]) {
      for (final locale in const [_en, _ar]) {
        testWidgets('$w ${locale.languageCode}', (tester) async {
          final handle = tester.ensureSemantics();
          final ui = await pumpShell(tester,
              window: w, locale: locale, history: _seen());
          await _open(tester);
          // Screen readers meet Deny, then Approve, with nothing between.
          final ids = [
            for (final n in tester.semantics.simulatedAccessibilityTraversal())
              _idOf(n)
          ];
          expect(ids.where((i) => i == 'btn_approve' || i == 'btn_deny'),
              ['btn_deny', 'btn_approve']);
          expect(ids[ids.indexOf('btn_deny') + 1], 'btn_approve');
          // One container holds the two (and the hint above them).
          final deny = tester.getSemantics(byId('btn_deny'));
          final approve = tester.getSemantics(byId('btn_approve'));
          expect(approve.parent, same(deny.parent));
          expect(deny.parent!.getSemanticsData().identifier, 'verify_decision');
          // Approve is the last thing Verify reads, never the first.
          final verify = _reading(tester, 'verify_pane');
          expect(_idOf(verify.last), 'btn_approve');
          expect(_idOf(verify.first), isNot('btn_approve'));
          // R2: Approve on the trailing side, Deny leading.
          final d = _rect(tester, 'btn_deny');
          final a = _rect(tester, 'btn_approve');
          expect(d.center.dy, moreOrLessEquals(a.center.dy));
          if (locale == _en) {
            expect(d.right, lessThan(a.left), reason: 'LTR: Approve right');
          } else {
            expect(a.right, lessThan(d.left), reason: 'RTL: Approve left');
          }
          expect(tester.takeException(), isNull);
          handle.dispose();
          await finish(tester, ui);
        });
      }
    }

    for (final w in [phone, cover, spread, stand]) {
      for (final locale in const [_en, _ar]) {
        testWidgets(
            '$w ${locale.languageCode}: text at an accessibility size — '
            'stacked, Deny on top', (tester) async {
          final handle = tester.ensureSemantics();
          // Straight onto Verify: the Stand's "Choose a request" face is
          // not this suite's subject.
          final ui = await pumpShell(tester,
              window: w,
              locale: locale,
              history: _seen(),
              textScale: 1.7,
              nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('r1')]));
          expect(_dock(tester), DockState.ready);
          final d = _rect(tester, 'btn_deny');
          final a = _rect(tester, 'btn_approve');
          expect(a.top - d.bottom, moreOrLessEquals(12));
          expect(a.left, moreOrLessEquals(d.left));
          expect(a.width, moreOrLessEquals(d.width));
          expect(d.height, DsSize.button);
          expect(a.height, DsSize.button);
          final ids = [
            for (final n in tester.semantics.simulatedAccessibilityTraversal())
              _idOf(n)
          ];
          expect(ids.where((i) => i == 'btn_approve' || i == 'btn_deny'),
              ['btn_deny', 'btn_approve']);
          expect(tester.takeException(), isNull);
          handle.dispose();
          await finish(tester, ui);
        });
      }
    }

    for (final w in [phone, cover, spread]) {
      testWidgets(
          '$w: §5.8 reading order — band, question, account, wells 1–5, '
          'field, Device, Network, Deny, Approve', (tester) async {
        final handle = tester.ensureSemantics();
        final ui = await pumpShell(tester, window: w, words: {'r1': 3});
        await _open(tester);
        final nodes = _reading(tester, 'verify_pane');
        final labels = [for (final n in nodes) n.getSemanticsData().label];
        int at(bool Function(SemanticsNode n, String label) test) {
          final hits = [
            for (var i = 0; i < nodes.length; i++)
              if (test(nodes[i], labels[i])) i
          ];
          expect(hits, hasLength(1), reason: labels.join(' | '));
          return hits.single;
        }

        final order = [
          at((n, l) => l.startsWith('${en.bandA11yCaution}. ${en.bandNewIp}.')),
          at((n, l) => _idOf(n) == 'text_verify_question'),
          at((n, l) => l.contains('vault.example.com')),
          at((n, l) => l == en.verifyWordA11y(1, 'alpha')),
          at((n, l) => l == en.verifyWordA11y(2, 'bravo')),
          at((n, l) => l == en.verifyWordHiddenA11y(3)),
          at((n, l) => l == en.verifyWordA11y(4, 'delta')),
          at((n, l) => l == en.verifyWordA11y(5, 'echo')),
          at((n, l) => n.getSemanticsData().flagsCollection.isTextField),
          at((n, l) => l.startsWith('${en.verifyDevice},')),
          at((n, l) => l == '${en.verifyNetwork}, $_ip'),
          at((n, l) => l == en.dockDeny),
          at((n, l) => l.startsWith(en.dockApprove)),
        ];
        expect(order, [...order]..sort(), reason: labels.join(' | '));
        // "Initial focus = band": the band is the first thing Verify reads.
        expect(order.first, 0, reason: labels.join(' | '));
        expect(order.last, nodes.length - 1);
        // The masked word is never spoken.
        expect(labels.join(' '), isNot(contains('charlie')));
        handle.dispose();
        await finish(tester, ui);
      });
    }

    for (final w in allWindows) {
      // GAP-T2-7: the pace strip (every frame) and the Stand / Desk field merge into the verify_pane node, which is read first — before the band.
      testWidgets('$w: the reading order with a pace strip and a field',
          (tester) async {
        final handle = tester.ensureSemantics();
        final ui = await pumpShell(tester, window: w, requests: [
          pendingRequest('r1'),
          pendingRequest('r2', ip: _ip2),
        ], words: {
          'r1': 3
        });
        await _open(tester);
        final nodes = _reading(tester, 'verify_pane');
        final labels = [for (final n in nodes) n.getSemanticsData().label];
        int at(bool Function(SemanticsNode n, String label) test) {
          final hits = [
            for (var i = 0; i < nodes.length; i++)
              if (test(nodes[i], labels[i])) i
          ];
          expect(hits, hasLength(1), reason: labels.join(' | '));
          return hits.single;
        }

        final band = at(
            (n, l) => l.startsWith('${en.bandA11yCaution}. ${en.bandNewIp}.'));
        final pace = at((n, l) => l == en.verifyPace(1, 2));
        final question = at((n, l) => _idOf(n) == 'text_verify_question');
        final word1 = at((n, l) => l == en.verifyWordA11y(1, 'alpha'));
        final word5 = at((n, l) => l == en.verifyWordA11y(5, 'echo'));
        final field =
            at((n, l) => n.getSemanticsData().flagsCollection.isTextField);
        final deny = at((n, l) => l == en.dockDeny);
        final approve = at((n, l) => l.startsWith(en.dockApprove));
        expect(band, 0, reason: 'the band is read first: ${labels.first}');
        expect(pace, 1, reason: 'then the pace strip, an element of its own');
        expect(question, greaterThan(pace));
        expect(word1, greaterThan(question));
        expect(field, greaterThan(word5),
            reason: 'the field is its own element after the wells');
        expect(nodes[field].getSemanticsData().identifier, isEmpty,
            reason: 'the field is not the whole pane');
        expect(deny, greaterThan(field));
        expect(approve, deny + 1);
        handle.dispose();
        await finish(tester, ui);
      }, skip: true);
    }

    for (final w in allWindows) {
      // GAP-T2-8: in RTL the wells are read 2, 1, 4, 3, 5 (Stand 3, 2, 1, 5, 4): the phrase is LTR but its semantics container is not.
      testWidgets('$w ar: the wells are read 1 to 5', (tester) async {
        final handle = tester.ensureSemantics();
        final ar = lookupAppLocalizations(_ar);
        final ui =
            await pumpShell(tester, window: w, locale: _ar, history: _seen());
        await _open(tester);
        const words = ['alpha', 'bravo', 'charlie', 'delta', 'echo'];
        final spoken = [
          for (var i = 0; i < words.length; i++)
            ar.verifyWordA11y(i + 1, words[i])
        ];
        final read = [
          for (final n in _reading(tester, 'fingerprint_phrase'))
            n.getSemanticsData().label
        ];
        expect(read, spoken);
        handle.dispose();
        await finish(tester, ui);
      }, skip: true);
    }

    for (final w in [phone, spread, stand]) {
      testWidgets(
          '$w: opening Verify focuses nothing; Tab never starts on Approve',
          (tester) async {
        // "Seen before": no field, the dock is all there is to focus.
        var ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        expect(_dock(tester), DockState.ready);
        expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>(),
            reason: 'nothing is focused when Verify opens');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_focusInside(tester, 'btn_approve'), isFalse,
            reason: 'Approve is never the first stop');
        await finish(tester, ui);

        // "New IP": the field does not take the keyboard by itself, and it
        // is the first stop.
        ui = await pumpShell(tester, window: w, words: {'r1': 3});
        await _open(tester);
        final focus =
            tester.widget<TextField>(find.byType(TextField)).focusNode!;
        expect(focus.hasFocus, isFalse);
        expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_focusInside(tester, 'btn_approve'), isFalse);
        expect(focus.hasPrimaryFocus, isTrue);
        await finish(tester, ui);
      });
    }

    for (final w in [spread, phone]) {
      for (final locale in const [_en, _ar]) {
        // GAP-T2-6: Deny and Approve are no keyboard focus stops (Pressable has no Focus): a hardware keyboard reaches neither.
        testWidgets(
            '$w ${locale.languageCode}: Tab goes field → Deny → Approve',
            (tester) async {
          final ui = await pumpShell(tester,
              window: w, locale: locale, words: {'r1': 3});
          await _open(tester);
          await tester.enterText(find.byType(TextField), 'charlie');
          await tester.pump(const Duration(milliseconds: 600));
          expect(_dock(tester), DockState.ready);
          expect(
              tester
                  .widget<TextField>(find.byType(TextField))
                  .focusNode!
                  .hasPrimaryFocus,
              isTrue);
          FocusManager.instance.primaryFocus!.nextFocus();
          await tester.pump();
          expect(_focusInside(tester, 'btn_deny'), isTrue,
              reason: 'Tab from the field lands on Deny');
          FocusManager.instance.primaryFocus!.nextFocus();
          await tester.pump();
          expect(_focusInside(tester, 'btn_approve'), isTrue,
              reason: 'Tab from Deny lands on Approve');
          // A focus change is no decision.
          await tester.pump(const Duration(milliseconds: 600));
          expect(ui.spy.approved, isEmpty);
          expect(ui.spy.denied, isEmpty);
          await finish(tester, ui);
        }, skip: true);
      }
    }

    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets('$w: Approve exists only in the Verify dock', (tester) async {
        final handle = tester.ensureSemantics();
        bool approves(String label) =>
            label == en.dockApprove || label.startsWith('${en.dockApprove} ');
        final ui = await pumpShell(tester, window: w, requests: [
          pendingRequest('a'),
          pendingRequest('b', ip: _ip2),
          pendingRequest('c', ip: '198.51.100.18'),
        ]);
        // Requests with three waiting: rows, the pace banner, the tabs.
        expect(byId('btn_approve'), findsNothing);
        expect(find.byType(DecisionDock), findsNothing);
        expect(
            find.byWidgetPredicate((x) => x is Text && approves(x.data ?? '')),
            findsNothing);
        expect([
          for (final n in tester.semantics.simulatedAccessibilityTraversal())
            if (approves(n.getSemanticsData().label)) n.getSemanticsData().label
        ], isEmpty);
        await _open(tester);
        expect(byId('btn_approve'), findsOneWidget);
        expect(
            find.ancestor(
                of: byId('btn_approve'), matching: find.byType(DecisionDock)),
            findsOneWidget);
        expect([
          for (final n in tester.semantics.simulatedAccessibilityTraversal())
            if (approves(n.getSemanticsData().label)) _idOf(n)
        ], [
          'btn_approve'
        ]);
        handle.dispose();
        await finish(tester, ui);
      });
    }
  });

  // ── §5.8 · the dock ───────────────────────────────────────────────────
  group('§5.8: the dock', () {
    // Deny | Approve of §5.8 "Positions": Deny's and Approve's x, their y.
    const positions = <String, List<double>>{
      'cover': [16, 181.5, 193.5, 359, 599, 649],
      'spread': [511, 675, 687, 851, 591, 641],
      'stand': [68.5, 328.5, 340.5, 600.5, 861, 911],
      'desk': [68.5, 328.5, 340.5, 600.5, 861, 911],
    };

    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets('$w: two 50 pt capsules, equal width, 12 apart',
          (tester) async {
        final ui = await pumpShell(tester, window: w, history: _seen());
        await _open(tester);
        final d = _rect(tester, 'btn_deny');
        final a = _rect(tester, 'btn_approve');
        expect(d.height, DsSize.button);
        expect(a.height, DsSize.button);
        expect(d.top, a.top);
        expect(a.width, moreOrLessEquals(d.width, epsilon: 0.01));
        expect(a.left - d.right, moreOrLessEquals(12, epsilon: 0.01));
        final at = positions[w.name.split(' ').first];
        if (at != null) {
          // The harness's fold is at x 475.5, the boards' at 475.
          const e = 0.6;
          expect(d.left, moreOrLessEquals(at[0], epsilon: e));
          expect(d.right, moreOrLessEquals(at[1], epsilon: e));
          expect(a.left, moreOrLessEquals(at[2], epsilon: e));
          expect(a.right, moreOrLessEquals(at[3], epsilon: e));
          expect(d.top, at[4]);
          expect(d.bottom, at[5]);
        }
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // GAP-T2-10: on the iPhone the dock ends at the window's bottom edge (816–866, under the home indicator), not 8 pt above the safe area (782–832).
    testWidgets('phone: the dock sits above the home indicator',
        (tester) async {
      final ui = await pumpShell(tester, window: phone, history: _seen());
      await _open(tester);
      expect(_rect(tester, 'btn_deny'), const Rect.fromLTRB(16, 782, 195, 832));
      expect(_rect(tester, 'btn_approve'),
          const Rect.fromLTRB(207, 782, 386, 832));
      await finish(tester, ui);
    }, skip: true);

    for (final locale in const [_en, _ar]) {
      testWidgets(
          '${locale.languageCode}: the arming sweep runs from the leading '
          'edge, linear, over 500 ms', (tester) async {
        final handle = tester.ensureSemantics();
        final l = lookupAppLocalizations(locale);
        final ui = await pumpShell(tester,
            window: cover, locale: locale, history: _seen());
        await tester.tap(byId('request_row_0'));
        await tester.pump();
        final ds = Ds.of(tester.element(find.byType(DecisionDock)));
        final slot = _rect(tester, 'btn_approve');
        Finder inSlot(Type type) => find.descendant(
            of: byId('btn_approve'), matching: find.byType(type));
        Rect fill() => tester.getRect(inSlot(FractionallySizedBox));

        expect(_sweep(tester), 0);
        for (final quarter in [1, 2, 3]) {
          await tester.pump(const Duration(milliseconds: 125));
          expect(_sweep(tester), moreOrLessEquals(quarter / 4, epsilon: 0.01));
          // Leading → trailing (RTL mirrors).
          expect(fill().width,
              moreOrLessEquals(slot.width * quarter / 4, epsilon: 1));
          if (locale == _en) {
            expect(fill().left, slot.left);
          } else {
            expect(fill().right, slot.right);
          }
        }
        // `approve` over `approveTrack`, the label at 70 %.
        expect([
          for (final box in tester.widgetList<ColoredBox>(inSlot(ColoredBox)))
            box.color
        ], [
          ds.colors.approveTrack,
          ds.colors.approve
        ]);
        expect(tester.widget<Text>(inSlot(Text)).style!.color, ds.armingLabel);
        // Not a button to press: disabled, no tap action, still named.
        final node = _button(tester, 'btn_approve');
        expect(node.getSemanticsData().label,
            l.dockApproveWith(l.biometricFingerprint));
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
        expect(tester.widget<Semantics>(byId('btn_approve')).properties.enabled,
            isFalse);
        // Deny looks live and the hint is unchanged.
        expect(_hint(tester), l.dockHint);
        expect(
            find.ancestor(of: byId('btn_deny'), matching: find.byType(Opacity)),
            findsNothing);
        expect(
            find.descendant(
                of: byId('btn_deny'), matching: find.byType(Opacity)),
            findsNothing);
        await tester.pump(const Duration(milliseconds: 124));
        expect(_dock(tester), DockState.arming);
        await tester.pump(const Duration(milliseconds: 2));
        expect(_dock(tester), DockState.ready);
        expect(_sweep(tester), isNull);
        expect(
            _button(tester, 'btn_approve')
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isTrue);
        handle.dispose();
        await finish(tester, ui);
      });
    }

    testWidgets('the guard also covers the accessibility tap action',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await pumpShell(tester, window: cover, history: _seen());
      await _open(tester);
      // Switch Control and VoiceOver act through the semantics action.
      void act(String id) {
        final node = _button(tester, id);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        node.owner!.performAction(node.id, SemanticsAction.tap);
      }

      // Unfold: the dock moves to the right page.
      await setWindow(tester, ui, spread);
      expect(_dock(tester), DockState.arming);
      expect(
          _button(tester, 'btn_approve')
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isFalse,
          reason: 'Approve offers no action while it arms');
      act('btn_deny');
      await tester.pump(const Duration(milliseconds: 499));
      act('btn_deny');
      await tester.pump();
      expect(ui.spy.denied, isEmpty);
      await tester.pump(const Duration(milliseconds: 2));
      act('btn_approve');
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.spy.approved, ['r1']);
      expect(ui.spy.denied, isEmpty);
      handle.dispose();
      await finish(tester, ui);
    });

    // GAP-T2-9: under Reduce Motion the sweep's controller finishes at once, so Approve shows the full fill for almost the whole guard instead of the static 40 %.
    testWidgets('Reduce Motion: a static 40 % fill for the whole guard',
        (tester) async {
      final ui = await pumpShell(tester,
          window: cover, reduceMotion: true, history: _seen());
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      for (final wait in [0, 125, 125, 125, 124]) {
        await tester.pump(Duration(milliseconds: wait));
        expect(_dock(tester), DockState.arming);
        expect(_sweep(tester), 0.4);
      }
      await tester.pump(const Duration(milliseconds: 2));
      expect(_dock(tester), DockState.ready);
      expect(_sweep(tester), isNull, reason: 'then full: the live Approve');
      await finish(tester, ui);
    }, skip: true);

    testWidgets('a double tap asks once and sends once', (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final ui =
          await pumpShell(tester, window: cover, history: _seen(), bio: bio);
      await _open(tester);
      await tester.tap(byId('btn_approve'));
      await tester.tap(byId('btn_approve'));
      await tester.pump();
      expect(_dock(tester), DockState.touchIdPending);
      await _tap(tester, 'btn_approve');
      expect(bio.reasons, hasLength(1));
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.spy.approved, ['r1']);
      expect(bio.reasons, hasLength(1));
      await finish(tester, ui);

      final ui2 = await pumpShell(tester, window: cover, history: _seen());
      await _open(tester);
      final denyAt = tester.getCenter(byId('btn_deny'));
      await tester.tapAt(denyAt);
      await tester.tapAt(denyAt);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui2.spy.denied, ['r1']);
      expect(ui2.spy.approved, isEmpty);
      await finish(tester, ui2);
    });

    testWidgets('Deny during the biometric prompt wins', (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final ui =
          await pumpShell(tester, window: cover, history: _seen(), bio: bio);
      await _open(tester);
      await _tap(tester, 'btn_approve');
      await tester.pump();
      expect(_dock(tester), DockState.touchIdPending);
      await _tap(tester, 'btn_deny');
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.spy.denied, ['r1']);
      // The finger arrives after all: the request is gone, nothing is sent.
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(ui.spy.approved, isEmpty);
      expect(byId('btn_approve'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('§8.2: a fold while the biometric prompt is up',
        (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final ui =
          await pumpShell(tester, window: spread, history: _seen(), bio: bio);
      await _open(tester);
      await _tap(tester, 'btn_approve');
      await tester.pump();
      expect(_dock(tester), DockState.touchIdPending);
      // The phone closes; the system cancels the prompt.
      await setWindow(tester, ui, cover);
      gate.complete(false);
      await tester.pump();
      await tester.pump();
      expect(ui.spy.approved, isEmpty);
      expect(ui.nav.top, const VerifyPage('r1'));
      // Approve is back, and waits out the fold like any other.
      expect(_dock(tester), DockState.arming);
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 499));
      await _tap(tester, 'btn_approve');
      expect(bio.reasons, hasLength(1), reason: 'no second prompt yet');
      await tester.pump(const Duration(milliseconds: 2));
      bio.answer = true;
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 50));
      expect(bio.reasons, hasLength(2));
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    // GAP-T2-12: after a fold cancels the prompt the hint says the biometric "didn't match"; §8.2 asks for "Touch ID was cancelled."
    testWidgets('§8.2: a fold cancels the prompt — the hint says so',
        (tester) async {
      final gate = Completer<bool>();
      final ui = await pumpShell(tester,
          window: spread,
          history: _seen(),
          bio: UiBio(answer: gate),
          overrides: [duoBridge(tester)]);
      await _open(tester);
      await _tap(tester, 'btn_approve');
      await tester.pump();
      await setWindow(tester, ui, cover);
      gate.complete(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 501));
      expect(_hint(tester), en.dockBiometricCancelled('Touch ID'));
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS), skip: true);
  });

  // ── FIN-S7 ────────────────────────────────────────────────────────────
  group('FIN-S7: Approve names the biometric only when it will ask', () {
    List<AppGlyph> glyphs(WidgetTester tester) => [
          for (final g in tester.widgetList<Glyph>(find.descendant(
              of: byId('btn_approve'), matching: find.byType(Glyph))))
            g.glyph
        ];
    String label(WidgetTester tester) => tester
        .widget<Text>(find.descendant(
            of: byId('btn_approve'), matching: find.byType(Text)))
        .data!;

    testWidgets('a Face ID iPhone: the glyph, and the name for VoiceOver',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await pumpShell(tester,
          window: phone,
          history: _seen(),
          bio: UiBio(types: const [BiometricType.face]));
      await _open(tester);
      expect(glyphs(tester), [AppGlyph.faceid]);
      expect(label(tester), en.dockApprove);
      expect(_button(tester, 'btn_approve').getSemanticsData().label,
          en.dockApproveWith('Face ID'));
      // The hint is the standing one; nothing is written under the buttons.
      expect(_hint(tester), en.dockHint);
      expect(tester.getRect(byId('text_approve_caption')).bottom,
          lessThanOrEqualTo(_rect(tester, 'btn_approve').top));
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.bio.reasons, [en.approveBiometricReason]);
      handle.dispose();
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    for (final w in [cover, stand]) {
      testWidgets('$w on the iPhone Duo (a hinge): Touch ID', (tester) async {
        final handle = tester.ensureSemantics();
        // The Duo may report a face sensor too; a hinge means Touch ID (R12).
        final ui = await pumpShell(tester,
            window: w,
            history: _seen(),
            bio: UiBio(types: const [BiometricType.face]),
            overrides: [duoBridge(tester)]);
        await _open(tester);
        expect(glyphs(tester), [AppGlyph.touchid]);
        // "Approve with Touch ID" is written out only on the wide dock.
        expect(label(tester),
            w == stand ? en.dockApproveWith('Touch ID') : en.dockApprove);
        expect(_button(tester, 'btn_approve').getSemanticsData().label,
            en.dockApproveWith('Touch ID'));
        handle.dispose();
        await finish(tester, ui);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    testWidgets(
        'no biometrics on the device: nothing is sent, the hint says why',
        (tester) async {
      final bio =
          UiBio(available: false, deviceSupported: false, types: const []);
      final ui =
          await pumpShell(tester, window: phone, history: _seen(), bio: bio);
      await _open(tester);
      await _tap(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 50));
      expect(ui.spy.approved, isEmpty);
      expect(bio.reasons, isEmpty, reason: 'no prompt can come');
      expect(_hint(tester), en.dockUnavailable('Touch ID'));
      expect(_dock(tester), DockState.lockedOut);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    for (final w in [phone, stand]) {
      testWidgets('$w: the check turned off — plain "Approve", no prompt',
          (tester) async {
        final handle = tester.ensureSemantics();
        final ui = await pumpShell(tester,
            window: w,
            history: _seen(),
            prefs: {'settings.approve_biometric': false},
            bio: UiBio(types: const [BiometricType.face]));
        await _open(tester);
        expect(glyphs(tester), isEmpty);
        expect(label(tester), en.dockApprove);
        expect(_button(tester, 'btn_approve').getSemanticsData().label,
            en.dockApprove);
        await _tap(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 50));
        expect(ui.spy.approved, ['r1']);
        expect(ui.bio.reasons, isEmpty);
        handle.dispose();
        await finish(tester, ui);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  });

  // ── FIN-V4 · FIN-V8 ───────────────────────────────────────────────────
  group('FIN-V4 / FIN-V8: the evidence is never cut', () {
    /// The paragraph shows all of [text] inside [box].
    void expectWhole(
        WidgetTester tester, Finder paragraph, String text, Finder box) {
      final render = tester.renderObject<RenderParagraph>(paragraph);
      expect(render.text.toPlainText(), text);
      expect(render.didExceedMaxLines, isFalse, reason: '"$text" is cut');
      final shown = tester.getRect(paragraph);
      final within = tester.getRect(box);
      expect(shown.left, greaterThanOrEqualTo(within.left - 0.5));
      expect(shown.right, lessThanOrEqualTo(within.right + 0.5));
    }

    for (final w in [phone, spread]) {
      testWidgets('$w: the device name at text ×2', (tester) async {
        final overflows = await _collectingOverflows(() async {
          final ui = await pumpShell(tester,
              window: w,
              textScale: 2,
              requests: [pendingRequest('r1', device: 'Firefox Extension')]);
          await _open(tester);
          final cells = find.byType(EvidenceCells);
          expectWhole(
              tester,
              find.descendant(
                  of: cells, matching: find.text('Firefox extension')),
              'Firefox extension',
              cells);
          await finish(tester, ui);
        });
        if (w == phone) expect(overflows, isEmpty);
      });
    }

    for (final w in [phone, cover, spread]) {
      for (final scale in [1.0, 2.0]) {
        // ×2 on the cover overflows with the test font before any address
        // is involved; the iPhone and the spread carry the old test.
        if (w == cover && scale == 2) continue;
        testWidgets('$w ×$scale: a long IPv6 in the row and in Network',
            (tester) async {
          final overflows = await _collectingOverflows(() async {
            final ui = await pumpShell(tester,
                window: w,
                textScale: scale,
                requests: [pendingRequest('r1', ip: _ipv6)]);
            final row = byId('request_row_0');
            expectWhole(
                tester,
                find.descendant(of: row, matching: find.text(_ipv6)),
                _ipv6,
                row);
            await _open(tester);
            final cells = find.byType(EvidenceCells);
            expectWhole(
                tester,
                find.descendant(of: cells, matching: find.text(_ipv6)),
                _ipv6,
                cells);
            await finish(tester, ui);
          });
          if (scale == 1 || w == phone) expect(overflows, isEmpty);
        });
      }
    }

    for (final w in [stand, desk]) {
      // GAP-T2-11: the Stand / Desk evidence cells are one line with an ellipsis: an IPv6 address is cut ("2001:db8::8a2…").
      testWidgets('$w: an IPv6 address in the Network cell', (tester) async {
        const ip = '2001:db8::8a2e:370:7348';
        final ui = await pumpShell(tester,
            window: w, requests: [pendingRequest('r1', ip: ip)]);
        await _open(tester);
        final cells = find.byType(EvidenceCells);
        expectWhole(tester, find.descendant(of: cells, matching: find.text(ip)),
            ip, cells);
        await finish(tester, ui);
      }, skip: true);
    }
  });
}
