// Renders the app, with real fonts, in the state of every board of DESIGN.md
// §9 that the signed-in shell or the lock screen can show, for the
// conformance review against docs/design/boards. Off by default:
//   flutter test test/ui/board_shots_test.dart --dart-define=SHOTS_DIR=/abs/dir
// writes, named after the board's file,
//   <dir>/<board>.png   the app at 2× (the system's status bar, camera, home
//                       indicator and keyboard are not the app's: not drawn);
//   <dir>/<board>.txt   every text and identified control with its rect;
//   <dir>/manifest.json [{board, png, texts, state, notes}].
//
// Data: the runtime demo of lib/demo_fixtures.dart (= DESIGN.md §7), with
// what a board needs on top of it:
// - the demo clock stands still at 09:41:00, and the waiting requests are
//   stamped against it, so the countdowns read 4:32 / 3:05 / 0:48;
// - Approve asks for biometrics as in a real session (the demo skips it),
//   answered by a scripted fake;
// - the list was fetched 12 s ago (the demo never fetches);
// - boards with no or one request, and the History boards, take the
//   matching subset of the demo requests / history.
// PIN, Setup, native (ex-*) and documentation (sys-*) boards are not here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart' show User;
// The project is on package:flutter/material.dart (material_ui is not a
// dependency yet): the same notice on every file that imports it.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/live_activity_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/services/settings_sync.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/nav.dart' show StripItem, TouchIdCue;
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

const _dir = String.fromEnvironment('SHOTS_DIR');

/// The renders are 2× (as the mockup renders they are compared with).
const double _dpr = 2;

// ── Demo data (DESIGN.md §7) ──

const _a = 'demo-a', _b = 'demo-b', _c = 'demo-c';
const _abc = [_a, _b, _c];

/// The answered request the History detail boards open (today 09:40, Denied).
const _denied0940 = 'demo-h-1';

/// The answered requests a board has.
enum _Answered {
  /// The whole demo history: the four of §7 and the five earlier approvals
  /// of B's IP that make "Approved here 6 times" true.
  all,

  /// Only the four §7 lists (the History boards draw exactly these).
  listed,
}

/// The demo's waiting requests [ids], stamped against [now] so that each
/// has exactly its §7 time left on the frozen clock.
List<AuthRequest> _waiting(DateTime now, List<String> ids) {
  final asked = demoNow().toUtc();
  return [
    for (final r in demoPendingRequests())
      if (ids.contains(r.id))
        AuthRequest(
          id: r.id,
          publicKey: r.publicKey,
          requestDeviceType: r.requestDeviceType,
          requestIpAddress: r.requestIpAddress,
          fingerprint: r.fingerprint,
          creationDate: now.toUtc().subtract(Duration(
              seconds:
                  (asked.difference(r.creationDate).inMilliseconds / 1000)
                      .round())),
        ),
  ];
}

List<HistoryEntry> _answered(_Answered which) => switch (which) {
      _Answered.all => demoHistoryEntries(),
      _Answered.listed => demoHistoryEntries().take(4).toList(),
    };

// ── Navigation the boards start on ──

HomeNav _verify(String id) =>
    HomeNav(requests: [const RequestsRoot(), VerifyPage(id)]);
const _history = HomeNav(requests: [RequestsRoot(), HistoryPage()]);
const _historyDetail = HomeNav(requests: [
  RequestsRoot(),
  HistoryPage(),
  HistoryDetailPage(_denied0940),
]);
const _settings = HomeNav(tab: HomeTab.settings);

// ── A board ──

typedef _Act = Future<void> Function(WidgetTester tester, _Stage s);
typedef _Check = void Function(WidgetTester tester, _Stage s);

class _Board {
  const _Board(
    this.name,
    this.window, {
    required this.state,
    this.notes = '',
    this.waiting = _abc,
    this.answered = _Answered.all,
    this.nav = const HomeNav(),
    this.lock = false,
    this.light = false,
    this.locale = const Locale('en'),
    this.syncOffered = false,
    this.act,
    this.check,
  });

  /// The board's file stem in docs/design/boards.
  final String name;
  final UiWindow window;

  /// How the scene is driven after it is mounted (for the manifest).
  final String state;
  final String notes;

  /// The demo requests that wait when the scene starts.
  final List<String> waiting;
  final _Answered answered;
  final HomeNav nav;

  /// The lock veil over the skeleton instead of the shell.
  final bool lock;
  final bool light;
  final Locale locale;

  /// Settings sync is available (Firebase is up) and signed out: "Off".
  final bool syncOffered;
  final _Act? act;

  /// Asserts that the scene reached the board's state.
  final _Check? check;
}

/// A mounted board.
class _Stage {
  _Stage(this.board, this.container, this.spy, this.bio, this.boundary,
      this.now);

  final _Board board;
  final ProviderContainer container;
  final SpyRequests spy;
  final UiBio bio;
  final GlobalKey boundary;

  /// The frozen demo clock.
  final DateTime now;

  /// Flutter errors (overflows…) seen while the board was driven.
  final problems = <String>[];

  /// What was seen while the board was driven, for the manifest (a part of
  /// the board's state the app does not show, how the shot was timed).
  final seen = <String>[];

