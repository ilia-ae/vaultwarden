// Requests root, risk signals, History and the sheets around a decision in
// the new UI (DESIGN.md §3.2, §5.3, §5.10–§5.15, §8.3; boards B02, B03, B09,
// B10, B24, B43; plan RD-20…24, RD-21a, RD-40, RD-43, RD-44, RD-48, RD-50,
// RD-50a, RD-51).
//
// It also carries the tests of the old Requests screen, the old request card
// and the old segmented tabs, ported to the new widgets:
// test/screens/requests_screen_test.dart, test/widgets/auth_request_card_test.dart
// and what the History filter still needs of test/widgets/segmented_tabs_test.dart.
//
// Widget tests draw every glyph 1 em wide (the test font), so copy is about
// twice as wide as on a device: the tests assert behaviour, structure, order
// and the size of fixed-size controls, not where a line of text ends.
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/risk.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/faces.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/overlays.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/kit/surface.dart';
import 'package:vault_approver/ui/kit/tick.dart';
import 'package:vault_approver/ui/requests/history_views.dart';
import 'package:vault_approver/ui/requests/requests_list.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';

import '../providers/provider_fakes.dart' show kEmail, kServer;
import 'ui_harness.dart';

// ───────────────────────────── shared data ─────────────────────────────

/// Friday, December 18, 9:41 local time: the demo clock of DESIGN.md §7.
final DateTime _t0 = DateTime(2026, 12, 18, 9, 41);

/// A clock the test moves; the app reads it through [requestClockProvider].
class _Clock {
  DateTime now = _t0;

  Override get override => requestClockProvider.overrideWithValue(() => now);

  /// Moves the clock and the fake timers together (the 1 s ticks fire).
  Future<void> advance(WidgetTester tester, Duration by) async {
    now = now.add(by);
    await tester.pump(by);
  }
}

/// A of §7: Chrome · macOS from a new IP, 4:32 left.
AuthRequest _a({Duration left = const Duration(minutes: 4, seconds: 32)}) =>
    pendingRequest('A',
        device: 'Chrome macOS',
        ip: '203.0.113.42',
        left: left,
        fingerprint: 'lantern-tundra-unwrapped-quartz-meadow',
        now: _t0);

/// B of §7: Safari · macOS from an IP approved before, 3:05 left.
AuthRequest _b({Duration left = const Duration(minutes: 3, seconds: 5)}) =>
    pendingRequest('B',
        device: 'Safari macOS',
        ip: '192.0.2.50',
        left: left,
        fingerprint: 'saffron-raven-willow-anchor-pebble',
        now: _t0);

/// C of §7: Firefox · Windows from an IP denied before, 0:48 left.
AuthRequest _c({Duration left = const Duration(seconds: 48)}) =>
    pendingRequest('C',
        device: 'Firefox Windows',
        ip: '198.51.100.18',
        left: left,
        fingerprint: 'marble-ember-violet-candle-harbor',
        now: _t0);

/// The answered requests of §7, newest first: today 09:40 denied, today
/// 09:02 approved, yesterday 18:21 approved, Dec 14 expired.
List<HistoryEntry> _answered() => [
      answered('h0940',
          device: 'Edge Windows',
          ip: '198.51.100.18',
          approved: false,
          ago: const Duration(minutes: 1),
          answerTime: const Duration(seconds: 4),
          signal: 'newIp',
          fingerprint: 'copper-lagoon-thistle-orbit-velvet',
          now: _t0),
      answered('h0902',
          device: 'Safari macOS',
          ip: '192.0.2.50',
          ago: const Duration(minutes: 39),
          answerTime: const Duration(seconds: 3),
          signal: 'seenBefore',
          fingerprint: 'pebble-raven-anchor-willow-saffron',
          now: _t0),
      answered('h1821',
          device: 'iOS',
          ip: '192.0.2.15',
          ago: const Duration(hours: 15, minutes: 20),
          answerTime: const Duration(seconds: 2),
          signal: 'seenBefore',
          fingerprint: 'harbor-cedar-walnut-zephyr-ember',
          now: _t0),
      answered('hDec14',
          device: 'Chrome Linux',
          ip: '203.0.113.9',
          approved: false,
          expired: true,
          ago: const Duration(days: 3, hours: 22, minutes: 36),
          signal: 'newIp',
          fingerprint: null,
          now: _t0),
    ];

/// One request from an IP approved before (L0: no type-word step), and the
/// history that makes it so.
AuthRequest _known({String id = 'r1', Duration? left}) => pendingRequest(id,
    ip: '192.0.2.50',
    left: left ?? const Duration(minutes: 4, seconds: 50),
    now: _t0);

List<HistoryEntry> _knownHistory() => [
      answered('seen',
          ip: '192.0.2.50', ago: const Duration(days: 2), now: _t0),
    ];

/// A phone tall enough to build every row of a long list at once.
const _tallPhone = UiWindow('tall phone 402×1700', Size(402, 1700),
    EdgeInsets.only(top: 54, bottom: 34));

/// The narrowest phone the old tests laid out (320 pt).
const _narrowPhone =
    UiWindow('narrow phone 320×900', Size(320, 900), EdgeInsets.only(top: 20));

// ─────────────────────────────── helpers ───────────────────────────────

Future<Ui> _pump(
  WidgetTester tester, {
  UiWindow window = phone,
  required List<AuthRequest> requests,
  List<HistoryEntry> history = const [],
  _Clock? clock,
  UiBio? bio,
  Map<String, Object> prefs = const {},
  Map<String, int> words = const {},
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  bool reduceMotion = false,
  HomeNav? nav,
  List<Override> overrides = const [],
}) =>
    pumpShell(
      tester,
      window: window,
      requests: requests,
      history: history,
      bio: bio,
      prefs: prefs,
      words: words,
      locale: locale,
      brightness: brightness,
      textScale: textScale,
      reduceMotion: reduceMotion,
      nav: nav,
      overrides: [(clock ?? _Clock()).override, ...overrides],
    );

/// Opens Verify of the row and waits out the decision guard.
Future<void> _open(WidgetTester tester, int row) async {
  await tapId(tester, 'request_row_$row');
  await tester.pump(const Duration(milliseconds: 700));
}

/// Lets a sheet, menu or page finish coming or going.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Ds _ds(WidgetTester tester) => Ds.of(tester.element(find.byType(HomeShell)));

/// [s] without the left-to-right isolates around IPs, hosts and emails.
String _plain(String s) => s.replaceAll(RegExp('[\u2066\u2069]'), '');

/// A Text whose visible characters are [plain].
Finder _text(String plain) => find.byWidgetPredicate(
    (w) => w is Text && _plain(w.data ?? '') == plain,
    description: 'Text "$plain"');

Finder _rowOf(String id) => find.byKey(ValueKey('row_$id'));
Finder _histOf(String id) => find.byKey(ValueKey('hist_$id'));

List<RequestRow> _rows(WidgetTester tester) =>
    tester.widgetList<RequestRow>(find.byType(RequestRow)).toList();

List<HistoryRow> _histRows(WidgetTester tester) =>
    tester.widgetList<HistoryRow>(find.byType(HistoryRow)).toList();

DsChip _chipOf(WidgetTester tester, String id) => tester.widget<DsChip>(
    find.descendant(of: _rowOf(id), matching: find.byType(DsChip)));

SignalTile _tileOf(WidgetTester tester, String id) => tester.widget<SignalTile>(
    find.descendant(of: _rowOf(id), matching: find.byType(SignalTile)));

SignalBand _band(WidgetTester tester) =>
    tester.widget<SignalBand>(find.byType(SignalBand));

DecisionDock _dock(WidgetTester tester) =>
    tester.widget<DecisionDock>(find.byType(DecisionDock));

Color? _colorOf(WidgetTester tester, Finder text) =>
    tester.widget<Text>(text).style?.color;

/// Boxes painted in [color] (the fill of a button, a wash, a sweep).
Finder _fills(Color color) => find.byWidgetPredicate((w) {
      if (w is ColoredBox) return w.color == color;
      if (w is DecoratedBox) {
        final d = w.decoration;
        return d is BoxDecoration && d.color == color;
      }
      return false;
    }, description: 'a box filled with $color');

/// The finders appear one under the other, in this order.
void _expectTopDown(WidgetTester tester, Map<String, Finder> parts) {
  double? last;
  String? lastName;
  parts.forEach((name, finder) {
    expect(finder, findsOneWidget, reason: name);
    final top = tester.getTopLeft(finder).dy;
    if (last != null) {
      expect(top, greaterThan(last!), reason: '$name is under $lastName');
    }
    last = top;
    lastName = name;
  });
}

/// Records the haptics the app asks for (the argument of
/// `HapticFeedback.vibrate`; null = the plain error buzz).
List<String?> _recordHaptics(WidgetTester tester) {
  final log = <String?>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      log.add(call.arguments as String?);
    }
    return null;
  });
  addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return log;
}

/// Records the URLs handed to the system browser.
List<String> _recordLaunches(WidgetTester tester) {
  final urls = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') {
      urls.add((call.arguments as Map)['url'] as String);
    }
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return urls;
}

/// Scroll actions do not make an iOS accessibility element on their own.
const _scrollActions = <SemanticsAction>{
  SemanticsAction.scrollUp,
  SemanticsAction.scrollDown,
  SemanticsAction.scrollLeft,
  SemanticsAction.scrollRight,
};

/// Identifiers that iOS would put on a container instead of a control: the
/// node has children and is not an element itself (no label, value or
/// action), so XCUITest and Maestro get a frame to tap, not the button
/// (DUO-46; the same check as test/widgets/control_id_test.dart).
List<String> _idsOnBareContainers() {
  bool bare(SemanticsNode node) {
    if (node.isMergedIntoParent) return false;
    final data = node.getSemanticsData();
    final sendsChildren =
        node.hasChildren && !node.mergeAllDescendantsIntoThisNode;
    final isElement = data.label.isNotEmpty ||
        data.value.isNotEmpty ||
        data.hint.isNotEmpty ||
        SemanticsAction.values
            .any((a) => !_scrollActions.contains(a) && data.hasAction(a));
    return sendsChildren && !isElement;
  }

  return [
    for (final node in find.semantics
        .byPredicate((n) => n.identifier.isNotEmpty)
        .evaluate())
      if (bare(node)) node.identifier,
  ];
}

/// The semantics node the platform receives with [id].
SemanticsNode _nodeWithId(String id) {
  var node =
      find.semantics.byPredicate((n) => n.identifier == id).evaluate().single;
  while (node.isMergedIntoParent) {
    node = node.parent!;
  }
  expect(node.getSemanticsData().identifier, id);
  return node;
}

/// [id] is a control of its own: a button with a label and a tap, the size
/// of what is drawn (never a screen-sized container).
void _expectOwnControl(WidgetTester tester, String id, {String? label}) {
  expect(_idsOnBareContainers(), isNot(contains(id)), reason: id);
  final node = _nodeWithId(id);
  final data = node.getSemanticsData();
  if (label != null) expect(data.label, label, reason: id);
  expect(data.label, isNotEmpty, reason: id);
  expect(data.hasAction(SemanticsAction.tap), isTrue, reason: id);
  expect(data.flagsCollection.isButton, isTrue, reason: id);
  final drawn = tester.getSize(byId(id).first);
  expect(node.rect.width, moreOrLessEquals(drawn.width, epsilon: 0.01),
      reason: id);
  expect(node.rect.height, moreOrLessEquals(drawn.height, epsilon: 0.01),
      reason: id);
}

/// Pending requests where a chosen few refuse to be denied.
class _PickySpy extends SpyRequests {
  _PickySpy(super.items, this.failing);

  final Set<String> failing;

  @override
  Future<void> deny(AuthRequest request) async {
    if (failing.contains(request.id)) throw Exception('refused');
    return super.deny(request);
  }
}

Future<void> _openHistory(WidgetTester tester) async {
  await tapId(tester, 'btn_all_history');
  await _settle(tester);
}

/// Opens History the way "All history" does, for the frames whose list is
/// too tall for the window with the test font (the row is under the edge).
Future<void> _pushHistory(WidgetTester tester, Ui ui) async {
  ui.navigator.push(const HistoryPage());
  await _settle(tester);
}

/// Lets layout overflow pass in a test that is about something else (the
/// old tests did the same): with the test font the History detail's count
/// row is wider than its page. GAP-T5-24 is the test of that row.
void _ignoreOverflow() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
}

Finder _filter() => find.byType(DsSegmented<HistoryFilter>);

/// A segment of the History filter, by its label.
Finder _segment(String label) =>
    find.descendant(of: _filter(), matching: find.text(label));

Future<void> _pickFilter(WidgetTester tester, String label) async {
  await tester.tap(_segment(label));
  await _settle(tester);
}

/// The ⋯ of the History page: a glass circle (phone, spread) or a strip
/// item (cover).
Finder _more() => find.byWidgetPredicate(
    (w) =>
        (w is GlassCircle && w.glyph == AppGlyph.ellipsis) ||
        (w is StripItem && w.glyph == AppGlyph.ellipsis),
    description: 'the More control');

List<String> _headers(WidgetTester tester, Finder within) => tester
    .widgetList<SectionHeader>(
        find.descendant(of: within, matching: find.byType(SectionHeader)))
    .map((h) => h.text)
    .toList();

