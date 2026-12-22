// Selection, vanished requests and continuity across fold / unfold / rotate
// in the new shell (lib/ui), against DESIGN.md §8.1 (opening the app), §8.2
// ("the right page wins"), R9 (nothing is picked, advanced or closed for the
// user), §5.8 (the outcome dock) and plan RD-26, RD-35, RD-42, RD-45, RD-46,
// RD-49.
//
// It carries over test/screens/duo_panes_test.dart, groups DUO-20/21, DUO-22,
// DUO-24, DUO-25, DUO-27 and DUO-28:
//
// * DUO-20/21: a selected request that disappears shows "No longer pending"
//   in place, without buttons, and nothing takes its place; what was answered
//   here says how; the phrase (now five wells);
// * DUO-22: list | Verify on the spread (the same physical halves in Arabic,
//   A1 #7), read on top / decide below on the Stand, nothing to tap and no
//   text in the fold band, faces in their own page;
// * DUO-24: selection, tab, view, typed word and PIN values survive fold,
//   unfold and rotation;
// * DUO-25: the lock skeleton has the pages of the screen it hides;
// * DUO-27: Settings (a tab now) beside its list, its state across a fold;
// * DUO-28: the pane swap, the approval haptic.
//
// `// GAP-T3-n` marks a test of the specified behaviour that the app does not
// have yet (skipped until lib/ changes).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/verify_state.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/link_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/faces.dart' show StatusFace;
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/history_views.dart';
import 'package:vault_approver/ui/requests/request_view.dart';
import 'package:vault_approver/ui/requests/requests_list.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

const _en = Locale('en');
const _ar = Locale('ar');

/// Past the decision guard (500 ms) and the pane swap (120 ms).
const _settle = Duration(milliseconds: 700);

/// iPad in portrait: still wide enough for the two pages, no bridge.
const _ipadPortrait = UiWindow('iPad 1032×1376', Size(1032, 1376),
    EdgeInsets.only(top: 24, bottom: 20));

/// Every frame of the design plus a wide window without the bridge.
const _frames = [...allWindows, ipadLandscape];

// The phrases of DESIGN.md §7: they tell whose Verify is on screen.
const _phraseA = 'lantern-tundra-unwrapped-quartz-meadow';
const _phraseB = 'saffron-raven-willow-anchor-pebble';
const _phraseC = 'marble-ember-violet-candle-harbor';

/// Every request asks for word 3, so words 1, 2, 4 and 5 show.
const _word3 = {'a': 3, 'b': 3, 'c': 3, 'd': 3};

/// Three waiting requests, newest first, each from an IP never seen.
List<AuthRequest> _three({DateTime? now}) => [
      pendingRequest('a',
          device: 'macOS Browser',
          ip: '203.0.113.42',
          fingerprint: _phraseA,
          left: const Duration(minutes: 4, seconds: 32),
          now: now),
      pendingRequest('b',
          device: 'Linux Desktop',
          ip: '192.0.2.50',
          fingerprint: _phraseB,
          left: const Duration(minutes: 3, seconds: 5),
          now: now),
      pendingRequest('c',
          device: 'Windows CLI',
          ip: '198.51.100.18',
          fingerprint: _phraseC,
          left: const Duration(minutes: 2, seconds: 10),
          now: now),
    ];

/// A request from an IP approved before: "Seen before", so a single one
/// needs no typed word.
AuthRequest _known(String id, {DateTime? now, Duration? left}) =>
    pendingRequest(id,
        device: 'macOS Browser',
        ip: '192.0.2.50',
        fingerprint: _phraseA,
        left: left ?? const Duration(minutes: 4, seconds: 30),
        now: now);

List<HistoryEntry> _approvedBefore({DateTime? now}) =>
    [answered('h1', ip: '192.0.2.50', now: now)];

/// A newer request that arrives on top of the list.
AuthRequest _newer() =>
    pendingRequest('d', device: 'iPad Safari', ip: '203.0.113.77');

FrameGeometry _geometry(WidgetTester tester, [Type host = HomeShell]) =>
    FrameGeometry.of(AdaptiveScope.of(tester.element(find.byType(host))));

/// The request whose Verify is on screen (exactly one).
String _verifyId(WidgetTester tester) =>
    tester.widget<VerifyView>(find.byType(VerifyView)).requestId;

Finder _verifyOf(String id) =>
    find.byWidgetPredicate((w) => w is VerifyView && w.requestId == id);

/// The band at the head of the Verify on screen.
SignalBand _band(WidgetTester tester) => tester.widget<SignalBand>(find
    .descendant(of: find.byType(VerifyView), matching: find.byType(SignalBand)));

Finder _tile(SignalKind kind) =>
    find.byWidgetPredicate((w) => w is SignalTile && w.kind == kind);

/// The waiting rows on screen, as `row_<request id>`, top to bottom.
List<String> _rowKeys(WidgetTester tester) => [
      for (final r in tester.widgetList<RequestRow>(find.byType(RequestRow)))
        (r.key! as ValueKey<String>).value,
    ];

/// The rows drawn as selected.
List<String> _selectedRows(WidgetTester tester) => [
      for (final r in tester.widgetList<RequestRow>(find.byType(RequestRow)))
        if (r.selected) (r.key! as ValueKey<String>).value,
    ];

List<Rect> _rowRects(WidgetTester tester) => [
      for (final e in find.byType(RequestRow).evaluate())
        _rectOf(e.renderObject! as RenderBox),
    ];

Rect _rectOf(RenderBox box) => box.localToGlobal(Offset.zero) & box.size;

/// What is typed into the type-word field.
String _typed(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

/// Types [word] and waits out the guard that restarts when it matches.
Future<void> _typeWord(WidgetTester tester, String word) async {
  await tester.enterText(find.byType(TextField), word);
  await tester.pump();
  await tester.pump(_settle);
}

Future<void> _open(WidgetTester tester, String rowId) async {
  await tapId(tester, rowId);
  await tester.pump(_settle);
}

Future<void> _tapRow(WidgetTester tester, String requestId) async {
  await tester.tap(find.byKey(ValueKey('row_$requestId')));
  await tester.pump();
  await tester.pump(_settle);
}

/// Neither Approve nor Deny is on screen.
void _expectNoDecision(WidgetTester tester) {
  expect(byId('btn_approve'), findsNothing);
  expect(byId('btn_deny'), findsNothing);
}

bool _inside(Rect outer, Rect inner) =>
    inner.left >= outer.left - 0.01 &&
    inner.top >= outer.top - 0.01 &&
    inner.right <= outer.right + 0.01 &&
    inner.bottom <= outer.bottom + 0.01;

bool _tabSelected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.selected ?? false;

/// The opacity [finder]'s widget is painted with (every fade above it).
double _opacityOf(WidgetTester tester, Finder finder) {
  var opacity = 1.0;
  RenderObject? node = tester.renderObject(finder);
  while (node != null) {
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

/// Records the haptics the app asks the platform for.
List<String> _recordHaptics(WidgetTester tester) {
  final log = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') log.add('${call.arguments}');
    return null;
  });
  addTearDown(() =>
      messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return log;
}

/// What R8 forbids in [band]: visible text (paragraphs, text fields) and
/// tappable semantics nodes whose rect overlaps it. Needs
/// `tester.ensureSemantics()`.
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

/// Pumps the home of a signed-in session as lib/app.dart builds it — the
/// lock screen (veil over the skeleton) while locked, the shell when not —
/// so a test can lock and unlock. The first load of the list finishes after
/// the first frame, as on a cold start.
Future<Ui> _pumpLockable(
  WidgetTester tester, {
  required UiWindow window,
  required List<AuthRequest> requests,
  bool locked = false,
  Locale locale = _en,
}) async {
  tester.view.physicalSize = window.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: window.padding.left * 3,
    top: window.padding.top * 3,
    right: window.padding.right * 3,
    bottom: window.padding.bottom * 3,
  );
  addTearDown(tester.view.reset);
  final privacy = mockPrivacyChannel(tester);
  final spy = SpyRequests(requests);
  final bio = UiBio();
  final h = await Harness.create(overrides: [
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory()),
    biometricServiceProvider.overrideWithValue(bio),
    wordIndexProvider.overrideWithValue(const WordIndexer.fixed(_word3)),
  ]);
  await h.signIn();
  h.container.read(isLockedProvider.notifier).state = locked;
  final geometry = ValueNotifier<DuoGeometry?>(window.geometry);
  addTearDown(geometry.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode: ThemeMode.dark,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: geometry, child: child!),
      home: Consumer(builder: (context, ref, _) {
        final isLocked = ref.watch(isLockedProvider);
        return UnlockShell(
          locked: isLocked,
          child: isLocked ? const LockSkeleton() : const HomeShell(),
        );
      }),
    ),
  ));
  await tester.pump();
  await tester.pump(_settle);
  return Ui(h, spy, bio, geometry, privacy);
}