  void collect(WidgetTester tester, String phase) {
    for (Object? e; (e = tester.takeException()) != null;) {
      problems.add('$phase: ${'$e'.split('\n').first}');
    }
  }

  /// The system keyboard with its top edge at [top] (window pt): the view
  /// gets the inset, and loses the bottom safe area it covers.
  void showKeyboard(WidgetTester tester, {required double top}) =>
      _applyView(tester, board.window,
          keyboard: board.window.size.height - top);
}

// ── Mounting ──

void _applyView(WidgetTester tester, UiWindow w, {double keyboard = 0}) {
  FakeViewPadding fake(EdgeInsets e) => FakeViewPadding(
        left: e.left * _dpr,
        top: e.top * _dpr,
        right: e.right * _dpr,
        bottom: e.bottom * _dpr,
      );
  tester.view.devicePixelRatio = _dpr;
  tester.view.physicalSize = w.size * _dpr;
  tester.view.viewPadding = fake(w.padding);
  tester.view.padding =
      fake(keyboard > 0 ? w.padding.copyWith(bottom: 0) : w.padding);
  tester.view.viewInsets = fake(EdgeInsets.only(bottom: keyboard));
}

/// What the Duo bridge says about the hinge of [w] (null: no bridge).
String? _hingeOf(UiWindow w) => switch (w.geometry?.hinge) {
      null => null,
      HingeStatus.closed => 'closed',
      HingeStatus.halfOpen => 'partiallyOpen',
      HingeStatus.flat => 'fullyOpen',
      HingeStatus.unknown => 'unknown',
    };

Future<_Stage> _mount(WidgetTester tester, _Board b) async {
  final w = b.window;
  _applyView(tester, w);
  addTearDown(tester.view.reset);
  mockPrivacyChannel(tester);
  // On screen, as on a device: the lock's automatic prompt waits for it.
  if (b.lock) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
  // §9 B16 / B37 / B45: Auto-lock "1 min"; everything else is the default.
  SharedPreferences.setMockInitialValues({'settings.lock_timeout': 60});
  final prefs = await SharedPreferences.getInstance();
  if (b.syncOffered) {
    firebaseReady = true;
    addTearDown(() => firebaseReady = false);
  }

  // The demo's day at 09:41:00, standing still.
  final day = demoNow();
  final now = DateTime(day.year, day.month, day.day, 9, 41);
  final spy = SpyRequests(_waiting(now, b.waiting));
  // A Face ID iPhone; the Duo (a hinge) is Touch ID only (R12).
  final hinge = _hingeOf(w);
  final bio = UiBio(
    types: [
      hinge == null ? BiometricType.face : BiometricType.fingerprint,
    ],
    // B08 / B32 / B47: the lock's own prompt is up and stays unanswered (the
    // Duo's Touch ID cue shows only while it is pending, §5.24).
    answer: b.lock ? Completer<bool>() : true,
  );
  final container = ProviderContainer(overrides: [
    settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
    ...runtimeDemoOverrides(),
    // On top of the runtime demo (a later override wins):
    runtimeDemoScopeProvider.overrideWithValue(false),
    requestClockProvider.overrideWithValue(() => now),
    authRequestsProvider.overrideWith(() => spy),
    historyProvider
        .overrideWith((ref) => HistoryNotifier.inMemory(_answered(b.answered))),
    requestsWatchProvider.overrideWith((ref) => RequestsWatch(
        lastChecked: now.subtract(const Duration(seconds: 12)))),
    biometricServiceProvider.overrideWithValue(bio),
    liveActivitySupportedProvider.overrideWith((ref) async => true),
    authStateProvider.overrideWith((ref) => Stream<User?>.value(null)),
    homeNavProvider.overrideWith((ref) => HomeNavNotifier(b.nav)),
    // B47: the lock counts what the unlocked shell last saw (RD-60a); it
    // never reads the list itself.
    if (b.lock) isLockedProvider.overrideWith((ref) => true),
    if (b.lock)
      lastPendingExpiriesProvider.overrideWith((ref) => [
            for (final r in _waiting(now, b.waiting))
              now.add(r.remaining(now)),
          ]),
    if (hinge != null) duoBridge(tester, hinge: hinge),
  ]);
  // The session and the bridge's first report are there before the first
  // frame, as when the app shows the shell.
  await container.read(sessionProvider.future);
  if (hinge != null) {
    final duo = container.read(duoGeometryServiceProvider);
    for (var i = 0; i < 10 && duo.state.value == null; i++) {
      await tester.idle();
    }
  }

  final geometry = ValueNotifier<DuoGeometry?>(w.geometry);
  addTearDown(geometry.dispose);
  final boundary = GlobalKey();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: b.locale,
        themeMode: b.light ? ThemeMode.light : ThemeMode.dark,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (context, child) =>
            AppFrame(duoGeometry: geometry, child: child!),
        home: b.lock
            ? const UnlockShell(locked: true, child: LockSkeleton())
            : const HomeShell(),
      ),
    ),
  ));
  await tester.pump();
  // Past the band's settle (400 ms) and the decision guard (500 ms).
  await tester.pump(const Duration(milliseconds: 700));
  return _Stage(b, container, spy, bio, boundary, now);
}

