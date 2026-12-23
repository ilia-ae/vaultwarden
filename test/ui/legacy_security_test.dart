// What the tests of the old UI asserted that the new tests did not carry
// yet, written against the new shell (DESIGN.md "Cover & Signal").
//
// The audit read every test of
//   test/screens/approve_safety_test.dart,
//   test/screens/decision_order_test.dart,
//   test/screens/duo_panes_test.dart,
//   test/screens/requests_screen_test.dart,
//   test/widgets/auth_request_card_test.dart,
//   test/screens/requests_screen_pin_tab_test.dart
// against test/ui/**, the app-level tests, test/screens/pin/** and the Setup
// tests. Everything not listed here is asserted there, at least as strictly,
// or was changed by DESIGN.md (then the old assertion is obsolete). What is
// left, and the old test each group carries:
//
// * duo_panes_test › "no overflow: Verify states, Settings panel, every PIN
//   tool": the same windows (the Duo inside, both ways; the cover, both ways;
//   a 13" iPad, both ways), text ×1, ×1.5 and ×2, English and Arabic. The new
//   suite lays the frames out at ×1 and ×2 one screen at a time; the cover
//   turned to landscape, the iPad in portrait and ×1.5 it did not.
// * duo_panes_test › DUO-22 "no tappable node on the fold": the scenes on the
//   PIN tab (the tool list and every tool), which the new fold tests skip.
// * duo_panes_test › DUO-24 "PIN values survive inner ↔ outer": the chain
//   went through the cover turned to landscape too.
// * requests_screen_test › "dispose pauses the requests notifier (R3)": the
//   shell itself, with the real notifier and the hub behind it.
// * auth_request_card_test › "text scale 2.0 at 320 pt" in Russian and
//   Arabic (the new suite has 320 pt in English only).
// * requests_screen_pin_tab_test › "leaving the tab with random YubiKey
//   values says they are gone": where the tabs stay on a tool page (spread,
//   iPad) the tab is left from the tool, the values are wiped and the next
//   visit says so (DESIGN.md §8.3: an info banner). Where a tool page hides
//   the tabs (iPhone, cover, Stand) the way out is Back to the tool list,
//   which erases them (as the tool's warning says); nothing of them is left.
//
// Also: the dock's capsule labels are drawn whole (scaled down) instead of
// cut, which the Russian "text ×2 at 320 pt" test needed (lib/ui/kit/
// decision.dart).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/pin/pin_area.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';

import '../screens/pin/pin_harness.dart'
    show fieldById, fieldText, inlineRunner, settleDerivation;
import 'ui_harness.dart';

// ───────────────────────────── windows ─────────────────────────────

/// The cover turned to landscape: the vertical bar on the trailing edge.
const _coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// The 13" iPad of the old suite, both ways (no bridge).
const _ipad13 = UiWindow('iPad 13" 1376×1032', Size(1376, 1032),
    EdgeInsets.only(top: 24, bottom: 20));
const _ipad13Portrait = UiWindow('iPad 13" 1032×1376', Size(1032, 1376),
    EdgeInsets.only(top: 24, bottom: 20));

/// The narrowest phone the old card was laid out on.
const _narrowPhone =
    UiWindow('narrow phone 320×900', Size(320, 900), EdgeInsets.only(top: 20));

const _en = Locale('en');
const _ar = Locale('ar');

/// Past the decision guard (500 ms) and the pane swap (120 ms).
const _settle = Duration(milliseconds: 700);

// ───────────────────────────── helpers ─────────────────────────────

/// Three waiting requests from IPs never seen: each Verify asks for word 3.
List<AuthRequest> _three() => [
      pendingRequest('a',
          device: 'macOS Browser',
          ip: '203.0.113.42',
          fingerprint: 'lantern-tundra-unwrapped-quartz-meadow'),
      pendingRequest('b',
          device: 'Linux Desktop',
          ip: '203.0.113.43',
          fingerprint: 'saffron-raven-willow-anchor-pebble'),
      pendingRequest('c',
          device: 'Windows CLI',
          ip: '203.0.113.44',
          fingerprint: 'marble-ember-violet-candle-harbor'),
    ];

const _word3 = {'a': 3, 'b': 3, 'c': 3};