Future<void> _lock(WidgetTester tester, Ui ui) async {
  ui.c.read(isLockedProvider.notifier).state = true;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _unlock(WidgetTester tester, Ui ui) async {
  ui.c.read(isLockedProvider.notifier).state = false;
  await tester.pump(); // the shell mounts
  await tester.pump(); // what the open event asked for
  await tester.pump(const Duration(seconds: 1)); // veil, pane swap, guard
}

void main() {
  // ───────────────────────── §8.1 Opening the app ─────────────────────────

  group('§8.1 opening the app', () {
    final t0 = DateTime(2026, 12, 18, 9, 41);

    for (final w in _frames) {
      testWidgets('$w, nothing waiting: the all-clear face, no decision',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            requests: const [],
            history: [
              answered('h1', now: t0, ago: const Duration(minutes: 1)),
            ],
            overrides: [requestClockProvider.overrideWithValue(() => t0)]);
        final g = _geometry(tester);
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        _expectNoDecision(tester);
        final clear = find.widgetWithText(StatusFace, en.reqEmptyTitle);
        expect(clear, findsOneWidget);
        switch (g.frame) {
          case UiFrame.phone || UiFrame.cover:
            // Requests root (status face).
            expect(find.byType(StatusFace), findsOneWidget);
            expect(_inside(g.content, tester.getRect(clear)), isTrue);
          case UiFrame.spread:
            // Requests | "Listening" face on the right page.
            expect(g.left!.contains(tester.getRect(clear).center), isTrue);
            final listening =
                find.widgetWithText(StatusFace, en.reqListeningTitle);
            expect(listening, findsOneWidget);
            expect(_inside(g.right!, tester.getRect(listening)), isTrue);
            expect(tester.getRect(listening).overlaps(g.fold!), isFalse);
          case UiFrame.stand || UiFrame.desk:
            // Status face on top / answered below.
            expect(find.byType(StatusFace), findsOneWidget);
            expect(tester.getRect(clear).bottom,
                lessThanOrEqualTo(g.fold!.top));
            expect(tester.getRect(find.byType(HistoryRow)).top,
                greaterThanOrEqualTo(g.fold!.bottom));
        }
        await finish(tester, ui);
      });

      testWidgets('$w, three waiting: nothing is selected, now or later',
          (tester) async {
        final ui = await pumpShell(tester, window: w, requests: _three());
        final g = _geometry(tester);
        void nothingPicked() {
          expect(ui.nav.stack, const [RequestsRoot()]);
          expect(find.byType(VerifyView), findsNothing);
          expect(find.byType(SignalBand), findsNothing);
          expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
          expect(_selectedRows(tester), isEmpty);
          // No dock, no buttons (B42).
          _expectNoDecision(tester);
          expect(byId('verify_decision'), findsNothing);
          expect(byId('btn_back_to_requests'), findsNothing);
        }

        nothingPicked();
        switch (g.frame) {
          case UiFrame.phone || UiFrame.cover:
            // Requests with the pace banner.
            expect(find.text(en.reqPaceBanner(3)), findsOneWidget);
            expect(byId('btn_deny_all'), findsOneWidget);
            expect(find.byType(StatusFace), findsNothing);
          case UiFrame.spread:
            // Requests | "Choose a request on the left" (RD-45, B42).
            final face = find.widgetWithText(StatusFace, en.reqChooseTitle);
            expect(face, findsOneWidget);
            expect(find.text(en.reqChooseBody(3)), findsOneWidget);
            expect(_inside(g.right!, tester.getRect(face)), isTrue);
            expect(find.descendant(of: face, matching: _tile(SignalKind.pace)),
                findsOneWidget);
            for (final r in _rowRects(tester)) {
              expect(g.left!.contains(r.center), isTrue, reason: '$r');
            }
          case UiFrame.stand || UiFrame.desk:
            // Pace + "Choose a request below" / rows (RD-46).
            final face = find.widgetWithText(StatusFace, en.reqChooseBelow);
            expect(face, findsOneWidget);
            expect(find.descendant(of: face, matching: _tile(SignalKind.pace)),
                findsOneWidget);
            expect(
                tester.getRect(face).bottom, lessThanOrEqualTo(g.fold!.top));
            for (final r in _rowRects(tester)) {
              expect(r.top, greaterThanOrEqualTo(g.fold!.bottom),
                  reason: '$r');
            }
        }
        await tester.pump(const Duration(seconds: 5));
        nothingPicked();
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }

    for (final w in [phone, cover, spread, stand]) {
      // GAP-T3-1: one waiting request does not open in Verify on a cold start or an unlock (only the deep link does)
      testWidgets(
          '$w, one waiting: it opens straight in Verify on a cold start '
          'and on unlock', (tester) async {
        final ui = await _pumpLockable(tester,
            window: w, requests: [_three().first]);
        void opened(String when) {
          expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')],
              reason: when);
          expect(_verifyId(tester), 'a');
          expect(byId('btn_approve'), findsOneWidget);
          switch (_geometry(tester).frame) {
            case UiFrame.phone || UiFrame.cover:
              // Verify(it); Back → Requests.
              expect(find.byType(RequestRow), findsNothing);
              expect(byId('btn_back'), findsOneWidget);
            case UiFrame.spread:
              // Requests (it selected) | Verify.
              expect(_selectedRows(tester), ['row_a']);
            case UiFrame.stand || UiFrame.desk:
              // Verify read / decide.
              expect(find.text(en.reqChooseBelow), findsNothing);
          }
        }

        // The first load brought exactly one.
        opened('cold start');
        // An open event never answers.
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        if (_geometry(tester).frame.isCompact) {
          await tapId(tester, 'btn_back');
          await tester.pump(const Duration(seconds: 5));
          expect(ui.nav.stack, const [RequestsRoot()],
              reason: 'Back → Requests, and it stays there');
          expect(_rowKeys(tester), ['row_a']);
        }
        await _lock(tester, ui);
        await _unlock(tester, ui);
        opened('unlock');
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      }, skip: true);
    }

    for (final w in [cover, spread, stand]) {
      testWidgets(
          '$w: vaultapprover://pending with one waiting opens its Verify '
          'after the unlock and answers nothing', (tester) async {
        final ui = await _pumpLockable(tester,
            window: w, requests: [_three().first], locked: true);
        expect(find.byType(HomeShell), findsNothing);
        // What an entry from outside leaves behind: locked, "open pending".
        ui.c.read(openPendingRequestedProvider.notifier).state = true;
        ui.c.read(isLockedProvider.notifier).state = false;
        await tester.pump(); // the shell mounts
        await tester.pump(); // Verify of the only request
        expect(ui.c.read(openPendingRequestedProvider), isFalse,
            reason: 'asked once');
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')]);
        expect(_verifyOf('a'), findsOneWidget);
        // It never answers, and the buttons wait out the guard first.
        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(_verifyId(tester), 'a');
        switch (_geometry(tester).frame) {
          case UiFrame.phone || UiFrame.cover:
            expect(find.byType(RequestRow), findsNothing);
            await tapId(tester, 'btn_back');
            await tester.pump(_settle);
            expect(ui.nav.stack, const [RequestsRoot()]);
            expect(_rowKeys(tester), ['row_a']);
          case UiFrame.spread:
            expect(_selectedRows(tester), ['row_a']);
          case UiFrame.stand || UiFrame.desk:
            expect(find.text(en.reqChooseBelow), findsNothing);
        }
        expect(ui.spy.denied, isEmpty);
        expect(ui.spy.approved, isEmpty);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: vaultapprover://pending with several waiting opens Requests, '
          'nothing selected', (tester) async {
        final ui = await _pumpLockable(tester,
            window: w, requests: _three(), locked: true);
        ui.c.read(openPendingRequestedProvider.notifier).state = true;
        await _unlock(tester, ui);
        expect(ui.c.read(openPendingRequestedProvider), isFalse);
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
        expect(_selectedRows(tester), isEmpty);
        _expectNoDecision(tester);
        await finish(tester, ui);
      });
    }
  });

  // ─────────────────────────── Selection (RD-26) ───────────────────────────

  group('selection', () {
    for (final w in [spread, ipadLandscape]) {
      testWidgets(
          '$w: a tap selects the row and shows its Verify on the right page; '
          'another tap replaces it', (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: _three(), words: _word3);
        final g = _geometry(tester);
        await _open(tester, 'request_row_1');
        expect(_selectedRows(tester), ['row_b']);
        expect(_verifyId(tester), 'b');
        expect(find.text('saffron'), findsOneWidget);
        expect(find.text('lantern'), findsNothing);
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('b')]);
        expect(
            _inside(g.right!, tester.getRect(find.byType(VerifyView))), isTrue);
        // One decision pair, for that request; the list keeps its rows.
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);
        expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);

        await _open(tester, 'request_row_2');
        expect(_selectedRows(tester), ['row_c']);
        expect(_verifyId(tester), 'c');
        expect(find.text('marble'), findsOneWidget);
        expect(find.text('saffron'), findsNothing);
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('c')],
            reason: 'replaced, not stacked');

        // The selected row again: nothing changes.
        await _open(tester, 'request_row_2');
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('c')]);
        expect(_selectedRows(tester), ['row_c']);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }

    for (final w in [stand, desk]) {
      testWidgets(
          '$w: a tap opens Verify on top; "Also waiting" lists the others '
          'below', (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: _three(), words: _word3);
        final fold = _geometry(tester).fold!;
        await _open(tester, 'request_row_1');
        expect(_verifyId(tester), 'b');
        expect(find.text('saffron'), findsOneWidget);
        expect(find.text(en.reqChooseBelow), findsNothing);
        expect(tester.getRect(find.byType(SignalBand)).bottom,
            lessThanOrEqualTo(fold.top));
        // RD-46: the others wait below, in 60 pt rows; the one on top is
        // not repeated.
        expect(find.text(en.reqAlsoWaiting(2).toUpperCase()), findsOneWidget);
        expect(_rowKeys(tester), ['row_a', 'row_c']);
        for (final row
            in tester.widgetList<RequestRow>(find.byType(RequestRow))) {
          expect(row.alsoWaiting, isTrue);
          expect(row.selected, isFalse);
        }
        for (final r in _rowRects(tester)) {
          expect(r.height, moreOrLessEquals(60, epsilon: 0.5));
          expect(r.top, greaterThanOrEqualTo(fold.bottom), reason: '$r');
        }

        // One of them: the Verify on top is now that request.
        await _tapRow(tester, 'c');
        expect(_verifyId(tester), 'c');
        expect(find.text('marble'), findsOneWidget);
        expect(_rowKeys(tester), ['row_a', 'row_b']);
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('c')]);
        await finish(tester, ui);
      });
    }

    for (final w in [phone, cover, spread, stand]) {
      testWidgets(
          '$w: an arriving request is listed, never opened or selected, '
          'without a haptic', (tester) async {
        final haptics = _recordHaptics(tester);
        final all = _three();
        final ui = await pumpShell(tester, window: w, requests: const []);
        void listOnly(List<String> rows) {
          expect(ui.nav.stack, const [RequestsRoot()]);
          expect(find.byType(VerifyView), findsNothing);
          expect(_rowKeys(tester), rows);
          expect(_selectedRows(tester), isEmpty);
          _expectNoDecision(tester);
        }

        // RD-49: the only one, but an arrival is not an open event.
        ui.spy.setItems([all[0]]);
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));
        listOnly(['row_a']);

        ui.spy.setItems(all);
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));
        listOnly(['row_a', 'row_b', 'row_c']);
        expect(haptics, isEmpty, reason: '§3.8: none on arrival');
        await finish(tester, ui);
      });
    }

    testWidgets(
        'spread: the selection follows the request when a newer one lands '
        'above it; the typed word stays; Approve waits again', (tester) async {
      final all = _three();
      final ui = await pumpShell(tester,
          window: spread, requests: all, words: _word3);
      await _open(tester, 'request_row_1');
      await _typeWord(tester, 'willow');

      // Every row moves down one.
      ui.spy.setItems([_newer(), ...all]);
      await tester.pump();
      expect(_rowKeys(tester), ['row_d', 'row_a', 'row_b', 'row_c']);
      expect(_selectedRows(tester), ['row_b']);
      expect(_verifyId(tester), 'b');
      expect(find.text('saffron'), findsOneWidget);
      expect(_typed(tester), 'willow');
      // The list changed under the finger: the tap is lost, nothing asked.
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await tester.pump(_settle);
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['b']);
      await finish(tester, ui);
    });

    testWidgets(
        'spread: another tab and back: the selection and its Verify are '
        'still there', (tester) async {
      final ui = await pumpShell(tester,
          window: spread, requests: _three(), words: _word3);
      await _open(tester, 'request_row_2');
      await tapId(tester, 'btn_open_settings');
      await tester.pump(_settle);
      expect(ui.nav.tab, HomeTab.settings);
      expect(find.byType(VerifyView), findsNothing);
      await tapId(tester, 'tab_vault');
      await tester.pump(_settle);
      expect(ui.nav.tab, HomeTab.requests);
      expect(_verifyId(tester), 'c');
      expect(_selectedRows(tester), ['row_c']);
      await finish(tester, ui);
    });

    for (final w in [cover, spread, stand]) {
      testWidgets(
          '$w: one of two goes away while nothing is selected: the last one '
          'is not opened', (tester) async {
        final all = _three();
        final ui =
            await pumpShell(tester, window: w, requests: [all[0], all[1]]);
        ui.spy.setItems([all[1]]);
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        expect(_rowKeys(tester), ['row_b']);
        expect(_selectedRows(tester), isEmpty);
        _expectNoDecision(tester);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: a lock closes the selected request and shows only the count; '
          'the unlock starts on Requests', (tester) async {
        final ui = await _pumpLockable(tester, window: w, requests: _three());
        await _open(tester, 'request_row_1');
        expect(_verifyId(tester), 'b');

        await _lock(tester, ui);
        expect(find.byType(HomeShell), findsNothing);
        expect(find.byType(VerifyView), findsNothing);
        expect(find.byType(RequestRow), findsNothing);
        expect(find.text(en.lockWaiting(3)), findsOneWidget);
        for (final secret in ['saffron', 'pebble', '192.0.2.50', 'Linux']) {
          expect(find.textContaining(secret), findsNothing, reason: secret);
        }

        await _unlock(tester, ui);
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
        expect(_selectedRows(tester), isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }
  });

  // ─────────────────── Vanished and expired requests (R9) ───────────────────

  group('vanished and expired requests', () {
    for (final w in [spread, ipadLandscape, stand, desk]) {
      testWidgets(
          '$w: a vanished request shows "No longer pending" in place, '
          'without buttons, and nothing takes its place', (tester) async {
        final all = _three();
        final ui =
            await pumpShell(tester, window: w, requests: all, words: _word3);
        final frame = _geometry(tester).frame;
        await _open(tester, 'request_row_1');
        expect(_verifyId(tester), 'b');
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);
        final place = tester.getRect(find.byType(VerifyView));

        ui.spy.setItems([all[0], all[2]]);
        await tester.pump();
        await tester.pump(_settle);
        void gone() {
          // In place: the same Verify, now a record of what was asked.
          expect(_verifyId(tester), 'b');
          expect(tester.getRect(find.byType(VerifyView)), place);
          final band = _band(tester);
          expect(band.level, BandLevel.gone);
          expect(band.word, en.bandGone);
          expect(band.reason, en.bandGoneReason);
          expect(band.left, isNull, reason: 'no timer');
          expect(find.text(en.bandGone), findsOneWidget);
          expect(
              find.descendant(
                  of: find.byType(VerifyView),
                  matching: find.byType(TimerCapsule)),
              findsNothing);
          // B06: the snapshot at 60 % — all five words, no masked well, no
          // field.
          for (final word in _phraseB.split('-')) {
            expect(find.text(word), findsOneWidget, reason: word);
          }
          expect(find.text(en.verifyCompareAll), findsOneWidget);
          expect(find.text('192.0.2.50'), findsOneWidget);
          expect(_opacityOf(tester, find.byType(PhraseWells)),
              moreOrLessEquals(0.6));
          expect(_opacityOf(tester, find.byType(EvidenceCells)),
              moreOrLessEquals(0.6));
          expect(find.byType(TypeWordField), findsNothing);
          // No Approve, no Deny; on the inner display no dock at all (§5.8).
          _expectNoDecision(tester);
          expect(byId('verify_decision'), findsNothing);
          expect(byId('btn_back_to_requests'), findsNothing);
          // No jump: nothing else is selected or shown.
          expect(_selectedRows(tester), isEmpty);
          expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('b')]);
        }

        gone();
        expect(_rowKeys(tester), ['row_a', 'row_c']);
        if (frame == UiFrame.spread) {
          expect(byId('verify_gone'), findsOneWidget);
          expect(byId('verify_pane'), findsNothing);
        }

        // Nothing advances by itself.
        await tester.pump(const Duration(seconds: 5));
        gone();

        // A new request arrives: still no jump.
        ui.spy.setItems([_newer(), all[0], all[2]]);
        await tester.pump();
        await tester.pump(_settle);
        gone();
        expect(_rowKeys(tester), ['row_d', 'row_a', 'row_c']);

        // The user picks another one: the buttons are back.
        await _tapRow(tester, 'c');
        expect(_verifyId(tester), 'c');
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }

    for (final w in [stand, desk]) {
      // GAP-T3-3: on Stand / Desk the vanished Verify keeps the id verify_pane instead of verify_gone
      testWidgets('$w: the vanished Verify carries the id verify_gone',
          (tester) async {
        final all = _three();
        final ui =
            await pumpShell(tester, window: w, requests: all, words: _word3);
        await _open(tester, 'request_row_1');
        expect(byId('verify_pane'), findsOneWidget);
        expect(byId('verify_gone'), findsNothing);
        ui.spy.setItems([all[0], all[2]]);
        await tester.pump();
        await tester.pump(_settle);
        expect(byId('verify_gone'), findsOneWidget);
        expect(byId('verify_pane'), findsNothing);
        await finish(tester, ui);
      }, skip: true);
    }

    for (final w in [phone, cover]) {
      testWidgets(
          '$w: "No longer pending" stays until Back; then the list, and the '
          'last request is not opened', (tester) async {
        final all = _three();
        final ui = await pumpShell(tester,
            window: w, requests: [all[0], all[1]], words: _word3);
        await _open(tester, 'request_row_0');
        ui.spy.setItems([all[1]]);
        await tester.pump();
        await tester.pump(_settle);
        expect(_verifyId(tester), 'a');
        expect(_band(tester).level, BandLevel.gone);
        expect(byId('verify_gone'), findsOneWidget);
        expect(find.text('lantern'), findsOneWidget);
        expect(_opacityOf(tester, find.byType(PhraseWells)),
            moreOrLessEquals(0.6));
        _expectNoDecision(tester);
        expect(find.byType(TypeWordField), findsNothing);
        // §5.8: the dock is one neutral 50 pt "Back to requests", no hint.
        final back = byId('btn_back_to_requests');
        expect(back, findsOneWidget);
        expect(find.text(en.dockBackToRequests), findsOneWidget);
        expect(tester.getSize(back).height, 50);
        expect(tester.getRect(back).left, 16);
        expect(byId('text_approve_caption'), findsNothing);
        if (w == cover) {
          expect(tester.getRect(back).bottom,
              lessThanOrEqualTo(w.size.height - w.padding.bottom));
        }

        // It never closes by itself.
        await tester.pump(const Duration(seconds: 5));
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')]);
        expect(_verifyId(tester), 'a');

        await tapId(tester, 'btn_back_to_requests');
        await tester.pump(_settle);
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        expect(_rowKeys(tester), ['row_b']);
        // RD-49: never after "No longer pending".
        await tester.pump(const Duration(seconds: 5));
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(VerifyView), findsNothing);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }

    for (final w in [cover, spread]) {
      testWidgets(
          '$w: it vanishes during the biometric prompt: nothing is sent',
          (tester) async {
        final prompt = Completer<bool>();
        final bio = UiBio(answer: prompt);
        final ui = await pumpShell(tester,
            window: w,
            requests: [_known('a')],
            history: _approvedBefore(),
            bio: bio);
        await _open(tester, 'request_row_0');
        await tapId(tester, 'btn_approve');
        expect(bio.reasons, hasLength(1), reason: 'the prompt is up');
        ui.spy.setItems(const []);
        await tester.pump();
        prompt.complete(true);
        await tester.pump();
        await tester.pump(_settle);
        // Re-read by id right before sending.
        expect(ui.spy.approved, isEmpty);
        expect(_verifyId(tester), 'a');
        expect(_band(tester).level, BandLevel.gone);
        _expectNoDecision(tester);
        await finish(tester, ui);
      });
    }

    for (final (from, to) in [
      (cover, spread),
      (spread, stand),
      (stand, spread),
      (spread, cover),
    ]) {
      testWidgets(
          '$from → $to: it vanishes mid-transition: "No longer pending" in '
          'place, no dock, nothing else opens', (tester) async {
        final all = _three();
        final ui = await pumpShell(tester,
            window: from, requests: all, words: _word3);
        await _open(tester, 'request_row_0');
        expect(_verifyId(tester), 'a');

        // In one frame the list changes and the window does.
        ui.spy.setItems([all[1], all[2]]);
        await setWindow(tester, ui, to);
        void gone() {
          expect(_verifyId(tester), 'a');
          expect(_band(tester).level, BandLevel.gone);
          expect(find.text('lantern'), findsOneWidget);
          _expectNoDecision(tester);
          expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')]);
          expect(_selectedRows(tester), isEmpty);
        }

        gone();
        await tester.pump(const Duration(milliseconds: 120));
        gone();
        await tester.pump(const Duration(seconds: 5));
        gone();
        final g = _geometry(tester);
        switch (g.frame) {
          case UiFrame.spread:
            expect(_inside(g.right!, tester.getRect(find.byType(VerifyView))),
                isTrue);
            expect(_rowKeys(tester), ['row_b', 'row_c']);
            expect(byId('btn_back_to_requests'), findsNothing);
          case UiFrame.stand || UiFrame.desk:
            expect(tester.getRect(find.byType(SignalBand)).bottom,
                lessThanOrEqualTo(g.fold!.top));
            expect(_rowKeys(tester), ['row_b', 'row_c']);
            expect(byId('btn_back_to_requests'), findsNothing);
          case UiFrame.phone || UiFrame.cover:
            expect(find.byType(RequestRow), findsNothing);
            expect(byId('btn_back_to_requests'), findsOneWidget);
        }
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'cover: the request times out on screen: the view stays, without '
        'Approve or Deny', (tester) async {
      var now = DateTime(2026, 12, 18, 9, 41);
      final ui = await pumpShell(tester,
          window: cover,
          requests: [
            _known('a', now: now, left: const Duration(seconds: 20)),
          ],
          history: _approvedBefore(now: now),
          overrides: [requestClockProvider.overrideWithValue(() => now)]);
      await _open(tester, 'request_row_0');
      expect(_band(tester).left, const Duration(seconds: 20));
      expect(byId('btn_approve'), findsOneWidget);

      // Its five minutes pass; the provider drops it from the list.
      now = now.add(const Duration(seconds: 30));
      ui.spy.setItems(const []);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')],
          reason: 'no view closes on expiry');
      expect(_verifyId(tester), 'a');
      expect(find.text('lantern'), findsOneWidget);
      expect(_band(tester).left, isNull);
      _expectNoDecision(tester);
      expect(byId('btn_back_to_requests'), findsOneWidget);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    // GAP-T3-4: at 0:00 Verify keeps Approve and Deny until the list drops the request, and never says "Expired"
    testWidgets(
        'cover: at 0:00 Approve and Deny go and the band says "Expired", '
        'before the list drops the request', (tester) async {
      var now = DateTime(2026, 12, 18, 9, 41);
      final ui = await pumpShell(tester,
          window: cover,
          requests: [
            _known('a', now: now, left: const Duration(minutes: 5)),
          ],
          history: _approvedBefore(now: now),
          overrides: [requestClockProvider.overrideWithValue(() => now)]);
      await _open(tester, 'request_row_0');
      expect(byId('btn_approve'), findsOneWidget);
      expect(byId('btn_deny'), findsOneWidget);

      // 9:46:01 — the countdown's next tick.
      now = now.add(const Duration(minutes: 5, seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      _expectNoDecision(tester);
      final band = _band(tester);
      expect(band.word, en.bandExpired);
      // "Timed out at 9:46. Start again on the other device."
      expect(band.reason, contains('9:46'));
      expect(band.reason, endsWith(en.bandExpiredReason('').split('.').last));
      expect(band.left, isNull);
      expect(find.byType(TypeWordField), findsNothing);
      expect(byId('btn_back_to_requests'), findsOneWidget);
      // In place, never closing by itself.
      await tester.pump(const Duration(seconds: 5));
      expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')]);
      expect(_verifyId(tester), 'a');
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    }, skip: true);
  });

  // ──────────────────────── Outcomes (RD-42, §5.8) ────────────────────────

  group('outcomes', () {
    for (final w in [phone, cover]) {
      testWidgets(
          '$w: Approved: the outcome band, one "Back to requests"; back on '
          'Requests after 1.5 s', (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: [_known('a')], history: _approvedBefore());
        await _open(tester, 'request_row_0');
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, ['a']);
        final band = _band(tester);
        expect(band.level, BandLevel.approved);
        expect(band.word, en.bandApproved);
        expect(band.reason, en.bandApprovedReason);
        expect(band.left, isNull);
        expect(
            find.descendant(
                of: find.byType(SignalBand),
                matching: _tile(SignalKind.approved)),
            findsOneWidget);
        // §5.8: one neutral button under "Returning to requests…".
        _expectNoDecision(tester);
        expect(byId('btn_back_to_requests'), findsOneWidget);
        expect(tester.getSize(byId('btn_back_to_requests')).height, 50);
        expect(find.text(en.dockReturning), findsOneWidget);

        // R9: the one view that closes by itself, 1.5 s after the approval.
        await tester.pump(const Duration(milliseconds: 1000));
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')],
            reason: 'not before 1.5 s');
        await tester.pump(const Duration(milliseconds: 600));
        expect(ui.nav.stack, const [RequestsRoot()]);
        await tester.pump(_settle);
        expect(find.byType(VerifyView), findsNothing);
        expect(find.text(en.reqEmptyTitle), findsOneWidget);
        await finish(tester, ui);
      });

      for (final button in ['btn_back', 'btn_back_to_requests']) {
        testWidgets(
            '$w: after Approved $button works before the 1.5 s are over; '
            'the request left waiting is not opened', (tester) async {
          final all = _three();
          final ui = await pumpShell(tester,
              window: w, requests: [all[0], all[1]], words: _word3);
          await _open(tester, 'request_row_0');
          await _typeWord(tester, 'unwrapped');
          await tapId(tester, 'btn_approve');
          expect(ui.spy.approved, ['a']);
          expect(_band(tester).level, BandLevel.approved);

          await tester.pump(const Duration(milliseconds: 300));
          await tapId(tester, button);
          expect(ui.nav.stack, const [RequestsRoot()],
              reason: 'Back works earlier');
          // The closed view's timer pops nothing more, and nothing opens.
          await tester.pump(const Duration(seconds: 5));
          expect(ui.nav.tab, HomeTab.requests);
          expect(ui.nav.stack, const [RequestsRoot()]);
          expect(find.byType(VerifyView), findsNothing);
          expect(_rowKeys(tester), ['row_b']);
          expect(ui.spy.approved, ['a']);
          expect(ui.spy.denied, isEmpty);
          await finish(tester, ui);
        });
      }
    }

    for (final w in [spread, stand, desk]) {
      testWidgets(
          '$w: answered here: the band says Approved and stays until the '
          'user picks; no dock; nothing advances', (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: _three(), words: _word3);
        await _open(tester, 'request_row_1');
        await _typeWord(tester, 'willow');
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, ['b']);
        void approved() {
          expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('b')]);
          expect(_verifyId(tester), 'b');
          final band = _band(tester);
          expect(band.level, BandLevel.approved);
          expect(band.word, en.bandApproved);
          expect(band.left, isNull);
          expect(
              find.descendant(
                  of: find.byType(VerifyView),
                  matching: _tile(SignalKind.approved)),
              findsOneWidget);
          // It says how, not "No longer pending".
          expect(find.text(en.bandGone), findsNothing);
          expect(find.text('saffron'), findsOneWidget);
          // Panes show no dock (§5.8).
          _expectNoDecision(tester);
          expect(byId('verify_decision'), findsNothing);
          expect(byId('btn_back_to_requests'), findsNothing);
          expect(find.text(en.dockReturning), findsNothing);
          expect(_rowKeys(tester), ['row_a', 'row_c']);
          expect(_selectedRows(tester), isEmpty, reason: 'no auto-advance');
        }

        approved();
        await tester.pump(const Duration(seconds: 5));
        approved();

        await _tapRow(tester, 'c');
        expect(_verifyId(tester), 'c');
        expect(byId('btn_approve'), findsOneWidget);
        expect(ui.spy.approved, ['b']);
        await finish(tester, ui);
      });
    }

    for (final w in [cover, spread]) {
      testWidgets(
          '$w: Denied: one tap, no biometric prompt, the outcome band; the '
          'view never returns by itself', (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: [_three().first], words: _word3);
        await _open(tester, 'request_row_0');
        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, ['a']);
        expect(ui.bio.reasons, isEmpty, reason: 'Deny never asks');
        // The follow-up sheet (not this file's subject): "No, it was me".
        await tester.pump(const Duration(milliseconds: 600));
        await tapId(tester, 'btn_deny_follow_no');
        await tester.pump(const Duration(milliseconds: 600));
        expect(byId('btn_deny_follow_no'), findsNothing);

        final band = _band(tester);
        expect(band.level, BandLevel.denied);
        expect(band.word, en.bandDenied);
        expect(band.left, isNull);
        _expectNoDecision(tester);
        if (_geometry(tester).frame.isCompact) {
          expect(byId('btn_back_to_requests'), findsOneWidget);
          expect(find.text(en.dockReturning), findsNothing);
        } else {
          expect(byId('btn_back_to_requests'), findsNothing);
        }
        await tester.pump(const Duration(seconds: 5));
        expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('a')],
            reason: 'only Approved returns');
        expect(_verifyId(tester), 'a');
        expect(ui.spy.approved, isEmpty);
        await finish(tester, ui);
      });
    }

    // GAP-T3-5: on the iPhone the dock ignores the bottom safe area (buttons at y 816–866, the home indicator inside them)
    testWidgets('phone: the dock keeps above the home indicator',
        (tester) async {
      final ui = await pumpShell(tester,
          window: phone, requests: [_three().first], words: _word3);
      final safeBottom = phone.size.height - phone.padding.bottom;
      await _open(tester, 'request_row_0');
      for (final id in ['btn_deny', 'btn_approve']) {
        expect(tester.getRect(byId(id)).bottom, lessThanOrEqualTo(safeBottom),
            reason: id);
      }
      ui.spy.setItems(const []);
      await tester.pump();
      await tester.pump(_settle);
      expect(tester.getRect(byId('btn_back_to_requests')).bottom,
          lessThanOrEqualTo(safeBottom));
      await finish(tester, ui);
    }, skip: true);
  });

  // ─────────────────────── Panes (DUO-22, R8, §5.23) ───────────────────────

  group('panes', () {
    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (ipadLandscape, _en),
      (_ipadPortrait, _ar),
    ]) {
      testWidgets(
          '$w ${locale.languageCode}: list on the left page, Verify on the '
          'right page', (tester) async {
        final ui = await pumpShell(tester,
            window: w, locale: locale, requests: _three(), words: _word3);
        final g = _geometry(tester);
        expect(g.frame, UiFrame.spread);
        final left = g.left!, right = g.right!, fold = g.fold!;
        // Three rows on the left page in every locale (A1 #7), filling its
        // content box from the 20 pt margin.
        expect(find.byType(RequestRow), findsNWidgets(3));
        for (final r in _rowRects(tester)) {
          expect(left.contains(r.center), isTrue, reason: '$r');
          expect(r.overlaps(fold), isFalse, reason: '$r');
          expect(r.left, moreOrLessEquals(left.left + 20));
          expect(r.right, greaterThan(left.center.dx));
          expect(r.height, moreOrLessEquals(72, epsilon: 0.5));
        }
        // Nothing is selected for the user.
        expect(find.byType(VerifyView), findsNothing);
        _expectNoDecision(tester);

        await _open(tester, 'request_row_0');
        expect(_verifyId(tester), 'a');
        final verify = tester.getRect(find.byType(VerifyView));
        expect(verify.left, moreOrLessEquals(right.left),
            reason: 'the page starts on the fold');
        expect(verify.right, moreOrLessEquals(right.right));
        // One decision pair, in the dock of the right page, off the fold.
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);
        final approve = tester.getRect(byId('btn_approve'));
        final deny = tester.getRect(byId('btn_deny'));
        for (final r in [approve, deny]) {
          expect(_inside(right, r), isTrue, reason: '$r');
          expect(r.overlaps(fold), isFalse, reason: '$r');
          expect(r.height, 50);
        }
        // R2: Approve trails.
        if (locale == _ar) {
          expect(approve.right, lessThan(deny.left));
        } else {
          expect(approve.left, greaterThan(deny.right));
        }
        await finish(tester, ui);
      });
    }

    for (final (w, locale) in [(stand, _en), (stand, _ar), (desk, _en)]) {
      testWidgets('$w ${locale.languageCode}: read on top, decide below',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w, locale: locale, requests: _three(), words: _word3);
        final fold = _geometry(tester).fold!;
        await _open(tester, 'request_row_0');
        Rect rect(Finder f) => tester.getRect(f);
        // Read zone (page): band, pace strip, question, wells, cells — in
        // that order, all above the fold band.
        final read = [
          rect(find.descendant(
              of: find.byType(VerifyView),
              matching: find.byType(SignalBand))),
          rect(find.byType(PaceStrip)),
          rect(byId('text_verify_question')),
          rect(byId('fingerprint_phrase')),
          rect(find.byType(EvidenceCells)),
        ];
        for (var i = 0; i < read.length; i++) {
          expect(read[i].bottom, lessThanOrEqualTo(fold.top),
              reason: 'read block $i ${read[i]}');
          if (i > 0) {
            expect(read[i].top, greaterThanOrEqualTo(read[i - 1].bottom));
          }
        }
        // Decide zone (ground): the field, "Also waiting", the hint and
        // Deny | Approve at the foot (§9.0 V-INP).
        final field = rect(find.byType(TypeWordField));
        final also = _rowRects(tester);
        final hint = rect(byId('text_approve_caption'));
        final deny = rect(byId('btn_deny'));
        final approve = rect(byId('btn_approve'));
        for (final r in [field, ...also, hint, deny, approve]) {
          expect(r.top, greaterThanOrEqualTo(fold.bottom), reason: '$r');
        }
        expect(also, hasLength(2));
        expect(also.first.top, greaterThanOrEqualTo(field.bottom));
        expect(hint.top, greaterThanOrEqualTo(also.last.bottom));
        expect(deny.top, greaterThanOrEqualTo(hint.bottom));
        // §5.8: two 50 pt capsules of equal width, 12 apart; Approve trails.
        expect(deny.height, 50);
        expect(approve.height, 50);
        expect(deny.top, approve.top);
        expect(deny.width, moreOrLessEquals(approve.width, epsilon: 0.5));
        if (locale == _ar) {
          expect(deny.left - approve.right, moreOrLessEquals(12));
        } else {
          expect(approve.left - deny.right, moreOrLessEquals(12));
        }
        // R3: the phrase reads left to right in every locale.
        expect(
            rect(find.byKey(const ValueKey('fingerprint_tile_1'))).left,
            greaterThan(
                rect(find.byKey(const ValueKey('fingerprint_tile_0'))).right));
        await finish(tester, ui);
      });
    }

    // The old "no Approve under a phrase not fully shown" moved the buttons
    // after the phrase when it did not fit the upper pane. DESIGN.md §5.8
    // pins the dock ("the body scrolls above it"); what stays: nothing is
    // drawn in the fold band and Approve works at every text size.
    for (final scale in const [1.0, 1.5, 2.0]) {
      for (final phrase in const [
        'ocean-mountain-river-cloud-a',
        'vertebrae-overreact-scrambled-shoplift-unclip',
      ]) {
        for (final locale in const [_en, _ar]) {
          testWidgets(
              'stand text ×$scale ${locale.languageCode} "$phrase": the read '
              'zone scrolls above the fold, the dock stays below, Approve '
              'works', (tester) async {
            final ui = await pumpShell(tester,
                window: stand,
                locale: locale,
                textScale: scale,
                requests: [
                  pendingRequest('a',
                      device: 'macOS Browser', fingerprint: phrase),
                  pendingRequest('b',
                      device: 'Linux Desktop', ip: '192.0.2.50'),
                ],
                words: const {'a': 1},
                nav: const HomeNav(
                    requests: [RequestsRoot(), VerifyPage('a')]));
            final fold = _geometry(tester).fold!;
            expect(_verifyId(tester), 'a');
            final scroll = find
                .ancestor(
                    of: byId('fingerprint_phrase'),
                    matching: find.byType(Scrollable))
                .first;
            final viewport = tester.getRect(scroll);
            expect(viewport.bottom, lessThanOrEqualTo(fold.top + 0.01));
            final extent =
                tester.state<ScrollableState>(scroll).position.maxScrollExtent;
            if (scale == 1.0 && phrase.length < 30) {
              // B49: at the default size all of it is read above the fold.
              expect(extent, 0);
              for (final f in [
                byId('fingerprint_phrase'),
                find.byType(EvidenceCells),
              ]) {
                expect(tester.getRect(f).bottom,
                    lessThanOrEqualTo(viewport.bottom));
              }
            }
            if (scale == 2.0) {
              expect(extent, greaterThan(0), reason: 'nothing that tall fits');
            }
            for (final id in ['btn_deny', 'btn_approve']) {
              expect(tester.getRect(byId(id)).top,
                  greaterThanOrEqualTo(fold.bottom),
                  reason: id);
            }
            expect(tester.takeException(), isNull);

            // Word 1, the guard, the biometric check.
            await _typeWord(tester, phrase.split('-').first);
            await tapId(tester, 'btn_approve');
            expect(ui.bio.reasons, hasLength(1));
            expect(ui.spy.approved, ['a']);
            await finish(tester, ui);
          });
        }
      }
    }

    for (final locale in const [_en, _ar]) {
      testWidgets(
          'spread ${locale.languageCode}: every page header sits inside its '
          'own page, off the fold', (tester) async {
        final l = lookupAppLocalizations(locale);
        final ui = await pumpShell(tester,
            window: spread,
            locale: locale,
            requests: _three(),
            history: [answered('h1')]);
        final g = _geometry(tester);
        void onPage(Finder title, Rect page, String name) {
          expect(title, findsOneWidget, reason: name);
          final r = tester.getRect(title);
          expect(_inside(page, r), isTrue, reason: '$name $r');
          expect(r.overlaps(g.fold!), isFalse, reason: '$name $r');
        }

        // No bar spans the fold (§4.3): each page has its own header.
        onPage(
            find.descendant(
                of: find.byType(RequestsList),
                matching: find.text(l.tabRequests)),
            g.left!,
            'Requests');
        ui.navigator.push(const HistoryPage());
        await tester.pump();
        await tester.pump(_settle);
        onPage(
            find.descendant(
                of: find.byType(HistoryList), matching: find.text(l.histTitle)),
            g.left!,
            'History');
        await tapId(tester, 'btn_open_settings');
        await tester.pump(_settle);
        onPage(
            find.descendant(
                of: find.byType(SettingsRootView),
                matching: find.text(l.tabSettings)),
            g.left!,
            'Settings');
        onPage(
            find.descendant(
                of: find.byType(SettingsDetailView),
                matching: find.text(l.setSecurity)),
            g.right!,
            'Security');
        await tapId(tester, 'tab_pin');
        await tester.pump(_settle);
        final pin = find.text(l.pinToolsTitle);
        expect(pin, findsWidgets);
        for (final e in pin.evaluate()) {
          final r = _rectOf(e.renderObject! as RenderBox);
          expect(r.overlaps(g.fold!), isFalse, reason: 'PIN tools $r');
        }
        await finish(tester, ui);
      });
    }

    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (ipadLandscape, _en),
      (stand, _en),
      (stand, _ar),
      (desk, _en),
    ]) {
      testWidgets(
          '$w ${locale.languageCode}: nothing to tap and no text in the fold '
          'band', (tester) async {
        final semantics = tester.ensureSemantics();
        final all = _three();
        final ui = await pumpShell(tester,
            window: w,
            locale: locale,
            requests: all,
            words: _word3,
            history: [
              for (var i = 0; i < 12; i++)
                answered('h$i',
                    ip: '198.51.100.$i',
                    approved: i.isEven,
                    ago: Duration(minutes: i + 1)),
            ]);
        final g = _geometry(tester);
        final spreadFrame = g.frame == UiFrame.spread;
        final where = <String, List<String>>{};
        void check(String scene) {
          final hits = _onFold(tester, g.fold!);
          if (hits.isNotEmpty) where[scene] = hits;
        }

        Future<void> show(HomePage? page) async {
          if (page == null) {
            ui.navigator.popToRoot();
          } else {
            ui.navigator.showDetail(page);
          }
          await tester.pump();
          await tester.pump(_settle);
        }

        check('choose a request');
        await _open(tester, 'request_row_0');
        // Stand / Desk with the type-word field: GAP-T3-8 below.
        if (spreadFrame) check('verify');
        ui.spy.setItems([all[1], all[2]]);
        await tester.pump();
        await tester.pump(_settle);
        check('no longer pending');
        ui.spy.setItems(const []);
        await show(null);
        check('all clear');
        ui.navigator.push(const HistoryPage());
        await tester.pump();
        await tester.pump(_settle);
        check('history');
        await show(const HistoryDetailPage('h0'));
        check('history detail');
        // Stand / Desk Settings: GAP-T3-9 below.
        if (spreadFrame) {
          await tapId(tester, 'btn_open_settings');
          await tester.pump(_settle);
          check('settings');
          for (final id in [
            'requests',
            'appearance',
            'about',
            'autoLock',
            'poll',
            'theme',
            'language',
          ]) {
            await show(SettingsSubPage(id));
            check('settings $id');
          }
        }
        expect(where, isEmpty);
        semantics.dispose();
        await finish(tester, ui);
      });
    }

    for (final w in [stand, desk]) {
      // GAP-T3-8: on Stand / Desk the verify_pane semantics node absorbs the type-word field: one tappable text field across the fold
      testWidgets(
          '$w: with the type-word field nothing tappable spans the fold; '
          'the field is its own element', (tester) async {
        final semantics = tester.ensureSemantics();
        final ui = await pumpShell(tester,
            window: w, requests: _three(), words: _word3);
        final fold = _geometry(tester).fold!;
        await _open(tester, 'request_row_0');
        expect(find.byType(TypeWordField), findsOneWidget);
        expect(_onFold(tester, fold), isEmpty);
        final pane = tester.getSemantics(byId('verify_pane'));
        expect(pane.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
        expect(pane.getSemanticsData().flagsCollection.isTextField, isFalse);
        final field = tester.getSemantics(find.byType(TextField));
        expect(field.id, isNot(pane.id));
        expect(field.getSemanticsData().flagsCollection.isTextField, isTrue);
        semantics.dispose();
        await finish(tester, ui);
      }, skip: true);

      // GAP-T3-9: on Stand / Desk the Settings list runs through the fold band (rows and section headers at y 455–495)
      testWidgets('$w: Settings keeps rows and text out of the fold band',
          (tester) async {
        final semantics = tester.ensureSemantics();
        final ui = await pumpShell(tester, window: w, requests: _three());
        final fold = _geometry(tester).fold!;
        await tapId(tester, 'btn_open_settings');
        await tester.pump(_settle);
        expect(_onFold(tester, fold), isEmpty, reason: 'Settings');
        for (final id in ['requests', 'appearance', 'about', 'autoLock']) {
          ui.navigator.popToRoot();
          ui.navigator.push(SettingsSubPage(id));
          await tester.pump();
          await tester.pump(_settle);
          expect(_onFold(tester, fold), isEmpty, reason: 'Settings › $id');
        }
        semantics.dispose();
        await finish(tester, ui);
      }, skip: true);
    }

    // The old placeholders were centred in their pane; §5.23: leading-
    // aligned at the region's content left, top in the upper third, never
    // centred on the inner display.
    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (stand, _en),
      (stand, _ar),
    ]) {
      testWidgets(
          '$w ${locale.languageCode}: status faces lead their own page',
          (tester) async {
        final l = lookupAppLocalizations(locale);
        final ui = await pumpShell(tester,
            window: w, locale: locale, requests: const []);
        final g = _geometry(tester);
        Rect tileOf(String title) => tester.getRect(find.descendant(
            of: find.widgetWithText(StatusFace, title),
            matching: find.byType(SignalTile)));
        void leads(Rect tile, Rect content, String name) {
          expect(tile.size, const Size(48, 48), reason: name);
          if (locale == _ar) {
            expect(tile.right, moreOrLessEquals(content.right, epsilon: 0.5),
                reason: name);
          } else {
            expect(tile.left, moreOrLessEquals(content.left, epsilon: 0.5),
                reason: name);
          }
          expect(tile.top - content.top, lessThan(content.height / 3),
              reason: '$name: top in the upper third');
        }

        if (g.frame == UiFrame.spread) {
          final left = g.left!, right = g.right!;
          // Left page content from x 20; right page content 36 from the
          // fold line and 16 from the strip (x 511–851).
          leads(
              tileOf(l.reqEmptyTitle),
              Rect.fromLTRB(left.left + 20, 0, g.fold!.left, g.size.height),
              'all clear');
          leads(
              tileOf(l.reqListeningTitle),
              Rect.fromLTRB(
                  right.left + 36, 0, right.right - 16, g.size.height),
              'listening');
          expect(left.contains(tileOf(l.reqEmptyTitle).center), isTrue);
          expect(right.contains(tileOf(l.reqListeningTitle).center), isTrue);
        } else {
          // Stand: in the read zone, 24 from the edges.
          final tile = tileOf(l.reqEmptyTitle);
          leads(tile, Rect.fromLTRB(24, 0, g.size.width - 24, g.fold!.top),
              'all clear');
          expect(tile.bottom, lessThanOrEqualTo(g.fold!.top));
        }
        await finish(tester, ui);
      });
    }

    // The old phones kept full cards with their own buttons; §1.1: rows
    // never carry Approve, the decision is a pushed Verify page.
    for (final w in [phone, cover]) {
      testWidgets('$w: rows carry no decision; Verify is a pushed page',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w, requests: _three(), words: _word3);
        expect(find.byType(RequestRow), findsNWidgets(3));
        _expectNoDecision(tester);

        await _open(tester, 'request_row_2');
        expect(_verifyId(tester), 'c');
        expect(find.text('marble'), findsOneWidget);
        expect(find.byType(RequestRow), findsNothing,
            reason: 'one page at a time');
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);

        await tapId(tester, 'btn_back');
        await tester.pump(_settle);
        expect(ui.nav.stack, const [RequestsRoot()]);
        expect(find.byType(RequestRow), findsNWidgets(3));
        expect(find.byType(VerifyView), findsNothing);
        _expectNoDecision(tester);
        await finish(tester, ui);
      });
    }
  });

  // ─────────────────────────── The phrase (§5.5) ───────────────────────────

  group('the phrase in its pane', () {
    void wellsTest(UiWindow w, Locale locale, double scale, double size) {
      testWidgets(
          '$w ${locale.languageCode} ×$scale: five identical opaque wells, '
          '$size pt mono, scaled, left to right', (tester) async {
        final l = lookupAppLocalizations(locale);
        final ui = await pumpShell(tester,
            window: w,
            locale: locale,
            textScale: scale,
            requests: [_known('a')],
            history: _approvedBefore(),
            nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('a')]));
        expect(tester.takeException(), isNull, reason: 'no overflow');
        final words = _phraseA.split('-');
        final sizes = <Size>{};
        for (var i = 0; i < 5; i++) {
          final well = find.byKey(ValueKey('fingerprint_tile_$i'));
          expect(well, findsOneWidget);
          final word = find.descendant(of: well, matching: find.text(words[i]));
          final style = tester.widget<Text>(word).style!;
          // R3: mono semibold, the frame's size, the same for all five.
          expect(style.fontSize, size);
          expect(style.fontWeight, FontWeight.w600);
          expect(style.fontFamily, kDsMono);
          final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: word, matching: find.byType(RichText)));
          expect(paragraph.textScaler.scale(10), moreOrLessEquals(10 * scale));
          final box = tester
              .widget<DecoratedBox>(find
                  .descendant(of: well, matching: find.byType(DecoratedBox))
                  .first)
              .decoration as BoxDecoration;
          expect(box.color!.a, 1.0, reason: 'opaque, never glass');
          sizes.add(tester.getSize(well));
        }
        expect(sizes, hasLength(1), reason: 'none highlighted');
        // What the phrase is for, and its pipeline id.
        expect(byId('fingerprint_phrase'), findsOneWidget);
        expect(find.text(l.verifyCompareAll), findsOneWidget);
        // Reading order is the phrase's: left to right, even in Arabic.
        final first =
            tester.getRect(find.byKey(const ValueKey('fingerprint_tile_0')));
        final second =
            tester.getRect(find.byKey(const ValueKey('fingerprint_tile_1')));
        expect(second.left > first.left || second.top >= first.bottom, isTrue);
        await finish(tester, ui);
      });
    }

    wellsTest(stand, _en, 1.0, 28);
    wellsTest(desk, _en, 1.0, 30);
    wellsTest(spread, _en, 1.0, 22);
    wellsTest(spread, _ar, 1.5, 22);
    wellsTest(ipadLandscape, _ar, 1.5, 22);

    for (final (w, locale) in [(spread, _en), (spread, _ar), (cover, _en)]) {
      // GAP-T3-6: at text ×2.0 Verify overflows on the spread and the cover (band, pace strip and dock sit outside the scroll view)
      testWidgets(
          '$w ${locale.languageCode} ×2.0: Verify with the pace strip and '
          'the type-word field lays out without overflow', (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            locale: locale,
            textScale: 2.0,
            requests: _three(),
            words: _word3,
            nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('a')]));
        expect(tester.takeException(), isNull);
        expect(_verifyId(tester), 'a');
        // AX sizes: one column of wells, Deny over Approve (§5.5, §5.8).
        final first =
            tester.getRect(find.byKey(const ValueKey('fingerprint_tile_0')));
        final second =
            tester.getRect(find.byKey(const ValueKey('fingerprint_tile_1')));
        expect(second.top, greaterThanOrEqualTo(first.bottom));
        expect(tester.getRect(byId('btn_approve')).top,
            greaterThanOrEqualTo(tester.getRect(byId('btn_deny')).bottom));
        // Still usable: the word, the guard, the biometric check.
        await _typeWord(tester, 'unwrapped');
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, ['a']);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      }, skip: true);
    }

    for (final (w, scale) in [
      (stand, 1.5),
      (stand, 2.0),
      (desk, 1.5),
      (spread, 2.0),
    ]) {
      // GAP-T3-7: the "Choose a request" faces overflow at large text (Stand / Desk read zone from ×1.5, spread right page at ×2.0)
      testWidgets(
          '$w ×$scale: the "Choose a request" face fits its page at large '
          'text', (tester) async {
        final ui = await pumpShell(tester,
            window: w, textScale: scale, requests: _three());
        expect(tester.takeException(), isNull);
        expect(
            find.text(_geometry(tester).frame == UiFrame.spread
                ? en.reqChooseTitle
                : en.reqChooseBelow),
            findsOneWidget);
        expect(find.text(en.reqChooseBody(3)), findsOneWidget);
        await finish(tester, ui);
      }, skip: true);
    }
  });

  // ──────────────────────── Continuity (§8.2, RD-35) ────────────────────────

  group('continuity across fold, unfold and rotation', () {
    testWidgets(
        'cover Verify(b) → unfold → rotate: list with b selected | '
        'Verify(b); the timer runs on; the typed word and the word asked '
        'stay; Approve waits again', (tester) async {
      var now = DateTime(2026, 12, 18, 9, 41);
      final ui = await pumpShell(tester,
          window: cover,
          requests: _three(now: now),
          words: const {'a': 3, 'b': 2, 'c': 4},
          overrides: [requestClockProvider.overrideWithValue(() => now)]);
      await _open(tester, 'request_row_1');
      expect(_verifyId(tester), 'b');
      expect(_band(tester).left, const Duration(minutes: 3, seconds: 5));
      expect(find.text(en.verifyCompareType(2)), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'rav');
      await tester.pump();

      // Unfold, 10 s later.
      now = now.add(const Duration(seconds: 10));
      await setWindow(tester, ui, spread);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.spread);
      // What the cover showed is the right page…
      expect(_verifyId(tester), 'b');
      expect(
          _inside(g.right!, tester.getRect(find.byType(VerifyView))), isTrue);
      expect(find.text('saffron'), findsOneWidget);
      // …and the list comes in on the left, with b selected.
      expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
      expect(_selectedRows(tester), ['row_b']);
      for (final r in _rowRects(tester)) {
        expect(g.left!.contains(r.center), isTrue, reason: '$r');
      }
      expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('b')]);
      // The timer continues: neither restarted nor frozen.
      expect(_band(tester).left, const Duration(minutes: 2, seconds: 55));
      // The typed word and the word it asks for are kept.
      expect(_typed(tester), 'rav');
      expect(find.text(en.verifyCompareType(2)), findsOneWidget);
      expect(find.text('raven'), findsNothing, reason: 'word 2 stays masked');

      // The rest of the word: Approve unlocks after the guard.
      await _typeWord(tester, 'raven');

      // Rotate to the Stand, 10 s later: the right page is the top half,
      // the left page the bottom half.
      now = now.add(const Duration(seconds: 10));
      await setWindow(tester, ui, stand);
      final fold = _geometry(tester).fold!;
      expect(_verifyId(tester), 'b');
      expect(tester.getRect(find.byType(SignalBand)).bottom,
          lessThanOrEqualTo(fold.top));
      expect(_rowKeys(tester), ['row_a', 'row_c']);
      for (final r in _rowRects(tester)) {
        expect(r.top, greaterThanOrEqualTo(fold.bottom), reason: '$r');
      }
      expect(_band(tester).left, const Duration(minutes: 2, seconds: 45));
      expect(_typed(tester), 'raven');
      // Re-arm: the tap right after the rotation is lost; nothing is asked.
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await tester.pump(_settle);
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['b']);
      await finish(tester, ui);
    });

    testWidgets(
        'cover list → unfold: nothing waiting: "Listening" on the right page',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, requests: const []);
      await setWindow(tester, ui, spread);
      await tester.pump(_settle);
      final g = _geometry(tester);
      final face = find.widgetWithText(StatusFace, en.reqListeningTitle);
      expect(face, findsOneWidget);
      expect(_inside(g.right!, tester.getRect(face)), isTrue);
      expect(find.byType(VerifyView), findsNothing);
      _expectNoDecision(tester);
      await finish(tester, ui);
    });

    testWidgets(
        'cover list → unfold: several waiting: "Choose a request on the '
        'left", nothing selected', (tester) async {
      final ui = await pumpShell(tester, window: cover, requests: _three());
      await setWindow(tester, ui, spread);
      await tester.pump(_settle);
      final g = _geometry(tester);
      final face = find.widgetWithText(StatusFace, en.reqChooseTitle);
      expect(face, findsOneWidget);
      expect(_inside(g.right!, tester.getRect(face)), isTrue);
      expect(find.byType(VerifyView), findsNothing);
      expect(_selectedRows(tester), isEmpty);
      expect(ui.nav.stack, const [RequestsRoot()]);
      _expectNoDecision(tester);
      // …and on: "Choose a request below" on the Stand.
      await setWindow(tester, ui, stand);
      await tester.pump(_settle);
      expect(find.text(en.reqChooseBelow), findsOneWidget);
      expect(find.byType(VerifyView), findsNothing);
      expect(_selectedRows(tester), isEmpty);
      await finish(tester, ui);
    });

    // GAP-T3-2: unfolding the cover's list with exactly one request waiting shows "Listening for requests", not its Verify
    testWidgets(
        'cover list → unfold: one waiting: its Verify on the right page',
        (tester) async {
      final ui = await pumpShell(tester,
          window: cover, requests: [_three().first], words: _word3);
      // On the list (as after Back from its Verify).
      ui.navigator.popToRoot();
      await tester.pump();
      await tester.pump(_settle);
      expect(ui.nav.stack, const [RequestsRoot()]);
      expect(_rowKeys(tester), ['row_a']);

      await setWindow(tester, ui, spread);
      await tester.pump(_settle);
      final g = _geometry(tester);
      expect(_verifyId(tester), 'a');
      expect(
          _inside(g.right!, tester.getRect(find.byType(VerifyView))), isTrue);
      expect(_selectedRows(tester), ['row_a']);
      expect(find.text(en.reqListeningTitle), findsNothing);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    }, skip: true);

    testWidgets(
        'spread → fold: the right page becomes the cover; Back goes to the '
        'list; the buttons wait again', (tester) async {
      final ui = await pumpShell(tester,
          window: spread, requests: _three(), words: _word3);
      await _open(tester, 'request_row_2');
      await tester.enterText(find.byType(TextField), 'vio');
      await tester.pump();

      await setWindow(tester, ui, cover);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.cover);
      // Instant: the same Verify fills the cover's content column.
      expect(_verifyId(tester), 'c');
      expect(_opacityOf(tester, find.byType(VerifyView)), 1.0);
      final verify = tester.getRect(find.byType(VerifyView));
      expect(verify.left, g.content.left);
      expect(verify.right, moreOrLessEquals(g.content.right));
      expect(find.text('marble'), findsOneWidget);
      expect(find.byType(RequestRow), findsNothing);
      expect(_typed(tester), 'vio');
      // Back, in the strip's top lane.
      expect(_inside(g.strip!, tester.getRect(byId('btn_back'))), isTrue);
      // Re-arm: a Deny right after the fold is lost.
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, isEmpty);
      await tester.pump(_settle);

      // Back → the left page.
      await tapId(tester, 'btn_back');
      await tester.pump(_settle);
      expect(ui.nav.stack, const [RequestsRoot()]);
      expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
      expect(find.byType(VerifyView), findsNothing);
      expect(ui.spy.denied, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('spread → fold with nothing selected: the cover is the list',
        (tester) async {
      final ui = await pumpShell(tester, window: spread, requests: _three());
      await setWindow(tester, ui, cover);
      await tester.pump(_settle);
      expect(ui.nav.stack, const [RequestsRoot()]);
      expect(find.byType(VerifyView), findsNothing);
      expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
      expect(find.text(en.reqPaceBanner(3)), findsOneWidget);
      expect(byId('btn_back'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets(
        'spread ↔ Stand: the right page is the top half, the left page the '
        'bottom half; the selection stays', (tester) async {
      final ui = await pumpShell(tester,
          window: spread, requests: _three(), words: _word3);
      await _open(tester, 'request_row_1');

      await setWindow(tester, ui, stand);
      await tester.pump(_settle);
      final fold = _geometry(tester).fold!;
      expect(_verifyId(tester), 'b');
      expect(tester.getRect(find.byType(SignalBand)).bottom,
          lessThanOrEqualTo(fold.top));
      expect(tester.getRect(byId('fingerprint_phrase')).bottom,
          lessThanOrEqualTo(fold.top));
      expect(_rowKeys(tester), ['row_a', 'row_c']);
      for (final r in _rowRects(tester)) {
        expect(r.top, greaterThanOrEqualTo(fold.bottom), reason: '$r');
      }
      expect(ui.nav.stack, const [RequestsRoot(), VerifyPage('b')]);

      await setWindow(tester, ui, spread);
      await tester.pump(_settle);
      final g = _geometry(tester);
      expect(_verifyId(tester), 'b');
      expect(
          _inside(g.right!, tester.getRect(find.byType(VerifyView))), isTrue);
      expect(_rowKeys(tester), ['row_a', 'row_b', 'row_c']);
      expect(_selectedRows(tester), ['row_b']);
      await finish(tester, ui);
    });

    // GAP-T3-10: scroll offsets are lost on fold, unfold and rotation (the lists are rebuilt without a shared controller)
    testWidgets(
        'Requests and History keep their scroll offset across fold, unfold '
        'and rotation', (tester) async {
      final ui = await pumpShell(tester, window: spread, requests: [
        for (var i = 0; i < 14; i++)
          pendingRequest('r$i', ip: '203.0.113.${i + 1}'),
      ], history: [
        for (var i = 0; i < 30; i++)
          answered('h$i',
              ip: '198.51.100.$i',
              approved: i.isEven,
              ago: Duration(minutes: i + 1)),
      ]);
      double offset(Type list) => tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(list), matching: find.byType(Scrollable))
              .first)
          .position
          .pixels;
      Future<double> scroll(Type list) async {
        await tester.drag(find.byType(list), const Offset(0, -300));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        return offset(list);
      }

      final requestsAt = await scroll(RequestsList);
      expect(requestsAt, greaterThan(100));
      for (final w in [stand, spread, cover, spread]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(offset(RequestsList), moreOrLessEquals(requestsAt),
            reason: 'Requests on $w');
      }

      ui.navigator.push(const HistoryPage());
      await tester.pump();
      await tester.pump(_settle);
      final historyAt = await scroll(HistoryList);
      expect(historyAt, greaterThan(100));
      for (final w in [cover, stand, spread]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(find.byType(HistoryList), findsOneWidget);
        expect(offset(HistoryList), moreOrLessEquals(historyAt),
            reason: 'History on $w');
      }
      await finish(tester, ui);
    }, skip: true);

    testWidgets(
        'Stand ↔ Desk: phrase 28 ↔ 30 pt, the wider fold band stays clear, '
        'the selection and the typed word stay, Approve waits again',
        (tester) async {
      final ui = await pumpShell(tester,
          window: stand, requests: _three(), words: _word3);
      await _open(tester, 'request_row_0');
      await _typeWord(tester, 'unwrapped');
      double phrase() =>
          tester.widget<Text>(find.text('lantern')).style!.fontSize!;
      expect(phrase(), 28);
      expect(_geometry(tester).fold!.height, 40);

      await setWindow(tester, ui, desk);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.desk);
      expect(g.fold!.height, 64, reason: 'y 443–507');
      expect(phrase(), 30);
      expect(_verifyId(tester), 'a');
      expect(_typed(tester), 'unwrapped');
      // DESK: the read zone ends above the band, the decide zone starts
      // under it.
      for (final f in [
        find.descendant(
            of: find.byType(VerifyView), matching: find.byType(SignalBand)),
        byId('fingerprint_phrase'),
        find.byType(EvidenceCells),
      ]) {
        expect(tester.getRect(f).bottom, lessThanOrEqualTo(g.fold!.top));
      }
      for (final f in [
        find.byType(TypeWordField),
        byId('btn_deny'),
        byId('btn_approve'),
      ]) {
        expect(tester.getRect(f).top, greaterThanOrEqualTo(g.fold!.bottom));
      }
      for (final r in _rowRects(tester)) {
        expect(r.top, greaterThanOrEqualTo(g.fold!.bottom), reason: '$r');
      }
      // Re-arm.
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await tester.pump(_settle);

      await setWindow(tester, ui, stand);
      expect(phrase(), 28);
      expect(_typed(tester), 'unwrapped');
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      await tester.pump(_settle);
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['a']);
      await finish(tester, ui);
    });

    for (final (from, to) in [(spread, cover), (cover, spread)]) {
      testWidgets(
          '$from → $to while the biometric prompt is up: the cancelled '
          'prompt sends nothing; Approve is back after the guard',
          (tester) async {
        final prompt = Completer<bool>();
        final bio = UiBio(answer: prompt);
        final ui = await pumpShell(tester,
            window: from,
            requests: [_known('a')],
            history: _approvedBefore(),
            bio: bio);
        await _open(tester, 'request_row_0');
        await tapId(tester, 'btn_approve');
        expect(bio.reasons, hasLength(1), reason: 'the prompt is up');

        // The system cancels the prompt when the phone folds or unfolds.
        await setWindow(tester, ui, to);
        prompt.complete(false);
        await tester.pump();
        await tester.pump(_settle);
        expect(ui.spy.approved, isEmpty);
        expect(_verifyId(tester), 'a');
        expect(_band(tester).level, BandLevel.seenBefore,
            reason: 'still waiting');
        expect(byId('btn_deny'), findsOneWidget);

        // Approve back to ready.
        bio.answer = true;
        await tapId(tester, 'btn_approve');
        expect(bio.reasons, hasLength(2));
        expect(ui.spy.approved, ['a']);
        await finish(tester, ui);
      });
    }

    // GAP-T3-13: a prompt cancelled by a fold reads "… didn't match. Try again." instead of "… was cancelled."
    testWidgets(
        'spread → fold while the biometric prompt is up: the hint says it '
        'was cancelled', (tester) async {
      final prompt = Completer<bool>();
      final bio = UiBio(answer: prompt);
      final ui = await pumpShell(tester,
          window: spread,
          requests: [_known('a')],
          history: _approvedBefore(),
          bio: bio);
      final method = ui.c.read(biometricKindProvider).label(en);
      await _open(tester, 'request_row_0');
      await tapId(tester, 'btn_approve');
      expect(bio.reasons, hasLength(1));
      await setWindow(tester, ui, cover);
      prompt.complete(false);
      await tester.pump();
      await tester.pump(_settle);
      expect(ui.spy.approved, isEmpty);
      expect(find.text(en.dockBiometricCancelled(method)), findsOneWidget);
      expect(find.text(en.dockBiometricFailed(method)), findsNothing);
      expect(
          tester.widget<DecisionDock>(find.byType(DecisionDock)).hintIsError,
          isFalse,
          reason: 'not a failure');
      await finish(tester, ui);
    }, skip: true);

    testWidgets(
        'the selection, the tab and the open view survive fold, unfold and '
        'rotation', (tester) async {
      final ui = await pumpShell(tester,
          window: spread,
          requests: _three(),
          words: _word3,
          history: [
            for (var i = 0; i < 30; i++)
              answered('h$i',
                  ip: '198.51.100.$i',
                  approved: i.isEven,
                  ago: Duration(minutes: i + 1)),
          ]);
      await _open(tester, 'request_row_2');
      expect(_verifyId(tester), 'c');

      // History, pushed from Requests.
      await tester.ensureVisible(byId('btn_all_history'));
      await tester.pump();
      await tapId(tester, 'btn_all_history');
      await tester.pump(_settle);
      expect(find.byType(HistoryList), findsOneWidget);
      for (final w in [cover, stand, desk, spread]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(find.byType(HistoryList), findsOneWidget,
            reason: 'History stays open on $w');
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.top, const HistoryPage());
      }
      // Back: the selection is where it was.
      await tapId(tester, 'btn_back');
      await tester.pump(_settle);
      expect(_verifyId(tester), 'c');
      expect(_selectedRows(tester), ['row_c']);

      // The PIN tab stays the PIN tab.
      await tapId(tester, 'tab_pin');
      await tester.pump(_settle);
      expect(ui.nav.tab, HomeTab.pin);
      for (final w in [cover, stand, spread]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.pin, reason: '$w');
        expect(find.byType(VerifyView), findsNothing);
        expect(find.byType(RequestsList), findsNothing);
      }
      // …and Requests still has its selection.
      await tapId(tester, 'tab_vault');
      await tester.pump(_settle);
      expect(_verifyId(tester), 'c');
      expect(_selectedRows(tester), ['row_c']);
      await finish(tester, ui);
    });

    for (final from in [spread, stand]) {
      testWidgets('PIN values survive $from ↔ cover; nothing is wiped',
          (tester) async {
        final ui = await pumpShell(tester, window: from, requests: _three());
        await tapId(tester, 'tab_pin');
        await tester.pump(_settle);
        await tapId(tester, 'pin_tool_shift');
        await tester.pump(_settle);
        final session = ui.c.read(pinSessionProvider);
        final wipes = <PinWipeReason>[];
        void onWipe() {
          final event = session.wipes.value;
          if (event != null) wipes.add(event.reason);
        }

        session.wipes.addListener(onWipe);
        Finder field() => find.descendant(
            of: byId('pin_shift_pin'), matching: find.byType(EditableText));
        await tester.enterText(field(), '1234');
        await tester.pump();
        for (final w in [cover, from, cover, from]) {
          await setWindow(tester, ui, w);
          await tester.pump(_settle);
          expect(tester.widget<EditableText>(field()).controller.text, '1234',
              reason: '$w');
          expect(ui.nav.tab, HomeTab.pin);
          expect(ui.nav.top, isA<PinToolPage>());
        }
        expect(wipes, isNot(contains(PinWipeReason.left)));
        expect(wipes, isEmpty);
        session.wipes.removeListener(onWipe);
        await finish(tester, ui);
      });
    }

    // GAP-T3-12: no unfold motion: the list appears in place at once (no 24 pt slide out of the seam, no 400 ms fade)
    testWidgets(
        'unfold: the left page slides 24 pt out of the seam and fades in '
        'over 400 ms; the right page does not move', (tester) async {
      final ui = await pumpShell(tester,
          window: cover, requests: _three(), words: _word3);
      await _open(tester, 'request_row_0');
      await setWindow(tester, ui, spread);
      Rect row() => tester.getRect(byId('request_row_0'));
      Rect band() => tester.getRect(find.descendant(
          of: find.byType(VerifyView), matching: find.byType(SignalBand)));
      final rowStart = row(), bandStart = band();
      expect(_opacityOf(tester, find.byType(RequestsList)), lessThan(1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_opacityOf(tester, find.byType(RequestsList)),
          inExclusiveRange(0, 1));
      expect(band(), bandStart, reason: 'the right page is still');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_opacityOf(tester, find.byType(RequestsList)), 1);
      expect(band(), bandStart);
      // Out of the seam: it starts up to 24 pt nearer the fold.
      expect(rowStart.left - row().left, inInclusiveRange(1, 24));
      expect(rowStart.top, row().top);
      await finish(tester, ui);
    }, skip: true);
  });

  // ─────────────────────── The lock skeleton (DUO-25) ───────────────────────

  group('the lock skeleton has the pages of the screen', () {
    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (ipadLandscape, _en),
      (cover, _en),
      (phone, _en),
    ]) {
      testWidgets('$w ${locale.languageCode}', (tester) async {
        final ui = await _pumpLockable(tester,
            window: w, locale: locale, requests: _three(), locked: true);
        final g = _geometry(tester, UnlockShell);
        final list = tester.getRect(find.byKey(LockSkeleton.listKey));
        final title = tester.getRect(find.byKey(LockSkeleton.titleKey));
        final verifyKey = find.byKey(LockSkeleton.verifyKey);
        expect(list.contains(title.center), isTrue,
            reason: 'the title silhouette is the list page\'s');
        Rect? silhouette;
        if (g.frame.isCompact) {
          // One page: no Verify silhouette.
          expect(verifyKey, findsNothing);
          expect(list.left, g.content.left);
          expect(list.right, moreOrLessEquals(g.content.right));
        } else {
          // The same physical halves in every locale (A1 #7).
          silhouette = tester.getRect(verifyKey);
          expect(list, g.left);
          expect(silhouette, g.right);
        }

        // The screen lands on the pages of its silhouettes.
        await _unlock(tester, ui);
        expect(find.byType(RequestRow), findsNWidgets(3));
        for (final r in _rowRects(tester)) {
          expect(list.contains(r.center), isTrue, reason: '$r');
        }
        await _open(tester, 'request_row_0');
        final verify = tester.getRect(find.byType(VerifyView));
        if (silhouette == null) {
          expect(list.contains(verify.center), isTrue);
        } else {
          expect(silhouette.contains(verify.center), isTrue,
              reason: 'Verify silhouette on the Verify page');
          expect(list.contains(tester.getRect(byId('request_row_0')).center),
              isTrue);
        }
        await finish(tester, ui);
      });
    }

    for (final w in [stand, desk]) {
      // GAP-T3-14: on Stand / Desk the lock skeleton is upside down: list silhouette on top, Verify silhouette below
      testWidgets('$w: the skeleton reads on top and lists below',
          (tester) async {
        final ui = await _pumpLockable(tester,
            window: w, requests: _three(), locked: true);
        final fold = _geometry(tester, UnlockShell).fold!;
        final list = tester.getRect(find.byKey(LockSkeleton.listKey));
        final verify = tester.getRect(find.byKey(LockSkeleton.verifyKey));
        // §4.4: page (read zone) above the fold, ground (the list) below.
        expect(verify.center.dy, lessThan(fold.top));
        expect(list.center.dy, greaterThan(fold.bottom));

        await _unlock(tester, ui);
        for (final r in _rowRects(tester)) {
          expect(list.contains(r.center), isTrue, reason: '$r');
        }
        await _open(tester, 'request_row_0');
        expect(
            verify.contains(tester
                .getRect(find.descendant(
                    of: find.byType(VerifyView),
                    matching: find.byType(SignalBand)))
                .center),
            isTrue);
        for (final r in _rowRects(tester)) {
          expect(list.contains(r.center), isTrue, reason: 'also waiting $r');
        }
        await finish(tester, ui);
      }, skip: true);
    }

    for (final locale in const [_en, _ar]) {
      // GAP-T3-15: on the spread the skeleton's title key wraps the whole list page and its bars reach into the fold band
      testWidgets(
          'spread ${locale.languageCode}: the skeleton title sits where the '
          'page title does and no bar enters the fold band', (tester) async {
        final l = lookupAppLocalizations(locale);
        final ui = await _pumpLockable(tester,
            window: spread, locale: locale, requests: _three(), locked: true);
        final g = _geometry(tester, UnlockShell);
        final fold = g.fold!;
        final title = tester.getRect(find.byKey(LockSkeleton.titleKey));
        expect(title.overlaps(fold), isFalse, reason: 'title $title');
        expect(g.left!.contains(title.center), isTrue);
        for (final key in [LockSkeleton.listKey, LockSkeleton.verifyKey]) {
          final bars = find.descendant(
              of: find.byKey(key), matching: find.byType(DecoratedBox));
          for (final e in bars.evaluate()) {
            final r = _rectOf(e.renderObject! as RenderBox);
            expect(r.overlaps(fold), isFalse, reason: 'bar $r');
          }
        }

        await _unlock(tester, ui);
        final real = tester.getRect(find.descendant(
            of: find.byType(RequestsList), matching: find.text(l.tabRequests)));
        if (locale == _ar) {
          expect(title.right, moreOrLessEquals(real.right, epsilon: 1));
        } else {
          expect(title.left, moreOrLessEquals(real.left, epsilon: 1));
        }
        expect((title.center.dy - real.center.dy).abs(), lessThan(8));
        await finish(tester, ui);
      }, skip: true);
    }
  });

  // ───────────────────── Settings is a tab (DUO-27) ─────────────────────

  group('Settings is a tab', () {
    for (final (w, locale) in [
      (spread, _en),
      (spread, _ar),
      (ipadLandscape, _en),
      (stand, _en),
    ]) {
      testWidgets(
          '$w ${locale.languageCode}: beside its list, not a panel over the '
          'second pane', (tester) async {
        final semantics = tester.ensureSemantics();
        final ui = await pumpShell(tester,
            window: w, locale: locale, requests: _three());
        final g = _geometry(tester);
        final routes = tester.state<NavigatorState>(find.byType(Navigator));
        await tapId(tester, 'btn_open_settings');
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.settings);
        expect(_tabSelected(tester, 'btn_open_settings'), isTrue);
        // No route above the shell: no side panel, no sheet, nothing to
        // close.
        expect(routes.canPop(), isFalse);
        expect(byId('settings_panel'), findsNothing);
        expect(byId('btn_close_settings'), findsNothing);
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        if (g.frame == UiFrame.spread) {
          // B45: categories on the left page, the category's rows on the
          // right page — in Arabic too — and nothing on the fold.
          expect(
              _inside(g.left!, tester.getRect(find.byType(SettingsRootView))),
              isTrue);
          expect(
              _inside(
                  g.right!, tester.getRect(find.byType(SettingsDetailView))),
              isTrue);
          expect(
              tester
                  .widget<SettingsDetailView>(find.byType(SettingsDetailView))
                  .id,
              'security');
          expect(_onFold(tester, g.fold!), isEmpty);
        } else {
          expect(find.byType(SettingsRootView), findsOneWidget);
        }

        // Requests is one tap away.
        await tapId(tester, 'tab_vault');
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.requests);
        expect(find.byType(SettingsRootView), findsNothing);
        expect(find.byType(RequestsList), findsOneWidget);
        semantics.dispose();
        await finish(tester, ui);
      });
    }

    for (final w in [phone, cover]) {
      testWidgets('$w: a tab root with the tabs in reach; no bottom sheet',
          (tester) async {
        final ui = await pumpShell(tester, window: w, requests: _three());
        final routes = tester.state<NavigatorState>(find.byType(Navigator));
        await tapId(tester, 'btn_open_settings');
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.settings);
        expect(ui.nav.stack, const [SettingsRoot()]);
        expect(find.byType(SettingsRootView), findsOneWidget);
        expect(routes.canPop(), isFalse);
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(byId('settings_panel'), findsNothing);
        expect(_tabSelected(tester, 'btn_open_settings'), isTrue);
        expect(byId('tab_vault'), findsOneWidget);
        await finish(tester, ui);
      });
    }

    testWidgets('its state survives fold, unfold and rotation',
        (tester) async {
      final ui = await pumpShell(tester, window: cover, requests: _three());
      await tapId(tester, 'btn_open_settings');
      await tester.pump(_settle);
      await tapId(tester, 'setting_auto_lock');
      await tester.pump(_settle);
      const picker = [SettingsRoot(), SettingsSubPage('autoLock')];
      expect(ui.nav.stack, picker);
      String shown() =>
          tester.widget<SettingsDetailView>(find.byType(SettingsDetailView)).id;
      bool chosen(int seconds) => tester
          .widget<OptionRow>(find.byWidgetPredicate(
              (w) => w is OptionRow && w.identifier == 'option_$seconds'))
          .chosen;
      expect(shown(), 'autoLock');
      expect(chosen(60), isTrue);
      for (final w in [spread, stand, cover, spread]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(ui.nav.tab, HomeTab.settings, reason: '$w');
        expect(ui.nav.stack, picker, reason: '$w');
        expect(shown(), 'autoLock', reason: '$w');
        expect(chosen(60), isTrue, reason: '$w');
      }

      // A choice made unfolded is the choice folded.
      await tapId(tester, 'option_300');
      expect(ui.c.read(lockTimeoutProvider), 300);
      await setWindow(tester, ui, cover);
      await tester.pump(_settle);
      expect(shown(), 'autoLock');
      expect(chosen(300), isTrue);
      expect(chosen(60), isFalse);
      await tapId(tester, 'btn_back');
      await tester.pump(_settle);
      expect(ui.nav.stack, const [SettingsRoot()]);
      expect(find.text(en.setMinutes(5)), findsOneWidget);
      await finish(tester, ui);
    });
  });

  // ─────────────────── Motion and haptics (DUO-28, §3.8) ───────────────────

  group('motion and haptics', () {
    // The old Verify pane slid in from the seam; §3.8: the right page
    // cross-fades for 120 ms and does not move.
    testWidgets(
        'spread: a selection cross-fades the right page in 120 ms; the '
        'page does not move', (tester) async {
      final ui = await pumpShell(tester,
          window: spread, requests: _three(), words: _word3);
      final choose = find.text(en.reqChooseTitle);
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(choose, findsOneWidget, reason: 'the old page is fading out');
      expect(_opacityOf(tester, _verifyOf('a')), inExclusiveRange(0, 1));
      final during = tester.getRect(_verifyOf('a'));
      await tester.pump(const Duration(milliseconds: 70));
      await tester.pump();
      expect(choose, findsNothing);
      expect(_opacityOf(tester, _verifyOf('a')), 1);
      expect(tester.getRect(_verifyOf('a')), during, reason: 'no slide');

      // Another selection plays it again.
      await tester.pump(_settle);
      await tester.tap(byId('request_row_1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(_verifyOf('a'), findsOneWidget);
      expect(_opacityOf(tester, _verifyOf('b')), inExclusiveRange(0, 1));
      expect(tester.getRect(_verifyOf('b')), during);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.pump();
      expect(_verifyOf('a'), findsNothing);
      expect(_opacityOf(tester, _verifyOf('b')), 1);
      await finish(tester, ui);
    });

    testWidgets(
        'spread, Reduce Motion: the swap is over within 150 ms and nothing '
        'slides', (tester) async {
      final ui = await pumpShell(tester,
          window: spread,
          reduceMotion: true,
          requests: _three(),
          words: _word3);
      await tester.tap(byId('request_row_0'));
      await tester.pump();
      final start = tester.getRect(_verifyOf('a'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text(en.reqChooseTitle), findsNothing);
      expect(_opacityOf(tester, _verifyOf('a')), 1);
      expect(tester.getRect(_verifyOf('a')), start);
      await finish(tester, ui);
    });

    testWidgets('approval: a success haptic, then the check mark',
        (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await pumpShell(tester,
          window: spread, requests: [_known('a')], history: _approvedBefore());
      await _open(tester, 'request_row_0');
      haptics.clear();
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, ['a']);
      expect(haptics, contains('HapticFeedbackType.mediumImpact'));
      expect(_band(tester).word, en.bandApproved);
      expect(
          find.descendant(
              of: find.byType(VerifyView),
              matching: _tile(SignalKind.approved)),
          findsOneWidget);
      expect(SignalKind.approved.glyph, AppGlyph.circleCheck);
      await finish(tester, ui);
    });

    testWidgets('no haptic on fold, unfold, rotation or arrival',
        (tester) async {
      final haptics = _recordHaptics(tester);
      final all = _three();
      final ui = await pumpShell(tester,
          window: cover, requests: [all[0]], words: _word3);
      await _open(tester, 'request_row_0');
      haptics.clear();
      for (final w in [spread, stand, desk, spread, cover]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
      }
      ui.spy.setItems(all);
      await tester.pump();
      await tester.pump(_settle);
      expect(_verifyId(tester), 'a');
      expect(haptics, isEmpty);
      await finish(tester, ui);
    });

    // GAP-T3-11: Verify is rebuilt from scratch on every frame change, so the "Denied here before" warning haptic fires again on unfold, rotation and fold
    testWidgets(
        'a "Denied here before" request warns once when it opens, not again '
        'on unfold, rotation or fold', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await pumpShell(tester,
          window: cover,
          requests: [
            pendingRequest('a', ip: '198.51.100.18', fingerprint: _phraseC),
          ],
          history: [answered('h1', ip: '198.51.100.18', approved: false)],
          words: _word3);
      await _open(tester, 'request_row_0');
      expect(_band(tester).level, BandLevel.deniedBefore);
      expect(haptics.where((h) => h == 'HapticFeedbackType.heavyImpact'),
          hasLength(1));
      haptics.clear();
      for (final w in [spread, stand, desk, spread, cover]) {
        await setWindow(tester, ui, w);
        await tester.pump(_settle);
        expect(haptics, isEmpty, reason: 'none on the way to $w');
      }
      await finish(tester, ui);
    }, skip: true);
  });
}