// ── Driving ──

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.tap(byId(id).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Deny: the request is answered and the follow-up sheet opens.
Future<void> _deny(WidgetTester tester, _Stage s) => _tap(tester, 'btn_deny');

/// Deny, then "Yes, it wasn't me": the Secure your account sheet.
Future<void> _denyThenSecure(WidgetTester tester, _Stage s) async {
  await _tap(tester, 'btn_deny');
  await tester.pump(const Duration(milliseconds: 600));
  await _tap(tester, 'btn_deny_follow_yes');
}

/// Approve with a biometric that matches.
Future<void> _approve(WidgetTester tester, _Stage s) =>
    _tap(tester, 'btn_approve');

/// Approve while the biometric prompt stays open.
Future<void> _approveWaiting(WidgetTester tester, _Stage s) async {
  s.bio.answer = Completer<bool>();
  await _tap(tester, 'btn_approve');
}

/// The request [id] leaves the list (answered elsewhere, withdrawn).
_Act _vanish(String id) => (tester, s) async {
      s.spy.setItems(_waiting(s.now, [
        for (final other in s.board.waiting)
          if (other != id) other,
      ]));
      await tester.pump();
    };

/// The screen starts being recorded or mirrored.
Future<void> _captured(WidgetTester tester, _Stage s) =>
    sendPrivacyEvent(tester, true);

/// Compare-and-type on the cover (§5.9): the field has focus, the keyboard
/// is up (its top at y 418, §4.5) and "unwrapp" is typed.
Future<void> _typeOnCover(WidgetTester tester, _Stage s) async {
  // A caret that does not blink away at the moment of the shot.
  EditableText.debugDeterministicCursor = true;
  addTearDown(() => EditableText.debugDeterministicCursor = false);
  final field = find.byType(EditableText);
  await tester.showKeyboard(field);
  await tester.pump();
  s.showKeyboard(tester, top: 418);
  await tester.pump();
  await tester.enterText(field, 'unwrapp');
  await tester.pump();
}

/// "Log out" at the end of the Settings list; then the list goes back to
/// its top, where the board draws it under the scrim.
Future<void> _logoutSheet(WidgetTester tester, _Stage s) async {
  final list = find
      .descendant(
          of: find.byType(SettingsRootView),
          matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(byId('btn_logout'), 240, scrollable: list);
  await tester.pump(const Duration(milliseconds: 300));
  await _tap(tester, 'btn_logout');
  tester.state<ScrollableState>(list).position.jumpTo(0);
  await tester.pump();
}

Future<void> _denyAllSheet(WidgetTester tester, _Stage s) =>
    _tap(tester, 'btn_deny_all');

/// Steps the Touch ID cue, when there is one, to the bright end of its
/// pulse (1.2 s a turn); false without a cue.
Future<bool> _cueAtFull(WidgetTester tester) async {
  final cue = find.byType(TouchIdCue);
  if (cue.evaluate().isEmpty) return false;
  final opacity =
      find.descendant(of: cue.first, matching: find.byType(Opacity));
  for (var i = 0; i < 60; i++) {
    if (tester.widget<Opacity>(opacity.first).opacity > 0.995) break;
    await tester.pump(const Duration(milliseconds: 25));
  }
  return true;
}

// ── Output ──

Future<void> _shoot(WidgetTester tester, _Stage s) async {
  final boundary = s.boundary.currentContext!.findRenderObject()!
      as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_dir/${s.board.name}.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Every text and identified control on screen with its rect (window pt),
/// top to bottom: `T`ext, `E`ditable text, `ID` = a Semantics identifier.
/// A lower-case kind is not reachable by a tap at its centre: under a scrim
/// or a sheet, or drawn without taking pointers.
String _describe(WidgetTester tester, Size size) {
  final screen = Offset.zero & size;
  final rows = <(double, double, String)>[];
  String range(double a, double b) =>
      '${a.toStringAsFixed(1)}-${b.toStringAsFixed(1)}';
  // Bidi isolates and marks are not for reading.
  String plain(String s) => s
      .replaceAll(RegExp('[\u2066-\u2069\u200e\u200f]'), '')
      .replaceAll('\n', ' / ');

  void add(Element e, String kind, String Function(Rect r) text) {
    final box = e.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (r.isEmpty || !r.overlaps(screen)) return;
    final hit = screen.contains(r.center) &&
        tester.hitTestOnBinding(r.center).path.any((p) => p.target == box);
    rows.add((r.top, r.left, '${hit ? kind : kind.toLowerCase()} ${text(r)}'));
  }

  String styled(Rect r, TextStyle? style, String text) {
    final size = style?.fontSize;
    final weight = style?.fontWeight?.value;
    return 'y${range(r.top, r.bottom)} x${range(r.left, r.right)} '
        '${size == null ? '-' : '${size.toStringAsFixed(0)}px'} '
        '${weight ?? '-'} ${plain(text)}';
  }

  for (final e in find.byType(RichText).evaluate()) {
    final span = (e.widget as RichText).text;
    final text = span.toPlainText();
    // The field's own hint is transparent (its placeholder is drawn apart).
    if (plain(text).trim().isEmpty || span.style?.color?.a == 0) continue;
    add(e, 'T', (r) => styled(r, span.style, text));
  }
  for (final e in find.byType(EditableText).evaluate()) {
    final w = e.widget as EditableText;
    add(e, 'E', (r) => styled(r, w.style, w.controller.text));
  }
  for (final e in find
      .byWidgetPredicate(
          (w) => w is Semantics && w.properties.identifier != null)
      .evaluate()) {
    final id = (e.widget as Semantics).properties.identifier!;
    add(
        e,
        'ID',
        (r) => '$id ${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)} '
            '@${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)}');
  }
  rows.sort((p, q) {
    final byTop = p.$1.compareTo(q.$1);
    return byTop != 0 ? byTop : p.$2.compareTo(q.$2);
  });
  return [
    'ROOT ${size.width.toStringAsFixed(0)}x${size.height.toStringAsFixed(0)}',
    for (final row in rows) row.$3,
  ].join('\n');
}

File get _manifest => File('$_dir/manifest.json');

/// The manifest's entries by board (empty without a readable manifest).
Map<String, Map<String, dynamic>> _recorded() {
  final byBoard = <String, Map<String, dynamic>>{};
  if (!_manifest.existsSync()) return byBoard;
  try {
    for (final item in jsonDecode(_manifest.readAsStringSync()) as List) {
      final entry = Map<String, dynamic>.from(item as Map);
      byBoard['${entry['board']}'] = entry;
    }
  } on FormatException {
    // A broken manifest is written anew.
  }
  return byBoard;
}

/// Writes the manifest: the boards in their order; entries of boards this
/// run did not render stay (a run may render one board).
void _writeManifest(Map<String, Map<String, dynamic>> byBoard) {
  _manifest
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert([
          for (final b in _boards)
            if (byBoard[b.name] case final entry?) entry,
        ])}\n');
}

/// Drops what an earlier run left of [b]: if this run fails, no stale shot
/// stands in for it.
void _forget(_Board b) {
  for (final ext in ['png', 'txt']) {
    final file = File('$_dir/${b.name}.$ext');
    if (file.existsSync()) file.deleteSync();
  }
  final byBoard = _recorded();
  if (byBoard.remove(b.name) != null) _writeManifest(byBoard);
}

/// "A" of `demo-a`.
String _letter(String id) => id.split('-').last.toUpperCase();

/// How [b] is set up and driven, for the manifest.
String _sceneOf(_Board b) {
  final hinge = _hingeOf(b.window);
  final frame = hinge == null
      ? '${b.window}'
      : '${b.window} (iPhone Duo, hinge $hinge)';
  final waiting = b.waiting.isEmpty
      ? 'nothing waiting'
      : 'waiting ${b.waiting.map(_letter).join(', ')}';
  final answered = switch (b.answered) {
    _Answered.all => 'the whole demo history',
    _Answered.listed => 'the four answered requests of §7',
  };
  String page(HomePage p) => switch (p) {
        RequestsRoot() => 'Requests',
        VerifyPage(:final requestId) => 'Verify ${_letter(requestId)}',
        HistoryPage() => 'History',
        HistoryDetailPage() => 'History detail (today 09:40, Denied)',
        PinRoot() => 'PIN tools',
        PinToolPage(:final tool) => 'PIN $tool',
        SettingsRoot() => 'Settings',
        SettingsSubPage(:final id) => 'Settings $id',
      };
  final start = b.lock
      ? 'UnlockShell(locked) over LockSkeleton'
      : 'HomeShell on ${b.nav.stack.map(page).join(' › ')}';
  return '$frame, ${b.light ? 'Light' : 'Dark'}, ${b.locale.languageCode}; '
      'demo data on the 09:41 clock: $waiting, $answered; $start. ${b.state}';
}

// ── One board, start to file ──

Future<void> _render(WidgetTester tester, _Board b) async {
  _forget(b);
  final s = await _mount(tester, b);
  s.collect(tester, 'mount');
  if (b.act != null) {
    await b.act!(tester, s);
    // Sheets (250 ms), pane swaps and the guard are over; an approved
    // request is still on screen (it goes back after 1.5 s on compact).
    await tester.pump(const Duration(milliseconds: 700));
  }
  if (await _cueAtFull(tester)) {
    s.seen.add('The Touch ID cue is shot at the bright end of its pulse.');
  }
  s.collect(tester, 'act');

  await _shoot(tester, s);
  final texts = File('$_dir/${b.name}.txt')
    ..writeAsStringSync('${_describe(tester, b.window.size)}\n');

  // The shot is kept either way; a scene that missed the board's state says
  // so in the manifest and fails the test.
  Object? wrongState;
  StackTrace? wrongStateAt;
  try {
    if (!b.lock) expect(find.byType(HomeShell), findsOneWidget);
    b.check?.call(tester, s);
  } catch (e, st) {
    wrongState = e;
    wrongStateAt = st;
  }
  s.collect(tester, 'check');
  _writeManifest(_recorded()
    ..[b.name] = {
      'board': b.name,
      'png': '$_dir/${b.name}.png',
      'texts': texts.path,
      'state': _sceneOf(b),
      'notes': [
        if (b.notes.isNotEmpty) b.notes,
        ...s.seen,
        if (wrongState != null)
          'NOT IN THE BOARD\'S STATE: ${switch (wrongState) {
            TestFailure(:final message) => '$message'.trim(),
            _ => '$wrongState',
          }}',
        for (final p in s.problems) 'Flutter error, $p',
      ].join(' '),
    });

  // A prompt that was left open is dismissed before the tree goes.
  if (s.bio.answer case final Completer<bool> prompt
      when !prompt.isCompleted) {
    prompt.complete(false);
    await tester.pump();
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  s.container.dispose();
  tester.takeException();

  if (wrongState != null) {
    Error.throwWithStackTrace(wrongState, wrongStateAt!);
  }
  expect(s.problems, isEmpty, reason: 'Flutter errors while rendering');
}

// ── Fonts ──

/// The app's faces as on a phone: SF for the system family, the bundled
/// JetBrains Mono. A missing file fails the run (the test font draws boxes).
Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) fail('Font for "$family" not found: $path');
    final loader = FontLoader(family)
      ..addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }

  const sf = '/System/Library/Fonts/SFNS.ttf';
  for (final family in [
    'Roboto',
    '.SF UI Display',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
  ]) {
    await load(family, sf);
  }
  // The design's text styles fall back to ".SF UI Text": Arabic comes from
  // there (SFNS has no Arabic; on a phone the system adds SF Arabic).
  await load('.SF UI Text', '/System/Library/Fonts/SFArabic.ttf');
  await load('JetBrains Mono',
      'assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf');
}

