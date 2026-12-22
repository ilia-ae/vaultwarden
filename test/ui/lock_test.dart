// The lock screen in the real App (DESIGN.md §5.25 lock veil, §5.24 Touch ID
// cue, boards B08 `ph-lock`, B32 `out-lock`, B47 `inL-lock`; R1, R8, R12;
// §8.1; plan RD-60, RD-60a, RD-15, RD-49):
//
// * a veil of the surface colour at 88 % over a data-free skeleton, with the
//   mark, the title, "Requests waiting: N" from the LAST KNOWN count and
//   nothing else about the requests, on screen or for screen readers;
// * one primary, worded by the phone's biometric (Face ID on the iPhone,
//   Touch ID on the Duo, fingerprint on Android); on the Duo the side-button
//   hint and the Touch ID cue;
// * key missing → Retry and Log out; no biometrics → Retry; a refused unlock
//   is a line under the title, never a SnackBar;
// * the overlay never prompts once the app is unlocked; a relock veils in one
//   frame; the reveal takes about 700 ms (none under Reduce Motion);
// * on the inner display the lock sits in the two halves, never on the fold;
// * what opens after the unlock (§8.1).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/providers/verify_state.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/faces.dart' show AppMark;
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/requests_list.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

const _codec = StandardMethodCodec();
const _duo = MethodChannel(DuoGeometryService.channelName);

final _iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

/// What the native Duo bridge reports for [w] (`DuoState.fromMap`).
Map<String, Object?> _bridgeReport(UiWindow w, int seq) {
  final g = w.geometry!;
  final fold = g.fold;
  return {
    'seq': seq,
    'hinge': switch (g.hinge) {
      HingeStatus.closed => 'closed',
      HingeStatus.halfOpen => 'partiallyOpen',
      HingeStatus.flat => 'fullyOpen',
      HingeStatus.unknown => 'unknown',
    },
    if (fold != null)
      'division': [
        {
          'x': fold.left,
          'y': fold.top,
          'width': fold.width,
          'height': fold.height,
          'active': g.hinge == HingeStatus.halfOpen,
        },
      ],
    'verticalBarEdge': g.verticalBarEdge.name,
    'window': [w.size.width, w.size.height],
  };
}

void _applyView(WidgetTester tester, UiWindow w) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
}

int _seq = 1;

/// The window changes to [w] (fold, unfold, rotate): the view and the
/// bridge's report in one frame.
Future<void> _setWindow(WidgetTester tester, UiWindow w) async {
  _applyView(tester, w);
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    DuoGeometryService.channelName,
    _codec.encodeMethodCall(MethodCall('state', _bridgeReport(w, ++_seq))),
    (_) {},
  );
  await tester.pump();
}

class _App {
  _App(this.h, this.bio, this.spy);

  final Harness h;
  final UiBio bio;

  /// The pending list under the test's control; null with the real notifier.
  final SpyRequests? spy;

  ProviderContainer get c => h.container;
  bool get locked => c.read(isLockedProvider);
  HomeNav get nav => c.read(homeNavProvider);
}

/// Pumps the real [App] for a signed-in account in [window]: locked as on a
/// cold start, or [unlocked] as after a successful unlock.
///
/// The pending list is a [SpyRequests] over [requests] (default: one request
/// `r1`); with [realRequests] it is the app's own notifier over the fake API
/// (`h.api.pending` = [requests]). On a Duo window the native bridge reports
/// the window's fold, vertical bar and hinge.
Future<_App> _pumpApp(
  WidgetTester tester, {
  UiWindow window = phone,
  List<AuthRequest>? requests,
  bool realRequests = false,
  UiBio? bio,
  Map<String, Object> prefs = const {},
  bool unlocked = false,
  bool keyMissing = false,
  List<Override> overrides = const [],
}) async {
  _applyView(tester, window);
  addTearDown(tester.view.reset);
  addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));
  // On screen, as on a device (the automatic prompt waits for it).
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.2.0',
    buildNumber: '43',
    buildSignature: '',
  );
  mockPrivacyChannel(tester);
  final messenger = tester.binding.defaultBinaryMessenger;
  if (window.geometry != null) {
    messenger.setMockMethodCallHandler(
      _duo,
      (call) async =>
          call.method == 'start' ? _bridgeReport(window, ++_seq) : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(_duo, null));
  }
  final b = bio ?? UiBio();
  final spy =
      realRequests ? null : SpyRequests(requests ?? [pendingRequest('r1')]);
  final h = await Harness.create(prefs: prefs, overrides: [
    biometricServiceProvider.overrideWithValue(b),
    if (spy != null) authRequestsProvider.overrideWith(() => spy),
    if (window.geometry != null)
      duoGeometryServiceProvider.overrideWith((ref) {
        final service = DuoGeometryService(supported: true);
        service.start();
        ref.onDispose(service.dispose);
        return service;
      }),
    ...overrides,
  ]);
  if (realRequests) h.api.pending = requests ?? [testRequest('r1')];
  unlocked ? await h.signIn() : await h.seedAccount();
  if (keyMissing) {
    await h.raw.delete(key: SecureStorageService.keyEncryptedUserKey);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(container: h.container, child: const App()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return _App(h, b, spy);
}

/// Leaves the app and comes back after the lock timeout (the default locks
/// at once): the key is gone and the lock screen asks again.
Future<void> _lock(WidgetTester tester) async {
  setLifecycle(tester, AppLifecycleState.paused);
  await tester.pump();
  setLifecycle(tester, AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// The lock screen as after a trip to the background: the app was open with
/// [requests], then locked. The automatic prompt stays unanswered unless
/// [bio] says otherwise.
Future<_App> _pumpLocked(
  WidgetTester tester, {
  UiWindow window = phone,
  List<AuthRequest>? requests,
  UiBio? bio,
  Map<String, Object> prefs = const {},
}) async {
  final app = await _pumpApp(
    tester,
    window: window,
    requests: requests,
    bio: bio ?? UiBio(answer: Completer<bool>()),
    prefs: prefs,
    unlocked: true,
  );
  await tester.pump(const Duration(milliseconds: 700));
  await _lock(tester);
  expect(app.locked, isTrue);
  expect(app.c.read(userKeyProvider), isNull);
  return app;
}

Future<void> _finish(WidgetTester tester, _App app) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  app.h.dispose();
}

/// The three waiting requests of DESIGN.md §7 (A, B, C).
List<AuthRequest> _three() => [
      pendingRequest('a',
          device: 'Chrome macOS',
          ip: '203.0.113.42',
          fingerprint: 'lantern-tundra-unwrapped-quartz-meadow'),
      pendingRequest('b',
          device: 'Safari macOS',
          ip: '192.0.2.50',
          left: const Duration(minutes: 3, seconds: 5),
          fingerprint: 'saffron-raven-willow-anchor-pebble'),
      pendingRequest('c',
          device: 'Firefox Windows',
          ip: '198.51.100.18',
          left: const Duration(seconds: 48),
          fingerprint: 'marble-ember-violet-candle-harbor'),
    ];

/// Every string drawn right now (a `Text` builds a `RichText`).
List<String> _shown(WidgetTester tester) => [
      for (final e in find.byType(RichText).evaluate())
        (e.widget as RichText).text.toPlainText(),
    ];

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(UnlockShell)));