/// Runs [body] and returns the "RenderFlex overflowed" reports it caused;
/// every other error still fails the test.
Future<List<String>> _overflowsDuring(Future<void> Function() body) async {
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

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.of(AdaptiveScope.of(tester.element(find.byType(HomeShell))));

Rect _rectOf(RenderBox box) => box.localToGlobal(Offset.zero) & box.size;

/// Every piece of visible text, text field and tappable semantics node that
/// reaches into [band] (R8: only backgrounds cross the fold).
List<String> _onFold(WidgetTester tester, Rect band) {
  final hits = <String>[];
  final dpr = tester.view.devicePixelRatio;
  final window = Offset.zero & (tester.view.physicalSize / dpr);

  bool painted(RenderObject box) {
    RenderObject? node = box;
    while (node != null) {
      if (node is RenderOffstage && node.offstage) return false;
      if (node is RenderOpacity && node.opacity == 0) return false;
      if (node is RenderAnimatedOpacity && node.opacity.value == 0) {
        return false;
      }
      node = node.parent;
    }
    return true;
  }

  // The part of [box] its scroll views and clips let through.
  Rect? visible(RenderBox box) {
    if (!box.attached || !box.hasSize || !painted(box)) return null;
    var rect = _rectOf(box).intersect(window);
    RenderObject? node = box.parent;
    while (node != null) {
      if (node is RenderViewportBase || node is RenderClipRect) {
        rect = rect.intersect(_rectOf(node as RenderBox));
      }
      node = node.parent;
    }
    return rect.width <= 0 || rect.height <= 0 ? null : rect;
  }

  for (final e in find.byType(RichText).evaluate()) {
    final box = e.renderObject! as RenderParagraph;
    final text = box.text.toPlainText().trim();
    if (text.isEmpty) continue;
    final rect = visible(box);
    if (rect != null && rect.overlaps(band)) hits.add('text "$text" $rect');
  }
  for (final e in find.byType(EditableText).evaluate()) {
    final rect = visible(e.renderObject! as RenderBox);
    if (rect != null && rect.overlaps(band)) hits.add('text field $rect');
  }

  void visit(SemanticsNode node, Matrix4 parent) {
    final transform = node.transform == null
        ? parent
        : (parent.clone()..multiply(node.transform!));
    final data = node.getSemanticsData();
    if (!data.flagsCollection.isHidden &&
        data.hasAction(SemanticsAction.tap)) {
      var rect = node.rect;
      final clip = node.parentPaintClipRect;
      if (clip != null) rect = rect.intersect(clip);
      if (!rect.isEmpty) {
        final r = MatrixUtils.transformRect(transform, rect);
        final pt = Rect.fromLTRB(
            r.left / dpr, r.top / dpr, r.right / dpr, r.bottom / dpr);
        if (pt.overlaps(band)) {
          hits.add('tappable "${data.label}" ${data.identifier} $pt');
        }
      }
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  final root =
      tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!;
  visit(root, Matrix4.identity());
  return hits;
}

/// Shows [tool] on the PIN tab the way the tool list does.
Future<void> _showTool(WidgetTester tester, Ui ui, PinTool tool) async {
  ui.navigator.popToRoot(HomeTab.pin);
  await tester.pump();
  ui.navigator.push(PinToolPage(tool.name));
  await tester.pump();
  await tester.pump(_settle);
  expect(ui.nav.top, PinToolPage(tool.name));
}

/// The real requests notifier, counting what the shell asks of it.
class _CountingRequests extends AuthRequestsNotifier {
  int pauses = 0;
  int resumes = 0;

  @override
  void pause() {
    pauses++;
    super.pause();
  }

  @override
  void resume() {
    resumes++;
    super.resume();
  }
}

void main() {
  // ── duo_panes_test › "no overflow: Verify states, Settings panel, every
  //    PIN tool" ──
  group('no overflow: Verify, a vanished request, Settings, every PIN tool',
      () {
    for (final window in [
      spread,
      stand,
      cover,
      _coverLandscape,
      _ipad13,
      _ipad13Portrait,
    ]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        for (final locale in const [_en, _ar]) {
          testWidgets('$window, text ×$scale, ${locale.languageCode}',
              (tester) async {
            final where = <String, List<String>>{};
            Future<void> scene(
                String name, Future<void> Function() body) async {
              final overflows = await _overflowsDuring(body);
              if (overflows.isNotEmpty) where[name] = overflows;
            }

            final all = _three();
            late Ui ui;
            await scene('requests', () async {
              ui = await pumpShell(tester,
                  window: window,
                  locale: locale,
                  textScale: scale,
                  requests: all,
                  words: _word3);
            });
            await scene('verify', () async {
              ui.navigator.openVerify('a');
              await tester.pump();
              await tester.pump(_settle);
              expect(find.byType(VerifyView), findsOneWidget);
              expect(byId('btn_approve'), findsOneWidget);
              expect(byId('btn_deny'), findsOneWidget);
            });
            await scene('vanished', () async {
              ui.spy.setItems(all.skip(1).toList());
              await tester.pump();
              await tester.pump(_settle);
              expect(byId('btn_approve'), findsNothing);
              expect(byId('btn_deny'), findsNothing);
            });
            await scene('settings', () async {
              ui.navigator.selectTab(HomeTab.settings);
              await tester.pump();
              await tester.pump(_settle);
            });
            await scene('pin tools', () async {
              ui.navigator.selectTab(HomeTab.pin);
              await tester.pump();
              await tester.pump(_settle);
              for (final tool in const [
                PinTool.pinShift,
                PinTool.pin24,
                PinTool.yubikey,
              ]) {
                await _showTool(tester, ui, tool);
              }
            });
            expect(where, isEmpty);
            expect(tester.takeException(), isNull);
            await finish(tester, ui);
          });
        }
      }
    }
  });

  // ── duo_panes_test › DUO-22 "no tappable node on the fold": the PIN
  //    scenes ──
  group('R8 on the PIN tab: nothing to tap and no text in the fold band', () {
    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (stand, _en),
      (stand, _ar),
      (desk, _en),
    ]) {
      testWidgets('$w ${locale.languageCode}: the tool list and every tool',
          (tester) async {
        final semantics = tester.ensureSemantics();
        final ui = await pumpShell(tester, window: w, locale: locale);
        final fold = _geometry(tester).fold!;
        final where = <String, List<String>>{};
        void check(String scene) {
          final hits = _onFold(tester, fold);
          if (hits.isNotEmpty) where[scene] = hits;
        }

        await tapId(tester, 'tab_pin');
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.pin);
        expect(find.byType(PinArea), findsOneWidget);
        check('tool list');
        for (final tool in const [
          PinTool.pinShift,
          PinTool.pin24,
          PinTool.yubikey,
        ]) {
          await _showTool(tester, ui, tool);
          check('pin ${tool.id}');
        }
        expect(where, isEmpty);
        expect(tester.takeException(), isNull);
        semantics.dispose();
        await finish(tester, ui);
      });
    }
  });

  // ── duo_panes_test › DUO-24 "PIN values survive inner ↔ outer, no
  //    PinWipeReason.left" ──
  for (final from in [spread, stand]) {
    testWidgets(
        'PIN values survive $from ↔ cover ↔ cover landscape; nothing is '
        'wiped', (tester) async {
      final ui = await pumpShell(tester, window: from, requests: _three());
      await tapId(tester, 'tab_pin');
      await tester.pump(_settle);
      await _showTool(tester, ui, PinTool.pinShift);
      final session = ui.c.read(pinSessionProvider);
      final wipes = <PinWipeReason>[];
      void onWipe() {
        final event = session.wipes.value;
        if (event != null) wipes.add(event.reason);
      }

      session.wipes.addListener(onWipe);
      addTearDown(() => session.wipes.removeListener(onWipe));
      await tester.enterText(fieldById('pin_shift_pin'), '1234');
      await tester.pump();
      for (final w in [cover, from, _coverLandscape, from, _coverLandscape]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(fieldText(tester, 'pin_shift_pin'), '1234', reason: '$w');
        expect(ui.nav.tab, HomeTab.pin, reason: '$w');
        expect(ui.nav.top, PinToolPage(PinTool.pinShift.name), reason: '$w');
        expect(identical(ui.c.read(pinSessionProvider), session), isTrue,
            reason: '$w: the same session');
      }
      expect(wipes, isNot(contains(PinWipeReason.left)));
      expect(wipes, isEmpty);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }

  // ── requests_screen_test › "dispose pauses the requests notifier (R3)" ──
  testWidgets(
      'R3: the shell resumes the real requests notifier when it mounts and '
      'pauses it, and the hub, when it goes (a lock or a log-out)',
      (tester) async {
    tester.view.physicalSize = phone.size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.2.0',
      buildNumber: '43',
      buildSignature: '',
    );
    mockPrivacyChannel(tester);
    final spy = _CountingRequests();
    final h = await Harness.create(overrides: [
      authRequestsProvider.overrideWith(() => spy),
      historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(const [])),
      biometricServiceProvider.overrideWithValue(UiBio()),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
    ]);
    await h.signIn();
    h.api.pending = [testRequest('r1')];
    final geometry = ValueNotifier<DuoGeometry?>(null);
    addTearDown(geometry.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: _en,
        theme: appTheme(Brightness.dark),
        builder: (context, child) =>
            AppFrame(duoGeometry: geometry, child: child!),
        home: const HomeShell(),
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(spy.resumes, 1, reason: 'the shell resumes polling');
    expect(spy.pauses, 0);
    // Unlocked: the list is polled.
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 16));
    final polled = h.api.pendingCalls;
    expect(polled, greaterThanOrEqualTo(2));

    // Locked or logged out: the shell goes away and polling must stop.
    await tester.pumpWidget(const SizedBox());
    expect(spy.pauses, 1);
    expect(h.hub.pauses, 1, reason: 'the WebSocket is paused too');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 30));
    }
    expect(h.api.pendingCalls, polled, reason: 'nothing is polled any more');
    expect(spy.resumes, 1);
    h.dispose();
  });

  // ── auth_request_card_test › "text scale 2.0 at 320 pt: the buttons
  //    stack full width, no overflow" (ru, ar) ──
  for (final locale in const [Locale('ru'), _ar]) {
    testWidgets(
        '320 pt, text ×2, ${locale.languageCode}: Deny over Approve, full '
        'width, labels whole, nothing overflows; both answer', (tester) async {
      final l = lookupAppLocalizations(locale);
      Future<Ui> open() async {
        final ui = await pumpShell(tester,
            window: _narrowPhone,
            locale: locale,
            textScale: 2,
            requests: [pendingRequest('r1', ip: '192.0.2.50')],
            history: [
              answered('seen', ip: '192.0.2.50', ago: const Duration(days: 2)),
            ]);
        await tester.ensureVisible(byId('request_row_0'));
        await tester.pump();
        await tapId(tester, 'request_row_0');
        await tester.pump(_settle);
        expect(find.byType(VerifyView), findsOneWidget);
        return ui;
      }

      var ui = await open();
      expect(tester.takeException(), isNull, reason: 'no overflow');
      final deny = tester.getRect(byId('btn_deny'));
      final approve = tester.getRect(byId('btn_approve'));
      // The same order as the row: Deny, then Approve under it.
      expect(approve.top, greaterThan(deny.bottom));
      for (final b in [deny, approve]) {
        expect((b.left, b.right), (16.0, 304.0));
        expect(b.height, greaterThanOrEqualTo(48));
        expect(b.bottom, lessThanOrEqualTo(900), reason: 'on screen');
      }
      // The labels are not clipped: whole, and drawn inside their capsule.
      for (final (id, label) in [
        ('btn_deny', l.dockDeny),
        ('btn_approve', l.dockApprove),
      ]) {
        final text = find.descendant(of: byId(id), matching: find.text(label));
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        final drawn = tester.getRect(text);
        final capsule = tester.getRect(byId(id));
        expect(drawn.left, greaterThanOrEqualTo(capsule.left - 0.5),
            reason: label);
        expect(drawn.right, lessThanOrEqualTo(capsule.right + 0.5),
            reason: label);
      }
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);

      ui = await open();
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, ['r1']);
      expect(ui.bio.reasons, isEmpty, reason: 'Deny never asks');
      await tester.pump(_settle);
      expect(tester.takeException(), isNull, reason: 'the follow-up sheet');
      await finish(tester, ui);
    });
  }

  // ── requests_screen_pin_tab_test › "leaving the tab with random YubiKey
  //    values says they are gone" ──
  group('random YubiKey values (they exist nowhere else)', () {
    /// Opens the YubiKey tool and makes random values for one serial.
    Future<PinSession> randomValues(WidgetTester tester, Ui ui) async {
      await tapId(tester, 'tab_pin');
      await tester.pump(_settle);
      await _showTool(tester, ui, PinTool.yubikey);
      await tester.ensureVisible(byId('yk_source_random'));
      await tester.pump();
      await tapId(tester, 'yk_source_random');
      await tester.enterText(fieldById('yk_serials'), '12345678');
      await settleDerivation(tester);
      expect(byId('yk_random_warning'), findsOneWidget);
      final session = ui.c.read(pinSessionProvider);
      expect(session.hasUnsavedValues, isTrue);
      expect(ui.c.read(pinMessagesProvider), isNull);
      return session;
    }

    /// The next visit: the tool opens empty.
    Future<void> expectGone(WidgetTester tester, Ui ui) async {
      await _showTool(tester, ui, PinTool.yubikey);
      expect(fieldText(tester, 'yk_serials'), isEmpty);
      expect(byId('yk_random_warning'), findsNothing);
      expect(byId('yk_result_12345678'), findsNothing);
      expect(ui.c.read(pinSessionProvider).hasUnsavedValues, isFalse);
    }

    /// The card of Back's confirm alert.
    Rect backAlert(WidgetTester tester) => tester.getRect(find
        .ancestor(
            of: find.text(en.pinYkRandomLoseTitle),
            matching: find.byType(DecoratedBox))
        .first);

    // The spread's PIN header has no Back (§4.3); the system back gesture
    // still asks. The alert opens on the left page, the tool's (B44), also
    // when the fold is off the window's centre (the shell's centre is then
    // nearer the right page).
    for (final w in const [
      spread,
      UiWindow(
        'spread, fold 450–490',
        Size(951, 669),
        EdgeInsets.only(right: 84, bottom: 20),
        DuoGeometry(
          fold: Rect.fromLTRB(450, 0, 490, 669),
          verticalBarEdge: VerticalBarEdge.trailing,
          hinge: HingeStatus.flat,
        ),
      ),
    ]) {
      testWidgets('$w: the back gesture asks on the left page', (tester) async {
        final ui = await pumpShell(tester, window: w);
        final session = await randomValues(tester, ui);
        await tester.binding.handlePopRoute();
        await tester.pump(_settle);
        expect(byId('pin_back_confirm'), findsOneWidget);
        final g =
            FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));
        expect(backAlert(tester).right, lessThanOrEqualTo(g.fold!.left));
        expect(byId('pin_back_confirm').hitTestable(), findsOneWidget);
        await tapId(tester, 'pin_back_cancel');
        await tester.pump(_settle);
        expect(ui.nav.top, isA<PinToolPage>(), reason: 'Cancel stays');
        expect(session.hasUnsavedValues, isTrue);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // Where the tabs stay on a tool page (§4.3), the tab is left straight
    // from the tool: the old trigger.
    for (final w in [spread, ipadLandscape]) {
      testWidgets(
          '$w: leaving the PIN tab from the tool wipes them; the next visit '
          'says so', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await randomValues(tester, ui);
        await tapId(tester, 'tab_vault');
        await tester.pump(_settle);
        await tester.pump();
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.c.exists(pinSessionProvider), isFalse,
            reason: 'the session and its values are gone');
        final message = ui.c.read(pinMessagesProvider);
        expect(message?.kind, PinMessageKind.info);
        expect(message?.text, en.pinWipedLeft);

        await tapId(tester, 'tab_pin');
        await tester.pump(_settle);
        expect(byId('pin_wiped_message'), findsOneWidget);
        expect(find.text(en.pinWipedLeft), findsOneWidget);
        await expectGone(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // Where a tool page hides the tabs (§4.1, §4.2, §4.4) the way out of
    // the tab is Back to the tool list first. Leaving the tool erases the
    // values, so Back asks first like switching tool, Clear and Wipe do
    // (§8.3; no default). Cancel keeps them; Erase leaves, and nothing of
    // them is left for the tab, the lock or the next visit.
    for (final w in [phone, cover, stand, desk]) {
      testWidgets(
          '$w: Back from the tool asks, then erases them; nothing of them '
          'survives the tab', (tester) async {
        final ui = await pumpShell(tester, window: w);
        final session = await randomValues(tester, ui);
        expect(byId('tab_vault'), findsNothing,
            reason: 'a tool page has no tabs here');
        await tapId(tester, 'btn_back');
        await tester.pump(_settle);
        expect(byId('pin_back_confirm'), findsOneWidget);
        expect(find.text(en.pinYkRandomLoseTitle), findsOneWidget);
        // R8: Stand / Desk ask in the bottom half, as the PIN area's Wipe
        // and Switch alerts do (the shell's centre is on the fold).
        final g =
            FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));
        if (g.frame.isStacked) {
          expect(backAlert(tester).top, greaterThanOrEqualTo(g.fold!.bottom));
          expect(byId('pin_back_confirm').hitTestable(), findsOneWidget);
        }
        await tapId(tester, 'pin_back_cancel');
        await tester.pump(_settle);
        expect(ui.nav.top, isA<PinToolPage>(), reason: 'Cancel stays');
        expect(session.hasUnsavedValues, isTrue);

        await tapId(tester, 'btn_back');
        await tester.pump(_settle);
        await tapId(tester, 'pin_back_confirm');
        await tester.pump(_settle);
        expect(ui.nav.top, const PinRoot());
        expect(identical(ui.c.read(pinSessionProvider), session), isTrue);
        expect(session.hasUnsavedValues, isFalse);
        expect(byId('yk_result_12345678'), findsNothing);

        await tapId(tester, 'tab_vault');
        await tester.pump(_settle);
        // A provider nobody listens to any more goes with the next frame.
        await tester.pump();
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.c.exists(pinSessionProvider), isFalse);
        await tapId(tester, 'tab_pin');
        await tester.pump(_settle);
        await expectGone(tester, ui);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });
}