// ── Expectations ──

final AppLocalizations _ar = lookupAppLocalizations(const Locale('ar'));

void _shows(String text) =>
    expect(find.text(text), findsWidgets, reason: '"$text" is on screen');

/// A strip item named [label] (drawn as its symbol only, §13 A8).
void _stripHas(WidgetTester tester, String label) => expect(
    tester
        .widgetList<StripItem>(find.byType(StripItem))
        .map((i) => i.label),
    contains(label));

void _showsNot(String text) =>
    expect(find.text(text), findsNothing, reason: '"$text" is not on screen');

void _showsId(String id) =>
    expect(byId(id), findsWidgets, reason: '#$id is on screen');

String _caps(String s) => s.toUpperCase();

/// Verify A among three: New IP, 1 of 3, word 3 to type, Approve locked.
void _verifyA(WidgetTester tester, _Stage s) {
  _shows(en.bandNewIp);
  _shows(en.verifyPace(1, 3));
  _shows(en.verifyCompareType(3));
  _shows(en.verifyFieldPlaceholder(3));
  _shows(en.dockLockedHint(3));
  expect(s.spy.approved, isEmpty);
}

/// Verify B alone: Seen before, all five words, Approve ready.
void _verifyBAlone(WidgetTester tester, _Stage s) {
  _shows(en.bandSeenBefore);
  _shows(en.verifyCompareAll);
  _showsNot(en.verifyRequestOf(1, 1));
  expect(find.byType(TextField), findsNothing);
}