Size _window(WidgetTester tester) =>
    tester.view.physicalSize / tester.view.devicePixelRatio;

/// The veil's backdrop blur: the one right above the lock's buttons (the
/// shell under it has glass of its own during the reveal).
Finder _veilBlur() => find
    .ancestor(
      of: find.byWidgetPredicate((w) =>
          w is Semantics &&
          (w.properties.identifier == 'btn_unlock' ||
              w.properties.identifier == 'btn_lock_retry')),
      matching: find.byType(BackdropFilter),
    )
    .first;

/// The veil's fill: the `ColoredBox` right under its blur.
ColoredBox _veilFill(WidgetTester tester) =>
    tester.widget<BackdropFilter>(_veilBlur()).child! as ColoredBox;

/// §5.25: a full overlay of the surface colour at 88 % over a data-free
/// skeleton; the real screen is not in the tree.
void _expectVeilOverSkeleton(WidgetTester tester) {
  expect(find.byType(LockSkeleton), findsOneWidget);
  expect(find.byType(HomeShell), findsNothing);
  expect(find.byType(RequestsList), findsNothing);
  expect(find.byType(VerifyView), findsNothing);
  // Data-free: bars and squares only.
  for (final type in [RichText, EditableText, Image]) {
    expect(
        find.descendant(
            of: find.byType(LockSkeleton), matching: find.byType(type)),
        findsNothing,
        reason: 'the skeleton shows no $type');
  }
  final shell = find.byType(UnlockShell);
  // One blur in the whole shell while locked: the veil's.
  expect(find.descendant(of: shell, matching: find.byType(BackdropFilter)),
      findsOneWidget);
  expect(tester.getRect(_veilBlur()), Offset.zero & _window(tester),
      reason: 'the veil covers the whole window');
  final ds = Ds.of(tester.element(shell));
  expect(ds.veil.a, closeTo(0.88, 0.001));
  expect(ds.veil.withValues(alpha: 1), ds.colors.ground);
  expect(_veilFill(tester).color, ds.veil, reason: 'full strength while locked');
  // No way around it: no tabs, no Back, no rows.
  for (final id in [
    'tab_vault',
    'tab_pin',
    'btn_open_settings',
    'btn_back',
    'request_row_0',
    'verify_pane',
    'btn_approve',
    'btn_deny',
  ]) {
    expect(byId(id), findsNothing, reason: id);
  }
}

/// R1: exactly one `approve`-filled button on the lock, the control [id].
void _expectOnePrimary(
  WidgetTester tester, {
  required String id,
  required String label,
  AppGlyph? glyph,
}) {
  final filled = tester
      .widgetList<DsButton>(find.byType(DsButton))
      .where((b) =>
          b.kind == DsButtonKind.primary || b.kind == DsButtonKind.approve)
      .toList();
  expect(filled.map((b) => b.label), [label]);
  final button = tester.widget<DsButton>(
      find.ancestor(of: byId(id), matching: find.byType(DsButton)));
  expect(button, same(filled.single));
  expect(button.glyph, glyph);
  expect(button.onPressed, isNotNull);
  // §10.9: a 50 pt capsule (never under the 44 pt target).
  expect(tester.getSize(byId(id)).height, greaterThanOrEqualTo(50));
}

void _expectNoCue(WidgetTester tester) {
  expect(find.byType(TouchIdCue), findsNothing);
  expect(find.byType(TouchIdCueLabel), findsNothing);
  expect(find.text(en.lockSideButton), findsNothing);
}

/// R8: none of the lock's pieces touches the fold band; the head is in the
/// first half (left page / top), the actions in the second.
void _expectHalves(WidgetTester tester) {
  final g = _geometry(tester);
  final fold = g.fold!;
  final first = g.left!, second = g.right!;
  for (final f in [find.byType(AppMark), find.text(en.lockTitle)]) {
    final r = tester.getRect(f);
    expect(r.overlaps(fold), isFalse, reason: '$f on the fold: $r');
    expect(first.contains(r.center), isTrue, reason: '$f not in the first half');
  }
  final button = tester.getRect(byId('btn_unlock'));
  expect(button.overlaps(fold), isFalse, reason: 'Unlock on the fold: $button');
  expect(second.contains(button.center), isTrue,
      reason: 'Unlock not in the second half');
  // No text at all inside the band.
  for (final e in find.byType(RichText).evaluate()) {
    final box = e.renderObject! as RenderBox;
    final r = box.localToGlobal(Offset.zero) & box.size;
    expect(r.overlaps(fold), isFalse,
        reason: '"${(e.widget as RichText).text.toPlainText()}" on the fold');
  }
}