void main() {
  // ══════════════════ Requests root: three waiting (B02) ══════════════════

  group('Requests root with three waiting (B02)', () {
    testWidgets('header, pace banner, WAITING · 3 and ANSWERED · TODAY, top down',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      ui.c.read(requestsWatchProvider.notifier).state = RequestsWatch(
          lastChecked: _t0.subtract(const Duration(seconds: 12)));
      await tester.pump();

      final header = tester.widget<StatusHeader>(find.byType(StatusHeader));
      expect(header.email, kEmail);
      expect(_plain(header.watchLine),
          'Listening · vault.example.com · 12 s ago');
      expect(header.actionLabel, 'Check now');
      expect(header.state, WatchState.listening);

      expect(find.text('WAITING · 3'), findsOneWidget);
      final rows = _rows(tester);
      expect(rows.map((r) => r.title),
          ['Chrome · macOS', 'Safari · macOS', 'Firefox · Windows']);
      expect(rows.map((r) => r.identifier),
          ['request_row_0', 'request_row_1', 'request_row_2']);
      expect(rows.map((r) => r.ip),
          ['203.0.113.42', '192.0.2.50', '198.51.100.18']);
      expect(rows.map((r) => formatClock(r.left)), ['4:32', '3:05', '0:48']);
      for (final t in ['4:32', '3:05', '0:48']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }

      expect(find.text('ANSWERED · TODAY'), findsOneWidget);
      expect(
          _histRows(tester).map(
              (h) => (h.title, h.time, h.outcomeWord, h.ip, h.answerTime)),
          [
            ('Edge · Windows', '09:40', 'Denied', '198.51.100.18', '4 s'),
            ('Safari · macOS', '09:02', 'Approved', '192.0.2.50', '3 s'),
          ]);
      expect(find.text('All history'), findsOneWidget);

      _expectTopDown(tester, {
        'status header': find.byType(StatusHeader),
        'pace banner': find.byType(DsBanner),
        'WAITING header': find.text('WAITING · 3'),
        'row A': _rowOf('A'),
        'row B': _rowOf('B'),
        'row C': _rowOf('C'),
        'ANSWERED header': find.text('ANSWERED · TODAY'),
        'Edge 09:40': _histOf('h0940'),
        'Safari 09:02': _histOf('h0902'),
        'All history': byId('btn_all_history'),
      });
      // Everything sits inside the 16 pt margins (§3.5).
      for (final f in [
        find.byType(StatusHeader),
        find.byType(DsBanner),
        _rowOf('A'),
        _histOf('h0940'),
      ]) {
        expect(tester.getRect(f).left, 16);
        expect(tester.getRect(f).right, 402 - 16);
      }

      // R9 / §8.1: three waiting, nothing is picked for the user.
      expect(find.byType(VerifyView), findsNothing);
      expect(ui.nav.top, const RequestsRoot());
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('each row: signal tile, countdown, IP and the level chip (§5.10)',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      final c = _ds(tester).colors;

      // R4: a glyph tile and a word for every level.
      expect(_tileOf(tester, 'A').kind, SignalKind.caution);
      expect(_tileOf(tester, 'B').kind, SignalKind.neutral);
      expect(_tileOf(tester, 'C').kind, SignalKind.danger);
      for (final id in ['A', 'B', 'C']) {
        expect(_tileOf(tester, id).size, 36, reason: id);
        expect(
            tester.getSize(find.descendant(
                of: _rowOf(id), matching: find.byType(SignalTile))),
            const Size(36, 36));
      }
      expect((_chipOf(tester, 'A').kind, _chipOf(tester, 'A').text),
          (ChipKind.newIp, 'New IP'));
      expect((_chipOf(tester, 'B').kind, _chipOf(tester, 'B').text),
          (ChipKind.seenBefore, 'Seen before'));
      expect((_chipOf(tester, 'C').kind, _chipOf(tester, 'C').text),
          (ChipKind.deniedBefore, 'Denied before'));

      // §5.12: the caution and danger chips are 22 pt capsules on a wash;
      // "Seen before" is plain secondary text, no fill, no glyph.
      Finder capsule(String id) => find.descendant(
          of: find.descendant(of: _rowOf(id), matching: find.byType(DsChip)),
          matching: find.byType(Container));
      expect(tester.getSize(capsule('A')).height, 22);
      expect((tester.widget<Container>(capsule('A')).decoration! as BoxDecoration).color,
          c.cautionWash);
      expect((tester.widget<Container>(capsule('C')).decoration! as BoxDecoration).color,
          c.dangerWash);
      expect(_colorOf(tester, find.text('New IP')), c.caution);
      expect(_colorOf(tester, find.text('Denied before')), c.danger);
      expect(capsule('B'), findsNothing);
      expect(_colorOf(tester, find.text('Seen before')), c.label2);

      // Under 1:00 the digits turn caution (§5.4); above they are label.
      expect(_colorOf(tester, find.text('0:48')), c.caution);
      expect(_colorOf(tester, find.text('4:32')), c.label);
      expect(_colorOf(tester, find.text('3:05')), c.label);

      // 72 pt rows (C's second line wraps with the test font).
      expect(tester.getSize(_rowOf('A')).height, 72);
      expect(tester.getSize(_rowOf('B')).height, 72);
      expect(tester.getSize(_rowOf('C')).height, greaterThanOrEqualTo(72));
      await finish(tester, ui);
    });

    testWidgets('rows carry no decision: no Approve, no Deny, no swipe (§1.1)',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      final c = _ds(tester).colors;
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      expect(find.byType(DecisionDock), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      // R1: nothing on the list wears the Approve fill.
      expect(_fills(c.approve), findsNothing);
      // The only buttons in the list are Check now, Deny all and the rows.
      expect(
          tester
              .widgetList<DsButton>(find.descendant(
                  of: find.byType(RequestsList),
                  matching: find.byType(DsButton)))
              .map((b) => b.label),
          ['Deny all']);

      // A swipe across a row answers nothing and removes nothing.
      await tester.drag(_rowOf('A'), const Offset(-300, 0));
      await tester.pump(const Duration(milliseconds: 500));
      expect(ui.spy.denied, isEmpty);
      expect(ui.spy.approved, isEmpty);
      expect(_rows(tester), hasLength(3));
      await finish(tester, ui);
    });

    testWidgets('a row is one button that reads device, IP, level and time left',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      final expected = {
        // §5.1: the time left is spelled out for screen readers.
        'request_row_0': 'Chrome · macOS, 203.0.113.42, New IP, '
            '4 minutes 32 seconds left',
        'request_row_1': 'Safari · macOS, 192.0.2.50, Seen before, '
            '3 minutes 5 seconds left',
        'request_row_2': 'Firefox · Windows, 198.51.100.18, Denied before, '
            '48 seconds left',
      };
      expected.forEach((id, label) {
        final node = tester.getSemantics(byId(id));
        final data = node.getSemanticsData();
        expect(node.isMergedIntoParent, isFalse, reason: id);
        expect(data.identifier, id);
        expect(data.label, label);
        expect(data.flagsCollection.isButton, isTrue, reason: id);
        expect(data.hasAction(SemanticsAction.tap), isTrue, reason: id);
      });
      // A7: the address and its trust status are read together, by one
      // node (the parts are not sent on their own).
      final line = RegExp(r'192\.0\.2\.50[\s\S]*Seen before');
      expect(
          find.semantics.byPredicate((n) =>
              !n.isMergedIntoParent && line.hasMatch(n.getSemanticsData().label)),
          findsOne);
      handle.dispose();
      await finish(tester, ui);
    });

    testWidgets('a row opens its Verify; Back returns to the list',
        (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      haptics.clear();
      await tapId(tester, 'request_row_1');
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('B')]);
      expect(find.byType(VerifyView), findsOneWidget);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      // Nothing was answered by opening it.
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      expect(ui.bio.reasons, isEmpty);

      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.top, const RequestsRoot());
      expect(_rows(tester), hasLength(3));
      await finish(tester, ui);
    });

    testWidgets('spread: the opened row is selected (wash, tint title), the '
        'others are not', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester,
          window: spread, requests: [_a(), _b(), _c()], history: _answered());
      expect(_rows(tester).where((r) => r.selected), isEmpty);

      await tapId(tester, 'request_row_1');
      await _settle(tester);
      final c = _ds(tester).colors;
      expect(_rows(tester).map((r) => r.selected), [false, true, false]);
      expect(_colorOf(tester, find.descendant(
          of: _rowOf('B'), matching: find.text('Safari · macOS'))), c.tint);
      expect(_colorOf(tester, find.descendant(
          of: _rowOf('A'), matching: find.text('Chrome · macOS'))), c.label);
      // §5.10: selectWash inset 4 inside the row.
      final wash = find.descendant(of: _rowOf('B'), matching: _fills(c.selectWash));
      expect(wash, findsOneWidget);
      expect(tester.getRect(wash), tester.getRect(_rowOf('B')).deflate(4));
      expect(
          tester.getSemantics(byId('request_row_1')).flagsCollection.isSelected,
          Tristate.isTrue);
      // The list stays; the detail replaces, never stacks.
      await tapId(tester, 'request_row_2');
      await _settle(tester);
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('C')]);
      expect(_rows(tester).map((r) => r.selected), [false, false, true]);
      handle.dispose();
      await finish(tester, ui);
    });
  });

  // ══════════════════════ ANSWERED · TODAY (§5.14) ══════════════════════

  group('ANSWERED · TODAY on the Requests root', () {
    testWidgets('the two latest answers of today, then All history',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: [
        answered('t3', ip: '192.0.2.3', ago: const Duration(minutes: 5), now: _t0),
        answered('t2', ip: '192.0.2.2', ago: const Duration(minutes: 50), now: _t0),
        answered('t1', ip: '192.0.2.1', ago: const Duration(hours: 2), now: _t0),
        answered('y1', ip: '192.0.2.9', ago: const Duration(hours: 20), now: _t0),
      ]);
      expect(find.text('ANSWERED · TODAY'), findsOneWidget);
      expect(_histRows(tester).map((h) => h.ip), ['192.0.2.3', '192.0.2.2']);
      expect(_histOf('t1'), findsNothing, reason: 'only two');
      expect(_histOf('y1'), findsNothing, reason: 'yesterday is not today');
      expect(byId('btn_all_history'), findsOneWidget);
      // The rows and "All history" share one box.
      final box = find.ancestor(
          of: byId('btn_all_history'), matching: find.byType(InsetBox));
      expect(find.descendant(of: box, matching: find.byType(HistoryRow)),
          findsNWidgets(2));
      await finish(tester, ui);
    });

    testWidgets('nothing answered today: no header, All history stays',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: [
        answered('y1', ip: '192.0.2.9', ago: const Duration(hours: 20), now: _t0),
      ]);
      expect(find.text('ANSWERED · TODAY'), findsNothing);
      expect(find.byType(HistoryRow), findsNothing);
      expect(byId('btn_all_history'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('no history at all: no answered box', (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      expect(find.text('ANSWERED · TODAY'), findsNothing);
      expect(byId('btn_all_history'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('midnight: an answer of 23:59 is not "today" at 00:01',
        (tester) async {
      final clock = _Clock()..now = DateTime(2026, 12, 18, 0, 1);
      final ui = await _pump(tester, clock: clock, requests: const [], history: [
        answered('late',
            ip: '192.0.2.9', ago: const Duration(minutes: 2), now: clock.now),
      ]);
      expect(find.text('ANSWERED · TODAY'), findsNothing);
      expect(_histOf('late'), findsNothing);
      expect(byId('btn_all_history'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('an answered row opens its detail over the History list',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await tester.tap(_histOf('h0940'));
      await _settle(tester);
      expect(ui.nav.stack, [
        const RequestsRoot(),
        const HistoryPage(),
        const HistoryDetailPage('h0940'),
      ]);
      expect(find.byType(HistoryDetail), findsOneWidget);
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.top, const HistoryPage());
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.top, const RequestsRoot());
      await finish(tester, ui);
    });

    testWidgets('All history opens History; a fresh answer leads the box (B48)',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b()], history: _answered());
      await tapId(tester, 'btn_all_history');
      await _settle(tester);
      expect(ui.nav.stack, [const RequestsRoot(), const HistoryPage()]);
      expect(find.byType(HistoryList), findsOneWidget);
      await tapId(tester, 'btn_back');
      await _settle(tester);

      // Denying A puts "Chrome · macOS · Denied" first under ANSWERED · TODAY.
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await tapId(tester, 'btn_back_to_requests');
      await _settle(tester);
      expect(ui.nav.top, const RequestsRoot());
      final first = _histRows(tester).first;
      expect((first.title, first.outcomeWord, first.ip),
          ('Chrome · macOS', 'Denied', '203.0.113.42'));
      expect(first.time, '09:41');
      expect(find.text('WAITING · 1'), findsOneWidget);
      await finish(tester, ui);
    });
  });

  // ═════════════════════════ All clear (B03) ═════════════════════════

  group('Requests root, all clear (B03)', () {
    testWidgets('status face with the weekly line; answered below; no badge',
        (tester) async {
      final ui = await _pump(tester, requests: const [], history: _answered());
      final face = tester.widget<StatusFace>(find.byType(StatusFace));
      expect(face.title, 'No sign-in requests');
      expect(face.subtitle,
          'Start “Log in with device” on the other device. It appears here.');
      expect(face.footnote, 'Last 7 days · 2 approved · 1 denied · 1 expired');
      final tile = face.tile as SignalTile;
      expect((tile.kind, tile.size), (SignalKind.neutral, 48.0));
      expect(byId('verify_empty'), findsOneWidget);
      for (final t in [face.title, face.subtitle!, face.footnote!]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }

      // §5.23 / §11 Δ11: leading-aligned at the content's left, in the
      // upper third; never centred.
      final tileRect = tester.getRect(find.descendant(
          of: find.byType(StatusFace), matching: find.byType(SignalTile)));
      expect(tileRect.left, 16);
      expect(tileRect.size, const Size(48, 48));
      expect(tileRect.top, lessThan(874 / 3));
      expect(tester.getTopLeft(find.text(face.title)).dx, 16);
      expect(tester.getTopLeft(find.text(face.footnote!)).dx, 16);

      expect(find.textContaining('WAITING'), findsNothing);
      expect(find.byType(RequestRow), findsNothing);
      expect(find.byType(DsBanner), findsNothing);
      expect(find.byType(DsBadge), findsNothing);
      _expectTopDown(tester, {
        'status header': find.byType(StatusHeader),
        'face': find.byType(StatusFace),
        'ANSWERED header': find.text('ANSWERED · TODAY'),
        'Edge 09:40': _histOf('h0940'),
        'Safari 09:02': _histOf('h0902'),
        'All history': byId('btn_all_history'),
      });
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final (w, gap) in [(phone, 40.0), (cover, 32.0)]) {
      testWidgets(
          '$w: the face starts $gap below the status header '
          '(B03 106 → 146, B33 56 → 88)', (tester) async {
        final ui = await _pump(tester,
            window: w, requests: const [], history: _answered());
        final header = tester.getRect(find.byType(StatusHeader));
        final tile = tester.getRect(find.descendant(
            of: find.byType(StatusFace), matching: find.byType(SignalTile)));
        expect(tile.top - header.bottom, closeTo(gap, 0.01));
        await finish(tester, ui);
      });
    }

    testWidgets('the weekly line counts seven days and hides when they are empty',
        (tester) async {
      final ui = await _pump(tester, requests: const [], history: [
        answered('old', ago: const Duration(days: 7, minutes: 1), now: _t0),
      ]);
      expect(tester.widget<StatusFace>(find.byType(StatusFace)).footnote, isNull);
      expect(find.textContaining('Last 7 days'), findsNothing);

      await ui.c.read(historyProvider.notifier).add(answered('edge',
          approved: false, ago: const Duration(days: 6, hours: 23), now: _t0));
      await tester.pump();
      expect(tester.widget<StatusFace>(find.byType(StatusFace)).footnote,
          'Last 7 days · 0 approved · 1 denied · 0 expired');
      await finish(tester, ui);
    });

    testWidgets('no history: the face alone, no weekly line, no answered box',
        (tester) async {
      final ui = await _pump(tester, requests: const []);
      final face = tester.widget<StatusFace>(find.byType(StatusFace));
      expect(face.title, en.reqEmptyTitle);
      expect(face.footnote, isNull);
      expect(byId('btn_all_history'), findsNothing);
      expect(find.byType(DsBadge), findsNothing);
      await finish(tester, ui);
    });

    // Old "empty states: on the screen centre" — the face is now leading in
    // every frame (§5.23: never centred on the inner display).
    for (final (w, margin) in [
      (phone, 16.0),
      (cover, 16.0),
      (spread, 20.0),
      (stand, 24.0),
      (desk, 24.0),
    ]) {
      testWidgets('$w: the all-clear face starts at the content margin',
          (tester) async {
        final ui = await _pump(tester, window: w, requests: const []);
        final title = find.text(en.reqEmptyTitle);
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(title).dx, margin);
        final face =
            find.ancestor(of: title, matching: find.byType(StatusFace));
        final tile = tester.getRect(
            find.descendant(of: face, matching: find.byType(SignalTile)));
        expect(tile.left, margin);
        expect(tile.size, const Size(48, 48));
        // Leading, in the upper third: not centred on the window.
        expect(tile.center.dx, lessThan(w.size.width / 4));
        expect(tile.top, lessThan(w.size.height / 3));
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('spread: the right page listens (§8.1), nothing to decide',
        (tester) async {
      final ui = await _pump(tester, window: spread, requests: const []);
      final listening = find.text(en.reqListeningTitle);
      expect(listening, findsOneWidget);
      // On the right page, clear of the fold band (R8).
      expect(tester.getTopLeft(listening).dx, greaterThan(495.5));
      expect(find.byType(VerifyView), findsNothing);
      expect(byId('btn_approve'), findsNothing);
      await finish(tester, ui);
    });

    // One waiting, none chosen: the right page says to choose it, as the
    // Stand does ("Choose a request below"). Never "Listening" beside a
    // waiting row, and the request does not open itself (RD-49).
    void expectChooseOne(WidgetTester tester, Ui ui) {
      final g = FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));
      final choose = find.text(en.reqChooseTitle);
      expect(choose, findsOneWidget);
      expect(tester.getRect(choose).left, greaterThanOrEqualTo(g.fold!.right));
      expect(g.right!.contains(tester.getCenter(choose)), isTrue);
      final face = find.ancestor(of: choose, matching: find.byType(StatusFace));
      expect(tester.widget<StatusFace>(face).subtitle, isNull);
      expect(
          tester
              .widget<SignalTile>(
                  find.descendant(of: face, matching: find.byType(SignalTile)))
              .kind,
          SignalKind.caution);
      expect(find.text(en.reqListeningTitle), findsNothing);
      expect(find.text(en.reqEmptyBody), findsNothing);
      expect(find.byType(VerifyView), findsNothing);
      expect(byId('btn_approve'), findsNothing);
      expect(ui.nav.top, const RequestsRoot());
      expect(_rows(tester).single.selected, isFalse);
    }

    testWidgets('spread: one request arrives; the right page says to choose it',
        (tester) async {
      final ui = await _pump(tester, window: spread, requests: const []);
      expect(find.text(en.reqListeningTitle), findsOneWidget);
      ui.spy.setItems([_a()]);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expectChooseOne(tester, ui);
      expect(ui.spy.approved, isEmpty);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('spread: Requests again from Verify with one waiting: choose '
        'it, not Listening', (tester) async {
      final ui = await _pump(tester, window: spread, requests: [_a()]);
      await _open(tester, 0);
      expect(ui.nav.top, const VerifyPage('A'));
      expect(find.byType(VerifyView), findsOneWidget);
      await tapId(tester, 'tab_vault');
      await _settle(tester);
      expectChooseOne(tester, ui);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('B51: Stand shows the watch line, Check now and the weekly line',
        (tester) async {
      final ui = await _pump(tester,
          window: stand, requests: const [], history: _answered());
      ui.c.read(requestsWatchProvider.notifier).state = RequestsWatch(
          lastChecked: _t0.subtract(const Duration(seconds: 12)));
      await tester.pump();
      // Read zone (top half): face, watch line with Check now, weekly line.
      // No account line on the Stand: the watch line names the host (§6,
      // board B51); only the spread's header drops it (§9.6).
      final watch = _text('Listening · vault.example.com · 12 s ago');
      expect(watch, findsOneWidget);
      expect(tester.getRect(watch).bottom, lessThan(455.5));
      expect(byId('btn_refresh'), findsOneWidget);
      expect(tester.getRect(byId('btn_refresh')).bottom, lessThan(455.5));
      final weekly =
          find.text('Last 7 days · 2 approved · 1 denied · 1 expired');
      expect(weekly, findsOneWidget);
      expect(tester.getRect(weekly).bottom, lessThan(455.5));
      await tapId(tester, 'btn_refresh');
      expect(ui.spy.refreshes, 1);
      // Decide zone: today, yesterday, then All history in its own box.
      _expectTopDown(tester, {
        'ANSWERED · TODAY': find.text('ANSWERED · TODAY'),
        'Edge 09:40': _histOf('h0940'),
        'YESTERDAY': find.text('YESTERDAY'),
        'iPhone 18:21': _histOf('h1821'),
        'All history': byId('btn_all_history'),
      });
      await finish(tester, ui);
    });
  });

  // ═══════════════════════ Status header (§5.13) ═══════════════════════

  group('status header (§5.13)', () {
    testWidgets('Listening · host · ago; the age follows the clock',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester, clock: clock, requests: [_a()]);
      ui.c.read(requestsWatchProvider.notifier).state =
          RequestsWatch(lastChecked: _t0);
      await tester.pump();
      StatusHeader header() =>
          tester.widget<StatusHeader>(find.byType(StatusHeader));
      expect(_plain(header().watchLine),
          'Listening · vault.example.com · just now');
      expect(header().state, WatchState.listening);
      // The host is an LTR isolate inside the sentence (§3.4).
      expect(header().watchLine, contains('\u2066vault.example.com\u2069'));

      await clock.advance(tester, const Duration(seconds: 12));
      expect(_plain(header().watchLine),
          'Listening · vault.example.com · 12 s ago');
      await clock.advance(tester, const Duration(seconds: 110));
      expect(_plain(header().watchLine),
          'Listening · vault.example.com · 2 min ago');
      expect(_text('Listening · vault.example.com · 2 min ago'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('Check now asks the server once per tap', (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      expect(find.text('Check now'), findsWidgets);
      expect(ui.spy.refreshes, 0);
      await tapId(tester, 'btn_refresh');
      expect(ui.spy.refreshes, 1);
      await tapId(tester, 'btn_refresh');
      expect(ui.spy.refreshes, 2);
      // A check answers nothing and moves nothing.
      expect(ui.nav.top, const RequestsRoot());
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('offline: caution line "last checked", Check now becomes Try again',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      ui.c.read(requestsWatchProvider.notifier).state = RequestsWatch(
          lastChecked: _t0.subtract(const Duration(minutes: 2, seconds: 5)),
          offline: true);
      await tester.pump();
      final c = _ds(tester).colors;
      final header = tester.widget<StatusHeader>(find.byType(StatusHeader));
      expect(header.state, WatchState.offline);
      expect(header.watchLine, 'Offline · last checked 2 min ago');
      expect(header.actionLabel, 'Try again');
      expect(_colorOf(tester, find.text('Offline · last checked 2 min ago')),
          c.caution);
      expect(find.text('Check now'), findsNothing);
      await tapId(tester, 'btn_refresh');
      expect(ui.spy.refreshes, 1);
      // The waiting rows stay while offline.
      expect(_rows(tester), hasLength(1));
      await finish(tester, ui);
    });

    testWidgets('the first check: a spinner and "Checking…"', (tester) async {
      final ui = await _pump(tester, requests: const []);
      ui.c.read(requestsWatchProvider.notifier).state =
          const RequestsWatch(checking: true);
      await tester.pump();
      final header = tester.widget<StatusHeader>(find.byType(StatusHeader));
      expect(header.state, WatchState.checking);
      expect(header.watchLine, 'Checking…');
      expect(
          find.descendant(
              of: find.byType(StatusHeader), matching: find.byType(DsSpinner)),
          findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('spread: title, account line, watch line and Check now',
        (tester) async {
      final ui = await _pump(tester, window: spread, requests: [_a(), _b()]);
      ui.c.read(requestsWatchProvider.notifier).state = RequestsWatch(
          lastChecked: _t0.subtract(const Duration(seconds: 12)));
      await tester.pump();
      // Each page has its own header; the list's sits on the left page.
      final title = find.descendant(
          of: find.byType(RequestsList), matching: find.text('Requests'));
      expect(title, findsOneWidget);
      expect(tester.getTopLeft(title).dx, 20);
      final account = _text('$kEmail · vault.example.com');
      // §9.6 / B41: the host is on the account line; the watch line says
      // "Listening · checked 12 s ago".
      final watch = _text('Listening · checked 12 s ago');
      _expectTopDown(tester, {
        'title': title,
        'account': account,
        'watch line': watch,
        'pace banner': find.byType(DsBanner),
      });
      expect(tester.getRect(byId('btn_refresh')).right, lessThanOrEqualTo(455.5));
      await tapId(tester, 'btn_refresh');
      expect(ui.spy.refreshes, 1);
      await finish(tester, ui);
    });

    testWidgets('no DEMO pill outside a demo build', (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      expect(tester.widget<StatusHeader>(find.byType(StatusHeader)).demoLabel,
          isNull);
      expect(find.text('DEMO'), findsNothing);
      expect(byId('btn_add_demo'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('offline before the first successful check does not claim one',
        (tester) async {
      final ui = await _pump(tester, requests: const []);
      ui.c.read(requestsWatchProvider.notifier).state =
          const RequestsWatch(offline: true);
      await tester.pump();
      final header = tester.widget<StatusHeader>(find.byType(StatusHeader));
      expect(header.state, WatchState.offline);
      expect(header.actionLabel, 'Try again');
      expect(header.watchLine, isNot(contains(en.reqAgoNow)));
      await finish(tester, ui);
    });
  });

  // ═══════════════════════════ Banners (§5.3) ═══════════════════════════

  group('banners on the Requests root (§5.3, §3.2)', () {
    List<HistoryEntry> threeDenials() => [
          for (final (i, minutes) in const [1, 4, 9].indexed)
            answered('deny$i',
                ip: '198.51.100.${40 + i}',
                approved: false,
                ago: Duration(minutes: minutes),
                now: _t0),
        ];

    DsBanner banner(WidgetTester tester, BannerKind kind) =>
        tester.widget<DsBanner>(find.byWidgetPredicate(
            (w) => w is DsBanner && w.kind == kind));

    Finder bannerOf(BannerKind kind) =>
        find.byWidgetPredicate((w) => w is DsBanner && w.kind == kind);

    testWidgets('pace: 2+ waiting, the count in words, inline Deny all',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b(), _c()]);
      final c = _ds(tester).colors;
      expect(banner(tester, BannerKind.pace).text,
          '3 requests at once — only one can be yours');
      final box = bannerOf(BannerKind.pace);
      // cautionWash box, radius 16, at least 56 tall, pace tile 28.
      expect(tester.widget<ClipRRect>(find.descendant(
              of: box, matching: find.byType(ClipRRect))).borderRadius,
          DsRadius.boxAll);
      expect(find.descendant(of: box, matching: _fills(c.cautionWash)),
          findsOneWidget);
      expect(tester.getSize(box).height, greaterThanOrEqualTo(56));
      final tile = tester.widget<SignalTile>(
          find.descendant(of: box, matching: find.byType(SignalTile)));
      expect((tile.kind, tile.size), (SignalKind.pace, 28.0));
      // Deny all: an inline capsule on `page` with danger text (R14), a
      // 44 pt target.
      final denyAll = find.descendant(of: box, matching: find.byType(DsButton));
      final button = tester.widget<DsButton>(denyAll);
      expect(button.label, 'Deny all');
      expect(button.kind, DsButtonKind.inline);
      expect(button.semanticsIdentifier, 'btn_deny_all');
      expect(find.descendant(of: denyAll, matching: _fills(c.page)),
          findsOneWidget);
      expect(find.descendant(of: denyAll, matching: _fills(c.control)),
          findsNothing);
      expect(_colorOf(tester, find.text('Deny all')), c.danger);
      expect(tester.getSize(denyAll).height, greaterThanOrEqualTo(44));
      expect(
          tester.getSize(find.descendant(of: denyAll, matching: _fills(c.page))).height,
          36);
      await finish(tester, ui);
    });

    testWidgets('pace follows the list: gone under two, back at two',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b()]);
      expect(banner(tester, BannerKind.pace).text,
          '2 requests at once — only one can be yours');
      ui.spy.setItems([_b()]);
      await tester.pump();
      expect(bannerOf(BannerKind.pace), findsNothing);
      expect(byId('btn_deny_all'), findsNothing);
      ui.spy.setItems(const []);
      await tester.pump();
      expect(find.byType(DsBanner), findsNothing);
      ui.spy.setItems([_a(), _b(), _c()]);
      await tester.pump();
      expect(banner(tester, BannerKind.pace).text,
          '3 requests at once — only one can be yours');
      await finish(tester, ui);
    });

    testWidgets('account: three denials in ten minutes, Secure › opens the sheet',
        (tester) async {
      final ui =
          await _pump(tester, requests: [_a()], history: threeDenials());
      final c = _ds(tester).colors;
      final account = banner(tester, BannerKind.account);
      expect(account.text, 'Someone may be trying to get in');
      expect(account.detail, contains('3'));
      expect(account.detail, contains('10'));
      final box = bannerOf(BannerKind.account);
      expect(find.descendant(of: box, matching: _fills(c.dangerWash)),
          findsOneWidget);
      final tile = tester.widget<SignalTile>(
          find.descendant(of: box, matching: find.byType(SignalTile)));
      expect((tile.kind, tile.size), (SignalKind.danger, 28.0));
      // The banner is above the list of waiting requests.
      _expectTopDown(tester, {
        'account banner': box,
        'WAITING': find.text('WAITING · 1'),
      });
      // "Secure ›": label-coloured text, a 44 pt target, opens the sheet.
      final secure = find.text('Secure ›');
      expect(_colorOf(tester, secure), c.label);
      expect(
          tester.getSize(find.ancestor(of: secure, matching: find.byType(ConstrainedBox)).first).height,
          greaterThanOrEqualTo(44));
      await tester.tap(secure);
      await _settle(tester);
      expect(find.text('Secure your account'), findsOneWidget);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      expect(find.text('Secure your account'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('account: what does not make three recent denials',
        (tester) async {
      // Two denials, one 11 minutes old, an expiry, an approval.
      final ui = await _pump(tester, requests: [_a()], history: [
        answered('d1', approved: false, ago: const Duration(minutes: 1), now: _t0),
        answered('d2', approved: false, ago: const Duration(minutes: 9), now: _t0),
        answered('old', approved: false, ago: const Duration(minutes: 11), now: _t0),
        answered('exp',
            approved: false, expired: true, ago: const Duration(minutes: 2), now: _t0),
        answered('ok', ago: const Duration(minutes: 3), now: _t0),
      ]);
      expect(bannerOf(BannerKind.account), findsNothing);

      // The third denial inside the window raises it at once.
      await ui.c.read(historyProvider.notifier).add(answered('d3',
          approved: false, ago: const Duration(minutes: 5), now: _t0));
      await tester.pump();
      expect(bannerOf(BannerKind.account), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('account and pace show together, both above WAITING',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b()], history: threeDenials());
      expect(bannerOf(BannerKind.account), findsOneWidget);
      expect(bannerOf(BannerKind.pace), findsOneWidget);
      final waiting = tester.getTopLeft(find.text('WAITING · 2')).dy;
      expect(tester.getRect(bannerOf(BannerKind.account)).bottom,
          lessThan(waiting));
      expect(tester.getRect(bannerOf(BannerKind.pace)).bottom,
          lessThan(waiting));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('account detail is the copy of §5.3', (tester) async {
      final ui =
          await _pump(tester, requests: [_a()], history: threeDenials());
      expect(banner(tester, BannerKind.account).detail,
          '3 requests denied in 10 minutes.');
      await finish(tester, ui);
    });

    testWidgets('account: the banner leaves when the ten minutes have passed',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester,
          clock: clock, requests: [_known()], history: [
        ...threeDenials(),
        ..._knownHistory(),
      ]);
      expect(bannerOf(BannerKind.account), findsOneWidget);
      // The oldest of the three is 9 minutes old: two more minutes end it.
      await clock.advance(tester, const Duration(minutes: 2));
      expect(bannerOf(BannerKind.account), findsNothing);
      // …and with it the extra friction (§3.2: "while shown").
      await _open(tester, 0);
      expect(find.byType(TypeWordField), findsNothing);
      await finish(tester, ui);
    });
  });

  // ══════════════ Friction follows risk (§3.2, RD-23) ══════════════

  group('who must type a word (§3.2, RD-23)', () {
    testWidgets('a single request from a seen IP: no field, Approve ready',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      expect(find.byType(TypeWordField), findsNothing);
      expect(find.byType(PaceStrip), findsNothing);
      expect(_dock(tester).state, DockState.ready);
      expect(tester.widget<PhraseWells>(find.byType(PhraseWells)).maskedIndex,
          isNull);
      await finish(tester, ui);
    });

    for (final (name, ip, history) in [
      ('a new IP', '203.0.113.42', <HistoryEntry>[]),
      (
        'an IP denied before',
        '198.51.100.18',
        [answered('d', ip: '198.51.100.18', approved: false, now: _t0)]
      ),
      (
        'an internal IP',
        '10.0.0.7',
        [answered('lan', ip: '10.0.0.7', now: _t0)]
      ),
      ('no IP', '', [answered('none', ip: '', now: _t0)]),
    ]) {
      testWidgets('$name: one well is masked and Approve is locked',
          (tester) async {
        final ui = await _pump(tester,
            requests: [pendingRequest('r1', ip: ip, now: _t0)],
            history: history,
            words: {'r1': 3});
        await _open(tester, 0);
        expect(find.byType(TypeWordField), findsOneWidget);
        expect(_dock(tester).state, DockState.locked);
        expect(tester.widget<PhraseWells>(find.byType(PhraseWells)).maskedIndex,
            2);
        // The hidden word is not on screen.
        expect(find.text('charlie'), findsNothing);
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);
        await finish(tester, ui);
      });
    }

    testWidgets('two at once: every request asks, seen IP or not',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known(id: 'r1'), _known(id: 'r2')],
          history: _knownHistory());
      await _open(tester, 1);
      expect(find.byType(TypeWordField), findsOneWidget);
      // §5.2 / §6: "1 of N at once" for every request (B C-board too).
      expect(tester.widget<PaceStrip>(find.byType(PaceStrip)).text,
          '1 of 2 at once — only one can be yours');
      expect(_dock(tester).state, DockState.locked);
      // The band still shows the IP level: both signals stay visible.
      expect(_band(tester).word, 'Seen before');
      await finish(tester, ui);
    });

    testWidgets('while the account alert shows, a seen IP asks too',
        (tester) async {
      final ui = await _pump(tester, requests: [_known()], history: [
        for (final m in const [1, 4, 9])
          answered('deny$m',
              ip: '198.51.100.$m',
              approved: false,
              ago: Duration(minutes: m),
              now: _t0),
        ..._knownHistory(),
      ]);
      await _open(tester, 0);
      expect(_band(tester).word, 'Seen before');
      expect(find.byType(TypeWordField), findsOneWidget);
      expect(_dock(tester).state, DockState.locked);
      await finish(tester, ui);
    });

    testWidgets('a second request arrives while Verify is open: the pace strip '
        'and the field appear, Approve disarms, nothing moves', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      expect(_dock(tester).state, DockState.ready);
      haptics.clear();

      ui.spy.setItems([_a(), _known()]);
      await tester.pump();
      // §5.2 / §6: "1 of N at once" for every request (B C-board too).
      expect(tester.widget<PaceStrip>(find.byType(PaceStrip)).text,
          '1 of 2 at once — only one can be yours');
      expect(find.byType(TypeWordField), findsOneWidget);
      expect(_dock(tester).state, isNot(DockState.ready));
      // A tap aimed at the old, ready Approve sends nothing.
      await tapId(tester, 'btn_approve');
      await tester.pump(const Duration(milliseconds: 700));
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      // No haptic, no navigation (§8.3).
      expect(haptics, isEmpty);
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('r1')]);
      await finish(tester, ui);
    });
  });

  // ═══════════ Risk levels in the rows (§3.2, RD-20, RD-21, A7) ═══════════

  group('risk level of a row (§3.2)', () {
    testWidgets('seen, new, denied, only-expired, no IP and internal IPs',
        (tester) async {
      final requests = [
        pendingRequest('seen', ip: '192.0.2.50', now: _t0),
        pendingRequest('new', ip: '203.0.113.42', now: _t0),
        pendingRequest('denied', ip: '198.51.100.18', now: _t0),
        pendingRequest('expiredOnly', ip: '203.0.113.9', now: _t0),
        pendingRequest('blank', ip: '   ', now: _t0),
        pendingRequest('lan', ip: '10.0.0.7', now: _t0),
        pendingRequest('wifi', ip: '192.168.1.20', now: _t0),
        pendingRequest('v6', ip: '2001:DB8::1', now: _t0),
      ];
      final history = [
        answered('h1', ip: '192.0.2.50', now: _t0),
        // One deny makes it L2, whatever was approved around it.
        answered('h2', ip: '198.51.100.18', now: _t0),
        answered('h3', ip: '198.51.100.18', approved: false, now: _t0),
        answered('h4', ip: '198.51.100.18', now: _t0),
        answered('h5',
            ip: '203.0.113.9', approved: false, expired: true, now: _t0),
        // R5: a blank or non-public IP never earns trust or blame.
        answered('h6', ip: '', now: _t0),
        answered('h7', ip: '   ', now: _t0),
        answered('h8', ip: '10.0.0.7', now: _t0),
        answered('h9', ip: '192.168.1.20', approved: false, now: _t0),
        // Matching ignores case and spaces.
        answered('h10', ip: ' 2001:db8::1 ', now: _t0),
      ];
      final ui = await _pump(tester,
          window: _tallPhone, requests: requests, history: history);
      final unknown = en.chipUnknownIp;
      final expected = {
        'seen': (SignalKind.neutral, ChipKind.seenBefore, 'Seen before', '192.0.2.50'),
        'new': (SignalKind.caution, ChipKind.newIp, 'New IP', '203.0.113.42'),
        'denied': (SignalKind.danger, ChipKind.deniedBefore, 'Denied before', '198.51.100.18'),
        'expiredOnly': (SignalKind.caution, ChipKind.newIp, 'New IP', '203.0.113.9'),
        'blank': (SignalKind.caution, ChipKind.newIp, unknown, '—'),
        'lan': (SignalKind.caution, ChipKind.newIp, unknown, '10.0.0.7'),
        'wifi': (SignalKind.caution, ChipKind.newIp, unknown, '192.168.1.20'),
        'v6': (SignalKind.neutral, ChipKind.seenBefore, 'Seen before', '2001:DB8::1'),
      };
      expected.forEach((id, e) {
        final row = tester.widget<RequestRow>(_rowOf(id));
        expect((row.kind, _chipOf(tester, id).kind, _chipOf(tester, id).text, row.ip), e,
            reason: id);
      });
      // Never "Seen before" or "Denied before" without a public IP.
      for (final id in ['blank', 'lan', 'wifi']) {
        expect(_chipOf(tester, id).text, isNot('Seen before'), reason: id);
        expect(_chipOf(tester, id).text, isNot('Denied before'), reason: id);
        expect(_chipOf(tester, id).text, isNot('New IP'), reason: id);
      }
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('no green before a decision (§1.5, R6)', (tester) async {
      for (final brightness in Brightness.values) {
        final ui = await _pump(tester,
            brightness: brightness,
            requests: [_a(), _b(), _c()],
            history: _answered());
        final c = _ds(tester).colors;
        final waiting = find.ancestor(of: _rowOf('B'), matching: find.byType(InsetBox));
        // The seen-before tile is the neutral one, not a success colour.
        final seen = tester.widget<SignalTile>(
            find.descendant(of: _rowOf('B'), matching: find.byType(SignalTile)));
        expect(seen.kind, SignalKind.neutral);
        expect(_ds(tester).tile(seen.kind).fill, isNot(c.success));
        expect(find.descendant(of: waiting, matching: _fills(c.success)),
            findsNothing);
        expect(find.descendant(of: waiting, matching: _fills(c.successWash)),
            findsNothing);
        for (final text in tester.widgetList<Text>(
            find.descendant(of: waiting, matching: find.byType(Text)))) {
          expect(text.style?.color, isNot(c.success), reason: '${text.data}');
        }
        // Green is for outcomes: the approved row under ANSWERED · TODAY.
        expect(_colorOf(tester, find.text('Approved')), c.success);
        await finish(tester, ui);
      }
    });

    testWidgets('the level changes with history, without a new list',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      expect(_chipOf(tester, 'A').text, 'New IP');
      await ui.c
          .read(historyProvider.notifier)
          .add(answered('ok', ip: '203.0.113.42', now: _t0));
      await tester.pump();
      expect(_chipOf(tester, 'A').text, 'Seen before');
      expect(_tileOf(tester, 'A').kind, SignalKind.neutral);
      await ui.c.read(historyProvider.notifier).add(
          answered('no', ip: '203.0.113.42', approved: false, now: _t0));
      await tester.pump();
      expect(_chipOf(tester, 'A').text, 'Denied before');
      expect(_tileOf(tester, 'A').kind, SignalKind.danger);
      await finish(tester, ui);
    });

    testWidgets('Verify opens with the same level, reason and timer as the row',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      final expected = [
        (BandLevel.newIp, 'New IP', 'First sign-in from this IP', '4:32'),
        (BandLevel.seenBefore, 'Seen before', en.bandSeenReasonN(1), '3:05'),
        (
          BandLevel.deniedBefore,
          'Denied here before',
          'You denied it today at 09:40',
          '0:48'
        ),
      ];
      for (final (i, e) in expected.indexed) {
        await tapId(tester, 'request_row_$i');
        await _settle(tester);
        final band = _band(tester);
        expect((band.level, band.word, band.reason, formatClock(band.left!)), e);
        await tapId(tester, 'btn_back');
        await _settle(tester);
      }
      await finish(tester, ui);
    });
  });

  // ═══════════════ Countdown (F5; §5.4, §5.10) ═══════════════

  group('countdown of a waiting request (F5)', () {
    testWidgets('five minutes from creation, ticking every second',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester,
          clock: clock, requests: [_known()], history: _knownHistory());
      expect(find.text('4:50'), findsOneWidget);
      await clock.advance(tester, const Duration(seconds: 1));
      expect(find.text('4:49'), findsOneWidget);
      await clock.advance(tester, const Duration(seconds: 49));
      expect(find.text('4:00'), findsOneWidget);
      expect(find.text('4:50'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('the countdown uses the server clock', (tester) async {
      // Created a minute ago by the phone's clock; the server's clock runs
      // two minutes ahead: three minutes are gone.
      final request = AuthRequest(
        id: 'r1',
        publicKey: 'test-public-key',
        requestDeviceType: 'Chrome',
        requestIpAddress: '192.0.2.50',
        creationDate: _t0.subtract(const Duration(minutes: 1)),
        fingerprint: 'alpha-bravo-charlie-delta-echo',
        serverClockOffset: const Duration(minutes: 2),
      );
      final ui = await _pump(tester,
          requests: [request], history: _knownHistory());
      expect(find.text('2:00'), findsOneWidget);
      await _open(tester, 0);
      expect(formatClock(_band(tester).left!), '2:00');
      await finish(tester, ui);
    });

    testWidgets('under a minute the ring and digits turn caution',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester,
          clock: clock,
          requests: [_known(left: const Duration(minutes: 1))],
          history: _knownHistory());
      final c = _ds(tester).colors;
      expect(_colorOf(tester, find.text('1:00')), c.label);
      await clock.advance(tester, const Duration(seconds: 1));
      expect(_colorOf(tester, find.text('0:59')), c.caution);
      expect(c.caution, isNot(c.danger), reason: 'caution, not the old red');
      // The ring is drawn in the same colour.
      final ring = tester.widget<TimerRing>(find.descendant(
          of: _rowOf('r1'), matching: find.byType(TimerRing)));
      expect(ring.left, const Duration(seconds: 59));
      await _open(tester, 0);
      expect(
          _colorOf(tester, find.descendant(
              of: find.byType(TimerCapsule), matching: find.text('0:59'))),
          c.caution);
      await finish(tester, ui);
    });

    test('the clock reads m:ss and stops at zero', () {
      expect(formatClock(const Duration(minutes: 4, seconds: 5)), '4:05');
      expect(formatClock(const Duration(seconds: 59)), '0:59');
      expect(formatClock(Duration.zero), '0:00');
      expect(formatClock(const Duration(seconds: -3)), '0:00');
      expect(formatClock(const Duration(minutes: 5)), '5:00');
    });
  });

  // ═════════════════════════ Arrival (§8.3) ═════════════════════════

  group('a request arrives (§8.3)', () {
    Finder wash(String id) => find.descendant(
        of: _rowOf(id), matching: find.byType(FadeTransition));

    testWidgets('it enters at the top of WAITING with a 1 s highlight; the '
        'badge and the header count it; no haptic, no navigation',
        (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester, requests: [_b()], history: _answered());
      await tester.pump(const Duration(seconds: 3));
      haptics.clear();
      expect(find.text('WAITING · 1'), findsOneWidget);
      expect(find.descendant(of: find.byType(DsBadge), matching: find.text('1')),
          findsOneWidget);

      ui.spy.setItems([_a(), _b()]);
      await tester.pump();
      expect(_rows(tester).map((r) => r.title),
          ['Chrome · macOS', 'Safari · macOS']);
      expect(tester.getTopLeft(_rowOf('A')).dy,
          lessThan(tester.getTopLeft(_rowOf('B')).dy));
      expect(_rows(tester).map((r) => r.highlight), [true, false]);
      // The wash starts full and fades out within a second.
      expect(wash('A'), findsOneWidget);
      expect(wash('B'), findsNothing);
      expect(tester.widget<FadeTransition>(wash('A')).opacity.value, 1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<FadeTransition>(wash('A')).opacity.value,
          inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 600));
      expect(
          wash('A').evaluate().every(
              (e) => (e.widget as FadeTransition).opacity.value == 0),
          isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(wash('A'), findsNothing);

      expect(find.text('WAITING · 2'), findsOneWidget);
      expect(find.descendant(of: find.byType(DsBadge), matching: find.text('2')),
          findsOneWidget);
      expect(haptics, isEmpty);
      expect(ui.nav.top, const RequestsRoot());
      expect(find.byType(VerifyView), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('the first request does not open itself (RD-49)',
        (tester) async {
      final ui = await _pump(tester, requests: const []);
      await tester.pump(const Duration(seconds: 2));
      ui.spy.setItems([_a()]);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(ui.nav.top, const RequestsRoot());
      expect(find.byType(VerifyView), findsNothing);
      expect(_rows(tester).single.title, 'Chrome · macOS');
      expect(find.text(en.reqEmptyTitle), findsNothing);
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('the rows that stay do not flash again', (tester) async {
      final ui = await _pump(tester, requests: [_b(), _c()]);
      await tester.pump(const Duration(seconds: 3));
      ui.spy.setItems([_a(), _b(), _c()]);
      await tester.pump();
      expect(wash('A'), findsOneWidget);
      expect(wash('B'), findsNothing);
      expect(wash('C'), findsNothing);
      // A request that left and came back is new again.
      await tester.pump(const Duration(seconds: 3));
      ui.spy.setItems([_a(), _c()]);
      await tester.pump();
      ui.spy.setItems([_a(), _b(), _c()]);
      await tester.pump();
      expect(wash('B'), findsOneWidget);
      expect(wash('A'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('Reduce Motion: the new row appears without the flash',
        (tester) async {
      final ui = await _pump(tester, reduceMotion: true, requests: [_b()]);
      await tester.pump(const Duration(seconds: 3));
      ui.spy.setItems([_a(), _b()]);
      await tester.pump();
      expect(_rows(tester).first.title, 'Chrome · macOS');
      expect(
          wash('A').evaluate().every(
              (e) => (e.widget as FadeTransition).opacity.value == 0),
          isTrue);
      await finish(tester, ui);
    });

    testWidgets('requests already waiting at the first load are not arrivals',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b(), _c()]);
      expect(_rows(tester).map((r) => r.highlight), [false, false, false]);
      for (final id in ['A', 'B', 'C']) {
        expect(wash(id), findsNothing, reason: id);
      }
      await finish(tester, ui);
    });

    testWidgets('the new row grows in over 250 ms (§3.8)', (tester) async {
      final ui = await _pump(tester, requests: [_b()]);
      await tester.pump(const Duration(seconds: 3));
      ui.spy.setItems([_a(), _b()]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSize(_rowOf('A')).height, inExclusiveRange(0, 72));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(_rowOf('A')).height, 72);
      await finish(tester, ui);
    });

    testWidgets('scrolled: nothing moves, a "1 new" capsule leads to the top',
        (tester) async {
      final many = [
        for (var i = 0; i < 12; i++)
          pendingRequest('r$i', ip: '203.0.113.${10 + i}', now: _t0),
      ];
      final ui = await _pump(tester, requests: many);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(en.reqNewArrivals(1)), findsNothing);
      await tester.drag(find.byType(RequestsList), const Offset(0, -400));
      await tester.pump();
      final before = tester.getTopLeft(_rowOf('r6')).dy;

      ui.spy.setItems([_a(), ...many]);
      await _settle(tester);
      expect(tester.getTopLeft(_rowOf('r6')).dy, before,
          reason: 'nothing under the finger moves');
      final capsule = find.text(en.reqNewArrivals(1));
      expect(capsule, findsOneWidget);
      final glass = find.ancestor(of: capsule, matching: find.byType(Glass));
      expect(glass, findsOneWidget);
      expect(tester.getSize(glass).height, 36);
      // A second arrival counts up; a tap goes to the top and clears it.
      ui.spy.setItems([_c(), _a(), ...many]);
      await _settle(tester);
      expect(find.text(en.reqNewArrivals(2)), findsOneWidget);
      await tester.tap(find.text(en.reqNewArrivals(2)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_rowOf('C'), findsOneWidget);
      expect(find.text(en.reqNewArrivals(2)), findsNothing);
      await finish(tester, ui);
    });
  });

  // ════ Expiry and the missing phrase in Verify (F5, A1, A2: old card tests) ════

  group('a request that can no longer be answered (F5, A2)', () {
    testWidgets('a live request counts down and can be approved',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      expect(formatClock(_band(tester).left!), '4:50');
      expect(
          find.descendant(
              of: find.byType(TimerCapsule), matching: find.text('4:50')),
          findsOneWidget);
      expect(find.text(en.bandExpired), findsNothing);
      expect(_dock(tester).state, DockState.ready);

      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, [en.approveBiometricReason]);
      expect(ui.spy.approved, ['r1']);
      expect(_band(tester).word, 'Approved');
      // Outcome bands carry no timer.
      expect(_band(tester).left, isNull);
      await finish(tester, ui);
    });

    testWidgets('it ticks every second; when its window closes and it leaves '
        'the list there is no Approve, no Deny and nothing moves',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester,
          clock: clock,
          requests: [_known(left: const Duration(seconds: 2))],
          history: _knownHistory());
      await _open(tester, 0);
      expect(formatClock(_band(tester).left!), '0:02');
      await clock.advance(tester, const Duration(seconds: 1));
      expect(formatClock(_band(tester).left!), '0:01');
      expect(_dock(tester).state, DockState.ready);

      // The notifier sweeps it away the moment it expires.
      clock.now = clock.now.add(const Duration(seconds: 1));
      ui.spy.setItems(const []);
      await _settle(tester);
      expect(byId('verify_gone'), findsOneWidget);
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      expect(_band(tester).left, isNull);
      expect(find.byType(TimerCapsule), findsNothing);
      // R9: the view neither closes nor moves on by itself.
      await tester.pump(const Duration(seconds: 5));
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('r1')]);
      expect(find.byType(VerifyView), findsOneWidget);
      // The ticker stops once nothing counts down.
      expect(
          tester
              .widget<SecondTick>(find
                  .descendant(
                      of: find.byType(VerifyView),
                      matching: find.byType(SecondTick))
                  .first)
              .active,
          isFalse);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      expect(ui.bio.reasons, isEmpty);

      await tapId(tester, 'btn_back_to_requests');
      await _settle(tester);
      expect(ui.nav.top, const RequestsRoot());
      await finish(tester, ui);
    });

    testWidgets('an answer in flight when the window closes is not sent',
        (tester) async {
      // Touch ID is still up when the request expires and is swept.
      final gate = Completer<bool>();
      final ui = await _pump(tester,
          bio: UiBio(answer: gate),
          requests: [_known(left: const Duration(seconds: 2))],
          history: _knownHistory());
      await _open(tester, 0);
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, hasLength(1));
      ui.spy.setItems(const []);
      await tester.pump();
      gate.complete(true);
      await _settle(tester);
      expect(ui.spy.approved, isEmpty,
          reason: 'the request is re-read by id before sending');
      expect(byId('btn_approve'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('expired but still listed: the Expired band, no Approve, no Deny',
        (tester) async {
      final clock = _Clock();
      // A list nobody sweeps (the demo; the moment before the sweep).
      final ui = await _pump(tester,
          clock: clock,
          requests: [_known(left: const Duration(seconds: 2))],
          history: _knownHistory());
      await _open(tester, 0);
      expect(_dock(tester).state, DockState.ready);
      await clock.advance(tester, const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 700));

      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      final band = _band(tester);
      expect(band.level, BandLevel.gone);
      expect(band.word, 'Expired');
      expect(band.reason,
          matches(r'^Timed out at 0?9:41\. Start again on the other device\.$'));
      expect(band.left, isNull);
      // In place: it does not close, nothing was sent.
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('r1')]);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('timed out while open: the band says Expired and when',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester,
          clock: clock,
          requests: [_known(left: const Duration(seconds: 2))],
          history: _knownHistory());
      await _open(tester, 0);
      await clock.advance(tester, const Duration(seconds: 3));
      ui.spy.setItems(const []);
      await _settle(tester);
      final band = _band(tester);
      expect(band.word, 'Expired');
      expect(band.reason,
          matches(r'^Timed out at 0?9:41\. Start again on the other device\.$'));
      expect(byId('btn_approve'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('a request without a creation date is never approvable (A2)',
        (tester) async {
      final request = AuthRequest(
        id: 'r1',
        publicKey: 'test-public-key',
        requestDeviceType: 'Chrome',
        requestIpAddress: '192.0.2.50',
        creationDate: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        hasCreationDate: false,
        fingerprint: 'alpha-bravo-charlie-delta-echo',
      );
      final ui = await _pump(tester,
          requests: [request], history: _knownHistory());
      await _open(tester, 0);
      expect(byId('btn_approve'), findsNothing);
      expect(_band(tester).left, isNull, reason: 'nothing counts down');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('the count is of requests that can still be answered',
        (tester) async {
      final clock = _Clock();
      final ui = await _pump(tester, clock: clock, requests: [
        pendingRequest('soon',
            ip: '203.0.113.5', left: const Duration(seconds: 30), now: _t0),
        // Its window closed a minute ago.
        pendingRequest('gone',
            ip: '203.0.113.6', left: const Duration(minutes: -1), now: _t0),
      ]);
      Finder badge(String n) =>
          find.descendant(of: find.byType(DsBadge), matching: find.text(n));
      expect(badge('1'), findsOneWidget);
      expect(find.text('WAITING · 1'), findsOneWidget);
      expect(find.byType(DsBanner), findsNothing,
          reason: 'one answerable request is not "several at once"');

      // 31 s later nothing is left to answer; the list itself did not change.
      await clock.advance(tester, const Duration(seconds: 31));
      expect(find.byType(DsBadge), findsNothing);
      expect(find.textContaining('WAITING'), findsNothing);
      await finish(tester, ui);
    });
  });

  group('a request without a phrase (A1)', () {
    for (final (name, ip) in [
      ('a seen IP', '192.0.2.50'),
      ('a new IP', '203.0.113.42'),
    ]) {
      testWidgets('$name: it says so, Approve is off, Deny works',
          (tester) async {
        final ui = await _pump(tester,
            requests: [
              pendingRequest('r1', ip: ip, fingerprint: null, now: _t0)
            ],
            history: _knownHistory());
        await _open(tester, 0);
        final c = _ds(tester).colors;
        final notice = find.descendant(
            of: byId('text_fingerprint_unavailable'),
            matching: find.text(en.dockNoPhrase));
        expect(notice, findsOneWidget);
        expect(_colorOf(tester, notice), c.danger);
        expect(find.byType(PhraseWells), findsNothing);
        expect(find.byType(TypeWordField), findsNothing);
        final dock = _dock(tester);
        expect(dock.state, DockState.locked);
        expect(dock.copy.hint, en.dockNoPhrase);
        expect(dock.hintIsError, isTrue);
        // The locked slot: neutral fill, no Approve fill anywhere.
        expect(_fills(c.approve), findsNothing);

        await tapId(tester, 'btn_approve');
        await tester.pump(const Duration(milliseconds: 700));
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, isEmpty);
        expect(ui.bio.reasons, isEmpty);

        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, ['r1']);
        await _settle(tester);
        await tapId(tester, 'btn_deny_follow_no');
        await _settle(tester);
        await finish(tester, ui);
      });
    }

    testWidgets('nothing asks to compare words that are not there',
        (tester) async {
      final ui = await _pump(tester,
          requests: [
            pendingRequest('r1',
                ip: '192.0.2.50', fingerprint: null, now: _t0)
          ],
          history: _knownHistory());
      await _open(tester, 0);
      expect(find.text(en.dockNoPhrase), findsWidgets);
      expect(find.text(en.verifyCompareAll), findsNothing);
      await finish(tester, ui);
    });
  });

  group('the phrase in Verify (old card: word by word)', () {
    testWidgets('five numbered wells, one word each', (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      final wells = find.byType(PhraseWells);
      expect(tester.widget<PhraseWells>(wells).words,
          ['alpha', 'bravo', 'charlie', 'delta', 'echo']);
      expect(find.text(en.verifyCompareAll), findsOneWidget);
      for (final (i, word) in
          ['alpha', 'bravo', 'charlie', 'delta', 'echo'].indexed) {
        expect(find.descendant(of: wells, matching: find.text(word)),
            findsOneWidget,
            reason: word);
        expect(find.descendant(of: wells, matching: find.text('${i + 1}')),
            findsOneWidget,
            reason: 'numeral ${i + 1}');
      }
      await finish(tester, ui);
    });

    testWidgets('a risky request hides the word to type and says which',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], words: {'A': 3});
      await _open(tester, 0);
      final wells = find.byType(PhraseWells);
      for (final word in ['lantern', 'tundra', 'quartz', 'meadow']) {
        expect(find.descendant(of: wells, matching: find.text(word)),
            findsOneWidget,
            reason: word);
      }
      expect(find.text('unwrapped'), findsNothing);
      expect(find.text('Compare 4 words · type word 3 below'), findsOneWidget);
      expect(find.descendant(of: wells, matching: find.text('other screen')),
          findsOneWidget);
      expect(_dock(tester).copy.hint, 'Type word 3 to unlock Approve');
      await finish(tester, ui);
    });
  });

  // ══════════ The dock as the old card tested it (R1, R2, DUO-46) ══════════

  group('Deny and Approve in Verify (old card: look and ids)', () {
    testWidgets('normal text: Deny and Approve side by side, Approve trailing',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      final deny = tester.getRect(byId('btn_deny'));
      final approve = tester.getRect(byId('btn_approve'));
      expect(deny.center.dy, moreOrLessEquals(approve.center.dy));
      // §5.8 PH: Deny 16–195, Approve 207–386, both 50 tall, 12 apart.
      expect((deny.left, deny.right), (16.0, 195.0));
      expect((approve.left, approve.right), (207.0, 386.0));
      expect(deny.height, 50);
      expect(approve.height, 50);
      await finish(tester, ui);
    });

    testWidgets('RTL: the pair is mirrored, Approve on the left',
        (tester) async {
      final ui = await _pump(tester,
          locale: const Locale('ar'),
          requests: [_known()],
          history: _knownHistory());
      await _open(tester, 0);
      final deny = tester.getRect(byId('btn_deny'));
      final approve = tester.getRect(byId('btn_approve'));
      expect((approve.left, approve.right), (16.0, 195.0));
      expect((deny.left, deny.right), (207.0, 386.0));
      expect(approve.right, lessThan(deny.left));
      await finish(tester, ui);
    });

    testWidgets('the dock stays clear of the home indicator (§5.8 PH)',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      final approve = tester.getRect(byId('btn_approve'));
      expect((approve.top, approve.bottom), (782.0, 832.0));
      expect(tester.getRect(byId('btn_deny')).bottom, 832);
      await finish(tester, ui);
    });

    for (final brightness in Brightness.values) {
      testWidgets('the Approve fill is Approve\'s alone (${brightness.name})',
          (tester) async {
        final ui = await _pump(tester,
            brightness: brightness,
            requests: [_known()],
            history: _knownHistory());
        final c = _ds(tester).colors;
        expect(_fills(c.approve), findsNothing, reason: 'the list');
        await _open(tester, 0);
        // R1: one approve-filled button, the dock's.
        expect(_fills(c.approve), findsOneWidget);
        expect(
            find.descendant(of: byId('btn_approve'), matching: _fills(c.approve)),
            findsOneWidget);
        expect(
            _colorOf(tester, find.descendant(
                of: byId('btn_approve'), matching: find.text('Approve'))),
            c.onApprove);
        // Deny: the neutral control fill, primary text.
        expect(
            find.descendant(of: byId('btn_deny'), matching: _fills(c.control)),
            findsOneWidget);
        expect(
            find.descendant(of: byId('btn_deny'), matching: _fills(c.approve)),
            findsNothing);
        expect(
            _colorOf(tester, find.descendant(
                of: byId('btn_deny'), matching: find.text('Deny'))),
            c.label);
        // The phrase wells are recessed neutrals: no accent, no tint.
        final wells = find.byType(PhraseWells);
        expect(find.descendant(of: wells, matching: _fills(c.well)),
            findsWidgets);
        for (final accent in [c.approve, c.tint, c.approveTrack, c.selectWash]) {
          expect(find.descendant(of: wells, matching: _fills(accent)),
              findsNothing);
        }
        await finish(tester, ui);
      });
    }

    for (final locale in const [Locale('en'), Locale('ru'), Locale('ar')]) {
      testWidgets(
          'text scale 2.0: the buttons stack full width, Deny first, nothing '
          'overflows (${locale.languageCode})', (tester) async {
        final l = lookupAppLocalizations(locale);
        Future<Ui> open() async {
          final ui = await _pump(tester,
              locale: locale,
              textScale: 2,
              requests: [_known()],
              history: _knownHistory());
          await _open(tester, 0);
          return ui;
        }

        var ui = await open();
        expect(tester.takeException(), isNull, reason: 'no overflow');
        final deny = tester.getRect(byId('btn_deny'));
        final approve = tester.getRect(byId('btn_approve'));
        // The same order as the row: Deny, then Approve under it, 12 apart.
        expect(approve.top - deny.bottom, 12);
        for (final b in [deny, approve]) {
          expect((b.left, b.right), (16.0, 386.0));
          expect(b.height, greaterThanOrEqualTo(48));
        }
        expect(approve.bottom, lessThanOrEqualTo(874));
        // The labels are whole.
        for (final (id, label) in [
          ('btn_deny', l.dockDeny),
          ('btn_approve', l.dockApprove),
        ]) {
          final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: byId(id), matching: find.text(label)));
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        }
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);

        ui = await open();
        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, ['r1']);
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: 'the follow-up sheet');
        await finish(tester, ui);
      });
    }

    testWidgets('text scale 2.0 at 320 pt: the buttons stay on screen, no overflow',
        (tester) async {
      final ui = await _pump(tester,
          window: _narrowPhone,
          textScale: 2,
          requests: [_known()],
          history: _knownHistory());
      await _open(tester, 0);
      expect(tester.takeException(), isNull, reason: 'no overflow');
      final deny = tester.getRect(byId('btn_deny'));
      final approve = tester.getRect(byId('btn_approve'));
      expect(approve.top, greaterThan(deny.bottom));
      for (final b in [deny, approve]) {
        expect((b.left, b.right), (16.0, 304.0));
        expect(b.height, greaterThanOrEqualTo(48));
        expect(b.bottom, lessThanOrEqualTo(900), reason: 'on screen');
      }
      await tapId(tester, 'btn_approve');
      expect(ui.spy.approved, ['r1']);
      await finish(tester, ui);
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
          'btn_approve / btn_deny are the buttons themselves '
          '(${locale.languageCode})', (tester) async {
        final handle = tester.ensureSemantics();
        final l = lookupAppLocalizations(locale);
        final ui = await _pump(tester,
            locale: locale, requests: [_known()], history: _knownHistory());
        await _open(tester, 0);
        expect(_idsOnBareContainers(), isNot(contains('btn_approve')));
        expect(_idsOnBareContainers(), isNot(contains('btn_deny')));
        for (final (id, label) in [
          ('btn_approve', l.dockApproveWith(l.biometricFingerprint)),
          ('btn_deny', l.dockDeny),
        ]) {
          final node = _nodeWithId(id);
          final data = node.getSemanticsData();
          expect(data.label, label, reason: id);
          expect(data.hasAction(SemanticsAction.tap), isTrue, reason: id);
          expect(data.flagsCollection.isButton, isTrue, reason: id);
          // Its own frame: the button's size, not the screen's.
          final drawn = tester.getSize(byId(id));
          expect(node.rect.width, moreOrLessEquals(drawn.width, epsilon: 0.01),
              reason: id);
          expect(
              node.rect.height, moreOrLessEquals(drawn.height, epsilon: 0.01),
              reason: id);
        }
        final deny = _nodeWithId('btn_deny');
        tester.semantics
            .tap(find.semantics.byPredicate((n) => n.id == deny.id));
        await tester.pump();
        expect(ui.spy.denied, ['r1']);
        handle.dispose();
        await _settle(tester);
        await finish(tester, ui);
      });
    }

    testWidgets('the ids of the list are on their controls (DUO-46)',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester,
          requests: [_a(), _b()], history: _answered());
      _expectOwnControl(tester, 'request_row_0');
      _expectOwnControl(tester, 'request_row_1');
      _expectOwnControl(tester, 'btn_refresh', label: 'Check now');
      _expectOwnControl(tester, 'btn_deny_all', label: 'Deny all');
      _expectOwnControl(tester, 'btn_all_history', label: 'All history');
      _expectOwnControl(tester, 'tab_vault', label: 'Requests, 2 waiting');
      // Rows are rows, not screens.
      expect(_nodeWithId('request_row_0').rect.height, lessThan(120));

      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      _expectOwnControl(tester, 'btn_deny_all_confirm', label: 'Deny all 2');
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      _expectOwnControl(tester, 'btn_deny_follow_yes',
          label: en.denyFollowYes);
      _expectOwnControl(tester, 'btn_deny_follow_no', label: en.denyFollowNo);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      _expectOwnControl(tester, 'btn_secure_done', label: en.done);
      handle.dispose();
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      await finish(tester, ui);
    });
  });

  // ═════ Deny → "Did someone else try to sign in?" → Secure (B07, B10) ═════

  group('Deny and its follow-up (§8.3, B07, B10)', () {
    testWidgets('one tap, no biometric, a warning haptic, the Denied band, '
        'then the sheet', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _open(tester, 0);
      haptics.clear();
      // A new IP: Approve is locked behind the word, Deny is not.
      expect(_dock(tester).state, DockState.locked);
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, ['A']);
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty, reason: 'Deny never asks');
      expect(ui.bio.ownerReasons, isEmpty);
      expect(haptics, ['HapticFeedbackType.heavyImpact']);
      await _settle(tester);

      final band = _band(tester);
      expect(band.level, BandLevel.denied);
      expect(band.word, 'Denied');
      expect(band.reason, 'Chrome · macOS was not signed in.');
      expect(band.left, isNull);
      expect(find.byType(PaceStrip), findsNothing);

      // B07: title, what was denied, two neutral buttons, the swipe note.
      final sheet = find.byType(DsSheetFrame);
      expect(sheet, findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text(
          'Did someone else try to sign in?')), findsOneWidget);
      expect(
          find.descendant(
              of: sheet,
              matching:
                  _text('You denied Chrome · macOS from 203.0.113.42.')),
          findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text(
          'Swiping down counts as “it was me”.')), findsOneWidget);
      final buttons = tester
          .widgetList<DsButton>(
              find.descendant(of: sheet, matching: find.byType(DsButton)))
          .toList();
      expect(buttons.map((b) => b.label), [en.denyFollowYes, en.denyFollowNo]);
      expect(buttons.map((b) => b.semanticsIdentifier),
          ['btn_deny_follow_yes', 'btn_deny_follow_no']);
      expect(buttons.every((b) => b.kind == DsButtonKind.neutral), isTrue);
      expect(buttons.first.glyph, AppGlyph.shieldCheck);
      expect(en.denyFollowYes, 'Yes, it wasn’t me');
      expect(en.denyFollowNo, 'No, it was me');
      // R1: no Approve fill in or behind the sheet; the dock is gone.
      expect(_fills(_ds(tester).colors.approve), findsNothing);
      expect(byId('btn_approve'), findsNothing);
      _expectTopDown(tester, {
        'title': find.text('Did someone else try to sign in?'),
        'yes': byId('btn_deny_follow_yes'),
        'no': byId('btn_deny_follow_no'),
        'swipe note': find.text('Swiping down counts as “it was me”.'),
      });
      // The sheet spans the phone's width at the bottom (§5.19).
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right, rect.bottom), (0.0, 402.0, 874.0));
      for (final id in ['btn_deny_follow_yes', 'btn_deny_follow_no']) {
        expect(tester.getSize(byId(id)).height, greaterThanOrEqualTo(50));
      }
      expect(tester.takeException(), isNull);

      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('"No, it was me" closes; the Denied view stays until the user '
        'leaves (R9)', (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(find.text('Secure your account'), findsNothing);
      // Only "Approved" returns by itself; a denial waits for the user.
      await tester.pump(const Duration(seconds: 4));
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('A')]);
      expect(_band(tester).word, 'Denied');
      expect(byId('btn_deny'), findsNothing);
      expect(byId('btn_approve'), findsNothing);
      await tapId(tester, 'btn_back_to_requests');
      await _settle(tester);
      expect(ui.nav.top, const RequestsRoot());
      expect(ui.spy.denied, ['A'], reason: 'denied once');
      await finish(tester, ui);
    });

    testWidgets('swiping down or tapping the scrim counts as "it was me"',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b()], history: _answered());
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tester.drag(find.text('Did someone else try to sign in?'),
          const Offset(0, 600));
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(find.text('Secure your account'), findsNothing);

      await tapId(tester, 'btn_back_to_requests');
      await _settle(tester);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsOneWidget);
      await tester.tapAt(const Offset(200, 80));
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(find.text('Secure your account'), findsNothing);
      expect(ui.spy.denied, ['A', 'B']);
      await finish(tester, ui);
    });

    testWidgets('"Yes, it wasn\'t me" opens Secure your account (B10)',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);

      // One sheet at a time (§3.7): the follow-up made way.
      final sheet = find.byType(DsSheetFrame);
      expect(sheet, findsOneWidget);
      expect(find.text('Did someone else try to sign in?'), findsNothing);
      // Large: from 8 under the status bar to the bottom.
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.top, rect.right, rect.bottom),
          (0.0, 54.0 + 8, 402.0, 874.0));

      final c = _ds(tester).colors;
      final tile = tester.widget<SignalTile>(
          find.descendant(of: sheet, matching: find.byType(SignalTile)));
      expect((tile.kind, tile.size), (SignalKind.danger, 48.0));
      _expectTopDown(tester, {
        'tile': find.descendant(of: sheet, matching: find.byType(SignalTile)),
        'title': find.text('Secure your account'),
        'body': find.text(
            'Someone may know your master password. Do these now:'),
        'change password': find.text('Change master password'),
        'review devices': find.text('Review devices'),
        'deauthorize': find.text('Deauthorize sessions'),
        'footer': find.text(en.secureFooter),
        'done': byId('btn_secure_done'),
      });
      // Each row names the server it opens, with the external-link glyph.
      expect(
          find.descendant(of: sheet, matching: _text('vault.example.com')),
          findsNWidgets(3));
      expect(
          find.descendant(
              of: sheet,
              matching: find.byWidgetPredicate(
                  (w) => w is Glyph && w.glyph == AppGlyph.arrowUpRight)),
          findsNWidgets(3));
      // "Done" is a neutral button; nothing here is Approve-blue (R1).
      final done = tester.widget<DsButton>(find.ancestor(
          of: byId('btn_secure_done'), matching: find.byType(DsButton)));
      expect((done.label, done.kind), ('Done', DsButtonKind.neutral));
      expect(_fills(c.approve), findsNothing);
      expect(tester.takeException(), isNull);

      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('A')]);
      await finish(tester, ui);
    });

    testWidgets('the Secure links open the session\'s web vault, never '
        'anything a request said', (tester) async {
      final launched = _recordLaunches(tester);
      // The device and IP of a request are attacker-controlled text.
      final hostile = pendingRequest('evil',
          device: 'https://evil.example/#/settings',
          ip: 'evil.example',
          now: _t0);
      final ui = await _pump(tester, requests: [hostile]);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      for (final label in [
        'Change master password',
        'Review devices',
        'Deauthorize sessions',
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
      }
      expect(launched, [
        '$kServer/#/settings/security/change-password',
        '$kServer/#/settings/security/device-management',
        '$kServer/#/settings/account',
      ]);
      expect(launched.every((u) => Uri.parse(u).host == 'vault.example.com'),
          isTrue);
      // Opening a link answers nothing and keeps the sheet.
      expect(find.text('Secure your account'), findsOneWidget);
      expect(ui.spy.denied, ['evil']);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('Deny is guarded for 500 ms after the view opens',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      await tapId(tester, 'request_row_0'); // ~100 ms into the guard
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, ['A']);
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('while the screen is shared Deny still works; Approve is a note',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_known()], history: _knownHistory());
      await _open(tester, 0);
      await capture(tester, true);
      await tester.pump(const Duration(milliseconds: 700));
      expect(byId('text_approve_blocked_capture'), findsOneWidget);
      expect(byId('btn_approve'), findsNothing);
      expect(_fills(_ds(tester).colors.approve), findsNothing);
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, ['r1']);
      expect(ui.spy.approved, isEmpty);
      await _settle(tester);
      expect(find.text('Did someone else try to sign in?'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('a deny that fails says so in the dock and can be repeated; '
        'no sheet, no Denied band', (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      await _open(tester, 0);
      ui.spy.denyError = Exception('offline');
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      expect(ui.spy.denied, isEmpty);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(_band(tester).level, BandLevel.newIp);
      final dock = _dock(tester);
      expect(dock.hintIsError, isTrue);
      expect(dock.copy.hint, en.denyFailedMessage('offline'));
      expect(dock.copy.hint, startsWith('Couldn'));
      expect(_colorOf(tester, find.text(dock.copy.hint)),
          _ds(tester).colors.danger);
      // Still there, still deniable.
      expect(_rows(tester), isEmpty);
      ui.spy.denyError = null;
      await tapId(tester, 'btn_deny');
      expect(ui.spy.denied, ['A']);
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('a request that vanished cannot be denied', (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      await _open(tester, 0);
      ui.spy.setItems(const []);
      await _settle(tester);
      expect(byId('btn_deny'), findsNothing);
      expect(byId('verify_gone'), findsOneWidget);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('cover: the sheet covers the content, not the strip (B39)',
        (tester) async {
      final ui = await _pump(tester, window: cover, requests: [_a()]);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      final rect = tester.getRect(find.byType(DsSheetFrame));
      expect((rect.left, rect.right), (0.0, 375.0));
      expect(tester.takeException(), isNull);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      final secure = tester.getRect(find.byType(DsSheetFrame));
      expect((secure.left, secure.right), (0.0, 375.0));
      expect(tester.takeException(), isNull);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('cover: the strip offers Close while the sheet is up (B39)',
        (tester) async {
      final ui = await _pump(tester, window: cover, requests: [_a()]);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      final close = find.byWidgetPredicate((w) =>
          w is StripItem && w.glyph == AppGlyph.xmark && w.label == 'Close');
      expect(close, findsOneWidget);
      expect(tester.getRect(close).left, greaterThanOrEqualTo(375));
      await tester.tap(close);
      await _settle(tester);
      // Closing is the safe choice: "it was me".
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(find.text('Secure your account'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('spread: the sheets open on the right page, off the fold (R8)',
        (tester) async {
      final ui = await _pump(tester,
          window: spread, requests: [_a(), _b()], history: _answered());
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      var rect = tester.getRect(find.byType(DsSheetFrame));
      expect(rect.left, greaterThanOrEqualTo(475.5));
      expect(rect.right, lessThanOrEqualTo(867));
      for (final id in ['btn_deny_follow_yes', 'btn_deny_follow_no']) {
        expect(tester.getRect(byId(id)).left, greaterThanOrEqualTo(495.5),
            reason: 'nothing tappable in the fold band');
      }
      // B48: the list on the left already shows the denial.
      final first = _histRows(tester).first;
      expect((first.title, first.outcomeWord), ('Chrome · macOS', 'Denied'));
      expect(find.text('WAITING · 1'), findsOneWidget);

      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      rect = tester.getRect(find.byType(DsSheetFrame));
      expect(rect.left, greaterThanOrEqualTo(475.5));
      expect(rect.right, lessThanOrEqualTo(867));
      expect(tester.takeException(), isNull);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      // On the inner display the Denied view stays in the pane.
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('A')]);
      expect(_band(tester).word, 'Denied');
      await finish(tester, ui);
    });

    for (final w in [stand, desk]) {
      testWidgets('$w: the follow-up opens in the lower half (R8)',
          (tester) async {
        final ui = await _pump(tester, window: w, requests: [_a()]);
        await _open(tester, 0);
        await tapId(tester, 'btn_deny');
        await _settle(tester);
        final rect = tester.getRect(find.byType(DsSheetFrame));
        expect(rect.top, greaterThanOrEqualTo(495.5));
        expect(tester.takeException(), isNull);
        await tapId(tester, 'btn_deny_follow_no');
        await _settle(tester);
        await finish(tester, ui);
      });
    }

    testWidgets('Stand: Secure your account fits the lower half',
        (tester) async {
      final ui = await _pump(tester, window: stand, requests: [_a()]);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'no overflow');
      final rect = tester.getRect(find.byType(DsSheetFrame));
      expect(rect.top, greaterThanOrEqualTo(495.5));
      final done = tester.getRect(byId('btn_secure_done'));
      expect(done.bottom, lessThanOrEqualTo(951));
      expect(tester.getRect(find.text('Secure your account')).top,
          greaterThanOrEqualTo(rect.top));
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('the Denied band reads "Denied. … was not signed in."',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester, requests: [_a()]);
      await _open(tester, 0);
      await tapId(tester, 'btn_deny');
      await _settle(tester);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      expect(_band(tester).semanticLabel,
          'Denied. Chrome · macOS was not signed in.');
      handle.dispose();
      await finish(tester, ui);
    });
  });

  // ═════════════════════════ Deny all (B24) ═════════════════════════

  group('Deny all (§8.3, B24)', () {
    testWidgets('an action sheet first: what, why, one red action, Cancel apart',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      final c = _ds(tester).colors;
      expect(find.text('Deny all 3 requests?'), findsOneWidget);
      expect(find.text('Use this if you didn’t start any of them.'),
          findsOneWidget);
      final action = find.text('Deny all 3');
      expect(action, findsOneWidget);
      expect(_colorOf(tester, action), c.danger);
      expect(find.descendant(of: byId('btn_deny_all_confirm'), matching: action),
          findsOneWidget);
      final cancel = find.text('Cancel');
      expect(cancel, findsOneWidget);
      expect(_colorOf(tester, cancel), c.label);
      _expectTopDown(tester, {
        'title': find.text('Deny all 3 requests?'),
        'message': find.text('Use this if you didn’t start any of them.'),
        'action': action,
        'cancel': cancel,
      });
      // 8 pt from the phone's edges; Cancel is its own group, 8 below.
      final actionRow = tester.getRect(byId('btn_deny_all_confirm'));
      expect((actionRow.left, actionRow.right), (8.0, 394.0));
      expect(actionRow.height, greaterThanOrEqualTo(56));
      // Nothing happened yet, and nothing here is Approve.
      expect(ui.spy.denied, isEmpty);
      expect(byId('btn_approve'), findsNothing);
      expect(_fills(c.approve), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(cancel);
      await _settle(tester);
      expect(find.text('Deny all 3 requests?'), findsNothing);
      expect(ui.spy.denied, isEmpty);
      expect(_rows(tester), hasLength(3));
      expect(find.byType(DsSheetFrame), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('a tap outside the sheet denies nothing', (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b()]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      await tester.tapAt(const Offset(200, 100));
      await _settle(tester);
      expect(find.text('Deny all 2 requests?'), findsNothing);
      expect(ui.spy.denied, isEmpty);
      expect(find.byType(DsSheetFrame), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('confirmed: every request is denied in order, one warning '
        'haptic, one follow-up for all', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      haptics.clear();
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(ui.spy.denied, ['A', 'B', 'C']);
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(haptics, ['HapticFeedbackType.heavyImpact']);

      // The follow-up, once.
      expect(find.byType(DsSheetFrame), findsOneWidget);
      expect(find.text('Did someone else try to sign in?'), findsOneWidget);
      expect(find.text('You denied 3 requests.'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      expect(find.text('Secure your account'), findsNothing);

      // Back on Requests: nothing waits, the denials lead ANSWERED · TODAY,
      // and three denials in ten minutes raise the account banner (§8.3).
      expect(ui.nav.top, const RequestsRoot());
      expect(find.byType(RequestRow), findsNothing);
      expect(find.byType(DsBadge), findsNothing);
      expect(find.text(en.reqEmptyTitle), findsOneWidget);
      expect(_histRows(tester).map((h) => h.outcomeWord), ['Denied', 'Denied']);
      expect(
          tester.widget<DsBanner>(find.byType(DsBanner)).kind, BannerKind.account);
      expect(ui.c.read(historyProvider).where((e) => !e.approved && !e.expired),
          hasLength(4));
      await finish(tester, ui);
    });

    testWidgets('"Yes, it wasn\'t me" after Deny all opens Secure your account',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b()]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(find.text('You denied 2 requests.'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_yes');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsOneWidget);
      expect(find.text('Secure your account'), findsOneWidget);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      expect(find.byType(DsSheetFrame), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('a request that arrives while the sheet is up is not denied',
        (tester) async {
      final ui = await _pump(tester, requests: [_b(), _c()]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      expect(find.text('Deny all 2 requests?'), findsOneWidget);
      // "Deny all 2" was offered; a third must not ride along.
      ui.spy.setItems([_a(), _b(), _c()]);
      await tester.pump();
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(ui.spy.denied, ['B', 'C']);
      expect(find.text('You denied 2 requests.'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      expect(_rows(tester).map((r) => r.title), ['Chrome · macOS']);
      await finish(tester, ui);
    });

    testWidgets('a request that left while the sheet was up is skipped',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b(), _c()]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      ui.spy.setItems([_a(), _c()]);
      await tester.pump();
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(ui.spy.denied, ['A', 'C']);
      expect(find.text('You denied 2 requests.'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('one refusal does not stop the rest; the sheet counts what went',
        (tester) async {
      final spy = _PickySpy([_a(), _b(), _c()], {'B'});
      final ui = await _pump(tester,
          requests: const [],
          overrides: [authRequestsProvider.overrideWith(() => spy)]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(spy.denied, ['A', 'C']);
      expect(find.text('You denied 2 requests.'), findsOneWidget);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      // The one that could not be denied still waits.
      expect(_rows(tester).map((r) => r.title), ['Safari · macOS']);
      await finish(tester, ui);
    });

    testWidgets('when nothing could be denied the user is told, in words',
        (tester) async {
      final ui = await _pump(tester, requests: [_a(), _b()]);
      ui.spy.denyError = Exception('SocketException: offline');
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      expect(ui.spy.denied, isEmpty);
      expect(find.byType(DsSheetFrame), findsNothing,
          reason: 'nothing was denied: no follow-up');
      expect(_rows(tester), hasLength(2));
      expect(
          find.textContaining(en.denyFailedMessage('').split(':').first),
          findsWidgets);
      // …and never as a raw exception, here or in the request's Verify.
      expect(find.textContaining('Exception'), findsNothing);
      await _open(tester, 0);
      expect(find.textContaining('Exception'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('spread: the action sheet and the follow-up stay on the right '
        'page (R8)', (tester) async {
      final ui = await _pump(tester, window: spread, requests: [_a(), _b()]);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      final row = tester.getRect(byId('btn_deny_all_confirm'));
      expect(row.left, greaterThanOrEqualTo(495.5));
      expect(row.right, lessThanOrEqualTo(867));
      await tapId(tester, 'btn_deny_all_confirm');
      await _settle(tester);
      final sheet = tester.getRect(find.byType(DsSheetFrame));
      expect(sheet.left, greaterThanOrEqualTo(475.5));
      expect(sheet.right, lessThanOrEqualTo(867));
      expect(ui.spy.denied, ['A', 'B']);
      await tapId(tester, 'btn_deny_follow_no');
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('Russian copy of the pace banner and the Deny all sheet (§6)',
        (tester) async {
      final ui = await _pump(tester,
          locale: const Locale('ru'), requests: [_a(), _b(), _c()]);
      expect(find.text('3 запроса одновременно — ваш только один'),
          findsOneWidget);
      await tapId(tester, 'btn_deny_all');
      await _settle(tester);
      expect(find.text('Отклонить все 3 запроса?'), findsOneWidget);
      expect(find.text('Если вы не начинали ни один из них.'), findsOneWidget);
      expect(find.text('Отклонить все 3'), findsOneWidget);
      expect(find.text('Отмена'), findsOneWidget);
      await finish(tester, ui);
    });
  });

  // ═════════════════════ History list (B09, B35) ═════════════════════

  group('History list (B09; RD-50)', () {
    testWidgets('Back, title, ⋯; filter; TODAY / YESTERDAY / DEC 14; footer',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await _openHistory(tester);
      expect(ui.nav.stack, [const RequestsRoot(), const HistoryPage()]);
      // A pushed page: no tab bar, a nav row with Back, the title and ⋯.
      expect(find.byType(PhoneTabBar), findsNothing);
      expect(byId('btn_back'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(_more(), findsOneWidget);
      expect(tester.widget<GlassCircle>(_more()).semanticLabel, 'More');
      expect(tester.getSize(_more()).shortestSide, greaterThanOrEqualTo(44));

      final filter = tester.widget<DsSegmented<HistoryFilter>>(_filter());
      expect(filter.segments.map((s) => s.label),
          ['All', 'Approved', 'Denied', 'Expired']);
      expect(filter.selected, HistoryFilter.all);

      final list = find.byType(HistoryList);
      expect(_headers(tester, list), ['Today', 'Yesterday', 'Dec 14']);
      for (final caps in ['TODAY', 'YESTERDAY', 'DEC 14']) {
        expect(find.text(caps), findsOneWidget, reason: caps);
      }
      // One box per day.
      expect(find.descendant(of: list, matching: find.byType(InsetBox)),
          findsNWidgets(3));
      Finder boxOf(String id) =>
          find.ancestor(of: _histOf(id), matching: find.byType(InsetBox));
      expect(find.descendant(of: boxOf('h0940'), matching: find.byType(HistoryRow)),
          findsNWidgets(2));
      expect(find.descendant(of: boxOf('h1821'), matching: find.byType(HistoryRow)),
          findsOneWidget);
      expect(find.descendant(of: boxOf('hDec14'), matching: find.byType(HistoryRow)),
          findsOneWidget);
      _expectTopDown(tester, {
        'nav row': byId('btn_back'),
        'filter': _filter(),
        'TODAY': find.text('TODAY'),
        'Edge 09:40': _histOf('h0940'),
        'Safari 09:02': _histOf('h0902'),
        'YESTERDAY': find.text('YESTERDAY'),
        'iPhone 18:21': _histOf('h1821'),
        'DEC 14': find.text('DEC 14'),
        'Chrome Dec 14': _histOf('hDec14'),
        'footer': find.text('Kept on this phone only.'),
      });
      // Nothing here decides anything.
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      expect(_fills(_ds(tester).colors.approve), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('a row: device, time, outcome word in its colour, IP, answer time',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      final c = _ds(tester).colors;
      expect(
          _histRows(tester).map(
              (h) => (h.title, h.outcome, h.outcomeWord, h.ip, h.answerTime)),
          [
            ('Edge · Windows', HistoryOutcome.denied, 'Denied', '198.51.100.18', '4 s'),
            ('Safari · macOS', HistoryOutcome.approved, 'Approved', '192.0.2.50', '3 s'),
            ('iPhone · Bitwarden app', HistoryOutcome.approved, 'Approved', '192.0.2.15', '2 s'),
            // Expired: no answer, so no answer time.
            ('Chrome · Linux', HistoryOutcome.expired, 'Expired', '203.0.113.9', null),
          ]);
      // Today's rows show the time, older ones the date.
      expect(tester.widget<HistoryRow>(_histOf('h0940')).time, '09:40');
      expect(tester.widget<HistoryRow>(_histOf('h0902')).time, '09:02');
      expect(tester.widget<HistoryRow>(_histOf('hDec14')).time, 'Dec 14');
      Color? word(String id, String w) => _colorOf(tester,
          find.descendant(of: _histOf(id), matching: find.text(w)));
      expect(word('h0940', 'Denied'), c.danger);
      expect(word('h0902', 'Approved'), c.success);
      expect(word('hDec14', 'Expired'), c.label2);
      // R4: a glyph beside the word.
      for (final (id, glyph) in [
        ('h0940', AppGlyph.circleX),
        ('h0902', AppGlyph.circleCheck),
        ('hDec14', AppGlyph.clock),
      ]) {
        expect(
            find.descendant(
                of: _histOf(id),
                matching: find.byWidgetPredicate(
                    (w) => w is Glyph && w.glyph == glyph && w.size == 22)),
            findsOneWidget,
            reason: id);
      }
      // No phrase in the list (it is in the detail).
      expect(find.textContaining('copper'), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('yesterday\'s rows show the time, as today\'s do',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      expect(tester.widget<HistoryRow>(_histOf('h1821')).time, '18:21');
      await finish(tester, ui);
    });

    testWidgets('the answer time is localized', (tester) async {
      final ui = await _pump(tester,
          locale: const Locale('ru'), requests: [_a()], history: _answered());
      await _openHistory(tester);
      expect(tester.widget<HistoryRow>(_histOf('h0940')).answerTime, '4 с');
      await finish(tester, ui);
    });

    testWidgets('no history: a face, the filter stays, no footer',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()]);
      ui.navigator.push(const HistoryPage());
      await _settle(tester);
      final face = tester.widget<StatusFace>(find.byType(StatusFace));
      expect(face.title, en.histEmpty);
      expect((face.tile as SignalTile).kind, SignalKind.time);
      expect(tester.getTopLeft(find.text(en.histEmpty)).dx, 16);
      expect(_filter(), findsOneWidget);
      expect(find.text('Kept on this phone only.'), findsNothing);
      expect(find.byType(HistoryRow), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('no swipe-to-delete: an entry leaves only with Clear history '
        '(RD-50a)', (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      expect(find.byType(Dismissible), findsNothing);
      for (final offset in const [Offset(-600, 0), Offset(600, 0)]) {
        await tester.drag(_histOf('h0902'), offset);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
      expect(ui.c.read(historyProvider).map((e) => e.requestId),
          ['h0940', 'h0902', 'h1821', 'hDec14']);
      expect(_histOf('h0902'), findsOneWidget);
      // The IP's trust is what it was.
      expect(
          signalForIp('192.0.2.50', ui.c.read(historyProvider)).level,
          RiskLevel.seenBefore);
      await finish(tester, ui);
    });

    // B09: filter track 106–138, "TODAY" 162, box end 308 → "YESTERDAY"
    // 332 (24 apart); B35 / B43 / B52: 16 apart. Measured from the 32 track,
    // not the control's 44 layout.
    for (final (w, gap) in [(phone, 24.0), (cover, 16.0), (spread, 16.0)]) {
      testWidgets('$w: the filter and the day groups are $gap apart',
          (tester) async {
        final ui = await _pump(tester,
            window: w, requests: [_a(), _b(), _c()], history: _answered());
        await _pushHistory(tester, ui);
        final track = tester.getRect(_filter()).bottom - DsSegmented.margin;
        expect(tester.getRect(find.text('TODAY')).top - track,
            moreOrLessEquals(gap, epsilon: 0.5));
        final today = tester.getRect(find.ancestor(
            of: _histOf('h0940'), matching: find.byType(InsetBox)));
        expect(tester.getRect(find.text('YESTERDAY')).top - today.bottom,
            moreOrLessEquals(gap, epsilon: 0.5));
        await finish(tester, ui);
      });
    }

    // With the test font the segments wrap and the track grows; its top and
    // the gap below it (test above) are what B09 fixes.
    testWidgets('phone (B09): the filter track starts at 106, 8 under the '
        'nav row', (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await _pushHistory(tester, ui);
      final layout = tester.getRect(_filter());
      expect(layout.top + DsSegmented.margin,
          moreOrLessEquals(106, epsilon: 0.5));
      await finish(tester, ui);
    });

    testWidgets('cover (B35): title, Back and More in the strip, tabs stay '
        'with the badge', (tester) async {
      final ui = await _pump(tester,
          window: cover, requests: [_a(), _b(), _c()], history: _answered());
      await _pushHistory(tester, ui);
      expect(find.text('History'), findsOneWidget);
      expect(tester.getTopLeft(find.text('History')).dx, 16);
      final items = tester
          .widgetList<StripItem>(find.byType(StripItem))
          .map((i) => i.label)
          .toList();
      expect(items, ['Back', 'More']);
      for (final item in find.byType(StripItem).evaluate()) {
        expect(tester.getRect(find.byWidget(item.widget)).left,
            greaterThanOrEqualTo(375));
      }
      // A list push keeps the tab capsule (§4.2), Requests selected.
      final tabs = tester.widget<StripTabs>(find.byType(StripTabs));
      expect(tabs.selected, 0);
      expect(find.descendant(of: find.byType(DsBadge), matching: find.text('3')),
          findsOneWidget);
      expect(_headers(tester, find.byType(HistoryList)),
          ['Today', 'Yesterday', 'Dec 14']);

      await tester.tap(_more());
      await _settle(tester);
      expect(find.text('Clear history…'), findsOneWidget);
      await tester.tapAt(const Offset(40, 600));
      await _settle(tester);
      expect(find.text('Clear history…'), findsNothing);
      expect(ui.c.read(historyProvider), hasLength(4));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('spread (B43): the list on the left, "choose an entry" on the '
        'right until one is picked', (tester) async {
      final ui = await _pump(tester,
          window: spread, requests: [_a(), _b(), _c()], history: _answered());
      await _pushHistory(tester, ui);
      // The left page has its own header: Back, title, ⋯.
      for (final f in [byId('btn_back'), find.text('History'), _more(), _filter()]) {
        expect(tester.getRect(f).right, lessThanOrEqualTo(455.5));
      }
      final choose = find.text(en.histChooseTitle);
      expect(choose, findsOneWidget);
      expect(tester.getTopLeft(choose).dx, greaterThan(495.5));
      expect(find.byType(HistoryDetail), findsNothing);

      await tester.tap(_histOf('h0940'));
      await _settle(tester);
      expect(ui.nav.stack, [
        const RequestsRoot(),
        const HistoryPage(),
        const HistoryDetailPage('h0940'),
      ]);
      expect(tester.getRect(find.byType(HistoryDetail)).left,
          greaterThanOrEqualTo(475.5));
      expect(_histRows(tester).map((h) => h.selected),
          [true, false, false, false]);
      final c = _ds(tester).colors;
      expect(find.descendant(of: _histOf('h0940'), matching: _fills(c.selectWash)),
          findsOneWidget);
      // Another row replaces the detail; the list keeps its place.
      await tester.tap(_histOf('h0902'));
      await _settle(tester);
      expect(ui.nav.stack.last, const HistoryDetailPage('h0902'));
      expect(ui.nav.stack, hasLength(3));
      expect(_histRows(tester).map((h) => h.selected),
          [false, true, false, false]);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final w in [stand, desk]) {
      testWidgets('$w (B52): the list below the fold, the detail above it',
          (tester) async {
        final ui = await _pump(tester,
            window: w, requests: [_a(), _b(), _c()], history: _answered());
        await _pushHistory(tester, ui);
        final fold = ui.geometry.value!.fold!;
        expect(tester.getRect(_filter()).top, greaterThanOrEqualTo(fold.bottom));
        expect(tester.getRect(find.text(en.histChooseBelow)).bottom,
            lessThanOrEqualTo(fold.top));
        await tester.tap(_histOf('h0940'));
        await _settle(tester);
        final detail = tester.getRect(find.byType(HistoryDetail));
        expect(detail.bottom, lessThanOrEqualTo(fold.top));
        expect(tester.getRect(_histOf('h0940')).top,
            greaterThanOrEqualTo(fold.bottom));
        expect(tester.widget<HistoryRow>(_histOf('h0940')).selected, isTrue);
        // The top bar keeps Back and the tabs (a list push).
        expect(byId('btn_back'), findsOneWidget);
        expect(find.byType(StandTopTabs), findsOneWidget);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('Stand: ⋯ in the top bar opens Clear history…', (tester) async {
      final ui = await _pump(tester,
          window: stand, requests: [_a()], history: _answered());
      await _pushHistory(tester, ui);
      expect(_more(), findsOneWidget);
      expect(tester.getRect(_more()).bottom, lessThan(455.5));
      await tester.tap(_more());
      await _settle(tester);
      expect(find.text('Clear history…'), findsOneWidget);
      await finish(tester, ui);
    });
  });

  // ═════════ The History filter (old segmented tabs, still needed) ═════════

  group('History filter (§5.17; old segmented tabs)', () {
    testWidgets('each segment filters; the day groups follow', (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      List<String> ips() => _histRows(tester).map((h) => h.ip).toList();
      final list = find.byType(HistoryList);

      await _pickFilter(tester, 'Denied');
      expect(ui.c.read(historyFilterProvider), HistoryFilter.denied);
      expect(ips(), ['198.51.100.18']);
      expect(_headers(tester, list), ['Today']);

      await _pickFilter(tester, 'Approved');
      expect(ips(), ['192.0.2.50', '192.0.2.15']);
      expect(_headers(tester, list), ['Today', 'Yesterday']);

      // The last segment is reachable too.
      await _pickFilter(tester, 'Expired');
      expect(ui.c.read(historyFilterProvider), HistoryFilter.expired);
      expect(ips(), ['203.0.113.9']);
      expect(_headers(tester, list), ['Dec 14']);
      // An expired request is neither approved nor denied.
      expect(_histRows(tester).single.outcome, HistoryOutcome.expired);

      await _pickFilter(tester, 'All');
      expect(ips(), hasLength(4));
      expect(find.text('Kept on this phone only.'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('a filter with nothing to show says so and stays in place',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: [
        answered('ok', now: _t0),
      ]);
      await _openHistory(tester);
      final before = tester.getRect(_filter());
      await _pickFilter(tester, 'Expired');
      expect(find.byType(HistoryRow), findsNothing);
      expect(find.text(en.histEmpty), findsOneWidget);
      expect(find.text('Kept on this phone only.'), findsNothing);
      expect(tester.getRect(_filter()), before,
          reason: 'the filter does not move with the list under it');
      await _pickFilter(tester, 'All');
      expect(find.byType(HistoryRow), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('the choice survives opening an entry and coming back',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      await _pickFilter(tester, 'Denied');
      await tester.tap(_histOf('h0940'));
      await _settle(tester);
      expect(ui.nav.top, const HistoryDetailPage('h0940'));
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(tester.widget<DsSegmented<HistoryFilter>>(_filter()).selected,
          HistoryFilter.denied);
      expect(_histRows(tester), hasLength(1));
      await finish(tester, ui);
    });

    testWidgets('equal segments across the content width, on a 32 pt track',
        (tester) async {
      // B52: x 24–645 on Stand, where one line holds every label even in
      // the test font. Laid out 44 tall, the 32 pt track centred (A3).
      final ui = await _pump(tester,
          window: stand, requests: [_a()], history: _answered());
      await _pushHistory(tester, ui);
      final c = _ds(tester).colors;
      final control = tester.getRect(_filter());
      expect((control.left, control.right, control.height), (24.0, 645.0, 44.0));
      final track = find.descendant(of: _filter(), matching: _fills(c.control));
      expect(tester.getSize(track).height, 32);
      expect(tester.getRect(track).center.dy, control.center.dy);
      final segments = [
        for (final label in ['All', 'Approved', 'Denied', 'Expired'])
          tester.getRect(find
              .ancestor(of: _segment(label), matching: find.byType(Pressable))
              .first),
      ];
      for (final (i, r) in segments.indexed) {
        expect(r.width, moreOrLessEquals((621 - 4) / 4), reason: 'segment $i');
        expect(r.height, 44, reason: 'segment $i');
        if (i > 0) expect(r.left, moreOrLessEquals(segments[i - 1].right));
      }
      // The thumb sits under the selected segment, 2 pt inside the track.
      final thumb = tester.getRect(find.descendant(
          of: _filter(), matching: find.byType(AnimatedPositionedDirectional)));
      expect(thumb.left, moreOrLessEquals(segments[0].left));
      expect(thumb.width, moreOrLessEquals(segments[0].width));
      expect(thumb.top - tester.getRect(track).top, 2);
      // Neutral: no accent on the control (R5).
      expect(find.descendant(of: _filter(), matching: _fills(c.tint)), findsNothing);
      expect(find.descendant(of: _filter(), matching: _fills(c.approve)), findsNothing);
      expect(_colorOf(tester, _segment('All')), c.label);
      for (final other in ['Approved', 'Denied', 'Expired']) {
        expect(_colorOf(tester, _segment(other)), c.label2, reason: other);
      }
      await finish(tester, ui);
    });

    testWidgets('iPhone (B09): the filter spans x 16–386 in four equal parts',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      final control = tester.getRect(_filter());
      expect((control.left, control.right), (16.0, 386.0));
      expect(control.height, greaterThanOrEqualTo(44));
      final widths = [
        for (final label in ['All', 'Approved', 'Denied', 'Expired'])
          tester
              .getRect(find
                  .ancestor(
                      of: _segment(label), matching: find.byType(Pressable))
                  .first)
              .width,
      ];
      for (final w in widths) {
        expect(w, moreOrLessEquals((370 - 4) / 4));
      }
      await finish(tester, ui);
    });

    testWidgets('a tap in the 44 pt band above or below the track selects',
        (tester) async {
      final ui = await _pump(tester,
          window: stand, requests: [_a()], history: _answered());
      await _pushHistory(tester, ui);
      final control = tester.getRect(_filter());
      final denied = tester.getCenter(_segment('Denied'));
      // The track is 32 tall inside 44: 6 pt above and below still answer.
      await tester.tapAt(Offset(denied.dx, control.top + 2));
      await _settle(tester);
      expect(ui.c.read(historyFilterProvider), HistoryFilter.denied);
      final expired = tester.getCenter(_segment('Expired'));
      await tester.tapAt(Offset(expired.dx, control.bottom - 2));
      await _settle(tester);
      expect(ui.c.read(historyFilterProvider), HistoryFilter.expired);
      await finish(tester, ui);
    });

    testWidgets('the thumb glides to the new segment with a selection haptic',
        (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      haptics.clear();
      final thumb = find.descendant(
          of: _filter(), matching: find.byType(AnimatedPositionedDirectional));
      double leftOf(String label) => tester
          .getRect(find
              .ancestor(of: _segment(label), matching: find.byType(Pressable))
              .first)
          .left;
      final from = tester.getRect(thumb).left;
      await tester.tap(_segment('Denied'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      // Mid-glide: between the two, the same width.
      expect(tester.getRect(thumb).left,
          inExclusiveRange(from, leftOf('Denied')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.getRect(thumb).left, moreOrLessEquals(leftOf('Denied')));
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      // The selected segment again: no haptic, no move.
      await tester.tap(_segment('Denied'));
      await _settle(tester);
      expect(haptics, hasLength(1));
      expect(tester.getRect(thumb).left, moreOrLessEquals(leftOf('Denied')));
      expect(ui.c.read(historyFilterProvider), HistoryFilter.denied);
      await finish(tester, ui);
    });

    testWidgets('Reduce Motion: the thumb jumps', (tester) async {
      final ui = await _pump(tester,
          reduceMotion: true, requests: [_a()], history: _answered());
      await _openHistory(tester);
      final thumb = find.descendant(
          of: _filter(), matching: find.byType(AnimatedPositionedDirectional));
      await tester.tap(_segment('Expired'));
      await tester.pump();
      await tester.pump();
      final target = tester.getRect(find
          .ancestor(of: _segment('Expired'), matching: find.byType(Pressable))
          .first);
      expect(tester.getRect(thumb).left, moreOrLessEquals(target.left));
      await finish(tester, ui);
    });

    testWidgets('semantics: four selectable buttons, one selected',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      SemanticsNode node(String label) => find.semantics
          .byPredicate((n) =>
              n.label == label &&
              n.getSemanticsData().hasAction(SemanticsAction.tap))
          .evaluate()
          .single;
      Tristate selected(String label) =>
          node(label).flagsCollection.isSelected;
      for (final label in ['All', 'Approved', 'Denied', 'Expired']) {
        expect(node(label).flagsCollection.isButton, isTrue, reason: label);
        expect(node(label).rect.height, greaterThanOrEqualTo(44), reason: label);
      }
      expect(selected('All'), Tristate.isTrue);
      expect(selected('Denied'), Tristate.isFalse);
      await _pickFilter(tester, 'Denied');
      expect(selected('Denied'), Tristate.isTrue);
      expect(selected('All'), Tristate.isFalse);
      handle.dispose();
      await finish(tester, ui);
    });

    testWidgets('RTL: the first segment is on the right, the thumb with it',
        (tester) async {
      final ar = lookupAppLocalizations(const Locale('ar'));
      final ui = await _pump(tester,
          locale: const Locale('ar'), requests: [_a()], history: _answered());
      await _openHistory(tester);
      final all = tester.getRect(find
          .ancestor(
              of: _segment(ar.histFilterAll), matching: find.byType(Pressable))
          .first);
      final expired = tester.getRect(find
          .ancestor(
              of: _segment(ar.histExpired), matching: find.byType(Pressable))
          .first);
      expect(all.left, greaterThan(expired.right - 1));
      expect(all.right, moreOrLessEquals(386 - 2));
      expect(expired.left, moreOrLessEquals(16 + 2));
      final thumb = find.descendant(
          of: _filter(), matching: find.byType(AnimatedPositionedDirectional));
      expect(tester.getRect(thumb).right, moreOrLessEquals(all.right));
      await _pickFilter(tester, ar.histExpired);
      expect(tester.getRect(thumb).left, moreOrLessEquals(expired.left));
      expect(ui.c.read(historyFilterProvider), HistoryFilter.expired);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('Bold Text: the labels stay whole', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(boldText: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      expect(MediaQuery.boldTextOf(tester.element(_filter())), isTrue);
      for (final label in ['All', 'Approved', 'Denied', 'Expired']) {
        final paragraph = tester.renderObject<RenderParagraph>(_segment(label));
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        final painted = tester.getRect(_segment(label));
        final control = tester.getRect(_filter());
        expect(painted.top, greaterThanOrEqualTo(control.top), reason: label);
        expect(painted.bottom, lessThanOrEqualTo(control.bottom), reason: label);
      }
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
          'text scale 2.0 at 320 pt: four segments, nothing clips '
          '(${locale.languageCode})', (tester) async {
        final l = lookupAppLocalizations(locale);
        final ui = await _pump(tester,
            window: _narrowPhone,
            textScale: 2,
            locale: locale,
            requests: [_a()],
            history: _answered());
        // At ×2 "All history" is below the window's edge: open it directly.
        await _pushHistory(tester, ui);
        expect(tester.takeException(), isNull);
        final control = tester.getRect(_filter());
        expect((control.left, control.right), (16.0, 304.0));
        // The control grows with text that wraps between words; a word
        // wider than its segment is scaled down whole instead of broken
        // (store capture fix 2026-12-22), so it may keep its 44.
        expect(control.height, greaterThanOrEqualTo(44),
            reason: 'the control grows with the text');
        for (final label in [
          l.histFilterAll,
          l.histApproved,
          l.histDenied,
          l.histExpired,
        ].where((t) => !t.contains(' '))) {
          // One line of footnoteStrong at ×2 is 36; two would be 72.
          expect(tester.getSize(_segment(label)).height, lessThan(50),
              reason: '"$label" is one word: never broken inside');
        }
        for (final label in [
          l.histFilterAll,
          l.histApproved,
          l.histDenied,
          l.histExpired,
        ]) {
          final paragraph =
              tester.renderObject<RenderParagraph>(_segment(label));
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
          final painted = tester.getRect(_segment(label));
          expect(painted.top, greaterThanOrEqualTo(control.top - 0.01));
          expect(painted.bottom, lessThanOrEqualTo(control.bottom + 0.01));
        }
        // Still tappable.
        await _pickFilter(tester, l.histExpired);
        expect(ui.c.read(historyFilterProvider), HistoryFilter.expired);
        await finish(tester, ui);
      });
    }
  });

  // ═══════════════ Clear history (§8.3, A1 #10; RD-20) ═══════════════

  group('Clear history (§8.3)', () {
    testWidgets('⋯ → Clear history… → an action sheet that says what else it '
        'resets; Cancel keeps everything', (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await _openHistory(tester);
      await tester.tap(_more());
      await _settle(tester);
      final c = _ds(tester).colors;
      // The menu: one destructive row.
      final item = find.text('Clear history…');
      expect(item, findsOneWidget);
      expect(_colorOf(tester, item), c.danger);
      expect(ui.c.read(historyProvider), hasLength(4));

      await tester.tap(item);
      await _settle(tester);
      expect(find.text('Clear history?'), findsOneWidget);
      expect(
          find.text('This also resets what the app knows about each IP.'),
          findsOneWidget);
      final action = find.text('Clear history');
      expect(action, findsOneWidget);
      expect(_colorOf(tester, action), c.danger);
      expect(find.text('Cancel'), findsOneWidget);
      expect(ui.c.read(historyProvider), hasLength(4), reason: 'not yet');

      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(find.text('Clear history?'), findsNothing);
      expect(ui.c.read(historyProvider), hasLength(4));
      expect(_histRows(tester), hasLength(4));
      await finish(tester, ui);
    });

    testWidgets('a tap outside the menu or the sheet clears nothing',
        (tester) async {
      final ui = await _pump(tester, requests: [_a()], history: _answered());
      await _openHistory(tester);
      await tester.tap(_more());
      await _settle(tester);
      await tester.tapAt(const Offset(60, 700));
      await _settle(tester);
      expect(find.text('Clear history…'), findsNothing);
      expect(ui.c.read(historyProvider), hasLength(4));

      await tester.tap(_more());
      await _settle(tester);
      await tester.tap(find.text('Clear history…'));
      await _settle(tester);
      await tester.tapAt(const Offset(200, 100));
      await _settle(tester);
      expect(find.text('Clear history?'), findsNothing);
      expect(ui.c.read(historyProvider), hasLength(4));
      await finish(tester, ui);
    });

    testWidgets('confirmed: History is empty and every IP is new again',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      expect(_chipOf(tester, 'B').text, 'Seen before');
      expect(_chipOf(tester, 'C').text, 'Denied before');
      await _openHistory(tester);
      await tester.tap(_more());
      await _settle(tester);
      await tester.tap(find.text('Clear history…'));
      await _settle(tester);
      await tester.tap(find.text('Clear history'));
      await _settle(tester);

      expect(ui.c.read(historyProvider), isEmpty);
      // Still on History, now empty.
      expect(ui.nav.stack, [const RequestsRoot(), const HistoryPage()]);
      expect(find.byType(HistoryRow), findsNothing);
      expect(find.text(en.histEmpty), findsOneWidget);
      // Nothing was answered by clearing.
      expect(ui.spy.denied, isEmpty);
      expect(ui.spy.approved, isEmpty);

      await tapId(tester, 'btn_back');
      await _settle(tester);
      // A1 #10: trust is gone with the history, for good and for bad.
      for (final id in ['A', 'B', 'C']) {
        expect(_chipOf(tester, id).text, 'New IP', reason: id);
        expect(_tileOf(tester, id).kind, SignalKind.caution, reason: id);
      }
      expect(byId('btn_all_history'), findsNothing);
      expect(find.text('ANSWERED · TODAY'), findsNothing);
      // …and the friction returns for the IP that was trusted.
      await _open(tester, 1);
      expect(_band(tester).word, 'New IP');
      await finish(tester, ui);
    });

    // R8: the confirmation opens where the ⋯ is: the left page on the
    // spread, in either text direction (the pages stay physical); the
    // bottom half on Stand / Desk.
    testWidgets('spread, right-to-left: the sheet opens on the left page, '
        'by the ⋯', (tester) async {
      const ar = Locale('ar');
      final l = lookupAppLocalizations(ar);
      final ui = await _pump(tester,
          window: spread, locale: ar, requests: [_a()], history: _answered());
      ui.navigator.push(const HistoryPage());
      await _settle(tester);
      final fold = FrameGeometry.fromContext(
              tester.element(find.byType(HomeShell)))
          .fold!;
      expect(tester.getRect(_more()).right, lessThanOrEqualTo(fold.left));
      await tester.tap(_more());
      await _settle(tester);
      await tester.tap(find.text(l.histClear));
      await _settle(tester);
      final sheet = tester.getRect(find
          .ancestor(
              of: find.text(l.histClearAction), matching: find.byType(ClipRRect))
          .first);
      expect(sheet.right, lessThanOrEqualTo(fold.left));
      await tester.tap(find.text(l.cancel));
      await _settle(tester);
      expect(ui.c.read(historyProvider), hasLength(4));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final w in [stand, desk]) {
      testWidgets('$w: the sheet opens in the bottom half', (tester) async {
        final ui = await _pump(tester,
            window: w, requests: [_a()], history: _answered());
        ui.navigator.push(const HistoryPage());
        await _settle(tester);
        final fold = FrameGeometry.fromContext(
                tester.element(find.byType(HomeShell)))
            .fold!;
        await tester.tap(_more());
        await _settle(tester);
        await tester.tap(find.text('Clear history…'));
        await _settle(tester);
        final action = find.text('Clear history');
        expect(tester.getRect(action).top, greaterThanOrEqualTo(fold.bottom));
        expect(action.hitTestable(), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(ui.c.read(historyProvider), hasLength(4));
        await finish(tester, ui);
      });
    }

    testWidgets('the stored history is deleted, not only hidden (RD-20)',
        (tester) async {
      final h = await Harness.create();
      addTearDown(h.dispose);
      await h.signIn();
      final history = h.container.read(historyProvider.notifier);
      await history.loaded;
      expect(history.isPersistent, isTrue);
      await history.add(answered('one', ip: '192.0.2.50', now: _t0));
      await history.add(answered('two',
          ip: '198.51.100.18', approved: false, now: _t0));
      Future<Iterable<String>> stored() async => (await h.keychain())
          .keys
          .where((k) => k.startsWith(SecureStorageService.historyKeyPrefix));
      expect(await stored(), hasLength(1));

      await history.clear();
      expect(h.container.read(historyProvider), isEmpty);
      expect(await stored(), isEmpty);
      expect(signalForIp('192.0.2.50', h.container.read(historyProvider)).level,
          RiskLevel.newIp);
      expect(
          signalForIp('198.51.100.18', h.container.read(historyProvider)).level,
          RiskLevel.newIp);
    });
  });

  // ═════════════════ History detail (B43, B52; RD-51) ═════════════════

  group('History detail (B43; RD-51)', () {
    Future<Ui> openDetail(
      WidgetTester tester,
      String id, {
      UiWindow window = spread,
      List<AuthRequest>? requests,
      List<HistoryEntry>? history,
      Locale locale = const Locale('en'),
      double textScale = 1,
    }) async {
      final ui = await _pump(tester,
          window: window,
          locale: locale,
          textScale: textScale,
          requests: requests ?? [_a(), _b(), _c()],
          history: history ?? _answered());
      ui.navigator.push(const HistoryPage());
      ui.navigator.showDetail(HistoryDetailPage(id));
      await _settle(tester);
      return ui;
    }

    final detail = find.byType(HistoryDetail);
    SignalBand band(WidgetTester tester) => tester.widget<SignalBand>(
        find.descendant(of: detail, matching: find.byType(SignalBand)));
    List<(SignalKind, double)> tiles(WidgetTester tester) => tester
        .widgetList<SignalTile>(
            find.descendant(of: detail, matching: find.byType(SignalTile)))
        .map((t) => (t.kind, t.size))
        .toList();

    testWidgets('a denied entry: outcome band, at the time, phrase, cells, '
        'from this IP now, account, "This wasn\'t me…"', (tester) async {
      final ui = await openDetail(tester, 'h0940');
      final b = band(tester);
      expect(b.level, BandLevel.denied);
      expect(b.word, 'Denied');
      expect(b.reason, 'Today at 09:40 · answered in 4 s');
      expect(b.left, isNull, reason: 'a record has no timer');
      expect(_headers(tester, detail),
          ['At the time', 'Phrase', 'From this IP now']);
      for (final caps in ['AT THE TIME', 'PHRASE', 'FROM THIS IP NOW']) {
        expect(find.text(caps), findsOneWidget, reason: caps);
      }
      // The band's tile, then "at the time" and "now", both 28.
      expect(tiles(tester), [
        (SignalKind.denied, 36.0),
        (SignalKind.caution, 28.0),
        (SignalKind.danger, 28.0),
      ]);
      expect(find.text('New IP · first sign-in from this IP'), findsOneWidget);
      expect(tester.widget<SmallWells>(find.byType(SmallWells)).words,
          ['copper', 'lagoon', 'thistle', 'orbit', 'velvet']);
      final cells = tester.widget<EvidenceCells>(
          find.descendant(of: detail, matching: find.byType(EvidenceCells)));
      expect((cells.device, cells.ip, cells.stand),
          ('Edge · Windows', '198.51.100.18', false));
      // Now: one denial, no approval, from this IP.
      expect(find.descendant(of: detail, matching: find.text('Denied here before')),
          findsOneWidget);
      expect(find.text('1 denied · 0 approved'), findsOneWidget);
      expect(_text('$kEmail · vault.example.com'), findsOneWidget);
      final wasntMe = find.ancestor(
          of: find.text('This wasn’t me…'), matching: find.byType(DsButton));
      expect(tester.widget<DsButton>(wasntMe).kind, DsButtonKind.neutral);
      expect(tester.getSize(wasntMe).height, 50);

      _expectTopDown(tester, {
        'band': find.descendant(of: detail, matching: find.byType(SignalBand)),
        'AT THE TIME': find.text('AT THE TIME'),
        'signal then': find.text('New IP · first sign-in from this IP'),
        'PHRASE': find.text('PHRASE'),
        'wells': find.byType(SmallWells),
        'cells': find.descendant(of: detail, matching: find.byType(EvidenceCells)),
        'FROM THIS IP NOW': find.text('FROM THIS IP NOW'),
        'signal now': find.descendant(
            of: detail, matching: find.text('Denied here before')),
        'account': _text('$kEmail · vault.example.com'),
        'wasn’t me': wasntMe,
      });
      // The right page, clear of the fold; no decision here (R1).
      final page = tester.getRect(detail);
      expect(page.left, greaterThanOrEqualTo(475.5));
      expect(tester.getRect(wasntMe).left, greaterThanOrEqualTo(495.5));
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);
      expect(_fills(_ds(tester).colors.approve), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('the phrase: five small numbered wells, 3 + 2, always LTR',
        (tester) async {
      _ignoreOverflow();
      for (final locale in const [Locale('en'), Locale('ar')]) {
        final ui = await openDetail(tester, 'h0940', locale: locale);
        Rect well(String word) => tester.getRect(find
            .ancestor(of: find.text(word), matching: find.byType(Container))
            .first);
        final w = [
          for (final word in ['copper', 'lagoon', 'thistle', 'orbit', 'velvet'])
            well(word),
        ];
        for (final r in w) {
          expect(r.height, 36);
          expect(r.width, moreOrLessEquals(w.first.width));
        }
        // 1 2 3 / 4 5, word 1 top-left in every locale (§3.4).
        expect(w[0].top, w[1].top);
        expect(w[1].top, w[2].top);
        expect(w[3].top, w[4].top);
        expect(w[3].top - w[0].bottom, 8);
        expect(w[0].left, lessThan(w[1].left));
        expect(w[1].left, lessThan(w[2].left));
        expect(w[3].left, w[0].left);
        expect(w[4].left, w[1].left);
        for (final (i, word) in
            ['copper', 'lagoon', 'thistle', 'orbit', 'velvet'].indexed) {
          final numeral = find.descendant(
              of: find
                  .ancestor(of: find.text(word), matching: find.byType(Container))
                  .first,
              matching: find.text('${i + 1}'));
          expect(numeral, findsOneWidget, reason: word);
          expect(tester.getRect(numeral).left,
              lessThan(tester.getRect(find.text(word)).left),
              reason: 'the numeral leads');
        }
        await finish(tester, ui);
      }
    });

    testWidgets('"From this IP now" links the request waiting from the same IP',
        (tester) async {
      final ui = await openDetail(tester, 'h0940');
      // C waits from 198.51.100.18, the IP of this entry.
      final row = find.descendant(of: detail, matching: find.byType(NavRow));
      expect(row, findsOneWidget);
      expect(tester.widget<NavRow>(row).label, en.histWaitingFromIpN(1));
      expect(tester.widget<NavRow>(row).link, isTrue);
      await tester.tap(row);
      await _settle(tester);
      expect(ui.nav.stack, [const RequestsRoot(), const VerifyPage('C')]);
      expect(find.byType(VerifyView), findsOneWidget);
      // Opening it answers nothing.
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('no link when nothing waits from that IP, or the IP is blank',
        (tester) async {
      var ui = await openDetail(tester, 'h0902', requests: [_a(), _c()]);
      expect(find.descendant(of: detail, matching: find.byType(NavRow)),
          findsNothing);
      await finish(tester, ui);

      ui = await openDetail(tester, 'blank', requests: [
        pendingRequest('p', ip: '', now: _t0),
      ], history: [
        answered('blank', ip: '', now: _t0),
      ]);
      expect(find.descendant(of: detail, matching: find.byType(NavRow)),
          findsNothing);
      // No IP: no trust either way, then or now.
      expect(find.text('0 denied · 0 approved'), findsOneWidget);
      expect(find.descendant(of: detail, matching: find.text(en.histSignalUnknown)),
          findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('the waiting link is the copy of B43', (tester) async {
      final ui = await openDetail(tester, 'h0940');
      expect(find.text('1 request waiting from this IP'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('"This wasn\'t me…" opens Secure your account, in the same half',
        (tester) async {
      final ui = await openDetail(tester, 'h0940');
      await tester.tap(find.text('This wasn’t me…'));
      await _settle(tester);
      expect(find.text('Secure your account'), findsOneWidget);
      expect(find.text('Did someone else try to sign in?'), findsNothing);
      final sheet = tester.getRect(find.byType(DsSheetFrame));
      expect(sheet.left, greaterThanOrEqualTo(475.5));
      expect(sheet.right, lessThanOrEqualTo(867));
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      expect(ui.nav.top, const HistoryDetailPage('h0940'));
      // History itself is untouched.
      expect(ui.c.read(historyProvider), hasLength(4));
      await finish(tester, ui);
    });

    testWidgets('an approved entry: the green outcome, counts of its IP now',
        (tester) async {
      final ui = await openDetail(tester, 'h0902');
      final b = band(tester);
      expect((b.level, b.word, b.reason),
          (BandLevel.approved, 'Approved', 'Today at 09:02 · answered in 3 s'));
      expect(tiles(tester), [
        (SignalKind.approved, 36.0),
        (SignalKind.neutral, 28.0),
        (SignalKind.neutral, 28.0),
      ]);
      expect(find.descendant(of: detail, matching: find.text('Seen before')),
          findsNWidgets(2), reason: 'at the time, and now');
      expect(find.text('0 denied · 1 approved'), findsOneWidget);
      // B waits from this IP.
      expect(tester.widget<NavRow>(find.descendant(
              of: detail, matching: find.byType(NavRow))).label,
          en.histWaitingFromIpN(1));
      await finish(tester, ui);
    });

    testWidgets('an expired entry: the time tile, when, never "answered in"',
        (tester) async {
      final ui = await openDetail(tester, 'hDec14');
      final b = band(tester);
      expect((b.level, b.word), (BandLevel.gone, 'Expired'));
      expect(b.reason, contains('Dec 14'));
      expect(b.reason, contains('11:05'));
      expect(b.reason, isNot(contains('answered')));
      expect(b.left, isNull);
      expect(tiles(tester).first, (SignalKind.time, 36.0));
      // No phrase was recorded: no PHRASE section.
      expect(_headers(tester, detail), ['At the time', 'From this IP now']);
      expect(find.byType(SmallWells), findsNothing);
      // An expiry is not trust: the IP is still new.
      expect(find.descendant(of: detail, matching: find.text('New IP')),
          findsOneWidget);
      expect(find.text('0 denied · 0 approved'), findsOneWidget);
      expect(find.text('This wasn’t me…'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('"at the time" shows what the request carried then',
        (tester) async {
      final cases = {
        'seenBefore': (SignalKind.neutral, en.histSignalSeen),
        'newIp': (SignalKind.caution, en.histSignalNew),
        'deniedBefore': (SignalKind.danger, en.histSignalDenied),
        'unknownIp': (SignalKind.caution, en.histSignalUnknown),
      };
      for (final MapEntry(key: signal, value: (kind, text)) in cases.entries) {
        final ui = await openDetail(tester, 'x', requests: const [], history: [
          answered('x', ip: '203.0.113.77', signal: signal, now: _t0),
        ]);
        expect(_headers(tester, detail).first, 'At the time', reason: signal);
        expect(tiles(tester)[1], (kind, 28.0), reason: signal);
        final row = find.descendant(of: detail, matching: find.text(text));
        expect(row, findsWidgets, reason: signal);
        // "Now" is computed from today's history, whatever it was then.
        expect(find.text('0 denied · 1 approved'), findsOneWidget);
        expect(tiles(tester)[2], (SignalKind.neutral, 28.0), reason: signal);
        await finish(tester, ui);
      }
    });

    testWidgets('an entry of an older build: no "at the time", no phrase',
        (tester) async {
      final old = HistoryEntry(
        requestId: 'old',
        deviceType: 'Chrome',
        ipAddress: '203.0.113.9',
        approved: true,
        respondedAt: _t0.subtract(const Duration(hours: 1)),
        requestCreatedAt:
            _t0.subtract(const Duration(hours: 1, seconds: 6)).toUtc(),
      );
      final ui = await openDetail(tester, 'old',
          requests: const [], history: [old]);
      expect(_headers(tester, detail), ['From this IP now']);
      expect(find.byType(SmallWells), findsNothing);
      expect(band(tester).reason, 'Today at 08:41 · answered in 6 s');
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('an approved entry offers "This wasn\'t me…" too',
        (tester) async {
      for (final w in [phone, spread]) {
        final ui = await openDetail(tester, 'h0902', window: w);
        expect(find.text('This wasn’t me…'), findsOneWidget, reason: '$w');
        await tester.tap(find.text('This wasn’t me…'));
        await _settle(tester);
        expect(find.text('Secure your account'), findsOneWidget);
        await tapId(tester, 'btn_secure_done');
        await _settle(tester);
        await finish(tester, ui);
      }
    });

    testWidgets('phone: the same detail as a pushed page; Back returns to the list',
        (tester) async {
      final ui = await _pump(tester,
          requests: [_a(), _b(), _c()], history: _answered());
      await _openHistory(tester);
      await tester.tap(_histOf('h0940'));
      await _settle(tester);
      expect(ui.nav.top, const HistoryDetailPage('h0940'));
      expect(find.byType(HistoryList), findsNothing);
      expect(find.byType(PhoneTabBar), findsNothing);
      expect(band(tester).word, 'Denied');
      expect(_headers(tester, detail),
          ['At the time', 'Phrase', 'From this IP now']);
      expect(tester.getRect(find.descendant(
              of: detail, matching: find.byType(SignalBand))).width,
          402, reason: 'the band is full bleed');
      expect(tester.getRect(find.byType(SmallWells)).left, 16);
      expect(tester.takeException(), isNull);
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.top, const HistoryPage());
      expect(_histRows(tester), hasLength(4));
      await finish(tester, ui);
    });

    testWidgets('phone: "This wasn\'t me…" keeps clear of the home indicator',
        (tester) async {
      final ui = await openDetail(tester, 'h0940', window: phone);
      final button = tester.getRect(find.ancestor(
          of: find.text('This wasn’t me…'), matching: find.byType(DsButton)));
      expect(button.bottom, lessThanOrEqualTo(874 - 34));
      await finish(tester, ui);
    });

    testWidgets('Stand (B52): band, phrase, three cells and an inline '
        '"This wasn\'t me…" above the fold', (tester) async {
      final ui = await openDetail(tester, 'h0940', window: stand);
      expect(band(tester).stand, isTrue);
      expect(tiles(tester).first, (SignalKind.denied, 32.0));
      expect(band(tester).reason, 'Today at 09:40 · answered in 4 s');
      // The read zone keeps to the phrase and the cells.
      expect(_headers(tester, detail), ['Phrase']);
      final cells = tester.widget<EvidenceCells>(
          find.descendant(of: detail, matching: find.byType(EvidenceCells)));
      expect((cells.stand, cells.device, cells.ip, cells.history),
          (true, 'Edge · Windows', '198.51.100.18', 'New IP at the time'));
      expect(cells.historyGlyph, AppGlyph.triangleExclamation);
      final wasntMe = find.ancestor(
          of: find.text('This wasn’t me…'), matching: find.byType(DsButton));
      expect(tester.widget<DsButton>(wasntMe).kind, DsButtonKind.inline);
      expect(tester.getSize(wasntMe).height, greaterThanOrEqualTo(44));
      expect(tester.getRect(wasntMe).left, 24);
      expect(tester.getRect(wasntMe).bottom, lessThanOrEqualTo(455.5));
      expect(tester.widget<DsButton>(wasntMe).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('Stand: "This wasn\'t me…" opens Secure your account, whole',
        (tester) async {
      final ui = await openDetail(tester, 'h0940', window: stand);
      await tester.tap(find.text('This wasn’t me…'));
      await _settle(tester);
      expect(find.text('Secure your account'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no overflow');
      // In one half (R8).
      final sheet = tester.getRect(find.byType(DsSheetFrame));
      expect(sheet.top >= 495.5 || sheet.bottom <= 455.5, isTrue);
      await tapId(tester, 'btn_secure_done');
      await _settle(tester);
      await finish(tester, ui);
    });

    // R8: on Stand and Desk it opens in the bottom half (the decide zone),
    // as after Deny, not over the entry in the read zone.
    for (final w in [stand, desk]) {
      testWidgets('$w: "This wasn\'t me…" opens it in the bottom half',
          (tester) async {
        final ui = await openDetail(tester, 'h0940', window: w);
        final fold = FrameGeometry.fromContext(
                tester.element(find.byType(HomeShell)))
            .fold!;
        await tester.tap(find.text('This wasn’t me…'));
        await _settle(tester);
        expect(find.text('Secure your account'), findsOneWidget);
        expect(tester.getRect(find.byType(DsSheetFrame)).top,
            greaterThanOrEqualTo(fold.bottom));
        expect(tester.getRect(byId('btn_secure_done')).top,
            greaterThanOrEqualTo(fold.bottom));
        expect(tester.getRect(byId('btn_secure_done')).bottom,
            lessThanOrEqualTo(w.size.height - w.padding.bottom));
        expect(byId('btn_secure_done').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tapId(tester, 'btn_secure_done');
        await _settle(tester);
        expect(find.text('Secure your account'), findsNothing);
        await finish(tester, ui);
      });
    }

    testWidgets('Stand: the third cell tells the signal the entry had',
        (tester) async {
      final ui = await openDetail(tester, 'h0902', window: stand);
      final cells = tester.widget<EvidenceCells>(
          find.descendant(of: detail, matching: find.byType(EvidenceCells)));
      expect(cells.history, isNot('New IP at the time'));
      expect(find.text('New IP at the time'), findsNothing);
      expect(cells.historyGlyph, isNot(AppGlyph.triangleExclamation));
      await finish(tester, ui);
    });

    testWidgets('text scale 2.0: the phrase words are whole, never cut '
        '(DUO-35)', (tester) async {
      _ignoreOverflow();
      final ui = await openDetail(tester, 'h0940', window: phone, textScale: 2);
      for (final word in ['copper', 'lagoon', 'thistle', 'orbit', 'velvet']) {
        final text = find.text(word);
        expect(tester.widget<Text>(text).overflow, isNot(TextOverflow.ellipsis),
            reason: word);
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse, reason: word);
        // Painted (after any scale-down) inside its well.
        final well = tester.getRect(find
            .ancestor(of: text, matching: find.byType(Container))
            .first);
        final painted = tester.getRect(text);
        expect(painted.left, greaterThanOrEqualTo(well.left), reason: word);
        expect(painted.right, lessThanOrEqualTo(well.right), reason: word);
        expect(painted.top, greaterThanOrEqualTo(well.top), reason: word);
        expect(painted.bottom, lessThanOrEqualTo(well.bottom), reason: word);
      }
      await finish(tester, ui);
    });

    testWidgets('text scale 2.0: the signal rows grow with their text',
        (tester) async {
      final ui = await openDetail(tester, 'h0940', window: phone, textScale: 2);
      for (final text in [
        find.text('New IP · first sign-in from this IP'),
        find.descendant(of: detail, matching: find.text('Denied here before')),
      ]) {
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.size.width, greaterThan(0));
        expect(
            paragraph.size.height,
            greaterThanOrEqualTo(
                paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.5),
            reason: 'the text is not cut');
      }
      await tester.scrollUntilVisible(find.text('1 denied · 0 approved'), 120,
          scrollable: find
              .descendant(of: detail, matching: find.byType(Scrollable))
              .first);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'no overflow');
      await finish(tester, ui);
    });
  });
}