void _threeWaiting(WidgetTester tester, _Stage s) {
  _shows(en.reqPaceBannerN(3));
  _shows(_caps(en.reqWaiting(3)));
  _shows(_caps(en.reqAnsweredToday));
  _showsId('request_row_2');
  expect(find.byType(VerifyView), findsNothing);
}

void _allClear(WidgetTester tester, _Stage s) {
  _shows(en.reqEmptyTitle);
  _shows(_caps(en.reqAnsweredToday));
  _showsNot(_caps(en.reqWaiting(1)));
}

void _approved(WidgetTester tester, _Stage s) {
  _shows(en.bandApproved);
  _shows(en.dockReturning);
  _shows(en.dockBackToRequests);
  expect(s.bio.reasons, [en.approveBiometricReason]);
  expect(s.spy.approved, [_b]);
}

void _vanished(WidgetTester tester, _Stage s) {
  _showsId('verify_gone');
  _shows(en.bandGone);
  _shows(en.verifyCompareAll);
  _shows(en.dockBackToRequests);
  _showsNot(en.dockDeny);
  expect(find.byType(TextField), findsNothing);
}

void _denyFollowUp(WidgetTester tester, _Stage s) {
  _shows(en.bandDenied);
  _shows(en.denyFollowTitle);
  _showsId('btn_deny_follow_yes');
  _showsId('btn_deny_follow_no');
  expect(s.spy.denied, [_a]);
}

void _historyList(WidgetTester tester, _Stage s) {
  _shows(en.histFilterAll);
  _shows(_caps(en.histToday));
  _shows(_caps(en.histYesterday));
  _shows(en.histFooter);
  expect(find.byKey(const ValueKey('hist_demo-h-4')), findsOneWidget);
}

/// The lock's prompt is up and unanswered (the automatic one waits for the
/// keychain, which a widget test does not answer in time).
Future<void> _unlockPrompt(WidgetTester tester, _Stage s) =>
    _tap(tester, 'btn_unlock');

_Check _locked(String method) => (tester, s) {
      _shows(en.lockTitle);
      _shows(en.lockWaitingCount(3));
      _shows(en.lockUnlockWith(method));
      expect(find.byType(HomeShell), findsNothing);
      if (method == 'Touch ID') {
        _shows(en.lockSideButton);
        expect(find.byType(TouchIdCue), findsOneWidget);
      } else {
        expect(find.byType(TouchIdCue), findsNothing);
      }
    };