void main() {
  group('boards', () {
    testWidgets(
        'B08 ph-lock: the veil over the skeleton, mark, title, count and '
        'one primary; no cue on the iPhone', (tester) async {
      final app = await _pumpLocked(tester,
          requests: _three(),
          bio: UiBio(
              answer: Completer<bool>(), types: const [BiometricType.face]));
      expect(tester.takeException(), isNull);
      _expectVeilOverSkeleton(tester);

      // Mark 56 at x 16, y 150–206; the title 16 below it; then the count.
      expect(tester.getRect(find.byType(AppMark)),
          const Rect.fromLTWH(16, 150, 56, 56));
      final title = find.text(en.lockTitle);
      expect(tester.getTopLeft(title), const Offset(16, 222));
      final count = find.text(en.lockWaitingCount(3));
      expect(count, findsOneWidget);
      expect(tester.getRect(count).top,
          greaterThanOrEqualTo(tester.getRect(title).bottom));
      // `tray` 15 before the words (status = glyph + word, R4).
      final tray = find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.tray && w.size == 15);
      expect(tray, findsOneWidget);
      expect(tester.getRect(tray).right,
          lessThanOrEqualTo(tester.getRect(count).left));

      // The primary at the bottom: x 16–386, ending at y 832.
      final button = tester.getRect(byId('btn_unlock'));
      expect(button.left, 16);
      expect(button.right, 386);
      expect(button.bottom, 832);
      expect(tester.getRect(count).bottom, lessThan(button.top));
      _expectOnePrimary(tester,
          id: 'btn_unlock',
          label: en.lockUnlockWith('Face ID'),
          glyph: AppGlyph.faceid);
      _expectNoCue(tester);

      expect(
          _shown(tester),
          unorderedEquals([
            en.lockTitle,
            en.lockWaitingCount(3),
            en.lockUnlockWith('Face ID'),
          ]));
      await _finish(tester, app);
    }, variant: _iOS);

    testWidgets(
        'B32 out-lock (Duo cover): Unlock with Touch ID, the side-button '
        'hint above it, the cue in the hardware lane; the strip holds '
        'nothing else', (tester) async {
      final app =
          await _pumpLocked(tester, window: cover, requests: _three());
      expect(tester.takeException(), isNull);
      _expectVeilOverSkeleton(tester);
      expect(_geometry(tester).frame, UiFrame.cover);

      expect(tester.getRect(find.byType(AppMark)),
          const Rect.fromLTWH(16, 96, 56, 56));
      final title = find.text(en.lockTitle);
      expect(tester.getTopLeft(title), const Offset(16, 168));
      final count = find.text(en.lockWaitingCount(3));
      expect(tester.getRect(count).top,
          greaterThanOrEqualTo(tester.getRect(title).bottom));

      final button = tester.getRect(byId('btn_unlock'));
      expect(button.left, 16);
      expect(button.right, 359);
      expect(button.bottom, 649);
      _expectOnePrimary(tester,
          id: 'btn_unlock',
          label: en.lockUnlockWith('Touch ID'),
          glyph: AppGlyph.touchid);

      // "Rest your finger on the side button", centred above the button.
      final hint = find.text(en.lockSideButton);
      expect(tester.getRect(hint).bottom, lessThanOrEqualTo(button.top));
      expect(tester.getRect(hint).top,
          greaterThan(tester.getRect(count).bottom));
      expect(tester.widget<Text>(hint).textAlign, TextAlign.center);

      // §5.24 OUT: the capsule 6×64 on the hardware edge, x 460–466,
      // y 300–364; "Touch ID" (glyph 304–326, label 332–345) in the strip.
      expect(tester.getRect(find.byType(TouchIdCue)),
          const Rect.fromLTRB(460, 300, 466, 364));
      final cueLabel = find.byType(TouchIdCueLabel);
      expect(tester.widget<TouchIdCueLabel>(cueLabel).label, 'Touch ID');
      expect(tester.getRect(cueLabel).top, 304);
      final cueText =
          find.descendant(of: cueLabel, matching: find.text('Touch ID'));
      expect(tester.getRect(cueText).top, 332);
      expect(tester.getRect(cueText).bottom, 345);
      expect(tester.getRect(cueLabel).left, greaterThanOrEqualTo(375));

      // Content stays in x 0–375; the strip has the system zone and the cue.
      for (final f in [find.byType(AppMark), title, count, hint]) {
        expect(tester.getRect(f).right, lessThanOrEqualTo(375), reason: '$f');
      }
      expect(
          _shown(tester),
          unorderedEquals([
            en.lockTitle,
            en.lockWaitingCount(3),
            en.lockSideButton,
            en.lockUnlockWith('Touch ID'),
            'Touch ID',
          ]));
      await _finish(tester, app);
    }, variant: _iOS);

    testWidgets(
        'B47 inL-lock (Duo spread): mark, title and count on the left page; '
        'hint and Unlock with Touch ID on the right page; nothing on the '
        'fold', (tester) async {
      final app =
          await _pumpLocked(tester, window: spread, requests: _three());
      expect(tester.takeException(), isNull);
      _expectVeilOverSkeleton(tester);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.spread);

      // The skeleton of the split: list bars left, page bars right.
      final list = tester.getRect(find.byKey(LockSkeleton.listKey));
      final page = tester.getRect(find.byKey(LockSkeleton.verifyKey));
      expect(list.right, lessThanOrEqualTo(g.fold!.center.dx));
      expect(page.left, greaterThanOrEqualTo(g.fold!.center.dx));

      expect(tester.getRect(find.byType(AppMark)),
          const Rect.fromLTWH(20, 96, 56, 56));
      final title = find.text(en.lockTitle);
      expect(tester.getTopLeft(title), const Offset(20, 168));
      final count = find.text(en.lockWaitingCount(3));
      expect(tester.getRect(count).top,
          greaterThanOrEqualTo(tester.getRect(title).bottom));
      expect(tester.getRect(count).right, lessThanOrEqualTo(g.fold!.left));

      // Right page content x 511–851; the primary ends at y 641.
      final button = tester.getRect(byId('btn_unlock'));
      expect(button.left, closeTo(511, 1));
      expect(button.right, 851);
      expect(button.bottom, 641);
      _expectOnePrimary(tester,
          id: 'btn_unlock',
          label: en.lockUnlockWith('Touch ID'),
          glyph: AppGlyph.touchid);
      final hint = tester.getRect(find.text(en.lockSideButton));
      expect(hint.bottom, lessThanOrEqualTo(button.top));
      expect(hint.left, greaterThanOrEqualTo(button.left));
      expect(hint.right, lessThanOrEqualTo(button.right));

      // §5.24 INL: capsule x 945–951, y 140–204; glyph 144–166 and label
      // 172–185 in the strip column x 887–931.
      expect(tester.getRect(find.byType(TouchIdCue)),
          const Rect.fromLTRB(945, 140, 951, 204));
      final cueLabel = find.byType(TouchIdCueLabel);
      expect(tester.getRect(cueLabel).top, 144);
      expect(tester.getRect(cueLabel).center.dx, 909);
      final cueText =
          find.descendant(of: cueLabel, matching: find.text('Touch ID'));
      expect(tester.getRect(cueText).top, 172);
      expect(tester.getRect(cueText).bottom, 185);

      _expectHalves(tester);
      await _finish(tester, app);
    }, variant: _iOS);

    for (final w in [stand, desk]) {
      testWidgets(
          '$w: title and count in the top half, the primary at the dock\'s '
          'place in the bottom half; nothing on the fold', (tester) async {
        final app = await _pumpLocked(tester, window: w, requests: _three());
        expect(tester.takeException(), isNull);
        _expectVeilOverSkeleton(tester);
        final g = _geometry(tester);
        expect(g.frame, w == desk ? UiFrame.desk : UiFrame.stand);
        // Desk keeps y 443–507 clear, Stand y 455–495.
        expect(g.fold!.height, w == desk ? 64 : 40);

        // Margins 24; 96 below the status area (0–40).
        expect(tester.getRect(find.byType(AppMark)),
            const Rect.fromLTWH(24, 136, 56, 56));
        expect(tester.getTopLeft(find.text(en.lockTitle)),
            const Offset(24, 208));
        expect(find.text(en.lockWaitingCount(3)), findsOneWidget);

        // The decision column x 68.5–600.5, buttons 861–911 (§5.8).
        expect(tester.getRect(byId('btn_unlock')),
            const Rect.fromLTRB(68.5, 861, 600.5, 911));
        _expectOnePrimary(tester,
            id: 'btn_unlock',
            label: en.lockUnlockWith('Touch ID'),
            glyph: AppGlyph.touchid);
        final hint = tester.getRect(find.text(en.lockSideButton));
        expect(hint.bottom, lessThanOrEqualTo(861));
        expect(hint.top, greaterThan(g.fold!.bottom));

        _expectHalves(tester);
        await _finish(tester, app);
      }, variant: _iOS);
    }

    for (final w in [stand, desk]) {
      testWidgets(
          '$w: the Touch ID cue is the 64×6 bar on the top edge with its '
          'label (§5.24)', (tester) async {
        final app = await _pumpLocked(tester, window: w);
        // INP/DESK: capsule 64×6 at x 40–104, y 0–6; "Touch ID" at x 40,
        // y 10–23.
        final cue = find.byType(TouchIdCue);
        expect(cue, findsOneWidget);
        expect(tester.widget<TouchIdCue>(cue).axis, Axis.horizontal);
        expect(tester.getRect(cue), const Rect.fromLTRB(40, 0, 104, 6));
        final label = find.descendant(
            of: find.byType(TouchIdCueLabel), matching: find.text('Touch ID'));
        expect(tester.getRect(label).left, 40);
        expect(tester.getRect(label).top, 10);
        expect(tester.getRect(label).bottom, 23);
        await _finish(tester, app);
      }, variant: _iOS);
    }

    testWidgets(
        'B32 / B47 details: the cue glyph sits on the strip\'s app column; '
        'the spread\'s hint is leading-aligned', (tester) async {
      var app = await _pumpLocked(tester, window: cover);
      // §4.2: app column x 398.5–442.5; §5.24: glyph x 409.5–431.5.
      expect(tester.getRect(find.byType(TouchIdCueLabel)).center.dx, 420.5);
      await _finish(tester, app);

      app = await _pumpLocked(tester, window: spread);
      final hint = find.text(en.lockSideButton);
      expect(tester.widget<Text>(hint).textAlign,
          isIn([null, TextAlign.start, TextAlign.left]));
      await _finish(tester, app);
    }, variant: _iOS);

    for (final brightness in Brightness.values) {
      testWidgets(
          'the veil is the surface colour at 88 % (${brightness.name})',
          (tester) async {
        final app = await _pumpLocked(tester, prefs: {
          'settings.theme_mode': brightness.name,
        });
        _expectVeilOverSkeleton(tester);
        // §5.25: dark rgba(0,0,0,0.88), light rgba(242,242,247,0.88).
        final veil = _veilFill(tester).color;
        final rgb =
            [veil.r, veil.g, veil.b].map((v) => (v * 255).round()).toList();
        expect(
            rgb, brightness == Brightness.dark ? [0, 0, 0] : [242, 242, 247]);
        expect(veil.a, closeTo(0.88, 0.001));
        await _finish(tester, app);
      });
    }

    testWidgets(
        'no overflow in any frame and language, also with the error line',
        (tester) async {
      for (final locale in ['en', 'ru', 'ar', 'zh']) {
        for (final w in allWindows) {
          final app = await _pumpLocked(tester,
              window: w,
              requests: _three(),
              bio: UiBio(answer: false),
              prefs: {'settings.locale': locale});
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull, reason: '$locale, $w');
          final l = lookupAppLocalizations(Locale(locale));
          expect(find.text(l.lockTitle), findsOneWidget, reason: '$locale, $w');
          expect(find.text(l.lockWaitingCount(3)), findsOneWidget);
          expect(find.text(l.unlockFailedMessage(l.errorBiometricFailed)),
              findsOneWidget);
          await _finish(tester, app);
        }
      }
    }, variant: _iOS);

    testWidgets('no overflow at accessibility text sizes (Dynamic Type to AX)',
        (tester) async {
      for (final scale in [2.0, 3.0]) {
        for (final w in allWindows) {
          for (final state in ['waiting', 'failed', 'key missing']) {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue);
            final app = await _pumpApp(tester,
                window: w,
                requests: _three(),
                keyMissing: state == 'key missing',
                bio: UiBio(
                    answer: state == 'failed' ? false : Completer<bool>()));
            await tester.pump(const Duration(seconds: 1));
            expect(tester.takeException(), isNull,
                reason: '×$scale, $w, $state');
            await _finish(tester, app);
          }
        }
      }
    }, variant: _iOS);

    for (final w in [cover, spread]) {
      testWidgets(
          '$w in Arabic: leading-aligned head; the cue and the halves stay '
          'physical', (tester) async {
        final app = await _pumpLocked(tester,
            window: w, prefs: {'settings.locale': 'ar'});
        expect(tester.takeException(), isNull);
        final ar = lookupAppLocalizations(const Locale('ar'));
        final g = _geometry(tester);
        final mark = tester.getRect(find.byType(AppMark));
        final title = tester.getRect(find.text(ar.lockTitle));
        // Leading is the right side now.
        expect(mark.right, title.right);
        expect(find.text(ar.lockUnlockWith('Touch ID')), findsOneWidget);
        // The strip and the side button do not move with the language.
        final cue = tester.getRect(find.byType(TouchIdCue));
        expect(cue.right, w.size.width);
        expect(cue.size, const Size(6, 64));
        final button = tester.getRect(byId('btn_unlock'));
        if (w == spread) {
          // Head on the left page, actions on the right page (A1 #7).
          expect(title.right, lessThanOrEqualTo(g.fold!.left));
          expect(button.left, greaterThanOrEqualTo(g.fold!.right));
          expect(button.right, lessThanOrEqualTo(g.strip!.left));
        } else {
          expect(mark.right, 359);
          expect(button.right, lessThanOrEqualTo(g.strip!.left));
        }
        await _finish(tester, app);
      }, variant: _iOS);
    }
  });

  group('the primary is worded by the biometric (R12, RD-15)', () {
    for (final (
          String name,
          TargetPlatform platform,
          UiWindow window,
          List<BiometricType> types,
          String method,
          AppGlyph glyph,
          bool duo
        ) in [
      (
        'iPhone with Face ID',
        TargetPlatform.iOS,
        phone,
        [BiometricType.face],
        'Face ID',
        AppGlyph.faceid,
        false
      ),
      (
        'iPhone with Touch ID',
        TargetPlatform.iOS,
        phone,
        [BiometricType.fingerprint],
        'Touch ID',
        AppGlyph.touchid,
        false
      ),
      (
        'iPhone Duo (cover), whatever the sensor list says',
        TargetPlatform.iOS,
        cover,
        [BiometricType.face],
        'Touch ID',
        AppGlyph.touchid,
        true
      ),
      (
        'Android',
        TargetPlatform.android,
        phone,
        [BiometricType.fingerprint, BiometricType.strong],
        'fingerprint',
        AppGlyph.touchid,
        false
      ),
    ]) {
      testWidgets('$name: "Unlock with $method"', (tester) async {
        // Nothing waits, so the texts are the lock's own.
        final app = await _pumpApp(tester,
            window: window,
            requests: const [],
            bio: UiBio(answer: Completer<bool>(), types: types));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        _expectOnePrimary(tester,
            id: 'btn_unlock', label: en.lockUnlockWith(method), glyph: glyph);
        expect(
            find.descendant(
                of: byId('btn_unlock'),
                matching: find.byWidgetPredicate(
                    (w) => w is Glyph && w.glyph == glyph && w.size == 20)),
            findsOneWidget);
        if (duo) {
          expect(find.text(en.lockSideButton), findsOneWidget);
          expect(find.byType(TouchIdCue), findsOneWidget);
          expect(
              _shown(tester),
              unorderedEquals([
                en.lockTitle,
                en.lockSideButton,
                en.lockUnlockWith(method),
                method,
              ]));
        } else {
          // "No cue on the iPhone."
          _expectNoCue(tester);
          expect(_shown(tester),
              unorderedEquals([en.lockTitle, en.lockUnlockWith(method)]));
        }
        await _finish(tester, app);
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('on the Duo the lock never says "Face ID" (R12)',
        (tester) async {
      Future<void> check(String state,
          {UiBio? bio, bool keyMissing = false}) async {
        final app = await _pumpApp(tester,
            window: cover, bio: bio, keyMissing: keyMissing);
        await tester.pump(const Duration(seconds: 1));
        expect(_shown(tester).where((t) => t.contains('Face ID')), isEmpty,
            reason: state);
        await _finish(tester, app);
      }

      await check('waiting', bio: UiBio(answer: Completer<bool>()));
      await check('refused', bio: UiBio(answer: false));
      await check('key missing', keyMissing: true);
    }, variant: _iOS);

    testWidgets(
        'biometrics unavailable on the Duo: the copy says Touch ID, never '
        'Face ID (R12, §10.11)', (tester) async {
      final app =
          await _pumpApp(tester, window: cover, bio: UiBio(available: false));
      await tester.pump(const Duration(seconds: 1));
      expect(byId('btn_unlock'), findsOneWidget);
      final shown = _shown(tester);
      expect(shown.where((t) => t.contains('Face ID')), isEmpty);
      expect(shown.where((t) => t.contains('Touch ID')), isNotEmpty);
      await _finish(tester, app);
    }, variant: _iOS);

    testWidgets(
        'the Touch ID cue shows only while the prompt is pending (§5.24)',
        (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final app = await _pumpApp(tester, window: cover, bio: bio);
      expect(bio.reasons, hasLength(1));
      expect(find.byType(TouchIdCue), findsOneWidget);
      expect(find.byType(TouchIdCueLabel), findsOneWidget);

      // Refused: nothing listens to the sensor until Unlock is tapped.
      gate.complete(false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.locked, isTrue);
      expect(find.byType(TouchIdCue), findsNothing);
      expect(find.byType(TouchIdCueLabel), findsNothing);

      // Asked again: the cue is back.
      bio.answer = Completer<bool>();
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(bio.reasons, hasLength(2));
      expect(find.byType(TouchIdCue), findsOneWidget);
      await _finish(tester, app);

      // No biometrics at all: nothing to rest a finger on.
      final none =
          await _pumpApp(tester, window: cover, bio: UiBio(available: false));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(TouchIdCue), findsNothing);
      await _finish(tester, none);
    }, variant: _iOS);

    testWidgets(
        'an iPad with Touch ID is not a Duo: no side-button hint, no cue '
        '(§5.24 "Duo only")', (tester) async {
      final app = await _pumpApp(tester,
          window: ipadLandscape,
          requests: const [],
          bio: UiBio(
              answer: Completer<bool>(),
              types: const [BiometricType.fingerprint]));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_geometry(tester).frame, UiFrame.spread);
      _expectOnePrimary(tester,
          id: 'btn_unlock',
          label: en.lockUnlockWith('Touch ID'),
          glyph: AppGlyph.touchid);
      _expectNoCue(tester);
      await _finish(tester, app);
    }, variant: _iOS);
  });

  // Store capture of 1.2.0 (43): on a 13" iPad the B47 pages left the text
  // small in the top-left corner and the button alone at the far bottom
  // right. Without a fold (no hinge, no measured fold) the lock is B08's
  // column, centred, at most 340 wide; the Duo spread keeps B47.
  group('the lock without a fold (iPad)', () {
    const ipadPortrait = UiWindow('iPad 1032×1376', Size(1032, 1376),
        EdgeInsets.only(top: 24, bottom: 20));
    for (final w in [ipadPortrait, ipadLandscape]) {
      testWidgets('${w.name}: mark, title, count and button in one centred '
          'column', (tester) async {
        final app =
            await _pumpLocked(tester, window: w, requests: _three());
        await tester.pump(const Duration(seconds: 1));
        expect(_geometry(tester).frame, UiFrame.spread);
        final title = tester.getRect(find.text(en.lockTitle));
        final count = tester.getRect(find.text(en.lockWaitingCount(3)));
        final button = tester.getRect(byId('btn_unlock'));
        // One column: the button right under the text, same left edge.
        expect(button.top - count.bottom, inInclusiveRange(24, 48));
        expect(button.left, closeTo(title.left, 0.5));
        expect(button.width, lessThanOrEqualTo(340));
        // Centred in the window, horizontally and vertically.
        final block = Rect.fromLTRB(button.left,
            title.top - 72, button.right, button.bottom);
        expect(block.center.dx, closeTo(w.size.width / 2, 48),
            reason: 'not in a corner');
        expect(block.center.dy, closeTo(w.size.height / 2, 80));
        expect(tester.takeException(), isNull);
        await _finish(tester, app);
      });
    }

    testWidgets('the Duo spread keeps B47: text on the left page, button on '
        'the right', (tester) async {
      final app = await _pumpLocked(tester, window: spread, requests: _three());
      await tester.pump(const Duration(seconds: 1));
      final g = _geometry(tester);
      final title = tester.getRect(find.text(en.lockTitle));
      final button = tester.getRect(byId('btn_unlock'));
      expect(title.right, lessThanOrEqualTo(g.fold!.left));
      expect(button.left, greaterThanOrEqualTo(g.fold!.right));
      await _finish(tester, app);
    });
  });

  group('what the lock shows', () {
    testWidgets(
        'no request data except the count, on screen or for screen readers',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _pumpApp(tester,
          unlocked: true,
          requests: _three(),
          bio: UiBio(answer: Completer<bool>()),
          overrides: [
            // Word 3 of A is the masked one; the others are on screen.
            wordIndexProvider
                .overrideWithValue(const WordIndexer.fixed({'a': 3})),
          ]);
      await tester.pump(const Duration(milliseconds: 700));
      // Verify of A is open: its phrase, device and IP are on screen.
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(VerifyView), findsOneWidget);
      expect(find.text('lantern'), findsOneWidget);
      expect(find.textContaining('203.0.113.42'), findsWidgets);

      await _lock(tester);
      expect(app.locked, isTrue);
      _expectVeilOverSkeleton(tester);
      expect(
          _shown(tester),
          unorderedEquals([
            en.lockTitle,
            en.lockWaitingCount(3),
            en.lockUnlockWith('fingerprint'),
          ]));
      for (final secret in [
        'lantern', 'tundra', 'unwrapped', 'quartz', 'meadow', // phrase A
        'saffron', 'marble', // phrases B, C
        '203.0.113', '192.0.2', '198.51.100', // IPs
        'Chrome', 'Safari', 'Firefox', 'macOS', 'Windows', // devices
        'user@example.com', 'vault.example.com', // the account
        '4:', '3:0', '0:4', // countdowns
      ]) {
        expect(find.textContaining(secret), findsNothing, reason: secret);
        expect(find.bySemanticsLabel(RegExp(RegExp.escape(secret))),
            findsNothing,
            reason: 'screen readers: $secret');
      }
      // The count is read out too, once.
      expect(find.bySemanticsLabel(en.lockWaitingCount(3)), findsOneWidget);
      semantics.dispose();
      await _finish(tester, app);
    });

    testWidgets('nothing waits: no count line', (tester) async {
      final app = await _pumpLocked(tester, requests: const []);
      expect(_shown(tester),
          unorderedEquals([en.lockTitle, en.lockUnlockWith('fingerprint')]));
      expect(
          find.byWidgetPredicate((w) => w is Glyph && w.glyph == AppGlyph.tray),
          findsNothing);
      await _finish(tester, app);
    });

    testWidgets(
        'the count is the last known one: nothing is fetched while locked, '
        'and requests that ran out are no longer counted (RD-60a)',
        (tester) async {
      var now = DateTime.now();
      final app = await _pumpApp(tester,
          realRequests: true,
          unlocked: true,
          requests: [
            testRequest('a'),
            testRequest('b', ip: '192.0.2.50'),
            testRequest('c', ip: '198.51.100.18'),
          ],
          bio: UiBio(answer: Completer<bool>()),
          overrides: [requestClockProvider.overrideWithValue(() => now)]);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(HomeShell), findsOneWidget);
      // Unlocked, the list is polled (every 15 s by default).
      final atStart = app.h.api.pendingCalls;
      expect(atStart, greaterThanOrEqualTo(1));
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(seconds: 16));
      expect(app.h.api.pendingCalls, atStart + 2);

      await _lock(tester);
      expect(app.locked, isTrue);
      expect(find.text(en.lockWaitingCount(3)), findsOneWidget);
      final atLock = app.h.api.pendingCalls;
      final connects = app.h.hub.connects.length;

      // The server's list changes; two minutes pass: nothing is asked.
      app.h.api.pending = [testRequest('a')];
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 15));
      }
      expect(app.locked, isTrue);
      expect(app.h.api.pendingCalls, atLock, reason: 'no polling while locked');
      expect(app.h.hub.connects, hasLength(connects));
      expect(app.h.hub.pauses, greaterThan(app.h.hub.resumes),
          reason: 'the hub stays paused');
      expect(find.text(en.lockWaitingCount(3)), findsOneWidget,
          reason: 'the last known count');

      // Their five minutes ran out meanwhile: they are not "waiting".
      now = now.add(const Duration(minutes: 6));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(minutes: 1));
      }
      expect(app.locked, isTrue);
      expect(app.h.api.pendingCalls, atLock);
      expect(_shown(tester),
          unorderedEquals([en.lockTitle, en.lockUnlockWith('fingerprint')]));
      await _finish(tester, app);
    });

    testWidgets(
        'cold start: nothing is fetched, polled or connected before the '
        'unlock; no count (RD-60a)', (tester) async {
      final bio = UiBio(answer: Completer<bool>());
      // Two waiting: the unlock stays on the list (with one, §8.1 opens its
      // Verify).
      final app = await _pumpApp(tester,
          realRequests: true,
          bio: bio,
          requests: [testRequest('r1'), testRequest('r2', ip: '192.0.2.50')]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 15));
      }
      expect(app.locked, isTrue);
      expect(bio.reasons, hasLength(1));
      expect(app.h.api.calls.where((c) => c == 'pending'), isEmpty);
      expect(app.h.hub.connects, isEmpty);
      // Nothing is known yet: the title and the button only.
      expect(_shown(tester),
          unorderedEquals([en.lockTitle, en.lockUnlockWith('fingerprint')]));

      // The unlock starts the list.
      (bio.answer! as Completer<bool>).complete(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.locked, isFalse);
      expect(app.h.api.pendingCalls, greaterThanOrEqualTo(1));
      expect(app.h.hub.connects, hasLength(1));
      // The shell mounts and starts the fetch in the frame after the unlock;
      // the reply is drawn in the next frame, already at full height (the
      // first load does not animate, §3.8).
      await tester.pump();
      expect(byId('request_row_0'), findsOneWidget);
      await _finish(tester, app);
    });
  });

  group('unlocking', () {
    testWidgets(
        'the prompt comes by itself; success opens the shell with the key',
        (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final app = await _pumpApp(tester, bio: bio);
      expect(bio.reasons, [en.biometricReason]);
      expect(bio.ownerReasons, isEmpty);
      expect(app.locked, isTrue);
      expect(app.c.read(userKeyProvider), isNull);
      expect(byId('btn_unlock'), findsOneWidget);

      gate.complete(true);
      await tester.pump();
      await tester.pump();
      expect(app.locked, isFalse);
      expect(app.c.read(userKeyProvider), Harness.userKey);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(LockSkeleton), findsNothing);
      expect(bio.reasons, hasLength(1));
      await _finish(tester, app);
    });

    testWidgets(
        'the reveal: real content under the veil, taps ignored, gone in '
        'about 700 ms', (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final app = await _pumpApp(tester, bio: bio);
      gate.complete(true);
      await tester.pump();
      await tester.pump();
      expect(app.locked, isFalse);

      // The real screen is mounted at once, under the veil.
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(LockSkeleton), findsNothing);
      expect(_veilFill(tester).color.a, closeTo(0.88, 0.001));

      // 300 ms in: the veil is still there, fading; Unlock no longer acts.
      await tester.pump(const Duration(milliseconds: 300));
      expect(byId('btn_unlock'), findsOneWidget);
      final fill = _veilFill(tester).color.a;
      expect(fill, greaterThan(0));
      expect(fill, lessThan(0.88));
      await tester.tap(byId('btn_unlock'), warnIfMissed: false);
      await tester.pump();
      expect(bio.reasons, hasLength(1), reason: 'no prompt once unlocked');
      expect(app.locked, isFalse);

      // §3.8: 700 ms; the spring's tail is gone well within 1.2 s.
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      expect(byId('btn_unlock'), findsNothing);
      expect(find.text(en.lockTitle), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      await _finish(tester, app);
    });

    testWidgets('Reduce Motion: the veil goes at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final gate = Completer<bool>();
      final app = await _pumpApp(tester, bio: UiBio(answer: gate));
      expect(byId('btn_unlock'), findsOneWidget);
      gate.complete(true);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(app.locked, isFalse);
      expect(byId('btn_unlock'), findsNothing);
      expect(find.text(en.lockTitle), findsNothing);
      await _finish(tester, app);
    });

    testWidgets('a relock veils in the first frame, without animation',
        (tester) async {
      final app = await _pumpApp(tester,
          unlocked: true, bio: UiBio(answer: Completer<bool>()));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(HomeShell), findsOneWidget);
      final key = app.c.read(userKeyProvider)!;

      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump(); // the first frame back
      expect(app.locked, isTrue);
      _expectVeilOverSkeleton(tester);
      // The key left memory: the provider is empty and the bytes are zero.
      expect(app.c.read(userKeyProvider), isNull);
      expect(key.every((b) => b == 0), isTrue);
      await _finish(tester, app);
    });

    testWidgets(
        'a refused unlock: a line under the title, no SnackBar; Unlock asks '
        'again', (tester) async {
      final bio = UiBio(answer: false);
      final app = await _pumpApp(tester, requests: const [], bio: bio);
      await tester.pump(const Duration(seconds: 1));
      expect(bio.reasons, hasLength(1));
      expect(app.locked, isTrue);
      expect(app.c.read(userKeyProvider), isNull);

      final message = en.unlockFailedMessage(en.errorBiometricFailed);
      final line = find.text(message);
      expect(line, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      final lineRect = tester.getRect(line);
      expect(lineRect.top,
          greaterThanOrEqualTo(tester.getRect(find.text(en.lockTitle)).bottom));
      expect(lineRect.bottom, lessThan(tester.getRect(byId('btn_unlock')).top));
      // In the danger colour, announced to screen readers.
      final ds = Ds.of(tester.element(line));
      expect(tester.widget<Text>(line).style!.color, ds.colors.danger);
      expect(
          find.ancestor(
              of: line,
              matching: find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.liveRegion == true)),
          findsOneWidget);
      // Still one primary, still worded the same.
      _expectOnePrimary(tester,
          id: 'btn_unlock',
          label: en.lockUnlockWith('fingerprint'),
          glyph: AppGlyph.touchid);

      // Asking again clears the line while the prompt is up.
      final gate = Completer<bool>();
      bio.answer = gate;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(bio.reasons, hasLength(2));
      expect(find.text(message), findsNothing);
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(app.locked, isFalse);
      expect(app.c.read(userKeyProvider), Harness.userKey);
      expect(find.byType(HomeShell), findsOneWidget);
      await _finish(tester, app);
    });

    testWidgets('a cancelled prompt says nothing', (tester) async {
      final bio = UiBio(answer: PlatformException(code: 'UserCancelled'));
      final app = await _pumpApp(tester, requests: const [], bio: bio);
      await tester.pump(const Duration(seconds: 1));
      expect(bio.reasons, hasLength(1));
      expect(app.locked, isTrue);
      expect(find.byType(SnackBar), findsNothing);
      expect(_shown(tester),
          unorderedEquals([en.lockTitle, en.lockUnlockWith('fingerprint')]));
      await _finish(tester, app);
    });

    testWidgets(
        'biometrics unavailable: the lock says so and offers Retry, which '
        'checks again', (tester) async {
      final bio = UiBio(available: false);
      final app = await _pumpApp(tester, requests: const [], bio: bio);
      await tester.pump(const Duration(seconds: 1));
      expect(app.locked, isTrue);
      expect(bio.reasons, isEmpty, reason: 'nothing to prompt with');
      // The method by name (R12): never "Face ID, Touch ID, or fingerprint".
      expect(find.text(en.lockMethodUnavailable(en.biometricFingerprintStart)),
          findsOneWidget);
      expect(find.text(en.lockTitle), findsNothing);
      // A caution tile takes the mark's place (status = glyph + word).
      expect(find.byType(AppMark), findsNothing);
      expect(
          find.byWidgetPredicate((w) =>
              w is SignalTile && w.kind == SignalKind.caution && w.size == 56),
          findsOneWidget);
      _expectOnePrimary(tester, id: 'btn_unlock', label: en.biometricRetry);
      expect(find.byType(SnackBar), findsNothing);

      // Still nothing: Retry changes nothing and does not prompt.
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(bio.reasons, isEmpty);
      expect(app.locked, isTrue);

      // Enrolled meanwhile: Retry prompts and unlocks.
      bio.available = true;
      await tester.tap(byId('btn_unlock'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(bio.reasons, hasLength(1));
      expect(app.locked, isFalse);
      expect(find.byType(HomeShell), findsOneWidget);
      await _finish(tester, app);
    });

    testWidgets(
        'key missing: Retry (the primary) and Log out, no prompt, no count; '
        'Log out asks in an action sheet', (tester) async {
      final bio = UiBio();
      final app = await _pumpApp(tester,
          requests: _three(), bio: bio, keyMissing: true);
      await tester.pump(const Duration(seconds: 1));
      expect(app.locked, isTrue);
      expect(bio.reasons, isEmpty, reason: 'no pointless prompt');
      expect(byId('btn_unlock'), findsNothing);
      expect(_shown(tester),
          unorderedEquals([en.lockKeyMissing, en.retry, en.setLogout]),
          reason: 'no count, no request data');
      // A danger tile with the lock glyph instead of the mark.
      expect(find.byType(AppMark), findsNothing);
      expect(
          find.byWidgetPredicate((w) =>
              w is SignalTile &&
              w.kind == SignalKind.danger &&
              w.glyph == AppGlyph.lock),
          findsOneWidget);
      _expectOnePrimary(tester, id: 'btn_lock_retry', label: en.retry);
      // Log out: destructive, under Retry, never the filled one.
      final logout = tester.widget<DsButton>(find.ancestor(
          of: byId('btn_lock_logout'), matching: find.byType(DsButton)));
      expect(logout.kind, DsButtonKind.neutral);
      expect(logout.destructive, isTrue);
      final retryRect = tester.getRect(byId('btn_lock_retry'));
      final logoutRect = tester.getRect(byId('btn_lock_logout'));
      expect(retryRect.height, 50);
      expect(logoutRect.height, 50);
      expect(logoutRect.top, retryRect.bottom + 12);
      expect(logoutRect.bottom, 832);

      // Retry while it is still gone: nothing changes.
      await tester.tap(byId('btn_lock_retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(bio.reasons, isEmpty);
      expect(find.text(en.lockKeyMissing), findsOneWidget);

      // Log out asks first (§5.19 action sheet: title, message, the
      // destructive row, Cancel apart).
      await tester.tap(byId('btn_lock_logout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('vault.example.com'), findsOneWidget);
      expect(find.text(en.setLogoutBody), findsOneWidget);
      expect(byId('btn_logout_confirm'), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(byId('btn_logout_confirm'), findsNothing);
      expect(app.c.read(sessionProvider).value, isNotNull,
          reason: 'Cancel keeps the account');
      expect(app.locked, isTrue);

      await tester.tap(byId('btn_lock_logout'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(byId('btn_logout_confirm'));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(app.c.read(sessionProvider).value, isNull);
      expect(find.byType(SetupScreen), findsOneWidget);
      expect(byId('btn_logout_confirm'), findsNothing);
      expect((await app.h.keychain())[SecureStorageService.keyDeviceId],
          isNotNull);
      await _finish(tester, app);
    });

    for (final w in [spread, stand, desk]) {
      testWidgets(
          '$w, key missing: Retry and Log out in the second half; the '
          'logout sheet opens in one half, off the fold (R8)', (tester) async {
        final app = await _pumpApp(tester, window: w, keyMissing: true);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        final g = _geometry(tester);
        final fold = g.fold!;
        for (final id in ['btn_lock_retry', 'btn_lock_logout']) {
          final r = tester.getRect(byId(id));
          expect(r.overlaps(fold), isFalse, reason: id);
          expect(g.right!.contains(r.center), isTrue, reason: id);
        }
        final title = tester.getRect(find.text(en.lockKeyMissing));
        expect(title.overlaps(fold), isFalse);
        expect(g.left!.contains(title.center), isTrue);

        await tester.tap(byId('btn_lock_logout'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final rows = [
          tester.getRect(byId('btn_logout_confirm')),
          tester.getRect(find.text(en.cancel)),
          tester.getRect(find.text(en.setLogoutBody)),
        ];
        final horizontal = g.frame == UiFrame.spread;
        double along(Offset o) => horizontal ? o.dx : o.dy;
        final sides = <bool>{};
        for (final r in rows) {
          expect(r.overlaps(fold), isFalse, reason: 'the sheet on the fold');
          sides.add(along(r.center) < along(fold.center));
        }
        expect(sides, hasLength(1), reason: 'the sheet spans both halves');
        expect(tester.takeException(), isNull);
        await _finish(tester, app);
      }, variant: _iOS);
    }

    testWidgets(
        'a resume inside the lock timeout: the overlay shown meanwhile '
        'never prompts', (tester) async {
      final bio = UiBio();
      final app = await _pumpApp(tester,
          unlocked: true, bio: bio, prefs: {'settings.lock_timeout': 60});
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(HomeShell), findsOneWidget);

      // Away: the veil is up at once, the key stays for 60 s.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      expect(app.locked, isTrue);
      expect(app.c.read(userKeyProvider), isNotNull);
      // Back: the first frame (not active yet) draws the lock…
      setLifecycle(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(byId('btn_unlock'), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(bio.reasons, isEmpty, reason: 'not before the app is active');
      // …then the app is active again, inside the timeout.
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(app.locked, isFalse);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(bio.reasons, isEmpty, reason: 'unlocked: nothing to ask');
      expect(bio.ownerReasons, isEmpty);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(app.c.read(userKeyProvider), Harness.userKey);
      await tester.pump(const Duration(seconds: 1));
      expect(byId('btn_unlock'), findsNothing);
      await _finish(tester, app);
    });

    testWidgets(
        'unfolding and folding while locked: the same lock, one prompt',
        (tester) async {
      final bio = UiBio(answer: Completer<bool>());
      final app = await _pumpLocked(tester, window: cover, bio: bio);
      expect(bio.reasons, hasLength(1));
      expect(_geometry(tester).frame, UiFrame.cover);

      await _setWindow(tester, spread);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(_geometry(tester).frame, UiFrame.spread);
      expect(app.locked, isTrue);
      _expectVeilOverSkeleton(tester);
      _expectHalves(tester);
      expect(tester.getRect(find.byType(TouchIdCue)).right, 951);

      await _setWindow(tester, stand);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(_geometry(tester).frame, UiFrame.stand);
      _expectHalves(tester);

      await _setWindow(tester, cover);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(_geometry(tester).frame, UiFrame.cover);
      expect(tester.getRect(byId('btn_unlock')).right, 359);
      expect(bio.reasons, hasLength(1), reason: 'no second prompt');
      expect(app.locked, isTrue);
      await _finish(tester, app);
    }, variant: _iOS);
  });

  group('after the unlock (§8.1, RD-49)', () {
    testWidgets('nothing waits: the Requests root', (tester) async {
      final app = await _pumpApp(tester,
          requests: const [], bio: UiBio(answer: true));
      await tester.pump(const Duration(seconds: 2));
      expect(app.locked, isFalse);
      expect(app.nav.tab, HomeTab.requests);
      expect(app.nav.top, const RequestsRoot());
      expect(find.byType(VerifyView), findsNothing);
      expect(find.text(en.reqEmptyTitle), findsOneWidget);
      await _finish(tester, app);
    });

    for (final w in [phone, cover, spread, stand]) {
      testWidgets(
          '$w, two or more wait: the Requests root, nothing selected, '
          'nothing answered (R9)', (tester) async {
        final app = await _pumpApp(tester,
            window: w, requests: _three(), bio: UiBio(answer: true));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        expect(app.locked, isFalse);
        expect(app.nav.tab, HomeTab.requests);
        expect(app.nav.top, const RequestsRoot());
        expect(find.byType(VerifyView), findsNothing);
        expect(byId('btn_approve'), findsNothing);
        expect(byId('btn_deny'), findsNothing);
        for (var i = 0; i < 3; i++) {
          expect(byId('request_row_$i'), findsOneWidget);
        }
        expect(app.spy!.approved, isEmpty);
        expect(app.spy!.denied, isEmpty);
        await _finish(tester, app);
      });
    }

    for (final w in [phone, spread]) {
      testWidgets('$w, exactly one waits: its Verify opens; Back → Requests',
          (tester) async {
        final app = await _pumpApp(tester, window: w, bio: UiBio(answer: true));
        await tester.pump(const Duration(seconds: 2));
        expect(app.locked, isFalse);
        expect(app.nav.tab, HomeTab.requests);
        expect(app.nav.top, const VerifyPage('r1'));
        expect(find.byType(VerifyView), findsOneWidget);
        expect(byId('btn_approve'), findsOneWidget);
        // Opened, never answered.
        expect(app.spy!.approved, isEmpty);
        expect(app.spy!.denied, isEmpty);
        if (w == spread) {
          // Requests (it selected) | Verify.
          expect(byId('request_row_0'), findsOneWidget);
        } else {
          await tapId(tester, 'btn_back');
          await tester.pump(const Duration(milliseconds: 500));
          expect(app.nav.top, const RequestsRoot());
          expect(byId('request_row_0'), findsOneWidget);
        }
        await _finish(tester, app);
      });
    }
  });
}
