// Approve safety in the new UI (DESIGN.md "Cover & Signal"): what must hold
// between a tap on Approve and the PUT, in every frame.
//
// Ported from test/screens/approve_safety_test.dart:
//
// * DUO-69 "<Touch ID> for every approval" (on by default): Approve sends
//   nothing without a successful fresh biometric check (failed, cancelled,
//   locked out, unavailable, an error); off: approves at once; Deny never
//   asks; no double prompt; the demo never asks.
// * DUO-66: while the screen is recorded, mirrored or AirPlayed Approve is a
//   note (Semantics id text_approve_blocked_capture) with the reason, Deny
//   works, Approve re-arms 500 ms after capture ends, capture that starts
//   during the biometric prompt still sends nothing.
// * Settings › Security: the biometric switch (off = the alert without a
//   default, then the device owner), the fold switches only where the
//   bridge reports a hinge.
//
// Added from the spec: every dock state of DESIGN.md §5.8, R1 (one approve
// fill), R2 (Approve trailing, never first focus, never the Return key),
// R12 / RD-15 (Touch ID on the Duo, Face ID on a Face ID iPhone, fingerprint
// on Android), RD-16 (setting off: a plain "Approve"), RD-47, RD-48 (no
// phrase = never approvable; a failed Deny can be retried).
//
// Tests marked GAP-T1-n describe the correct behaviour the new UI does not
// have yet; they are skipped until lib/ catches up.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart' show DsSpinner;
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/rows.dart' show DsSwitchVisual;
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/pin/pin_area.dart';
import 'package:vault_approver/ui/requests/request_view.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/utils/error_formatter.dart';
import 'package:vault_approver/widgets/decision_guard.dart';

import 'ui_harness.dart';

// ── Frames ──

/// A phone and both inner-display frames (where the old tests had "a phone
/// and the Verify pane").
const _frames = [phone, spread, stand];

/// The frames only an iPhone Duo has.
const _duoFrames = [cover, spread, stand, desk];

/// Stand and Desk: the dock is ≥ 480 wide there.
bool _isStacked(UiWindow w) => w == stand || w == desk;

final _iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

// ── Finders ──

Finder get _approve => byId('btn_approve');
Finder get _deny => byId('btn_deny');
Finder get _note => byId('text_approve_blocked_capture');
Finder get _back => byId('btn_back_to_requests');
Finder get _caption => byId('text_approve_caption');
Finder get _dockBox => byId('verify_decision');

/// The busy spinner of a capsule: the kit's own or the platform's (named
/// by type so this file needs no Cupertino import).
Finder get _spinner => find.byWidgetPredicate((w) =>
    w is DsSpinner || '${w.runtimeType}' == 'CupertinoActivityIndicator');

// ── Pumping ──

/// One approval from the default request's IP an hour ago: the request is
/// "Seen before" (L0), so Verify asks for no word and the dock starts ready.
List<HistoryEntry> _knownIp([String ip = '203.0.113.9']) =>
    [answered('known-$ip', ip: ip)];

/// Taps [finder], which must be on screen and reachable: a tap that misses
/// would let every "nothing was sent" below pass for the wrong reason.
Future<void> _press(WidgetTester tester, Finder finder) async {
  expect(finder.hitTestable(), findsOneWidget,
      reason: 'not on screen, or covered');
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Opens Verify of the first waiting request the way a user does (a tap on
/// its row), then waits out the decision guard ([settle]).
///
/// [known] = the request's IP was approved before (no type-word step).
Future<Ui> _open(
  WidgetTester tester, {
  UiWindow window = phone,
  UiBio? bio,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  List<AuthRequest>? requests,
  List<HistoryEntry>? history,
  bool known = true,
  Map<String, int> words = const {},
  Locale locale = const Locale('en'),
  bool reduceMotion = false,
  bool settle = true,
}) async {
  final ui = await pumpShell(
    tester,
    window: window,
    bio: bio,
    prefs: prefs,
    overrides: overrides,
    requests: requests,
    history: history ?? (known ? _knownIp() : const []),
    words: words,
    locale: locale,
    reduceMotion: reduceMotion,
  );
  await _press(tester, byId('request_row_0'));
  if (settle) await tester.pump(const Duration(milliseconds: 600));
  expect(find.byType(VerifyView), findsOneWidget);
  return ui;
}

/// Opens the Settings tab.
Future<Ui> _openSettings(
  WidgetTester tester, {
  UiWindow window = phone,
  UiBio? bio,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  List<HistoryEntry> history = const [],
}) async {
  final ui = await pumpShell(tester,
      window: window,
      bio: bio,
      prefs: prefs,
      overrides: overrides,
      history: history);
  await _press(tester, byId('btn_open_settings'));
  await tester.pump(const Duration(milliseconds: 400));
  expect(ui.nav.tab, HomeTab.settings);
  return ui;
}

/// Lets a completed prompt (or send) land and the dock redraw.
Future<void> _land(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// Turns the semantics tree on for the rest of the test; dispose the handle
/// before the test ends.
Future<SemanticsHandle> _semantics(WidgetTester tester) async {
  final handle = tester.ensureSemantics();
  await tester.pump();
  return handle;
}

// ── What the dock shows ──

DsColors _c(WidgetTester tester) =>
    Ds.of(tester.element(find.byType(HomeShell))).colors;

/// The dock's state; null when Verify shows no dock at all.
DockState? _state(WidgetTester tester) {
  final dock = find.byType(DecisionDock);
  return dock.evaluate().isEmpty
      ? null
      : tester.widget<DecisionDock>(dock).state;
}

Text _hintText(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: _caption, matching: find.byType(Text)));

/// The line above the buttons.
String _hint(WidgetTester tester) => _hintText(tester).data!;

SignalBand _band(WidgetTester tester) =>
    tester.widget<SignalBand>(find.byType(SignalBand));

List<String> _texts(WidgetTester tester, Finder of) => [
      for (final t in tester.widgetList<Text>(
          find.descendant(of: of, matching: find.byType(Text))))
        t.data ?? '',
    ];

List<AppGlyph> _glyphs(WidgetTester tester, Finder of) => [
      for (final g in tester.widgetList<Glyph>(
          find.descendant(of: of, matching: find.byType(Glyph))))
        g.glyph,
    ];

Iterable<Color> _fillsOf(Iterable<Widget> widgets) sync* {
  for (final w in widgets) {
    if (w is ColoredBox) yield w.color;
    if (w is DecoratedBox) {
      final d = w.decoration;
      if (d is BoxDecoration && d.color != null) yield d.color!;
    }
  }
}

/// The colours [of] is filled with (a capsule's fill; the sweep and its
/// track while arming).
Set<Color> _fills(WidgetTester tester, Finder of) => _fillsOf(tester
        .widgetList(find.descendant(of: of, matching: find.bySubtype<Widget>())))
    .toSet();

/// How many `approve` fills the whole screen draws (R1: at most one).
int _approveFills(WidgetTester tester) {
  final approve = _c(tester).approve;
  return _fillsOf(tester.allWidgets).where((c) => c == approve).length;
}

/// The word this run's phone uses for its biometric (R12 / RD-15).
String _method(Ui ui) => ui.c.read(biometricKindProvider).label(en);

/// The same sentence, whatever the case of its first letter: the
/// biometric's name starts some dock lines, and its capital on Android is a
/// test of its own (GAP-T1-10).
Matcher _says(String sentence) => predicate<String>(
    (s) => s.toLowerCase() == sentence.toLowerCase(), 'says "$sentence"');

/// No visible text and (with the semantics tree on) no label says [word].
void _never(WidgetTester tester, String word) {
  expect(find.textContaining(word, findRichText: true), findsNothing,
      reason: 'the screen says "$word"');
  if (tester.binding.semanticsEnabled) {
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(word))), findsNothing,
        reason: 'a screen-reader label says "$word"');
  }
}