// ── The boards (DESIGN.md §9.1–§9.8, in their order) ──

final List<_Board> _boards = [
  // §9.1 phone-core
  _Board('Main', phone,
      nav: _verify(_a),
      state: 'Nothing more: Approve is locked until word 3 is typed.',
      check: (tester, s) {
        _verifyA(tester, s);
        _shows(en.verifyRequestOf(1, 3));
      }),
  const _Board('ph-requests-waiting', phone,
      state: 'Nothing more: three wait, nothing is selected.',
      check: _threeWaiting),
  const _Board('ph-requests-clear', phone,
      waiting: [],
      state: 'Nothing more: nothing waits.',
      check: _allClear),
  _Board('ph-verify-known', phone,
      waiting: const [_b],
      nav: _verify(_b),
      state: 'Nothing more: the only request, Approve is ready.',
      check: (tester, s) {
        _verifyBAlone(tester, s);
        _shows(en.dockHint);
        _shows(en.dockApprove);
      }),
  _Board('ph-verify-approved', phone,
      waiting: const [_b],
      nav: _verify(_b),
      state: 'Approve tapped, Face ID matched (scripted), the server took '
          'it; shot 0.8 s later, before the 1.5 s return to Requests.',
      act: _approve,
      check: _approved),
  _Board('ph-verify-vanished', phone,
      nav: _verify(_c),
      state: 'Then C left the waiting list (answered elsewhere / withdrawn) '
          'while its Verify was open; A and B still wait.',
      act: _vanish(_c),
      check: _vanished),
  _Board('ph-deny-followup', phone,
      nav: _verify(_a),
      state: 'Deny tapped: A is denied and the follow-up sheet is open.',
      act: _deny,
      check: _denyFollowUp),
  _Board('ph-lock', phone,
      lock: true,
      state: 'Locked; its unlock prompt is up, unanswered.',
      act: _unlockPrompt,
      check: _locked('Face ID')),

  // §9.2 phone-more
  _Board('ph-history', phone,
      nav: _history,
      answered: _Answered.listed,
      state: 'Nothing more: filter All.',
      notes: 'History holds only the four answered requests §7 lists; the '
          'app\'s demo history also has five older approvals of 192.0.2.50 '
          '(Dec 9–13), which would add five day groups.',
      check: (tester, s) {
        _historyList(tester, s);
        _shows(en.histTitle);
      }),
  _Board('ph-secure-account', phone,
      nav: _verify(_a),
      state: 'Deny tapped, then "Yes, it wasn\'t me" in the follow-up '
          'sheet: Secure your account is open at its large detent.',
      act: _denyThenSecure,
      check: (tester, s) {
        _shows(en.secureTitle);
        _shows(en.secureChangePassword);
        _showsId('btn_secure_done');
        expect(s.spy.denied, [_a]);
      }),
  _Board('ph-settings', phone,
      nav: _settings,
      syncOffered: true,
      state: 'Nothing more: the list is at its top.',
      notes: 'Auto-lock is set to 1 min, Live Activity is supported and '
          'Settings sync is offered but signed out (as on the board).',
      check: (tester, s) {
        _shows(en.setApproveWith('Face ID'));
        _shows(en.setLiveActivity);
        _shows(en.setSettingsSync);
        _showsNot(en.setLockClosed);
      }),
  _Board('ph-logout-sheet', phone,
      nav: _settings,
      syncOffered: true,
      state: 'The list was scrolled to its end and "Log out" tapped: the '
          'action sheet is open.',
      notes: 'After the tap the list was put back to its top (the board '
          'draws Settings unscrolled under the scrim); on a phone "Log out" '
          'is reached only by scrolling, so the real background is the end '
          'of the list.',
      act: _logoutSheet,
      check: (tester, s) {
        _shows(en.setLogoutBody);
        _showsId('btn_logout_confirm');
        _shows(en.cancel);
      }),
  _Board('ph-deny-all-sheet', phone,
      state: '"Deny all" tapped in the pace banner: the action sheet is '
          'open, nothing is denied yet.',
      act: _denyAllSheet,
      check: (tester, s) {
        _shows(en.denyAllTitleN(3));
        _showsId('btn_deny_all_confirm');
        expect(s.spy.denied, isEmpty);
      }),

  // §9.4 outer
  const _Board('out-requests-waiting', cover,
      state: 'Nothing more: three wait, nothing is selected.',
      check: _threeWaiting),
  _Board('out-verify-new', cover,
      nav: _verify(_a),
      state: 'Nothing more: Approve is locked until word 3 is typed.',
      check: _verifyA),
  _Board('out-verify-typing', cover,
      nav: _verify(_a),
      state: 'The type-word field has focus, the keyboard is up (bottom '
          'view inset 260: its top at y 418) and "unwrapp" is typed.',
      notes: 'The system keyboard is not the app\'s: y 418–678 is empty in '
          'the shot. The caret is held visible.',
      act: _typeOnCover,
      check: (tester, s) {
        _shows(en.bandNewIp);
        _shows(en.verifyCompareType(3));
        _shows('unwrapp');
        // Compare-and-type: the question and the cells are collapsed.
        _showsNot(en.verifyQuestion);
        _showsNot(en.verifyDevice);
        expect(s.spy.approved, isEmpty);
      }),
  _Board('out-verify-touchid', cover,
      waiting: const [_b],
      nav: _verify(_b),
      state: 'Approve tapped; the Touch ID prompt is left open (a scripted '
          'biometric that does not answer).',
      act: _approveWaiting,
      check: (tester, s) {
        _verifyBAlone(tester, s);
        _shows(en.dockBiometricPending('Touch ID'));
        _shows(en.dockSideButton);
        expect(s.bio.reasons, [en.approveBiometricReason]);
        expect(s.spy.approved, isEmpty);
        if (find.byType(TouchIdCue).evaluate().isEmpty) {
          s.seen.add('The app draws no Touch ID cue in the strip while the '
              'prompt is open (the board has the capsule, glyph and label '
              'in the hardware lane).');
        }
      }),
  _Board('out-verify-approved', cover,
      waiting: const [_b],
      nav: _verify(_b),
      state: 'Approve tapped, Touch ID matched (scripted), the server took '
          'it; shot 0.8 s later, before the 1.5 s return to Requests.',
      act: _approve,
      check: _approved),
  _Board('out-verify-captured', cover,
      waiting: const [_b],
      nav: _verify(_b),
      state: 'The native side reported that the screen is recorded or '
          'mirrored (privacy event "captured").',
      act: _captured,
      check: (tester, s) {
        _verifyBAlone(tester, s);
        _showsId('text_approve_blocked_capture');
        _shows(en.dockCaptured);
        _shows(en.dockDeny);
      }),
  _Board('out-verify-vanished', cover,
      nav: _verify(_c),
      state: 'Then C left the waiting list (answered elsewhere / withdrawn) '
          'while its Verify was open; A and B still wait.',
      act: _vanish(_c),
      check: _vanished),
  _Board('out-lock', cover,
      lock: true,
      state: 'Locked; its unlock prompt is up, unanswered.',
      act: _unlockPrompt,
      check: _locked('Touch ID')),

  // §9.5 outer-more
  const _Board('out-requests-clear', cover,
      waiting: [],
      state: 'Nothing more: nothing waits.',
      check: _allClear),
  _Board('out-verify-danger', cover,
      nav: _verify(_c),
      state: 'Nothing more: Approve is locked until word 4 is typed.',
      check: (tester, s) {
        _shows(en.bandDeniedBefore);
        _shows(en.verifyCompareType(4));
        _shows(en.verifyFieldPlaceholder(4));
        _shows(en.dockLockedHint(4));
      }),
  _Board('out-history', cover,
      nav: _history,
      answered: _Answered.listed,
      state: 'Nothing more: filter All.',
      notes: 'History holds only the four answered requests §7 lists (see '
          'ph-history).',
      check: (tester, s) {
        _historyList(tester, s);
        // §13 A8: the strip shows symbols only; the items carry the names.
        _stripHas(tester, en.stripBack);
        _stripHas(tester, en.stripMore);
      }),
  _Board('out-settings', cover,
      nav: _settings,
      syncOffered: true,
      state: 'Nothing more: the list is at its top.',
      notes: 'Auto-lock is set to 1 min, Live Activity is supported and '
          'Settings sync is offered but signed out (as on the board).',
      check: (tester, s) {
        _shows(en.setApproveWith('Touch ID'));
        _shows(en.setLockClosed);
        _shows(en.setWipeClosed);
        _shows(en.setLiveActivity);
      }),
  _Board('out-deny-followup', cover,
      nav: _verify(_a),
      state: 'Deny tapped: A is denied and the follow-up sheet is open.',
      act: _deny,
      check: _denyFollowUp),
  _Board('out-verify-ar', cover,
      nav: _verify(_a),
      locale: const Locale('ar'),
      state: 'Nothing more: Approve is locked until word 3 is typed.',
      notes: 'The system is left to right (the strip stays on the right); '
          'only the app\'s language is Arabic. The fixed mockup render is '
          'audit_fix/out-verify-ar.png (audit_final has the shifted one).',
      check: (tester, s) {
        _shows(_ar.bandNewIp);
        _shows(_ar.verifyCompareType(3));
        _shows(_ar.dockDeny);
        _stripHas(tester, _ar.stripBack);
        // R2: Approve trailing — on the left in RTL.
        expect(tester.getCenter(byId('btn_approve').first).dx,
            lessThan(tester.getCenter(byId('btn_deny').first).dx));
        expect(Directionality.of(tester.element(find.byType(VerifyView))),
            TextDirection.rtl);
      }),

  // §9.6 inner-land
  _Board('inL-list-verify', spread,
      nav: _verify(_a),
      state: 'Nothing more: A is selected on the left page.',
      check: (tester, s) {
        _verifyA(tester, s);
        _shows(en.reqPaceBannerN(3));
        _showsId('request_row_2');
      }),
  _Board('inL-choose', spread,
      state: 'Nothing more: three wait, nothing is selected.',
      check: (tester, s) {
        _threeWaiting(tester, s);
        _shows(en.reqChooseTitle);
      }),
  // §13 A10 / A11: nothing waits on the spread. The left page says so,
  // with the account, the watch line and "Check now" under it; the right
  // page says how, its face on the line of the left face.
  _Board('inL-clear', spread,
      waiting: const [],
      state: 'Nothing more: nothing waits.',
      check: (tester, s) {
        _allClear(tester, s);
        _shows(en.reqHowTitle);
        _shows(en.reqStep1);
        _shows(en.reqStep3);
        _showsNot(en.reqEmptyBody);
        final left = tester.getRect(find.text(en.reqEmptyTitle));
        final right = tester.getRect(find.text(en.reqHowTitle));
        final check = tester.getRect(find.text(en.reqCheckNow));
        expect(check.top, greaterThan(left.bottom),
            reason: '"Check now" sits under "No sign-in requests"');
        expect(right.top, closeTo(left.top, 0.5),
            reason: 'both pages read level (owner, 2026-12-23)');
      }),
  _Board('inL-history-detail', spread,
      nav: _historyDetail,
      answered: _Answered.listed,
      state: 'Nothing more: the entry is selected on the left page.',
      notes: 'History holds only the four answered requests §7 lists (see '
          'ph-history).',
      check: (tester, s) {
        _historyList(tester, s);
        _shows(en.bandDenied);
        _shows(_caps(en.histAtTheTime));
        _shows(_caps(en.histFromIpNow));
        _shows(en.histWasntMe);
      }),
  _Board('inL-settings', spread,
      nav: _settings,
      syncOffered: true,
      state: 'Nothing more: Security is the category shown.',
      notes: 'Auto-lock is set to 1 min and Settings sync is offered (the '
          'Sync category), as on the board.',
      check: (tester, s) {
        _showsId('setting_category_security');
        _showsId('setting_category_sync');
        _shows(en.setApproveWith('Touch ID'));
        _shows(en.setLockClosed);
      }),
  _Board('inL-lock', spread,
      lock: true,
      state: 'Locked; its unlock prompt is up, unanswered.',
      act: _unlockPrompt,
      check: _locked('Touch ID')),
  _Board('inL-deny-followup', spread,
      nav: _verify(_a),
      state: 'Deny tapped: A is denied (it moved to Answered on the left '
          'page) and the follow-up sheet is open in the right half.',
      act: _deny,
      check: (tester, s) {
        _denyFollowUp(tester, s);
        _shows(_caps(en.reqWaiting(2)));
        // R8: the sheet opens in one half, clear of the fold band.
        expect(tester.getRect(find.text(en.denyFollowTitle)).left,
            greaterThan(495));
      }),

  // §9.7 inner-port
  _Board('inP-read-decide', stand,
      nav: _verify(_a),
      state: 'Nothing more: Approve is locked until word 3 is typed.',
      check: (tester, s) {
        _verifyA(tester, s);
        _shows(_caps(en.reqAlsoWaiting(2)));
        _shows(en.dockApproveWith('Touch ID'));
      }),
  _Board('tab-desk', desk,
      nav: _verify(_b),
      state: 'Nothing more: Approve is locked until word 2 is typed.',
      check: (tester, s) {
        _shows(en.bandSeenBefore);
        _shows(en.verifyCompareType(2));
        _shows(en.verifyFieldPlaceholder(2));
        _shows(_caps(en.reqAlsoWaiting(2)));
      }),
  const _Board('inP-clear', stand,
      waiting: [],
      state: 'Nothing more: nothing waits.',
      check: _allClear),
  _Board('inP-history', stand,
      nav: _historyDetail,
      answered: _Answered.listed,
      state: 'Nothing more: the entry is selected in the list below.',
      notes: 'History holds only the four answered requests §7 lists (see '
          'ph-history).',
      check: (tester, s) {
        _historyList(tester, s);
        _shows(en.bandDenied);
        _shows(en.histNewIpAtTime);
        _shows(en.histWasntMe);
      }),

  // §9.8 system-light
  _Board('ph-verify-new-light', phone,
      nav: _verify(_a),
      light: true,
      state: 'Nothing more: Main in Light.',
      check: (tester, s) {
        _verifyA(tester, s);
        _shows(en.verifyRequestOf(1, 3));
      }),
  const _Board('ph-requests-waiting-light', phone,
      light: true,
      state: 'Nothing more: ph-requests-waiting in Light.',
      check: _threeWaiting),
  _Board('out-verify-new-light', cover,
      nav: _verify(_a),
      light: true,
      state: 'Nothing more: out-verify-new in Light.',
      check: _verifyA),
  const _Board('out-requests-waiting-light', cover,
      light: true,
      state: 'Nothing more: out-requests-waiting in Light.',
      check: _threeWaiting),
  _Board('inL-list-verify-light', spread,
      nav: _verify(_a),
      light: true,
      state: 'Nothing more: inL-list-verify in Light.',
      check: (tester, s) {
        _verifyA(tester, s);
        _showsId('request_row_2');
      }),
];

void main() {
  setUpAll(() async {
    if (_dir.isNotEmpty) await _loadFonts();
  });

  for (final board in _boards) {
    testWidgets(
      board.name,
      (tester) => _render(tester, board),
      // An iPhone: Face ID / Touch ID wording, iOS scrolling and sheets.
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      skip: _dir.isEmpty,
    );
  }
}