/// The semantics below [root], in the order a screen reader walks them.
List<SemanticsData> _readingOrder(SemanticsNode root) {
  final out = <SemanticsData>[];
  void visit(SemanticsNode node) {
    out.add(node.getSemanticsData());
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(root);
  return out;
}

/// "16", "181.5".
String _pt(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// [UiBio] that also keeps the texts handed to the system prompt.
class _RecordingBio extends UiBio {
  _RecordingBio({super.types});

  final alerts = <BiometricAlerts?>[];

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) {
    this.alerts.add(alerts);
    return super.authenticate(reason: reason, alerts: alerts);
  }
}

// ── Settings ──

const _bioRow = 'setting_approve_biometric';
const _lockRow = 'setting_lock_on_fold';
const _wipeRow = 'setting_wipe_pin_on_fold';

/// What the switch of row [id] shows.
bool _switchOn(WidgetTester tester, String id) => tester
    .widget<DsSwitchVisual>(
        find.descendant(of: byId(id), matching: find.byType(DsSwitchVisual)))
    .value;

/// Taps the switch row [id] and lets an alert open.
Future<void> _flip(WidgetTester tester, String id) async {
  await _press(tester, byId(id));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Taps the alert's button labelled [label] and lets the alert close.
Future<void> _alertTap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder get _turnOff => find.text(en.setTurnOff);

void main() {
  group('DUO-69: a fresh biometric check before every approval', () {
    for (final w in allWindows) {
      testWidgets('$w: on by default, approves only after a successful check',
          (tester) async {
        final ui = await _open(tester, window: w);
        expect(ui.c.read(approveBiometricProvider), isTrue);
        expect(_state(tester), DockState.ready);
        expect(ui.bio.reasons, isEmpty, reason: 'opening asks nothing');
        await _press(tester, _approve);
        expect(ui.bio.reasons, [en.approveBiometricReason]);
        expect(ui.spy.approved, ['r1']);
        expect(_band(tester).level, BandLevel.approved);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      for (final (name, answer, error) in <(String, Object?, bool)>[
        ('fails', false, true),
        // How a cancelled prompt is worded is GAP-T1-6.
        ('is cancelled', PlatformException(code: 'UserCancelled'), false),
        ('is locked out', PlatformException(code: 'LockedOut'), true),
      ]) {
        testWidgets('$w: the check $name: nothing is sent', (tester) async {
          final ui =
              await _open(tester, window: w, bio: UiBio(answer: answer));
          final calm = _hint(tester);
          await _press(tester, _approve);
          expect(ui.bio.reasons, hasLength(1));
          expect(ui.spy.approved, isEmpty);
          expect(ui.spy.denied, isEmpty);
          // The dock says so in place.
          expect(_hint(tester), isNot(calm));
          if (error) {
            expect(_hintText(tester).style!.color, _c(tester).danger);
          }
          // Nothing closed or moved on: the request is still there to
          // answer, Deny included.
          expect(ui.nav.top, const VerifyPage('r1'));
          expect(_band(tester).level, BandLevel.seenBefore);
          expect(_deny.hitTestable(), findsOneWidget);
          await finish(tester, ui);
        });
      }

      testWidgets(
          '$w: after a failed or cancelled check Approve is back for another '
          'try, and every try asks again', (tester) async {
        final bio = UiBio(answer: false);
        final ui = await _open(tester, window: w, bio: bio);
        await _press(tester, _approve);
        await _press(tester, _approve);
        expect(bio.reasons, hasLength(2));
        bio.answer = PlatformException(code: 'UserCancelled');
        await _press(tester, _approve);
        await _press(tester, _approve);
        expect(bio.reasons, hasLength(4));
        expect(ui.spy.approved, isEmpty);
        // A failure does not stick: the next good check approves.
        bio.answer = true;
        await _press(tester, _approve);
        expect(bio.reasons, hasLength(5));
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: biometrics locked out (unavailable, with a passcode): nothing '
          'is sent, how to clear it is said', (tester) async {
        final ui =
            await _open(tester, window: w, bio: UiBio(available: false));
        final c = _c(tester);
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(_state(tester), DockState.lockedOut);
        expect(_hint(tester), _says(en.dockLockedOut(_method(ui))));
        expect(_hintText(tester).style!.color, c.danger);
        // Not pushed towards turning the protection off, and not told the
        // phone has no biometrics.
        expect(_hint(tester), isNot(_says(en.dockUnavailable(_method(ui)))));
        expect(
            find.descendant(
                of: _dockBox, matching: find.textContaining('Settings')),
            findsNothing);
        // §5.8: the grey slot with the padlock (§13 A10), no biometric
        // glyph; Deny is live.
        expect(_fills(tester, _approve), {c.control});
        expect(_glyphs(tester, _approve), [AppGlyph.lock]);
        expect(_approveFills(tester), 0);
        await _press(tester, _deny);
        expect(ui.spy.denied, ['r1']);
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: no passcode, so no biometrics (not a lockout): nothing is '
          'sent, and it is said as such', (tester) async {
        final ui = await _open(tester,
            window: w, bio: UiBio(available: false, deviceSupported: false));
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(_hint(tester), _says(en.dockUnavailable(_method(ui))));
        expect(_hintText(tester).style!.color, _c(tester).danger);
        expect(_hint(tester), isNot(_says(en.dockLockedOut(_method(ui)))));
        await finish(tester, ui);
      });

      testWidgets('$w: off: approves at once, no prompt', (tester) async {
        final ui = await _open(tester,
            window: w,
            bio: UiBio(answer: false),
            prefs: {'settings.approve_biometric': false});
        expect(ui.c.read(approveBiometricProvider), isFalse);
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets('$w: Deny never asks', (tester) async {
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: false));
        await _press(tester, _deny);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.bio.ownerReasons, isEmpty);
        expect(ui.spy.denied, ['r1']);
        expect(ui.spy.approved, isEmpty);
        expect(_band(tester).level, BandLevel.denied);
        await finish(tester, ui);
      });

      testWidgets('$w: a second tap during the prompt does not prompt again',
          (tester) async {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: pending));
        await _press(tester, _approve);
        await _press(tester, _approve);
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(1));
        expect(ui.spy.approved, isEmpty);
        pending.complete(true);
        await _land(tester);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets('$w: the demo never asks', (tester) async {
        final ui = await _open(tester,
            window: w,
            bio: UiBio(answer: false),
            overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });
    }

    testWidgets('one check never covers two approvals', (tester) async {
      final ui = await pumpShell(tester, requests: [
        pendingRequest('r1'),
        pendingRequest('r2', ip: '192.0.2.50'),
      ], history: [
        ..._knownIp(),
        ..._knownIp('192.0.2.50'),
      ], words: {
        'r1': 1
      });
      await _press(tester, byId('request_row_0'));
      await tester.pump(const Duration(milliseconds: 600));
      // Two at once: the word first.
      await tester.enterText(find.byType(TextField), 'alpha');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await _press(tester, _approve);
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['r1']);
      // Back on Requests (compact, 1.5 s); the other request is opened by
      // hand and asks for its own check.
      await tester.pump(const Duration(milliseconds: 1600));
      expect(ui.nav.top, const RequestsRoot());
      await _press(tester, byId('request_row_0'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(ui.nav.top, const VerifyPage('r2'));
      expect(ui.bio.reasons, hasLength(1));
      await _press(tester, _approve);
      expect(ui.bio.reasons, hasLength(2));
      expect(ui.spy.approved, ['r1', 'r2']);
      await finish(tester, ui);
    });

    testWidgets(
        'the shell goes away during the prompt (a lock): nothing is sent',
        (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester, bio: UiBio(answer: pending));
      await _press(tester, _approve);
      // A lock replaces the shell with the lock screen.
      await tester.pumpWidget(const SizedBox());
      pending.complete(true);
      await _land(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    for (final w in _frames) {
      testWidgets(
          '$w: the request vanishes during the prompt: nothing is sent, no '
          'Approve, no Deny, nothing moves on', (tester) async {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: pending));
        await _press(tester, _approve);
        ui.spy.setItems([]); // answered on another device
        await tester.pump();
        pending.complete(true);
        await _land(tester);
        expect(ui.spy.approved, isEmpty);
        expect(_band(tester).level, BandLevel.gone);
        expect(_approve, findsNothing);
        expect(_deny, findsNothing);
        expect(_note, findsNothing);
        // R9: it stays in place.
        await tester.pump(const Duration(seconds: 3));
        expect(ui.nav.top, const VerifyPage('r1'));
        expect(_band(tester).level, BandLevel.gone);
        await finish(tester, ui);
      });
    }

    testWidgets('the request is re-read by id right before it is sent',
        (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester, bio: UiBio(answer: pending));
      await _press(tester, _approve);
      // A refresh during the prompt hands out a new object for the same id.
      ui.spy.setItems([pendingRequest('r1', device: 'Firefox')]);
      await tester.pump();
      pending.complete(true);
      await _land(tester);
      expect(ui.spy.approved, ['r1']);
      // The spy files what it was given: the request as it is now.
      expect(ui.c.read(historyProvider).first.deviceType, 'Firefox');
      await finish(tester, ui);
    });

    for (final w in _frames) {
      testWidgets(
          '$w: Deny while the check is pending wins: the request is denied '
          'and a check that then passes sends nothing', (tester) async {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: pending));
        await _press(tester, _approve);
        // §5.8: Deny is live while the check waits.
        await _press(tester, _deny);
        expect(ui.spy.denied, ['r1']);
        pending.complete(true);
        await _land(tester);
        expect(ui.spy.approved, isEmpty);
        expect(_band(tester).level, BandLevel.denied);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'Deny while the check is pending wins even before the list has '
        'refreshed', (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester, bio: UiBio(answer: pending));
      // The server took the deny, the refresh has not landed yet: the
      // request is still in the list.
      ui.spy.resolveOnAnswer = false;
      await _press(tester, _approve);
      await _press(tester, _deny);
      expect(ui.spy.denied, ['r1']);
      pending.complete(true);
      await _land(tester);
      expect(ui.spy.approved, isEmpty);
      expect(_band(tester).level, BandLevel.denied);
      await finish(tester, ui);
    });

    testWidgets(
        'the countdown runs out while Verify is open and the list has not '
        'dropped the request yet: no Approve, no Deny', (tester) async {
      var now = DateTime(2026, 12, 21, 9, 41);
      final ui = await _open(
        tester,
        requests: [
          pendingRequest('r1', left: const Duration(seconds: 20), now: now),
        ],
        history: [answered('known', now: now)],
        overrides: [requestClockProvider.overrideWithValue(() => now)],
      );
      expect(_state(tester), DockState.ready);
      now = now.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 1)); // the countdown ticks
      expect(_approve, findsNothing);
      expect(_deny, findsNothing);
      expect(ui.nav.top, const VerifyPage('r1'));
      await finish(tester, ui);
    });

    testWidgets('a cancelled check says it was cancelled, Approve is ready',
        (tester) async {
      final bio = UiBio(answer: PlatformException(code: 'UserCancelled'));
      final ui = await _open(tester, bio: bio);
      final c = _c(tester);
      await _press(tester, _approve);
      expect(ui.spy.approved, isEmpty);
      expect(_hint(tester), _says(en.dockBiometricCancelled(_method(ui))));
      expect(_fills(tester, _approve), {c.approve});
      expect(_glyphs(tester, _approve), isNotEmpty);
      await _press(tester, _approve);
      expect(bio.reasons, hasLength(2));
      await finish(tester, ui);
    });

    testWidgets('a lockout thrown by the prompt shows the locked-out dock',
        (tester) async {
      for (final code in ['LockedOut', 'PermanentlyLockedOut']) {
        final ui = await _open(tester,
            bio: UiBio(answer: PlatformException(code: code)));
        final c = _c(tester);
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(1), reason: code);
        expect(ui.spy.approved, isEmpty, reason: code);
        expect(_hint(tester), _says(en.dockLockedOut(_method(ui))),
            reason: code);
        expect(_hintText(tester).style!.color, c.danger, reason: code);
        expect(_fills(tester, _approve), {c.control}, reason: code);
        expect(_glyphs(tester, _approve), [AppGlyph.lock], reason: code);
        await finish(tester, ui);
      }
    });

    testWidgets(
        'locked out, then unlocked with the passcode: Approve can be tried '
        'again', (tester) async {
      final bio = UiBio(available: false);
      final ui = await _open(tester, bio: bio);
      await _press(tester, _approve);
      expect(_state(tester), DockState.lockedOut);
      // The user unlocks the phone with its passcode and comes back (with
      // Auto-lock "Never" the shell survives the trip).
      bio.available = true;
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await _press(tester, _approve);
      expect(bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    testWidgets(
        'no biometrics, then the setting is turned off: Approve works',
        (tester) async {
      final ui = await _open(tester,
          bio: UiBio(available: false, deviceSupported: false));
      await _press(tester, _approve);
      expect(ui.spy.approved, isEmpty);
      // The way out on a phone without a passcode (nobody to ask there).
      ui.c.read(approveBiometricProvider.notifier).state = false;
      await tester.pump(const Duration(seconds: 1));
      await _press(tester, _approve);
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });
  });

  group('DUO-66: no Approve while the screen is captured', () {
    for (final w in allWindows) {
      testWidgets(
          '$w: Approve becomes a note with the reason, nothing is sent, '
          'Deny works', (tester) async {
        final handle = await _semantics(tester);
        final ui = await _open(tester, window: w);
        final c = _c(tester);
        expect(_note, findsNothing);
        final slot = tester.getRect(_approve);
        await capture(tester, true);
        // The explanation with its pipeline id, inside Verify.
        expect(
            find.descendant(of: find.byType(VerifyView), matching: _note),
            findsOneWidget);
        expect(_dockBox, findsOneWidget);
        expect(_state(tester), DockState.captured);
        expect(_hint(tester), en.dockCaptured);
        expect(_hintText(tester).style!.color, c.label2);
        // §5.8: a note in Approve's slot (rectangle.slash + "Off while
        // shared" on `control`), not a button.
        expect(_approve, findsNothing);
        expect(tester.getRect(_note), slot);
        expect(_texts(tester, _note), [en.dockOffWhileShared]);
        expect(_glyphs(tester, _note), [AppGlyph.rectangleSlash]);
        expect(_fills(tester, _note), {c.control});
        expect(_approveFills(tester), 0);
        final note = tester.getSemantics(
            find.bySemanticsIdentifier('text_approve_blocked_capture'));
        expect(note, isSemantics(label: en.dockOffWhileShared));
        expect(note, isNot(isSemantics(isButton: true)));
        expect(note, isNot(isSemantics(hasTapAction: true)));
        await tester.pump(const Duration(milliseconds: 600));
        await _press(tester, _note);
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        // Deny is live, in reach without scrolling.
        await _press(tester, _deny);
        expect(ui.spy.denied, ['r1']);
        expect(tester.takeException(), isNull);
        handle.dispose();
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      testWidgets('$w: capture ends: Approve is back after the decision guard',
          (tester) async {
        final ui = await _open(tester, window: w);
        await capture(tester, true);
        await capture(tester, false);
        expect(_note, findsNothing);
        // A tap right away is held back (the button just changed)…
        expect(_state(tester), DockState.arming);
        await _press(tester, _approve);
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        // …and accepted after 500 ms.
        await tester.pump(kDecisionGuard);
        expect(_state(tester), DockState.ready);
        await _press(tester, _approve);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets('$w: capture that starts during the prompt: nothing is sent',
          (tester) async {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: pending));
        await _press(tester, _approve);
        await capture(tester, true);
        expect(_state(tester), DockState.captured);
        pending.complete(true);
        await _land(tester);
        expect(ui.spy.approved, isEmpty);
        expect(_state(tester), DockState.captured);
        expect(_approve, findsNothing);
        // Deny still works (after the guard the change started).
        await tester.pump(const Duration(milliseconds: 600));
        await _press(tester, _deny);
        expect(ui.spy.denied, ['r1']);
        expect(ui.spy.approved, isEmpty);
        await finish(tester, ui);
      });
    }

    testWidgets('capture starts: Deny waits out the guard too',
        (tester) async {
      final ui = await _open(tester);
      await capture(tester, true);
      await _press(tester, _deny);
      expect(ui.spy.denied, isEmpty);
      await tester.pump(kDecisionGuard);
      await _press(tester, _deny);
      expect(ui.spy.denied, ['r1']);
      await finish(tester, ui);
    });

    testWidgets('captured before Verify opens: the dock opens with the note',
        (tester) async {
      final ui = await pumpShell(tester, history: _knownIp());
      await capture(tester, true);
      await _press(tester, byId('request_row_0'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(_note, findsOneWidget);
      expect(_approve, findsNothing);
      await _press(tester, _note);
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });

    for (final (name, prefs, overrides) in <(
      String,
      Map<String, Object>,
      List<Override>
    )>[
      ('the setting off', {'settings.approve_biometric': false}, []),
      ('the demo', {}, [runtimeDemoScopeProvider.overrideWithValue(true)]),
    ]) {
      testWidgets('$name: still no Approve while captured', (tester) async {
        final ui = await _open(tester, prefs: prefs, overrides: overrides);
        await capture(tester, true);
        await tester.pump(const Duration(milliseconds: 600));
        expect(_approve, findsNothing);
        await _press(tester, _note);
        expect(ui.spy.approved, isEmpty);
        await capture(tester, false);
        await tester.pump(const Duration(milliseconds: 600));
        await _press(tester, _approve);
        expect(ui.spy.approved, ['r1']);
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'captured beats the type-word step; the step is back when capture '
        'ends', (tester) async {
      final ui = await _open(tester, known: false);
      expect(_state(tester), DockState.locked);
      await capture(tester, true);
      expect(_state(tester), DockState.captured);
      expect(_approve, findsNothing);
      await capture(tester, false);
      await tester.pump(const Duration(milliseconds: 600));
      expect(_state(tester), DockState.locked);
      await _press(tester, _approve);
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });
  });

  group('§5.8 the decision dock', () {
    test('the copy of the table (EN)', () {
      String plain(String s) => s.replaceAll('’', "'");
      expect(en.dockHint, 'Approve only if you started this sign-in');
      expect(en.dockLockedHint(3), 'Type word 3 to unlock Approve');
      expect(en.dockDeny, 'Deny');
      expect(en.dockApprove, 'Approve');
      expect(en.dockApproveWith('Touch ID'), 'Approve with Touch ID');
      expect(en.dockBiometricPending('Touch ID'), 'Touch ID…');
      expect(en.dockSideButton, 'Use Touch ID on the side button');
      expect(en.dockApproving, 'Approving…');
      expect(en.reqTryAgain, 'Try again');
      expect(
          plain(en.dockFailed), "Couldn't approve. Check the connection.");
      expect(plain(en.dockBiometricFailed('Touch ID')),
          "Touch ID didn't match. Try again.");
      expect(
          en.dockLockedOut('Touch ID'),
          'Touch ID is locked. Unlock your phone with its passcode, then '
          'try again.');
      expect(en.dockOffWhileShared, 'Off while shared');
      expect(
          en.dockCaptured,
          'Approve is off while the screen is shared or recorded. Deny '
          'still works.');
      expect(en.dockBackToRequests, 'Back to requests');
      expect(en.dockReturning, 'Returning to requests…');
    });

    // §5.8 "Positions": Deny x, Approve x, the buttons' y.
    const places = {
      'phone': (16.0, 195.0, 207.0, 386.0, 782.0, 832.0),
      'cover': (16.0, 181.5, 193.5, 359.0, 599.0, 649.0),
      'spread': (511.0, 675.0, 687.0, 851.0, 591.0, 641.0),
      'stand': (68.5, 328.5, 340.5, 600.5, 861.0, 911.0),
      'desk': (68.5, 328.5, 340.5, 600.5, 861.0, 911.0),
    };

    for (final w in allWindows) {
      final (dl, dr, al, ar, top, bottom) = places[w.name.split(' ').first]!;

      testWidgets(
          '$w: two 50-tall capsules of equal width, 12 apart: Deny '
          '${_pt(dl)}–${_pt(dr)} | Approve ${_pt(al)}–${_pt(ar)}',
          (tester) async {
        final ui = await _open(tester, window: w);
        final deny = tester.getRect(_deny);
        final approve = tester.getRect(_approve);
        expect(deny.height, 50);
        expect(approve.height, 50);
        expect(deny.width, closeTo(approve.width, 0.01));
        expect(approve.left - deny.right, closeTo(12, 0.01));
        expect(deny.top, approve.top);
        // The spread's page starts at the fold centre (475.5): half a
        // point off the spec's rounded numbers.
        expect(deny.left, closeTo(dl, 0.51));
        expect(deny.right, closeTo(dr, 0.51));
        expect(approve.left, closeTo(al, 0.51));
        expect(approve.right, closeTo(ar, 0.51));
        // The hint is above the buttons, inside the same dock.
        expect(tester.getRect(_caption).bottom, lessThan(deny.top));
        expect(
            find.descendant(of: _dockBox, matching: _approve), findsOneWidget);
        expect(find.descendant(of: _dockBox, matching: _deny), findsOneWidget);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });

      if (w != phone) {
        testWidgets(
            '$w: the buttons sit at y ${_pt(top)}–${_pt(bottom)}, pinned to '
            'the bottom of Verify', (tester) async {
          final ui = await _open(tester, window: w);
          expect(tester.getRect(_deny).top, closeTo(top, 0.01));
          expect(tester.getRect(_approve).bottom, closeTo(bottom, 0.01));
          await finish(tester, ui);
        });
      }
    }

    testWidgets(
        'phone: the buttons sit at y 782–832, above the home indicator',
        (tester) async {
      final ui = await _open(tester);
      expect(tester.getRect(_deny).top, closeTo(782, 0.01));
      expect(tester.getRect(_approve).bottom, closeTo(832, 0.01));
      expect(tester.getRect(_approve).bottom,
          lessThanOrEqualTo(phone.size.height - phone.padding.bottom));
      // The same slot holds "Back to requests" after an answer (B05).
      await _press(tester, _approve);
      expect(tester.getRect(_back).top, closeTo(782, 0.01));
      expect(tester.getRect(_back).bottom, closeTo(832, 0.01));
      await finish(tester, ui);
    });

    for (final w in allWindows) {
      testWidgets('$w: ready: Deny | glyph + Approve, the calm hint',
          (tester) async {
        final ui = await _open(tester, window: w);
        final c = _c(tester);
        expect(_state(tester), DockState.ready);
        expect(_hint(tester), en.dockHint);
        expect(_hintText(tester).style!.color, c.label2);
        expect(_hintText(tester).textAlign, TextAlign.center);
        expect(_texts(tester, _deny), [en.dockDeny]);
        expect(_fills(tester, _deny), {c.control});
        // "Approve with <method>" only where the dock is ≥ 480 wide.
        expect(_texts(tester, _approve), [
          _isStacked(w) ? en.dockApproveWith(_method(ui)) : en.dockApprove,
        ]);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        expect(_fills(tester, _approve), {c.approve});
        expect(_approveFills(tester), 1);
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      testWidgets(
          '$w: arming: the sweep runs for 500 ms, Approve and Deny take no '
          'taps, the hint stays', (tester) async {
        // Straight after the selection: the guard has just been restarted.
        final ui = await _open(tester, window: w, settle: false);
        final c = _c(tester);
        final ds = Ds.of(tester.element(find.byType(HomeShell)));
        final sweep = find.descendant(
            of: _approve, matching: find.byType(FractionallySizedBox));
        double filled() =>
            tester.widget<FractionallySizedBox>(sweep).widthFactor!;
        expect(_state(tester), DockState.arming);
        expect(_hint(tester), en.dockHint);
        // `approve` sweeps over `approveTrack` from the leading edge; the
        // label is the 70 % white.
        expect(_fills(tester, _approve), {c.approveTrack, c.approve});
        expect(_approveFills(tester), 1);
        expect(
            tester
                .widget<Align>(
                    find.ancestor(of: sweep, matching: find.byType(Align)).first)
                .alignment,
            Alignment.centerLeft);
        final early = filled();
        expect(early, inExclusiveRange(0, 1));
        expect(
            tester
                .widget<Text>(find.descendant(
                    of: _approve, matching: find.byType(Text)))
                .style!
                .color,
            ds.armingLabel);
        // Deny looks live (not dimmed) but takes no tap either.
        expect(find.descendant(of: _deny, matching: find.byType(Opacity)),
            findsNothing);
        await _press(tester, _approve);
        await _press(tester, _deny);
        expect(filled(), greaterThan(early));
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await tester.pump(kDecisionGuard);
        expect(_state(tester), DockState.ready);
        expect(_fills(tester, _approve), {c.approve});
        await _press(tester, _approve);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });
    }

    testWidgets('arming in RTL: the sweep starts at the right',
        (tester) async {
      final ui =
          await _open(tester, locale: const Locale('ar'), settle: false);
      expect(_state(tester), DockState.arming);
      final sweep = find.descendant(
          of: _approve, matching: find.byType(FractionallySizedBox));
      expect(
          tester
              .widget<Align>(
                  find.ancestor(of: sweep, matching: find.byType(Align)).first)
              .alignment,
          Alignment.centerRight);
      await finish(tester, ui);
    });

    testWidgets(
        'Reduce Motion never shortens the guard: no tap counts for 500 ms',
        (tester) async {
      final ui = await _open(tester, reduceMotion: true, settle: false);
      expect(_state(tester), DockState.arming);
      await _press(tester, _approve);
      await _press(tester, _deny);
      // 450 ms after the change: still not armed.
      await tester.pump(const Duration(milliseconds: 150));
      expect(_state(tester), DockState.arming);
      await _press(tester, _approve);
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      expect(_state(tester), DockState.ready);
      await _press(tester, _approve);
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    testWidgets(
        'arming with Reduce Motion: a static 40 % fill for the 500 ms, then '
        'the full one', (tester) async {
      final ui = await _open(tester, reduceMotion: true, settle: false);
      final c = _c(tester);
      double filled() => tester
          .widget<FractionallySizedBox>(find.descendant(
              of: _approve, matching: find.byType(FractionallySizedBox)))
          .widthFactor!;
      expect(_state(tester), DockState.arming);
      expect(filled(), 0.4);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_state(tester), DockState.arming);
      expect(filled(), 0.4);
      await tester.pump(kDecisionGuard);
      expect(_state(tester), DockState.ready);
      expect(_fills(tester, _approve), {c.approve});
      await finish(tester, ui);
    });

    for (final w in allWindows) {
      testWidgets(
          '$w: locked (type-word pending): a grey Approve with the padlock, '
          'no biometric glyph, '
          'the hint names the word; the word unlocks it through the sweep',
          (tester) async {
        final ui =
            await _open(tester, window: w, known: false, words: {'r1': 3});
        final c = _c(tester);
        expect(_state(tester), DockState.locked);
        expect(_hint(tester), en.dockLockedHint(3));
        expect(_hintText(tester).style!.color, c.label2);
        expect(_texts(tester, _approve), [
          _isStacked(w) ? en.dockApproveWith(_method(ui)) : en.dockApprove,
        ]);
        expect(_glyphs(tester, _approve), [AppGlyph.lock]);
        expect(_fills(tester, _approve), {c.control});
        expect(
            tester
                .widget<Text>(find.descendant(
                    of: _approve, matching: find.byType(Text)))
                .style!
                .color,
            c.label2);
        expect(_approveFills(tester), 0);
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        // A wrong word keeps it locked.
        await tester.enterText(find.byType(TextField), 'alpha');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(_state(tester), DockState.locked);
        // The right one: the sweep, then ready.
        await tester.enterText(find.byType(TextField), 'charlie');
        await tester.pump();
        expect(_state(tester), DockState.arming);
        await _press(tester, _approve);
        expect(ui.spy.approved, isEmpty);
        await tester.pump(kDecisionGuard);
        expect(_state(tester), DockState.ready);
        expect(_hint(tester), en.dockHint);
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(1));
        expect(ui.spy.approved, ['r1']);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('locked: Deny is one tap all the same', (tester) async {
      final ui = await _open(tester, known: false);
      expect(_state(tester), DockState.locked);
      await _press(tester, _deny);
      expect(ui.spy.denied, ['r1']);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });

    testWidgets(
        'a second request arrives while Approve is ready: the dock locks, '
        'nothing navigates (§8.3)', (tester) async {
      final ui = await _open(tester, words: {'r1': 2});
      expect(_state(tester), DockState.ready);
      ui.spy.setItems(
          [pendingRequest('r1'), pendingRequest('r2', ip: '192.0.2.50')]);
      await tester.pump();
      expect(_state(tester), DockState.locked);
      expect(_hint(tester), en.dockLockedHint(2));
      expect(ui.nav.top, const VerifyPage('r1'));
      await tester.pump(const Duration(milliseconds: 600));
      await _press(tester, _approve);
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });

    for (final w in allWindows) {
      testWidgets(
          '$w: waiting for the check: glyph + "<method>…" on the approve '
          'fill, Deny stays live', (tester) async {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: pending));
        final c = _c(tester);
        await _press(tester, _approve);
        expect(_state(tester), DockState.touchIdPending);
        expect(_texts(tester, _approve).single,
            _says(en.dockBiometricPending(_method(ui))));
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        expect(_fills(tester, _approve), {c.approve});
        expect(_approveFills(tester), 1);
        expect(_hintText(tester).style!.color, c.label2);
        expect(_fills(tester, _deny), {c.control});
        expect(find.descendant(of: _deny, matching: find.byType(Opacity)),
            findsNothing);
        expect(_deny.hitTestable(), findsOneWidget);
        expect(ui.spy.approved, isEmpty);
        pending.complete(true);
        await _land(tester);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: approving: a spinner + "Approving…", Deny dimmed and dead, '
          'the hint unchanged', (tester) async {
        final ui = await _open(tester, window: w);
        final c = _c(tester);
        final gate = ui.spy.approveGate = Completer<void>();
        await _press(tester, _approve);
        expect(_state(tester), DockState.approving);
        expect(_texts(tester, _approve), [en.dockApproving]);
        expect(_glyphs(tester, _approve), isEmpty);
        expect(find.descendant(of: _approve, matching: _spinner),
            findsOneWidget);
        expect(_fills(tester, _approve), {c.approve});
        expect(_approveFills(tester), 1);
        expect(_hint(tester), en.dockHint);
        // Deny: 40 %, and a tap does nothing.
        expect(
            tester
                .widget<Opacity>(find.descendant(
                    of: _deny, matching: find.byType(Opacity)))
                .opacity,
            0.4);
        await _press(tester, _deny);
        expect(ui.spy.denied, isEmpty);
        // No second prompt, no second send.
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(1));
        gate.complete();
        await _land(tester);
        expect(ui.spy.approved, ['r1']);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: failed: "Try again" and a danger line; the retry asks for '
          'the check again', (tester) async {
        final ui = await _open(tester, window: w);
        final c = _c(tester);
        ui.spy.approveError = Exception('offline');
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(1));
        expect(ui.spy.approved, isEmpty);
        expect(_state(tester), DockState.failed);
        expect(_texts(tester, _approve), [en.reqTryAgain]);
        expect(_glyphs(tester, _approve), isEmpty);
        expect(_fills(tester, _approve), {c.approve});
        expect(_hint(tester), en.dockFailed);
        expect(_hintText(tester).style!.color, c.danger);
        expect(_band(tester).level, BandLevel.seenBefore);
        expect(_deny.hitTestable(), findsOneWidget);
        ui.spy.approveError = null;
        await _press(tester, _approve);
        expect(ui.bio.reasons, hasLength(2));
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: biometric failed: Approve again with its glyph, a danger '
          'line', (tester) async {
        final ui =
            await _open(tester, window: w, bio: UiBio(answer: false));
        final c = _c(tester);
        await _press(tester, _approve);
        expect(_state(tester), DockState.biometricFailed);
        expect(_texts(tester, _approve), [
          _isStacked(w) ? en.dockApproveWith(_method(ui)) : en.dockApprove,
        ]);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        expect(_fills(tester, _approve), {c.approve});
        expect(_hint(tester), _says(en.dockBiometricFailed(_method(ui))));
        expect(_hintText(tester).style!.color, c.danger);
        expect(_approveFills(tester), 1);
        await finish(tester, ui);
      });
    }

    testWidgets('failed: Deny still answers the request', (tester) async {
      final ui = await _open(tester);
      ui.spy.approveError = Exception('offline');
      await _press(tester, _approve);
      expect(_state(tester), DockState.failed);
      await _press(tester, _deny);
      expect(ui.spy.denied, ['r1']);
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    testWidgets(
        'the request times out between the tap and the send: nothing is '
        'approved, Approve is no longer offered', (tester) async {
      final ui = await _open(tester);
      ui.spy.approveError = const AuthRequestExpiredException();
      await _press(tester, _approve);
      expect(ui.spy.approved, isEmpty);
      expect(_approveFills(tester), 0);
      ui.spy.approveError = null;
      if (_approve.evaluate().isNotEmpty) await _press(tester, _approve);
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    for (final w in [phone, cover]) {
      testWidgets(
          '$w: approved: one neutral "Back to requests", and back by itself '
          'after 1.5 s', (tester) async {
        final ui = await _open(tester, window: w);
        final c = _c(tester);
        await _press(tester, _approve);
        expect(_state(tester), DockState.outcome);
        expect(_approve, findsNothing);
        expect(_deny, findsNothing);
        expect(_hint(tester), en.dockReturning);
        expect(_texts(tester, _back), [en.dockBackToRequests]);
        expect(_fills(tester, _back), {c.control});
        expect(_approveFills(tester), 0);
        final r = tester.getRect(_back);
        expect(r.height, 50);
        expect(r.left, 16);
        expect(r.right, w == phone ? 386 : 359);
        // R9: the only automatic return, and not before 1.5 s.
        await tester.pump(const Duration(milliseconds: 1300));
        expect(ui.nav.top, const VerifyPage('r1'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(ui.nav.top, const RequestsRoot());
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });

      testWidgets('$w: approved: "Back to requests" works before the 1.5 s',
          (tester) async {
        final ui = await _open(tester, window: w);
        await _press(tester, _approve);
        await _press(tester, _back);
        expect(ui.nav.top, const RequestsRoot());
        // The timer that was running pops nothing else later.
        await _press(tester, byId('btn_open_settings'));
        await tester.pump(const Duration(seconds: 2));
        expect(ui.nav.tab, HomeTab.settings);
        expect(ui.nav.top, const SettingsRoot());
        await finish(tester, ui);
      });

      testWidgets(
          '$w: denied: no dock behind the follow-up (B07), then "Back to '
          'requests", no automatic return', (tester) async {
        final ui = await _open(tester, window: w);
        await _press(tester, _deny);
        await tester.pump(const Duration(milliseconds: 400));
        // B07: behind the follow-up sheet the dock is hidden.
        expect(_state(tester), isNull);
        expect(_approve, findsNothing);
        expect(_deny, findsNothing);
        expect(_caption, findsNothing);
        expect(_back, findsNothing);
        await tester.pump(const Duration(seconds: 3));
        expect(ui.nav.top, const VerifyPage('r1'));
        // "No, it was me" closes the sheet; then Back by hand.
        await _press(tester, byId('btn_deny_follow_no'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(_state(tester), DockState.outcome);
        expect(_caption, findsNothing);
        await _press(tester, _back);
        expect(ui.nav.top, const RequestsRoot());
        await finish(tester, ui);
      });

      testWidgets(
          '$w: vanished: "Back to requests", no Approve, no Deny, no '
          'automatic return', (tester) async {
        final ui = await _open(tester, window: w);
        ui.spy.setItems([]);
        await tester.pump();
        expect(byId('verify_gone'), findsOneWidget);
        expect(_state(tester), DockState.outcome);
        expect(_approve, findsNothing);
        expect(_deny, findsNothing);
        expect(_caption, findsNothing);
        expect(_approveFills(tester), 0);
        await tester.pump(const Duration(seconds: 3));
        expect(ui.nav.top, const VerifyPage('r1'));
        await _press(tester, _back);
        expect(ui.nav.top, const RequestsRoot());
        await finish(tester, ui);
      });
    }

    for (final w in [spread, stand, desk]) {
      testWidgets(
          '$w: approved, denied or vanished: the pane shows no dock and '
          'nothing moves on', (tester) async {
        for (final what in ['approved', 'denied', 'vanished']) {
          final ui = await _open(tester, window: w);
          switch (what) {
            case 'approved':
              await _press(tester, _approve);
            case 'denied':
              await _press(tester, _deny);
            default:
              ui.spy.setItems([]);
              await tester.pump();
          }
          expect(find.byType(DecisionDock), findsNothing, reason: what);
          expect(_approve, findsNothing, reason: what);
          expect(_deny, findsNothing, reason: what);
          expect(_back, findsNothing, reason: what);
          expect(_approveFills(tester), 0, reason: what);
          await tester.pump(const Duration(seconds: 3));
          expect(ui.nav.top, const VerifyPage('r1'), reason: what);
          expect(_band(tester).level.name,
              what == 'vanished' ? 'gone' : what);
          expect(tester.takeException(), isNull, reason: what);
          await finish(tester, ui);
        }
      });
    }

    testWidgets('a vanished request carries the id verify_gone in every frame',
        (tester) async {
      for (final w in allWindows) {
        final ui = await _open(tester, window: w);
        ui.spy.setItems([]);
        await tester.pump();
        expect(byId('verify_gone'), findsOneWidget, reason: '$w');
        expect(byId('verify_pane'), findsNothing, reason: '$w');
        await finish(tester, ui);
      }
    });

    for (final w in [phone, stand]) {
      testWidgets(
          '$w: accessibility text sizes: Deny on top, Approve below, 12 '
          'apart, both 50 tall', (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            textScale: 2,
            history: _knownIp(),
            nav: const HomeNav(requests: [RequestsRoot(), VerifyPage('r1')]));
        expect(_state(tester), DockState.ready);
        final deny = tester.getRect(_deny);
        final approve = tester.getRect(_approve);
        expect(deny.height, 50);
        expect(approve.height, 50);
        expect(approve.top - deny.bottom, closeTo(12, 0.01));
        expect(approve.left, deny.left);
        expect(approve.width, deny.width);
        expect(_approve.hitTestable(), findsOneWidget);
        expect(_deny.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      for (final (name, prefs, overrides) in <(
        String,
        Map<String, Object>,
        List<Override>
      )>[
        ('biometrics on', {}, []),
        ('the setting off', {'settings.approve_biometric': false}, []),
        ('the demo', {}, [runtimeDemoScopeProvider.overrideWithValue(true)]),
      ]) {
        testWidgets(
            '$w, $name: a request without a phrase can never be approved',
            (tester) async {
          final ui = await _open(tester,
              window: w,
              prefs: prefs,
              overrides: overrides,
              requests: [pendingRequest('r1', fingerprint: null)]);
          final c = _c(tester);
          // RD-48: said where the phrase would be, with its pipeline id.
          expect(_texts(tester, byId('text_fingerprint_unavailable')),
              [en.dockNoPhrase]);
          expect(find.byType(PhraseWells), findsNothing);
          expect(find.byType(TextField), findsNothing);
          // The dock: a grey Approve and the reason as an error line.
          expect(_state(tester), DockState.locked);
          expect(_hint(tester), en.dockNoPhrase);
          expect(_hintText(tester).style!.color, c.danger);
          expect(_fills(tester, _approve), {c.control});
          expect(_glyphs(tester, _approve), [AppGlyph.lock]);
          expect(_approveFills(tester), 0);
          await _press(tester, _approve);
          expect(ui.bio.reasons, isEmpty);
          expect(ui.spy.approved, isEmpty);
          // Deny is what is left.
          await _press(tester, _deny);
          expect(ui.spy.denied, ['r1']);
          expect(ui.spy.approved, isEmpty);
          await finish(tester, ui);
        });
      }

      testWidgets(
          '$w: a failed Deny shows a danger line and can be retried',
          (tester) async {
        final ui = await _open(tester, window: w);
        final error = Exception('offline');
        ui.spy.denyError = error;
        await _press(tester, _deny);
        expect(ui.spy.denied, isEmpty);
        expect(_hint(tester), en.denyFailedMessage(formatError(error, en)));
        expect(_hintText(tester).style!.color, _c(tester).danger);
        // Nothing else changed: no outcome, no follow-up, both buttons.
        expect(_band(tester).level, BandLevel.seenBefore);
        expect(byId('btn_deny_follow_no'), findsNothing);
        expect(_approve.hitTestable(), findsOneWidget);
        ui.spy.denyError = null;
        await _press(tester, _deny);
        expect(ui.spy.denied, ['r1']);
        expect(_band(tester).level, BandLevel.denied);
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });
    }

    testWidgets('a failed Deny does not stand in the way of Approve',
        (tester) async {
      final ui = await _open(tester);
      ui.spy.denyError = Exception('offline');
      await _press(tester, _deny);
      expect(ui.spy.denied, isEmpty);
      await _press(tester, _approve);
      expect(ui.bio.reasons, hasLength(1));
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    for (final w in allWindows) {
      testWidgets(
          '$w: reading order: band, question, Device, Network, words 1–5, '
          'Deny, then Approve last (§13 A11)', (tester) async {
        final handle = await _semantics(tester);
        final ui =
            await _open(tester, window: w, known: false, words: {'r1': 3});
        final order = _readingOrder(
            tester.getSemantics(find.bySemanticsIdentifier('verify_pane')));
        int at(bool Function(SemanticsData) test, String what) {
          final i = order.indexWhere(test);
          expect(i, isNonNegative, reason: 'no "$what" in the pane');
          return i;
        }

        int labelled(String start) =>
            at((d) => d.label.startsWith(start), start);
        final stops = [
          labelled('${en.bandA11yCaution}. ${en.bandNewIp}'),
          at((d) => d.identifier == 'text_verify_question', 'question'),
          labelled('${en.verifyDevice},'),
          labelled('${en.verifyNetwork},'),
          labelled('Word 1,'),
          labelled('Word 2,'),
          labelled('Word 3,'),
          labelled('Word 4,'),
          labelled('Word 5,'),
          labelled(en.dockDeny),
          labelled(en.dockApprove),
        ];
        expect(stops, orderedEquals([...stops]..sort()),
            reason: 'reading order of the pane');
        // R2: Approve is never first; nothing follows it in the pane.
        expect(order.lastIndexWhere((d) => d.label.isNotEmpty), stops.last);
        // On compact frames and the spread the field follows the words,
        // before Deny.
        if (!_isStacked(w)) {
          final field = order.indexWhere((d) =>
              d.label.startsWith(en.verifyFieldPlaceholder(3)) &&
              d.identifier != 'verify_pane');
          expect(field, inExclusiveRange(stops[8], stops[9]));
        }
        handle.dispose();
        await finish(tester, ui);
      });
    }

    testWidgets(
        'Stand and Desk: the type-word field is its own element, between '
        'the wells and Deny', (tester) async {
      final handle = await _semantics(tester);
      for (final w in [stand, desk]) {
        final ui =
            await _open(tester, window: w, known: false, words: {'r1': 3});
        final pane =
            tester.getSemantics(find.bySemanticsIdentifier('verify_pane'));
        expect(pane, isNot(isSemantics(isTextField: true)), reason: '$w');
        final field = tester.getSemantics(find.byType(TextField));
        expect(field, isNot(same(pane)), reason: '$w');
        expect(field, isSemantics(isTextField: true), reason: '$w');
        final order = _readingOrder(pane);
        expect(
            order.indexWhere(
                (d) => d.label.startsWith(en.verifyFieldPlaceholder(3))),
            inExclusiveRange(
                order.indexWhere((d) => d.label.startsWith('Word 5,')),
                order.indexWhere((d) => d.label == en.dockDeny)),
            reason: '$w');
        await finish(tester, ui);
      }
      handle.dispose();
    });

    testWidgets(
        'btn_approve, btn_deny and btn_back_to_requests are ids of the '
        'buttons themselves', (tester) async {
      final handle = await _semantics(tester);
      final ui = await _open(tester);
      expect(
          tester.getSemantics(find.bySemanticsIdentifier('btn_approve')),
          isSemantics(
              label: en.dockApproveWith(_method(ui)),
              isButton: true,
              hasTapAction: true));
      expect(
          tester.getSemantics(find.bySemanticsIdentifier('btn_deny')),
          isSemantics(
              label: en.dockDeny, isButton: true, hasTapAction: true));
      await _press(tester, _approve);
      expect(
          tester
              .getSemantics(find.bySemanticsIdentifier('btn_back_to_requests')),
          isSemantics(
              label: en.dockBackToRequests,
              isButton: true,
              hasTapAction: true));
      handle.dispose();
      await finish(tester, ui);
    });
  });

  group('§5.24 the Touch ID cue while Approve waits', () {
    testWidgets(
        'spread: the cue is on the hardware edge with the Touch ID symbol in '
        'the strip (no text, §13 A8), only while the check is pending',
        (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester,
          window: spread,
          bio: UiBio(answer: pending),
          overrides: [duoBridge(tester)]);
      expect(find.byType(TouchIdCue), findsNothing);
      await _press(tester, _approve);
      final cue = tester.getRect(find.byType(TouchIdCue));
      expect(cue.size, const Size(6, 64));
      expect(cue.right, spread.size.width);
      expect(tester.getRect(find.byType(TouchIdCueLabel)).left,
          greaterThanOrEqualTo(spread.size.width - spread.padding.right));
      expect(_texts(tester, find.byType(TouchIdCueLabel)), isEmpty);
      expect(
          tester.widget<TouchIdCueLabel>(find.byType(TouchIdCueLabel)).label,
          'Touch ID',
          reason: 'VoiceOver still says it');
      expect(_hint(tester), en.dockSideButton);
      pending.complete(false);
      await _land(tester);
      expect(find.byType(TouchIdCue), findsNothing);
      expect(find.byType(TouchIdCueLabel), findsNothing);
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets('spread: the cue sits at y 140–204', (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester,
          window: spread,
          bio: UiBio(answer: pending),
          overrides: [duoBridge(tester)]);
      await _press(tester, _approve);
      expect(tester.getRect(find.byType(TouchIdCue)),
          const Rect.fromLTRB(945, 140, 951, 204));
      pending.complete(false);
      await _land(tester);
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets(
        'cover: the cue is beside the side button (x 460–466, y 300–364) '
        'with the Touch ID symbol in the strip, only while the check is '
        'pending',
        (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester,
          window: cover,
          bio: UiBio(answer: pending),
          overrides: [duoBridge(tester)]);
      expect(find.byType(TouchIdCue), findsNothing);
      await _press(tester, _approve);
      expect(tester.getRect(find.byType(TouchIdCue)),
          const Rect.fromLTRB(460, 300, 466, 364));
      final label = tester.getRect(find.byType(TouchIdCueLabel));
      expect(label.left, greaterThanOrEqualTo(375));
      expect(label.top, closeTo(304, 0.01));
      expect(_texts(tester, find.byType(TouchIdCueLabel)), isEmpty);
      pending.complete(false);
      await _land(tester);
      expect(find.byType(TouchIdCue), findsNothing);
      await finish(tester, ui);
    }, variant: _iOS);

    // G6: §5.24 places the side button only for the cover in portrait
    // (closed, the bar on the right) and the spread (the bar on the right):
    // "Unknown pose: hint text only".
    const coverLandscape = UiWindow(
      'cover landscape 678×466',
      Size(678, 466),
      EdgeInsets.only(right: 84, bottom: 21),
      DuoGeometry(
          verticalBarEdge: VerticalBarEdge.trailing,
          hinge: HingeStatus.closed),
    );

    testWidgets(
        'cover in landscape: no cue (the side button is not beside the '
        'strip); the dock\'s hint says where to touch', (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester,
          window: coverLandscape,
          bio: UiBio(answer: pending),
          overrides: [duoBridge(tester)]);
      await _press(tester, _approve);
      expect(_state(tester), DockState.touchIdPending);
      expect(find.byType(TouchIdCue), findsNothing);
      expect(find.byType(TouchIdCueLabel), findsNothing);
      expect(_hint(tester), en.dockSideButton);
      pending.complete(false);
      await _land(tester);
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets(
        'the owner check in Settings (tabs shown): the cue only on the cover '
        'in portrait and on the spread with the bar on the right',
        (tester) async {
      const spreadLeftBar = UiWindow(
        'spread 951×669, the bar on the left',
        Size(951, 669),
        EdgeInsets.only(left: 84, bottom: 20),
        DuoGeometry(
          fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
          verticalBarEdge: VerticalBarEdge.leading,
          hinge: HingeStatus.flat,
        ),
      );
      for (final (w, cue) in [
        (cover, const Rect.fromLTRB(460, 300, 466, 364)),
        (spread, const Rect.fromLTRB(945, 140, 951, 204)),
        (coverLandscape, null),
        (spreadLeftBar, null),
      ]) {
        final ui = await pumpShell(tester,
            window: w,
            nav: const HomeNav(tab: HomeTab.settings),
            overrides: [
              duoBridge(tester),
              ownerCheckPendingProvider.overrideWith((ref) => true),
            ]);
        if (cue == null) {
          expect(find.byType(TouchIdCue), findsNothing, reason: '$w');
          expect(find.byType(TouchIdCueLabel), findsNothing, reason: '$w');
        } else {
          expect(tester.getRect(find.byType(TouchIdCue)), cue, reason: '$w');
        }
        expect(tester.takeException(), isNull, reason: '$w');
        await finish(tester, ui);
      }
    }, variant: _iOS);

    testWidgets(
        'Stand and Desk: a 64×6 cue on the top edge with "Touch ID" under '
        'it, only while the check is pending', (tester) async {
      for (final w in [stand, desk]) {
        final pending = Completer<bool>();
        final ui = await _open(tester,
            window: w,
            bio: UiBio(answer: pending),
            overrides: [duoBridge(tester)]);
        expect(find.byType(TouchIdCue), findsNothing, reason: '$w');
        await _press(tester, _approve);
        final cue = tester.getRect(find.byType(TouchIdCue));
        expect(cue.size, const Size(64, 6), reason: '$w');
        expect(cue.top, 0, reason: '$w');
        expect(_texts(tester, find.byType(TouchIdCueLabel)), ['Touch ID'],
            reason: '$w');
        expect(tester.getRect(find.byType(TouchIdCueLabel)).top,
            greaterThanOrEqualTo(cue.bottom),
            reason: '$w');
        pending.complete(false);
        await _land(tester);
        expect(find.byType(TouchIdCue), findsNothing, reason: '$w');
        await finish(tester, ui);
      }
    }, variant: _iOS);

    testWidgets('the iPhone never shows the cue (R12)', (tester) async {
      for (final types in [
        [BiometricType.face],
        [BiometricType.fingerprint],
      ]) {
        final pending = Completer<bool>();
        final ui =
            await _open(tester, bio: UiBio(answer: pending, types: types));
        await _press(tester, _approve);
        expect(_state(tester), DockState.touchIdPending);
        expect(find.byType(TouchIdCue), findsNothing);
        expect(find.byType(TouchIdCueLabel), findsNothing);
        pending.complete(false);
        await _land(tester);
        await finish(tester, ui);
      }
    }, variant: _iOS);

    testWidgets(
        'a wide window that is not a Duo (an iPad with Face ID) shows no '
        'cue and never says "Touch ID"', (tester) async {
      final pending = Completer<bool>();
      final ui = await _open(tester,
          window: ipadLandscape,
          bio: UiBio(answer: pending, types: [BiometricType.face]));
      await _press(tester, _approve);
      expect(_state(tester), DockState.touchIdPending);
      expect(find.byType(TouchIdCue), findsNothing);
      expect(find.byType(TouchIdCueLabel), findsNothing);
      _never(tester, 'Touch ID');
      pending.complete(false);
      await _land(tester);
      await finish(tester, ui);
    }, variant: _iOS);
  });

  group('R1, R2: where Approve lives', () {
    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets(
          '$w: the list never carries Approve; Verify has exactly one, in '
          'its dock', (tester) async {
        final ui = await pumpShell(tester, window: w, requests: [
          pendingRequest('a'),
          pendingRequest('b', ip: '192.0.2.50'),
          pendingRequest('c', ip: '198.51.100.18'),
        ]);
        expect(_approve, findsNothing);
        expect(_deny, findsNothing);
        expect(find.byType(DecisionDock), findsNothing);
        expect(find.text(en.dockApprove), findsNothing);
        expect(_approveFills(tester), 0);
        await _press(tester, byId('request_row_0'));
        await tester.pump(const Duration(milliseconds: 600));
        expect(_approve, findsOneWidget);
        expect(
            find.descendant(
                of: find.byType(VerifyView),
                matching: find.descendant(of: _dockBox, matching: _approve)),
            findsOneWidget);
        expect(_approveFills(tester), lessThanOrEqualTo(1));
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      testWidgets('$w: at most one approve fill, whatever the dock shows',
          (tester) async {
        final pending = Completer<bool>();
        final bio = UiBio();
        final ui = await _open(tester, window: w, bio: bio);
        void fills(int n, String when) {
          expect(_approveFills(tester), n, reason: when);
        }

        fills(1, 'ready');
        await capture(tester, true);
        fills(0, 'captured');
        await capture(tester, false);
        fills(1, 'arming');
        await tester.pump(const Duration(milliseconds: 600));
        fills(1, 'ready again');
        bio.answer = pending;
        await _press(tester, _approve);
        fills(1, 'waiting for the check');
        pending.complete(false);
        await _land(tester);
        fills(1, 'biometric failed');
        bio.available = false;
        await _press(tester, _approve);
        fills(0, 'locked out');
        await _press(tester, _deny);
        fills(0, 'denied');
        expect(ui.spy.denied, ['r1']);
        await finish(tester, ui);
      });
    }

    for (final w in allWindows) {
      testWidgets('$w: Approve trails, Deny leads; mirrored in Arabic',
          (tester) async {
        var ui = await _open(tester, window: w);
        expect(tester.getCenter(_deny).dx,
            lessThan(tester.getCenter(_approve).dx));
        expect(tester.getCenter(_deny).dy, tester.getCenter(_approve).dy);
        final ltr = (tester.getRect(_deny), tester.getRect(_approve));
        await finish(tester, ui);
        ui = await _open(tester, window: w, locale: const Locale('ar'));
        expect(tester.getCenter(_approve).dx,
            lessThan(tester.getCenter(_deny).dx));
        // The same two slots, swapped.
        expect(tester.getRect(_approve), ltr.$1);
        expect(tester.getRect(_deny), ltr.$2);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final w in _frames) {
      testWidgets(
          '$w: Return, Space and Tab never press Approve; nothing in the '
          'dock has the focus', (tester) async {
        final ui = await _open(tester,
            window: w, prefs: {'settings.approve_biometric': false});
        expect(_state(tester), DockState.ready);
        final dock = tester.element(_dockBox);
        var inDock = false;
        FocusManager.instance.primaryFocus?.context
            ?.visitAncestorElements((e) {
          inDock = inDock || e == dock;
          return !inDock;
        });
        expect(inDock, isFalse);
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.tab,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.tab,
          LogicalKeyboardKey.tab,
          LogicalKeyboardKey.enter,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 100));
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });

      for (final biometric in [true, false]) {
        testWidgets(
            '$w, biometrics ${biometric ? 'on' : 'off'}: Done on the '
            'type-word field never approves', (tester) async {
          final ui = await _open(tester,
              window: w,
              known: false,
              words: {'r1': 3},
              prefs: {'settings.approve_biometric': biometric});
          await tester.enterText(find.byType(TextField), 'charlie');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          expect(_state(tester), DockState.ready);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          expect(ui.bio.reasons, isEmpty);
          expect(ui.spy.approved, isEmpty);
          // The button still does.
          expect(_state(tester), DockState.ready);
          await _press(tester, _approve);
          expect(ui.spy.approved, ['r1']);
          await finish(tester, ui);
        });
      }
    }
  });

  group('R12, RD-15, RD-16: the words for the biometric', () {
    test('which biometric this phone asks for', () {
      BiometricKind kind(TargetPlatform p,
              {bool hinge = false, List<BiometricType> has = const []}) =>
          biometricKindFor(platform: p, hasHinge: hinge, available: has);
      const iOS = TargetPlatform.iOS;
      // The Duo (a hinge) is Touch ID only, whatever the platform lists.
      expect(kind(iOS, hinge: true), BiometricKind.touchId);
      expect(kind(iOS, hinge: true, has: [BiometricType.face]),
          BiometricKind.touchId);
      expect(kind(iOS, hinge: true, has: [BiometricType.fingerprint]),
          BiometricKind.touchId);
      // An iPhone with a face sensor says Face ID; one without, Touch ID.
      expect(kind(iOS, has: [BiometricType.face]), BiometricKind.faceId);
      expect(
          kind(iOS, has: [BiometricType.fingerprint]), BiometricKind.touchId);
      expect(kind(iOS), BiometricKind.touchId);
      // Android says fingerprint, foldable or not.
      for (final has in [
        <BiometricType>[],
        [BiometricType.fingerprint],
        [BiometricType.face],
        [BiometricType.strong, BiometricType.weak],
      ]) {
        for (final hinge in [false, true]) {
          expect(kind(TargetPlatform.android, hinge: hinge, has: has),
              BiometricKind.fingerprint);
        }
      }
    });

    test('its name and glyph', () {
      final ru = lookupAppLocalizations(const Locale('ru'));
      expect(BiometricKind.touchId.label(en), 'Touch ID');
      expect(BiometricKind.touchId.label(ru), 'Touch ID');
      expect(BiometricKind.faceId.label(en), 'Face ID');
      expect(BiometricKind.faceId.label(ru), 'Face ID');
      expect(BiometricKind.fingerprint.label(en), 'fingerprint');
      expect(BiometricKind.fingerprint.label(ru), 'отпечаток');
      expect(BiometricKind.fingerprint.labelStart(en), 'Fingerprint');
      expect(BiometricKind.fingerprint.labelStart(ru), 'Отпечаток');
      expect(BiometricKind.touchId.labelStart(en), 'Touch ID');
      // `faceid` only for Face ID; Touch ID and Android use `touchid`.
      expect(BiometricKind.faceId.glyph, AppGlyph.faceid);
      expect(BiometricKind.touchId.glyph, AppGlyph.touchid);
      expect(BiometricKind.fingerprint.glyph, AppGlyph.touchid);
    });

    testWidgets(
        'iPhone with Face ID: the faceid glyph and "Face ID" in every '
        'state, never "Touch ID"', (tester) async {
      final handle = await _semantics(tester);
      final pending = Completer<bool>();
      final bio = UiBio(answer: pending, types: [BiometricType.face]);
      final ui = await _open(tester, bio: bio);
      expect(ui.c.read(biometricKindProvider), BiometricKind.faceId);
      expect(_glyphs(tester, _approve), [AppGlyph.faceid]);
      expect(_texts(tester, _approve), [en.dockApprove]);
      expect(find.bySemanticsLabel('Approve with Face ID'), findsOneWidget);
      _never(tester, 'Touch ID');
      await _press(tester, _approve);
      expect(_texts(tester, _approve), ['Face ID…']);
      expect(_glyphs(tester, _approve), [AppGlyph.faceid]);
      _never(tester, 'Touch ID');
      pending.complete(false);
      await _land(tester);
      expect(_hint(tester), en.dockBiometricFailed('Face ID'));
      _never(tester, 'Touch ID');
      bio.available = false;
      await _press(tester, _approve);
      expect(_hint(tester), en.dockLockedOut('Face ID'));
      _never(tester, 'Touch ID');
      handle.dispose();
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets('iPhone with Touch ID: "Touch ID", never "Face ID"',
        (tester) async {
      final handle = await _semantics(tester);
      final pending = Completer<bool>();
      final bio = UiBio(answer: pending, types: [BiometricType.fingerprint]);
      final ui = await _open(tester, bio: bio);
      expect(ui.c.read(biometricKindProvider), BiometricKind.touchId);
      expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
      expect(find.bySemanticsLabel('Approve with Touch ID'), findsOneWidget);
      await _press(tester, _approve);
      expect(_texts(tester, _approve), ['Touch ID…']);
      _never(tester, 'Face ID');
      pending.complete(false);
      await _land(tester);
      expect(_hint(tester), en.dockBiometricFailed('Touch ID'));
      _never(tester, 'Face ID');
      handle.dispose();
      await finish(tester, ui);
    }, variant: _iOS);

    for (final w in _duoFrames) {
      testWidgets(
          'iPhone Duo $w: "Touch ID" in every state, never "Face ID" (even '
          'when the platform lists a face sensor)', (tester) async {
        final handle = await _semantics(tester);
        final pending = Completer<bool>();
        final bio = UiBio(answer: pending, types: [BiometricType.face]);
        final ui = await _open(tester,
            window: w, bio: bio, overrides: [duoBridge(tester)]);
        expect(ui.c.read(biometricKindProvider), BiometricKind.touchId);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        // "Approve with Touch ID" where the dock is ≥ 480 wide (Stand).
        expect(_texts(tester, _approve),
            [_isStacked(w) ? 'Approve with Touch ID' : 'Approve']);
        expect(
            find.bySemanticsLabel('Approve with Touch ID'), findsOneWidget);
        _never(tester, 'Face ID');
        await _press(tester, _approve);
        expect(_texts(tester, _approve), ['Touch ID…']);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        expect(_hint(tester), en.dockSideButton);
        _never(tester, 'Face ID');
        pending.complete(false);
        await _land(tester);
        expect(_hint(tester), en.dockBiometricFailed('Touch ID'));
        _never(tester, 'Face ID');
        bio.available = false;
        await _press(tester, _approve);
        expect(_hint(tester), en.dockLockedOut('Touch ID'));
        _never(tester, 'Face ID');
        expect(tester.takeException(), isNull);
        handle.dispose();
        await finish(tester, ui);
      }, variant: _iOS);
    }

    for (final w in [phone, stand]) {
      testWidgets(
          'Android $w: the touchid glyph and "fingerprint", never "Touch '
          'ID" or "Face ID"', (tester) async {
        final handle = await _semantics(tester);
        final pending = Completer<bool>();
        final bio = UiBio(answer: pending);
        final ui = await _open(tester, window: w, bio: bio);
        void neither() {
          _never(tester, 'Touch ID');
          _never(tester, 'Face ID');
        }

        expect(ui.c.read(biometricKindProvider), BiometricKind.fingerprint);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid]);
        expect(
            find.bySemanticsLabel('Approve with fingerprint'), findsOneWidget);
        neither();
        await _press(tester, _approve);
        expect(_texts(tester, _approve).single, _says('fingerprint…'));
        neither();
        pending.complete(false);
        await _land(tester);
        expect(_hint(tester), _says(en.dockBiometricFailed('fingerprint')));
        neither();
        bio.available = false;
        await _press(tester, _approve);
        expect(_hint(tester), _says(en.dockLockedOut('fingerprint')));
        neither();
        handle.dispose();
        await finish(tester, ui);
      });
    }

    testWidgets(
        'Android: a line that starts with the biometric starts with a '
        'capital', (tester) async {
      final pending = Completer<bool>();
      final bio = UiBio(answer: pending);
      final ui = await _open(tester, bio: bio);
      final name = en.biometricFingerprintStart;
      await _press(tester, _approve);
      expect(_texts(tester, _approve), [en.dockBiometricPending(name)]);
      pending.complete(false);
      await _land(tester);
      expect(_hint(tester), en.dockBiometricFailed(name));
      bio.available = false;
      await _press(tester, _approve);
      expect(_hint(tester), en.dockLockedOut(name));
      // Inside a sentence it stays lowercase.
      expect(en.dockApproveWith(_method(ui)), 'Approve with fingerprint');
      await finish(tester, ui);
    });

    for (final w in allWindows) {
      testWidgets(
          '$w: the setting off: a plain "Approve", no glyph, no "…" state, '
          'no cue', (tester) async {
        final handle = await _semantics(tester);
        final ui = await _open(tester,
            window: w, prefs: {'settings.approve_biometric': false});
        final c = _c(tester);
        expect(_state(tester), DockState.ready);
        // Also where the dock is wide: no "Approve with …".
        expect(_texts(tester, _approve), [en.dockApprove]);
        expect(_glyphs(tester, _approve), isEmpty);
        expect(_fills(tester, _approve), {c.approve});
        expect(find.bySemanticsLabel(en.dockApprove), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Approve with')), findsNothing);
        final gate = ui.spy.approveGate = Completer<void>();
        await _press(tester, _approve);
        // Straight to sending.
        expect(_state(tester), DockState.approving);
        expect(ui.bio.reasons, isEmpty);
        expect(find.byType(TouchIdCue), findsNothing);
        expect(find.byType(TouchIdCueLabel), findsNothing);
        gate.complete();
        await _land(tester);
        expect(ui.spy.approved, ['r1']);
        handle.dispose();
        await finish(tester, ui);
      });
    }

    testWidgets(
        'iPhone Duo, the setting off: no glyph, no cue, no "Touch ID" in '
        'the dock', (tester) async {
      for (final w in _duoFrames) {
        final ui = await _open(tester,
            window: w,
            prefs: {'settings.approve_biometric': false},
            overrides: [duoBridge(tester)]);
        expect(_texts(tester, _approve), [en.dockApprove], reason: '$w');
        expect(_glyphs(tester, _approve), isEmpty, reason: '$w');
        final gate = ui.spy.approveGate = Completer<void>();
        await _press(tester, _approve);
        expect(find.byType(TouchIdCue), findsNothing, reason: '$w');
        expect(
            find.descendant(
                of: _dockBox, matching: find.textContaining('Touch ID')),
            findsNothing,
            reason: '$w');
        gate.complete();
        await _land(tester);
        expect(ui.spy.approved, ['r1'], reason: '$w');
        await finish(tester, ui);
      }
    }, variant: _iOS);

    testWidgets('the demo never asks, yet its dock looks like the real one',
        (tester) async {
      for (final w in [phone, stand]) {
        final ui = await _open(tester,
            window: w,
            bio: UiBio(answer: false),
            overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
        expect(_glyphs(tester, _approve), [AppGlyph.touchid], reason: '$w');
        expect(
            _texts(tester, _approve),
            [
              _isStacked(w) ? en.dockApproveWith(_method(ui)) : en.dockApprove,
            ],
            reason: '$w');
        await _press(tester, _approve);
        expect(ui.bio.reasons, isEmpty, reason: '$w');
        expect(ui.spy.approved, ['r1'], reason: '$w');
        await finish(tester, ui);
      }
    });

    testWidgets(
        'the lockout alert of the system prompt names this phone\'s '
        'biometric only', (tester) async {
      // The iPhone first: the Duo bridge stays mocked until the test ends.
      var bio = _RecordingBio(types: [BiometricType.face]);
      var ui = await _open(tester, bio: bio);
      await _press(tester, _approve);
      expect(bio.alerts.single!.lockedOut, contains('Face ID'));
      expect(bio.alerts.single!.lockedOut, isNot(contains('Touch ID')));
      await finish(tester, ui);
      bio = _RecordingBio(types: [BiometricType.face]);
      ui = await _open(tester,
          window: cover, bio: bio, overrides: [duoBridge(tester)]);
      await _press(tester, _approve);
      expect(bio.alerts.single!.lockedOut, contains('Touch ID'));
      expect(bio.alerts.single!.lockedOut, isNot(contains('Face ID')));
      await finish(tester, ui);
    }, variant: _iOS);
  });

  group('Settings › Security', () {
    for (final w in [phone, spread, stand]) {
      testWidgets(
          '$w, without a hinge: the biometric switch and Auto-lock, no '
          'fold switches, nothing approve-blue', (tester) async {
        final ui = await _openSettings(tester, window: w);
        final kind = ui.c.read(biometricKindProvider);
        expect(_texts(tester, byId(_bioRow)),
            [en.setApproveWith(kind.labelStart(en))]);
        expect(_switchOn(tester, _bioRow), isTrue);
        expect(byId('setting_auto_lock'), findsOneWidget);
        expect(byId(_lockRow), findsNothing);
        expect(byId(_wipeRow), findsNothing);
        expect(byId('setting_desk_awake'), findsNothing);
        expect(find.text(en.setLockClosed), findsNothing);
        expect(find.text(en.setWipeClosed), findsNothing);
        // B16: "Asked right before each approval."; B45 (the spread's
        // Security page) names the method.
        expect(
            find.text(w == spread
                ? en.setApproveFooterMethod(kind.labelStart(en))
                : en.setApproveFooter),
            findsOneWidget);
        if (w != spread) {
          expect(find.text(en.setSecurity.toUpperCase()), findsOneWidget);
        }
        // R1: Approve and its fill belong to Verify only.
        expect(_approve, findsNothing);
        expect(_approveFills(tester), 0);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final w in [phone, cover, spread, stand]) {
      testWidgets(
          '$w: turning it off: the alert first, then the device owner, '
          'once; turning it on asks nothing', (tester) async {
        final ui = await _openSettings(tester, window: w);
        await _flip(tester, _bioRow);
        // §8.3: the alert says what is given up. Nobody was asked yet and
        // nothing changed.
        expect(find.text(en.setTurnOffTitle(_method(ui))), findsOneWidget);
        expect(find.text(en.setTurnOffBody), findsOneWidget);
        expect(ui.bio.ownerReasons, isEmpty);
        expect(ui.c.read(approveBiometricProvider), isTrue);
        expect(_switchOn(tester, _bioRow), isTrue);
        await _alertTap(tester, en.setTurnOff);
        expect(ui.bio.ownerReasons, [en.securityTurnOffReason]);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.c.read(approveBiometricProvider), isFalse);
        expect(_switchOn(tester, _bioRow), isFalse);
        expect(_turnOff, findsNothing);
        // Back on: no alert, no check.
        await _flip(tester, _bioRow);
        expect(_turnOff, findsNothing);
        expect(ui.bio.ownerReasons, hasLength(1));
        expect(ui.c.read(approveBiometricProvider), isTrue);
        expect(_switchOn(tester, _bioRow), isTrue);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'the alert has no default: Return, Space, Escape and a tap outside '
        'pick nothing; Cancel keeps the protection and asks nobody',
        (tester) async {
      final ui = await _openSettings(tester);
      await _flip(tester, _bioRow);
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.escape,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(_turnOff, findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_turnOff, findsOneWidget);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      // §5.19: two named choices, never OK / Yes / No.
      expect(find.text(en.cancel), findsOneWidget);
      for (final word in ['OK', 'Ok', 'Yes', 'No']) {
        expect(find.text(word), findsNothing);
      }
      await _alertTap(tester, en.cancel);
      expect(_turnOff, findsNothing);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(_switchOn(tester, _bioRow), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('the system Back on the alert is the safe choice',
        (tester) async {
      final ui = await _openSettings(tester);
      await _flip(tester, _bioRow);
      expect(_turnOff, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_turnOff, findsNothing);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      await finish(tester, ui);
    });

    for (final (name, answer) in <(String, Object?)>[
      ('fails', false),
      ('is cancelled', PlatformException(code: 'UserCancelled')),
    ]) {
      testWidgets('turning it off: the owner check $name, it stays on',
          (tester) async {
        final ui =
            await _openSettings(tester, bio: UiBio(ownerAnswer: answer));
        await _flip(tester, _bioRow);
        await _alertTap(tester, en.setTurnOff);
        expect(ui.bio.ownerReasons, hasLength(1));
        expect(ui.c.read(approveBiometricProvider), isTrue);
        expect(_switchOn(tester, _bioRow), isTrue);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'turning it off: a second tap during the owner prompt does not '
        'prompt again', (tester) async {
      final pending = Completer<bool>();
      final ui =
          await _openSettings(tester, bio: UiBio(ownerAnswer: pending));
      await _flip(tester, _bioRow);
      await _alertTap(tester, en.setTurnOff);
      expect(ui.bio.ownerReasons, hasLength(1));
      await _flip(tester, _bioRow);
      expect(_turnOff, findsNothing);
      expect(ui.bio.ownerReasons, hasLength(1));
      expect(ui.c.read(approveBiometricProvider), isTrue);
      pending.complete(true);
      await _land(tester);
      expect(ui.c.read(approveBiometricProvider), isFalse);
      await finish(tester, ui);
    });

    testWidgets(
        'no passcode: it turns off after the alert, without a prompt',
        (tester) async {
      final ui = await _openSettings(tester,
          bio: UiBio(available: false, deviceSupported: false));
      await _flip(tester, _bioRow);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      await _alertTap(tester, en.setTurnOff);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(ui.c.read(approveBiometricProvider), isFalse);
      await finish(tester, ui);
    });

    testWidgets('the demo: it turns off after the alert, without a prompt',
        (tester) async {
      final ui = await _openSettings(tester,
          bio: UiBio(ownerAnswer: false),
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await _flip(tester, _bioRow);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      await _alertTap(tester, en.setTurnOff);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(ui.c.read(approveBiometricProvider), isFalse);
      await finish(tester, ui);
    });

    testWidgets(
        'off: the row carries the caution mark and the footer says what '
        'is given up (§5.16)', (tester) async {
      final handle = await _semantics(tester);
      final ui = await _openSettings(tester,
          prefs: {'settings.approve_biometric': false});
      expect(_switchOn(tester, _bioRow), isFalse);
      expect(_glyphs(tester, byId(_bioRow)),
          contains(AppGlyph.triangleExclamation));
      expect(find.text(en.setWeakened), findsOneWidget);
      expect(find.text(en.setApproveFooter), findsNothing);
      // The switch says its state to a screen reader too.
      expect(tester.getSemantics(find.bySemanticsIdentifier(_bioRow)),
          isSemantics(hasToggledState: true, isToggled: false));
      await _flip(tester, _bioRow);
      expect(_switchOn(tester, _bioRow), isTrue);
      expect(_glyphs(tester, byId(_bioRow)),
          isNot(contains(AppGlyph.triangleExclamation)));
      expect(find.text(en.setWeakened), findsNothing);
      expect(find.text(en.setApproveFooter), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsIdentifier(_bioRow)),
          isSemantics(hasToggledState: true, isToggled: true));
      handle.dispose();
      await finish(tester, ui);
    });

    testWidgets(
        'the dock follows the switch: off in Settings, then Approve is '
        'plain and sends at once', (tester) async {
      final ui = await _openSettings(tester,
          bio: UiBio(answer: false), history: _knownIp());
      await _flip(tester, _bioRow);
      await _alertTap(tester, en.setTurnOff);
      expect(ui.c.read(approveBiometricProvider), isFalse);
      await _press(tester, byId('tab_vault'));
      await tester.pump(const Duration(milliseconds: 400));
      await _press(tester, byId('request_row_0'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(_texts(tester, _approve), [en.dockApprove]);
      expect(_glyphs(tester, _approve), isEmpty);
      await _press(tester, _approve);
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    testWidgets('the PIN tab gets the live "wipe when closed" setting',
        (tester) async {
      final ui = await pumpShell(tester,
          prefs: {'settings.wipe_pin_on_fold': true});
      await _press(tester, byId('tab_pin'));
      await tester.pump(const Duration(seconds: 1));
      final area = tester.widget<PinArea>(find.byType(PinArea));
      expect(area.wipeOnFold!(), isTrue);
      ui.c.read(wipePinOnFoldProvider.notifier).state = false;
      expect(area.wipeOnFold!(), isFalse);
      await finish(tester, ui);
    });

    for (final w in [cover, spread, stand]) {
      testWidgets(
          'iPhone Duo $w: the fold switches too, off by default; "Lock '
          'when phone is closed" turns off only through the alert and the '
          'device owner, "Wipe PIN tools" freely', (tester) async {
        final ui = await _openSettings(tester,
            window: w, overrides: [duoBridge(tester)]);
        expect(_texts(tester, byId(_bioRow)), ['Touch ID for every approval']);
        expect(_texts(tester, byId(_lockRow)), [en.setLockClosed]);
        expect(_texts(tester, byId(_wipeRow)), [en.setWipeClosed]);
        expect(ui.c.read(lockOnFoldProvider), isFalse);
        expect(ui.c.read(wipePinOnFoldProvider), isFalse);
        expect(_switchOn(tester, _lockRow), isFalse);
        expect(_switchOn(tester, _wipeRow), isFalse);
        for (final (id, provider) in [
          (_lockRow, lockOnFoldProvider),
          (_wipeRow, wipePinOnFoldProvider),
        ]) {
          await _flip(tester, id);
          expect(ui.c.read(provider), isTrue, reason: id);
          expect(_switchOn(tester, id), isTrue, reason: id);
        }
        // Turning them on asked nothing.
        expect(_turnOff, findsNothing);
        expect(ui.bio.ownerReasons, isEmpty);
        // "Lock when phone is closed" off: the alert, then the device
        // owner; refused, it stays on.
        ui.bio.ownerAnswer = false;
        await _flip(tester, _lockRow);
        expect(find.text(en.setTurnOffLockTitle), findsOneWidget);
        expect(ui.bio.ownerReasons, isEmpty);
        expect(ui.c.read(lockOnFoldProvider), isTrue);
        await _alertTap(tester, en.setTurnOff);
        expect(ui.bio.ownerReasons, [en.securityTurnOffReason]);
        expect(ui.c.read(lockOnFoldProvider), isTrue);
        // Cancel keeps it too, and asks nobody.
        await _flip(tester, _lockRow);
        await _alertTap(tester, en.cancel);
        expect(ui.bio.ownerReasons, hasLength(1));
        expect(ui.c.read(lockOnFoldProvider), isTrue);
        ui.bio.ownerAnswer = true;
        await _flip(tester, _lockRow);
        await _alertTap(tester, en.setTurnOff);
        expect(ui.bio.ownerReasons, hasLength(2));
        expect(ui.c.read(lockOnFoldProvider), isFalse);
        // "Wipe PIN tools when closed" turns off freely.
        await _flip(tester, _wipeRow);
        expect(_turnOff, findsNothing);
        expect(ui.bio.ownerReasons, hasLength(2));
        expect(ui.c.read(wipePinOnFoldProvider), isFalse);
        expect(ui.bio.reasons, isEmpty);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      }, variant: _iOS);
    }

    testWidgets(
        'the words of Settings on a Face ID iPhone: "Face ID", never '
        '"Touch ID"', (tester) async {
      final handle = await _semantics(tester);
      final ui = await _openSettings(tester,
          bio: UiBio(types: [BiometricType.face]));
      expect(_texts(tester, byId(_bioRow)), ['Face ID for every approval']);
      _never(tester, 'Touch ID');
      await _flip(tester, _bioRow);
      expect(find.text('Approve without Face ID?'), findsOneWidget);
      _never(tester, 'Touch ID');
      await _alertTap(tester, en.cancel);
      handle.dispose();
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets(
        'the words of Settings on the Duo: "Touch ID", never "Face ID" '
        '(even when the platform lists a face sensor)', (tester) async {
      final handle = await _semantics(tester);
      final ui = await _openSettings(tester,
          window: cover,
          bio: UiBio(types: [BiometricType.face]),
          overrides: [duoBridge(tester)]);
      expect(_texts(tester, byId(_bioRow)), ['Touch ID for every approval']);
      _never(tester, 'Face ID');
      await _flip(tester, _bioRow);
      // §8.3, literally.
      expect(find.text('Approve without Touch ID?'), findsOneWidget);
      expect(
          find.text(
              'Anyone holding your unlocked phone could approve sign-ins.'),
          findsOneWidget);
      _never(tester, 'Face ID');
      await _alertTap(tester, en.cancel);
      handle.dispose();
      await finish(tester, ui);
    }, variant: _iOS);

    testWidgets('the words of Settings on Android: "fingerprint"',
        (tester) async {
      final ui = await _openSettings(tester);
      expect(
          _texts(tester, byId(_bioRow)), ['Fingerprint for every approval']);
      await _flip(tester, _bioRow);
      expect(find.text('Approve without fingerprint?'), findsOneWidget);
      _never(tester, 'Touch ID');
      _never(tester, 'Face ID');
      await _alertTap(tester, en.cancel);
      await finish(tester, ui);
    });
  });
}
