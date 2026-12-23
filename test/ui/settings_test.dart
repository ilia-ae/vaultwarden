// Settings in the new UI (DESIGN.md §5.16, §8.3, §9 B16 / B23 / B37 / B45,
// R13; plan RD-62, RD-62a, RD-63).
//
// Ported from the tests of the old Settings sheet / side panel and of the
// three-style theme:
//   test/screens/duo_menus_test.dart     → "Settings is a tab", "while
//       Settings is open", "DEMO_TAB", "lock screen", "empty Requests"
//   test/widgets/option_pills_test.dart  → "pickers" (R13)
//   test/demo/demo_theme_test.dart       → "DEMO_THEME"
//   test/theme/style_switch_test.dart    → "the theme setting", "no Style",
//       "every page lays out", "Verify on the spread"
// and extended with the normative statements of the spec sections above.
//
// A `GAP-T6-<n>` comment marks a test of the correct behaviour that the new
// UI does not have yet (skipped until lib/ changes).
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User, UserInfo;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/settings_snapshot.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/pin_tools/pin_shift.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/auth_service.dart';
import 'package:vault_approver/services/client_cert_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/live_activity_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/services/settings_sync.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/faces.dart' show AppMark, StatusFace;
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/kit/surface.dart';
import 'package:vault_approver/ui/requests/history_views.dart';
import 'package:vault_approver/ui/requests/requests_list.dart';
import 'package:vault_approver/ui/requests/request_view.dart' show phraseWords;
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/widgets/client_cert_section.dart';
import 'package:vault_approver/widgets/cloud_account_delete_button.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../providers/provider_fakes.dart' show testSession;
import 'ui_harness.dart';

// ───────────────────────────── helpers ─────────────────────────────

const _en = Locale('en');
const _ar = Locale('ar');

/// Three waiting requests (the tab badge reads 3, as on the boards).
List<AuthRequest> _three() => [
      pendingRequest('a'),
      pendingRequest('b', ip: '192.0.2.50'),
      pendingRequest('c', ip: '198.51.100.18'),
    ];

/// The frame geometry the shell lays out in.
FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));

/// The global rectangle of [element]'s render box.
Rect _rectOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

NavigatorState _navigator(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

/// Lets a tab switch, a push or a pop finish (pane swap 120 ms, §3.8).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Whether the control with Semantics identifier [id] is marked selected.
bool? _selected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id).first).properties.selected;

/// Every render object a pointer can reach inside [area] (probed on a grid
/// of [step] pt, the edges included).
Set<RenderObject> _hitsIn(WidgetTester tester, Rect area, {double step = 4}) {
  final hits = <RenderObject>{};
  final r = area.deflate(0.25);
  if (r.width <= 0 || r.height <= 0) return hits;
  List<double> axis(double a, double b) =>
      [for (var v = a; v < b; v += step) v, b];
  for (final x in axis(r.left, r.right)) {
    for (final y in axis(r.top, r.bottom)) {
      for (final e in tester.hitTestOnBinding(Offset(x, y)).path) {
        final target = e.target;
        if (target is RenderObject) hits.add(target);
      }
    }
  }
  return hits;
}

/// The nearest Semantics identifier (or label) above [element], for
/// messages.
String _nameOf(Element element) {
  String? name;
  element.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Semantics) {
      name = w.properties.identifier ?? w.properties.label;
    }
    return name == null;
  });
  return name ?? element.widget.runtimeType.toString();
}

/// The text and the tap targets a user can reach inside [band] (R8: the
/// fold band takes backgrounds only). Text counts where its glyphs are.
List<String> _textAndTapsIn(WidgetTester tester, Rect band) {
  final hits = _hitsIn(tester, band);
  final found = <String>{};
  for (final p in hits.whereType<RenderParagraph>()) {
    final text = p.text.toPlainText();
    if (text.trim().isEmpty) continue;
    final toGlobal = p.getTransformTo(null);
    final glyphs = p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length));
    if (glyphs.any((b) =>
        MatrixUtils.transformRect(toGlobal, b.toRect()).overlaps(band))) {
      found.add('text "$text"');
    }
  }
  for (final e in find
      .byWidgetPredicate((w) => w is GestureDetector && w.onTap != null)
      .evaluate()) {
    if (hits.contains(e.renderObject)) found.add('tap target ${_nameOf(e)}');
  }
  return found.toList()..sort();
}

/// The render objects of the Settings views (root list and detail page).
Set<RenderObject> _settingsRenderObjects(WidgetTester tester) {
  final all = <RenderObject>{};
  void collect(RenderObject o) {
    all.add(o);
    o.visitChildren(collect);
  }

  for (final type in [SettingsRootView, SettingsDetailView]) {
    for (final e in find.byType(type).evaluate()) {
      final ro = e.renderObject;
      if (ro != null) collect(ro);
    }
  }
  return all;
}

/// The global rectangles of the boxes and ruled groups of the Settings
/// views (what holds their rows).
List<Rect> _settingsRowRects(WidgetTester tester, Finder within) => [
      for (final type in [
        AccountRow,
        ValueRow,
        SwitchRow,
        OptionRow,
        NavRow,
        InfoRow,
        DestructiveRow,
        CategoryRow,
      ])
        for (final e
            in find.descendant(of: within, matching: find.byType(type)).evaluate())
          tester.getRect(find.byWidget(e.widget)),
    ];


/// The row with Semantics identifier [id] (inside [within], when two views
/// show one), scrolled into view in its list when it is not on screen: the
/// root list is lazy and longer than a phone.
Future<Finder> _reveal(WidgetTester tester, String id, {Finder? within}) async {
  final row =
      within == null ? byId(id) : find.descendant(of: within, matching: byId(id));
  if (row.hitTestable().evaluate().isEmpty) {
    final lists = find.descendant(
        of: within ?? _settingsViews, matching: find.byType(Scrollable));
    for (final list in lists.evaluate().toList()) {
      if (row.evaluate().isNotEmpty) break;
      try {
        await tester.scrollUntilVisible(row, 120,
            scrollable: find.byWidget(list.widget), maxScrolls: 40);
      } on StateError {
        // Not in this list.
      }
    }
    if (row.evaluate().isNotEmpty) {
      await tester.ensureVisible(row.first);
      await tester.pump();
    }
  }
  return row;
}

/// Taps the Settings row [id] (scrolling to it first) and lets it act.
Future<void> _tapRow(WidgetTester tester, String id, {Finder? within}) async {
  final row = await _reveal(tester, id, within: within);
  expect(row.hitTestable(), findsOneWidget, reason: id);
  await tester.tap(row);
  await _settle(tester);
}

/// The option row labelled [label] of the open picker.
Finder _option(String label) => find.widgetWithText(OptionRow, label);

/// The labels of the open picker's rows, top to bottom, and the chosen one.
List<String> _options(WidgetTester tester) => [
      for (final r in tester.widgetList<OptionRow>(find.byType(OptionRow)))
        r.label
    ];
List<String> _chosen(WidgetTester tester) => [
      for (final r in tester.widgetList<OptionRow>(find.byType(OptionRow)))
        if (r.chosen) r.label
    ];

/// The value a [ValueRow] shows.
String _valueOf(WidgetTester tester, String id) => tester
    .widget<ValueRow>(
        find.ancestor(of: byId(id), matching: find.byType(ValueRow)))
    .value;

/// The brightness the shell is drawn in.
Brightness _shown(WidgetTester tester) =>
    Ds.of(tester.element(find.byType(HomeShell))).brightness;

/// A client-certificate store with nothing (or [info]) in it: Settings ›
/// Account & server reads it, and nothing here may touch a keychain.
class _Certs extends Fake implements ClientCertService {
  _Certs([this.stored]);

  final ClientCertificateInfo? stored;

  /// How often the store was asked for a certificate.
  int reads = 0;

  @override
  Stream<String> get changes => const Stream.empty();

  @override
  Future<ClientCertificateInfo?> info(String url) async {
    reads++;
    return stored;
  }
}

const _duoChannel = MethodChannel(DuoGeometryService.channelName);

/// What the native Duo bridge reports for [w] (null: no bridge).
Map<String, Object?>? _report(UiWindow w, {int seq = 1}) {
  final g = w.geometry;
  if (g == null) return null;
  return {
    'seq': seq,
    'hinge': switch (g.hinge) {
      HingeStatus.closed => 'closed',
      HingeStatus.halfOpen => 'partiallyOpen',
      HingeStatus.flat => 'fullyOpen',
      HingeStatus.unknown => 'unknown',
    },
    'division': [
      if (g.fold case final fold?)
        {
          'x': fold.left,
          'y': fold.top,
          'width': fold.width,
          'height': fold.height,
          'active': g.hinge == HingeStatus.halfOpen,
        },
    ],
    'occlusion': const <Object>[],
    'verticalBarEdge': g.verticalBarEdge.name,
    'layoutDirection': 'ltr',
    'reduceTransparency': g.reduceTransparency,
    'window': [w.size.width, w.size.height],
  };
}

void _applyWindow(WidgetTester tester, UiWindow w) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
}

/// A started Duo bridge that reports [w] (a hinge: the fold settings show,
/// iOS says "Touch ID"). Use the result as an override.
Future<Override> _bridge(WidgetTester tester, UiWindow w) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      _duoChannel, (call) async => call.method == 'start' ? _report(w) : null);
  addTearDown(() => messenger.setMockMethodCallHandler(_duoChannel, null));
  final service = DuoGeometryService(supported: true);
  addTearDown(service.dispose);
  await service.start();
  return duoGeometryServiceProvider.overrideWithValue(service);
}

/// The native side reports a new window (fold, unfold, rotate) to the App.
Future<void> _reportWindow(WidgetTester tester, UiWindow w, int seq) async {
  _applyWindow(tester, w);
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    DuoGeometryService.channelName,
    const StandardMethodCodec()
        .encodeMethodCall(MethodCall('state', _report(w, seq: seq))),
    (_) {},
  );
  await tester.pump();
}

/// What [_pumpApp] returns.
class _AppUi {
  _AppUi(this.h, this.spy, this.bio, this.prefs);

  final Harness h;
  final SpyRequests spy;
  final UiBio bio;

  /// The saved settings (what survives a restart).
  final SharedPreferences prefs;

  ProviderContainer get c => h.container;
  HomeNav get nav => c.read(homeNavProvider);
}

/// Pumps the real [App], signed in and unlocked, in [window]: here the
/// settings are saved, the theme and the language follow their providers
/// and a lock closes the views (the shell harness pins those).
Future<_AppUi> _pumpApp(
  WidgetTester tester, {
  UiWindow window = phone,
  Map<String, Object> prefs = const {},
  List<AuthRequest>? requests,
  UiBio? bio,
  List<Override> overrides = const [],
}) async {
  _applyWindow(tester, window);
  addTearDown(tester.view.reset);
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.2.0',
    buildNumber: '43',
    buildSignature: '',
  );
  mockPrivacyChannel(tester);
  addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));
  // Two waiting: the unlock stays on the Requests root (with exactly one,
  // §8.1 opens its Verify, which hides the tabs on compact frames).
  final spy = SpyRequests(requests ??
      [pendingRequest('r1'), pendingRequest('r2', ip: '192.0.2.50')]);
  final b = bio ?? UiBio();
  final h = await Harness.create(prefs: prefs, overrides: [
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(const [])),
    biometricServiceProvider.overrideWithValue(b),
    clientCertServiceProvider.overrideWithValue(_Certs()),
    if (window.geometry != null) await _bridge(tester, window),
    ...overrides,
  ]);
  await h.signIn();
  await tester.pumpWidget(
      UncontrolledProviderScope(container: h.container, child: const App()));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  expect(find.byType(HomeShell), findsOneWidget);
  return _AppUi(h, spy, b, await SharedPreferences.getInstance());
}

Future<void> _finishApp(WidgetTester tester, _AppUi app) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  app.h.dispose();
}


/// The iPhone and the Duo cover with room for the whole list: the list is
/// lazy, so rows that are off screen are not built. For tests of what the
/// list holds and in what order.
const _tallPhone = UiWindow('phone (tall)', Size(402, 2400),
    EdgeInsets.only(top: 54, bottom: 34));
const _tallCover = UiWindow(
  'cover (tall)',
  Size(466, 2400),
  EdgeInsets.only(right: 91, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// A signed-in session that is simply there (another server, another
/// account) — the harness signs in `user@example.com` on
/// `vault.example.com`.
class _FixedSession extends SessionNotifier {
  _FixedSession(this._session);
  final UserSession _session;

  @override
  Future<UserSession?> build() async => _session;
}

/// Pumps the shell on the Settings tab, at [page] (null: the list).
/// [hinge] adds the Duo bridge of [window] (the fold settings, "Touch ID").
Future<Ui> _pumpSettings(
  WidgetTester tester, {
  UiWindow window = phone,
  String? page,
  bool hinge = false,
  bool liveActivity = false,
  ClientCertificateInfo? certificate,
  _Certs? certs,
  UserSession? session,
  List<AuthRequest>? requests,
  UiBio? bio,
  Map<String, Object> prefs = const {},
  Locale locale = _en,
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  List<Override> overrides = const [],
}) async =>
    pumpShell(
      tester,
      window: window,
      requests: requests ?? _three(),
      bio: bio,
      prefs: prefs,
      locale: locale,
      brightness: brightness,
      textScale: textScale,
      nav: HomeNav(tab: HomeTab.settings, settings: [
        const SettingsRoot(),
        if (page != null) SettingsSubPage(page),
      ]),
      overrides: [
        clientCertServiceProvider
            .overrideWithValue(certs ?? _Certs(certificate)),
        liveActivitySupportedProvider.overrideWith((ref) async => liveActivity),
        if (hinge) await _bridge(tester, window),
        if (session != null)
          sessionProvider.overrideWith(() => _FixedSession(session)),
        ...overrides,
      ],
    );

/// [finders] each find one widget, and they run down the page in this order.
void _expectInOrder(WidgetTester tester, List<Finder> finders) {
  double? last;
  for (final f in finders) {
    expect(f, findsOneWidget);
    final top = tester.getRect(f).top;
    if (last != null) expect(top, greaterThan(last), reason: '$f');
    last = top;
  }
}

Finder _header(String text) =>
    find.widgetWithText(SectionHeader, text.toUpperCase());
Finder _footer(String text) => find.widgetWithText(SectionFooter, text);

/// The weakened-security mark (§5.16: `triangle.exclamation` 14 `caution`)
/// inside [row].
Finder _weakenedMark(Finder row) => find.descendant(
    of: row,
    matching: find.byWidgetPredicate(
        (w) => w is Glyph && w.glyph == AppGlyph.triangleExclamation));


/// The page title a compact frame shows for the open Settings page: the
/// nav row's `headline` (iPhone), the `title3` above the page (cover) or in
/// the top bar (Stand / Desk). Not the tab's label.
Finder _pageTitle(String text) => find.descendant(
    of: find.byType(HomeShell),
    matching: find.byWidgetPredicate((w) =>
        w is Text &&
        w.data == text &&
        (w.style?.fontSize == 17 || w.style?.fontSize == 20) &&
        w.style?.fontWeight == FontWeight.w600));

/// Every fill colour painted under [within] (boxes and decorations).
Set<Color> _fills(WidgetTester tester, Finder within) {
  final colors = <Color>{};
  for (final e in find
      .descendant(of: within, matching: find.byType(ColoredBox))
      .evaluate()) {
    colors.add((e.widget as ColoredBox).color);
  }
  for (final e in find
      .descendant(of: within, matching: find.byType(DecoratedBox))
      .evaluate()) {
    final d = (e.widget as DecoratedBox).decoration;
    if (d is BoxDecoration && d.color != null) colors.add(d.color!);
  }
  return colors;
}

/// The Settings views on screen (root list and / or page).
Finder get _settingsViews => find.byWidgetPredicate(
    (w) => w is SettingsRootView || w is SettingsDetailView);


/// The alert on screen (§5.19): its card, found by its [title].
Finder _alertCard(String title) => find
    .ancestor(of: find.text(title), matching: find.byType(DecoratedBox))
    .first;

/// A button of the alert / sheet on screen, by its label.
Finder _button(String label) => find.widgetWithText(DsButton, label);

/// [rect] lies in one half of the window: wholly on one side of the fold
/// band and never on it (R8).
void _expectInOneHalf(Rect rect, FrameGeometry g) {
  final fold = g.fold;
  if (fold == null) return;
  expect(rect.overlaps(fold), isFalse, reason: '$rect on the fold $fold');
  final vertical = fold.height > fold.width; // the spread's fold
  final a = vertical ? rect.left : rect.top;
  final b = vertical ? rect.right : rect.bottom;
  final lo = vertical ? fold.left : fold.top;
  final hi = vertical ? fold.right : fold.bottom;
  expect(b <= lo || a >= hi, isTrue, reason: '$rect across the fold $fold');
}

/// Whether the switch row [id] is on.
bool _isOn(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.toggled!;


/// The two groups of the action sheet on screen (§5.19): the one with the
/// title and [actionId]'s row, and the separate Cancel group under it.
({Rect group, Rect cancel}) _actionSheet(WidgetTester tester, String actionId) {
  final group = tester.getRect(find
      .ancestor(of: byId(actionId), matching: find.byType(ClipRRect))
      .first);
  final cancel = tester.getRect(find
      .ancestor(of: find.text(en.cancel), matching: find.byType(ClipRRect))
      .first);
  return (group: group, cancel: cancel);
}

/// A cloud-sync account (Firebase user) signed in with [providers].
class _SyncUser extends Fake implements User {
  _SyncUser({this.providers = const ['google.com']});

  final List<String> providers;

  @override
  String get uid => 'uid-1';

  @override
  String? get email => 'alex@gmail.example';

  @override
  String? get displayName => 'Alex';

  @override
  List<UserInfo> get providerData =>
      [for (final p in providers) _SyncProvider(p)];
}

class _SyncProvider extends Fake implements UserInfo {
  _SyncProvider(this.providerId);

  @override
  final String providerId;
}

/// Apple / Google + Firebase, recorded.
class _SyncAuth extends Fake implements AuthService {
  final calls = <String>[];

  /// Thrown by the next sign-in instead of signing in.
  Object? error;

  /// Holds the next sign-in until the test completes it.
  Completer<void>? gate;

  Future<User> _signIn(String provider) async {
    calls.add(provider);
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return _SyncUser();
  }

  @override
  Future<User> signInWithGoogle() => _signIn('google');

  @override
  Future<User> signInWithApple() => _signIn('apple');

  @override
  Future<void> signOut() async => calls.add('signOut');
}

/// The Firestore document of the synced settings, recorded.
class _SyncStore extends Fake implements SettingsSyncService {
  final remote = StreamController<SettingsSnapshot?>.broadcast();
  final pushes = <Map<String, dynamic>>[];

  @override
  Future<void> push(String uid, SettingsSnapshot s) async =>
      pushes.add(s.toMap());

  @override
  Stream<SettingsSnapshot?> watch(String uid) => remote.stream;
}

class _SyncCoordinator extends Fake implements SettingsSyncCoordinator {
  int deletes = 0;

  @override
  Future<void> deleteAccount() async => deletes++;

  @override
  void dispose() {}
}


/// Runs [body] and returns the layout overflows it caused (instead of
/// failing at the first), by scene.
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

/// Text set in the bundled variable mono whose `wght` axis is not its
/// weight (FIN-S9): it would render at the font's default weight.
List<String> _monoWeightMismatches(WidgetTester tester) {
  final found = <String>[];
  void visit(InlineSpan span, TextStyle inherited) {
    final style = span.style == null ? inherited : inherited.merge(span.style);
    if (span is TextSpan) {
      final text = span.text;
      if (text != null &&
          text.trim().isNotEmpty &&
          style.fontFamily == kDsMono) {
        final weight = (style.fontWeight ?? FontWeight.w400).value.toDouble();
        final axis = style.fontVariations
            ?.where((v) => v.axis == 'wght')
            .map((v) => v.value)
            .firstOrNull;
        if (axis != weight) {
          found.add('mono "$text": weight $weight, wght axis $axis');
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    visit(paragraph.text, const TextStyle());
  }
  return found;
}

/// Every Settings page reachable without Firebase.
const _pages = <String?>[
  null,
  'security',
  'requests',
  'appearance',
  'account',
  'autoLock',
  'poll',
  'theme',
  'language',
  'about',
  'pinTools',
];


/// Pumps the lock screen (the veil over its skeleton) in [w] for a
/// signed-in, locked account. The unlock prompt it starts stays up (it
/// waits on a gate that the tear-down releases), so the screen can be
/// measured.
Future<Harness> _pumpLock(WidgetTester tester, UiWindow w,
    {Locale locale = _en, List<AuthRequest> requests = const []}) async {
  _applyWindow(tester, w);
  addTearDown(tester.view.reset);
  mockPrivacyChannel(tester);
  final gate = Completer<bool>();
  addTearDown(() => gate.isCompleted ? null : gate.complete(false));
  final h = await Harness.create(overrides: [
    authRequestsProvider.overrideWith(() => SpyRequests(requests)),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(const [])),
    biometricServiceProvider.overrideWithValue(UiBio(answer: gate)),
    clientCertServiceProvider.overrideWithValue(_Certs()),
    if (w.geometry != null) await _bridge(tester, w),
  ]);
  await h.seedAccount();
  await h.container.read(sessionProvider.future);
  final geometry = ValueNotifier<DuoGeometry?>(w.geometry);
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
      home: const UnlockShell(locked: true, child: LockSkeleton()),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return h;
}

void main() {
  // ══════════ Settings is a tab (was a sheet / a side panel) ══════════
  //
  // Old: test/screens/duo_menus_test.dart › "Settings opens where it should,
  // and closes" (7 scenes × en / ar). The sheet, the side panel, its Close
  // button, Escape and the scrim are gone (§1.7: three tabs); what stays is
  // where Settings shows and that it keeps off the fold and the strip.
  group('Settings is a tab', () {
    for (final w in [...allWindows, ipadLandscape]) {
      for (final locale in const [_en, _ar]) {
        testWidgets(
            '$w, ${locale.languageCode}: the tab opens it in place, clear '
            'of the strip', (tester) async {
          final ui = await pumpShell(tester,
              window: w, locale: locale, requests: _three());
          expect(find.byType(SettingsRootView), findsNothing);
          expect(_selected(tester, 'tab_vault'), isTrue);

          await tapId(tester, 'btn_open_settings');
          await _settle(tester);
          expect(ui.nav.tab, HomeTab.settings);
          expect(ui.nav.top, const SettingsRoot());
          expect(find.byType(SettingsRootView), findsOneWidget);
          // A tab of the app, not a route above it: nothing was pushed.
          expect(_navigator(tester).canPop(), isFalse);
          expect(find.byType(BottomSheet), findsNothing);
          expect(find.byType(DraggableScrollableSheet), findsNothing);
          expect(byId('settings_panel'), findsNothing);
          expect(byId('btn_close_settings'), findsNothing);
          // Its tab is the selected one, with the three tabs still there.
          expect(_selected(tester, 'btn_open_settings'), isTrue);
          expect(_selected(tester, 'tab_vault'), isFalse);
          expect(_selected(tester, 'tab_pin'), isFalse);
          for (final id in ['tab_vault', 'tab_pin', 'btn_open_settings']) {
            expect(byId(id).hitTestable(), findsOneWidget, reason: id);
          }

          final g = _geometry(tester);
          final root = find.byType(SettingsRootView);
          final rows = _settingsRowRects(tester, root);
          expect(rows, isNotEmpty);
          final content = g.content;
          switch (g.frame) {
            case UiFrame.phone:
              // Under the status bar and the nav row; the glass tab bar
              // floats over the list's foot.
              expect(tester.getRect(root).top, w.padding.top + 44);
              expect(find.byType(PhoneTabBar), findsOneWidget);
              for (final r in rows) {
                expect(r.left, 16, reason: '$r');
                expect(r.right, w.size.width - 16, reason: '$r');
              }
            case UiFrame.cover:
              // The 375 pt content column; the tabs live in the strip.
              final strip = g.strip!;
              expect(find.byType(StripTabs), findsOneWidget);
              expect(strip.contains(tester.getCenter(find.byType(StripTabs))),
                  isTrue);
              for (final r in rows) {
                expect(r.left, content.left + 16, reason: '$r');
                expect(r.right, content.right - 16, reason: '$r');
              }
            case UiFrame.spread:
              // Categories on the left page, the page of one on the right
              // page, the tabs in the strip — in Arabic too (§13 A1 #7:
              // the pages are physical).
              final fold = g.fold!;
              final strip = g.strip!;
              final detail = find.byType(SettingsDetailView);
              expect(detail, findsOneWidget);
              for (final r in rows) {
                expect(r.right, lessThanOrEqualTo(fold.left), reason: '$r');
                expect(r.left, greaterThanOrEqualTo(content.left + 20));
              }
              final pageRows = _settingsRowRects(tester, detail);
              expect(pageRows, isNotEmpty);
              for (final r in pageRows) {
                expect(r.left, greaterThanOrEqualTo(fold.right), reason: '$r');
                expect(r.right, lessThanOrEqualTo(strip.left - 16),
                    reason: '$r');
              }
              expect(strip.contains(tester.getCenter(find.byType(StripTabs))),
                  isTrue);
            case UiFrame.stand:
            case UiFrame.desk:
              // Under the status line and the 52 pt top bar that holds the
              // tabs.
              expect(tester.getRect(root).top, w.padding.top + 52);
              expect(find.byType(StandTopTabs), findsOneWidget);
              for (final r in rows) {
                expect(r.left, 24, reason: '$r');
                expect(r.right, w.size.width - 24, reason: '$r');
              }
          }

          // Never over the strip: no pointer in the strip reaches Settings.
          if (g.strip case final strip?) {
            final settings = _settingsRenderObjects(tester);
            expect(_hitsIn(tester, strip, step: 6).intersection(settings),
                isEmpty);
          }
          expect(tester.takeException(), isNull);

          // Leaving is a tab switch; coming back shows the same root.
          await tapId(tester, 'tab_vault');
          await _settle(tester);
          expect(ui.nav.tab, HomeTab.requests);
          expect(find.byType(SettingsRootView), findsNothing);
          await tapId(tester, 'btn_open_settings');
          await _settle(tester);
          expect(find.byType(SettingsRootView), findsOneWidget);
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }

    // R8: nothing tappable and no text in the fold band (inner landscape
    // x 455–495; a wide window without a fold keeps the same band around
    // its seam).
    for (final w in [spread, ipadLandscape]) {
      for (final locale in const [_en, _ar]) {
        testWidgets(
            '$w, ${locale.languageCode}: nothing tappable and no text on '
            'the fold', (tester) async {
          final ui = await pumpShell(tester,
              window: w,
              locale: locale,
              requests: _three(),
              nav: const HomeNav(tab: HomeTab.settings));
          final g = _geometry(tester);
          expect(_textAndTapsIn(tester, g.fold!), isEmpty);
          // A picker and the account page keep off it as well.
          for (final page in ['autoLock', 'language', 'account', 'about']) {
            ui.navigator.showDetail(SettingsSubPage(page));
            await _settle(tester);
            expect(_textAndTapsIn(tester, g.fold!), isEmpty, reason: page);
          }
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }

    for (final w in [stand, desk]) {
      testWidgets('$w: nothing tappable and no text on the fold',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            requests: _three(),
            nav: const HomeNav(tab: HomeTab.settings));
        final g = _geometry(tester);
        // y 455–495 (Desk 443–507): only backgrounds cross it.
        expect(_textAndTapsIn(tester, g.fold!), isEmpty);
        // Scrolled, too: the band stays clear in every position.
        await tester.drag(find.byType(SettingsRootView), const Offset(0, -80));
        await _settle(tester);
        expect(_textAndTapsIn(tester, g.fold!), isEmpty);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  // ══════════ While Settings is open ══════════
  //
  // Old: duo_menus_test.dart › "while Settings is open".
  group('while Settings is open', () {
    // Old: "rotate, then fold: it follows the window and still closes".
    testWidgets('rotate, then fold: the same page follows the window',
        (tester) async {
      final ui = await pumpShell(tester,
          window: spread,
          requests: _three(),
          prefs: {'settings.lock_timeout': 60});
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await tapId(tester, 'setting_auto_lock');
      await _settle(tester);
      expect(ui.nav.top, const SettingsSubPage('autoLock'));
      expect(_selected(tester, 'option_60'), isTrue);
      await tapId(tester, 'option_300');
      await _settle(tester);
      expect(_selected(tester, 'option_300'), isTrue);

      // Rotate: the inner display upright (Stand).
      await setWindow(tester, ui, stand);
      await _settle(tester);
      expect(_geometry(tester).frame, UiFrame.stand);
      expect(ui.nav.tab, HomeTab.settings);
      expect(ui.nav.top, const SettingsSubPage('autoLock'));
      expect(_selected(tester, 'option_300'), isTrue);
      expect(_selected(tester, 'option_60'), isFalse);
      expect(tester.takeException(), isNull);

      // Fold: the cover shows the same page, inside its content column,
      // with Back and the tabs in the strip.
      await setWindow(tester, ui, cover);
      await _settle(tester);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.cover);
      expect(ui.nav.top, const SettingsSubPage('autoLock'));
      expect(_selected(tester, 'option_300'), isTrue);
      final page = find.byType(SettingsDetailView);
      for (final r in _settingsRowRects(tester, page)) {
        expect(r.left, g.content.left + 16, reason: '$r');
        expect(r.right, g.content.right - 16, reason: '$r');
      }
      expect(_hitsIn(tester, g.strip!, step: 6)
          .intersection(_settingsRenderObjects(tester)), isEmpty);
      expect(g.strip!.contains(tester.getCenter(byId('btn_back'))), isTrue);
      expect(byId('btn_open_settings').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // It still closes: Back returns to the list, which shows the choice.
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.top, const SettingsRoot());
      expect(find.byType(SettingsDetailView), findsNothing);
      expect(
          find.descendant(
              of: byId('setting_auto_lock'),
              matching: find.text(en.setMinutes(5))),
          findsOneWidget);

      // Unfold again: categories | page, nothing lost.
      await tapId(tester, 'setting_auto_lock');
      await _settle(tester);
      await setWindow(tester, ui, spread);
      await _settle(tester);
      expect(_geometry(tester).frame, UiFrame.spread);
      expect(ui.nav.top, const SettingsSubPage('autoLock'));
      expect(find.byType(SettingsRootView), findsOneWidget);
      expect(_selected(tester, 'option_300'), isTrue);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    // Old: "a selected request and the decision guard survive it" (the
    // second of two rows was selected, Settings opened inside the guard).
    for (final w in [spread, stand]) {
      testWidgets(
          '$w: a selected request, its typed word and the decision guard '
          'survive a visit', (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            requests: [pendingRequest('a'), pendingRequest('b')],
            words: {'a': 1, 'b': 2});
        await tapId(tester, 'request_row_1');
        await tester.pump(const Duration(milliseconds: 700));
        expect(ui.nav.top, const VerifyPage('b'));
        // Word 2 of "alpha-bravo-…": the match re-arms the guard (500 ms).
        await tester.enterText(find.byType(TextField), 'bravo');
        await tester.pump();

        // Inside the guard: over to Settings …
        await tapId(tester, 'btn_open_settings');
        expect(ui.nav.tab, HomeTab.settings);
        expect(find.byType(SettingsRootView), findsOneWidget);
        // (R1: Approve and Deny live in the Verify dock only. While the
        // page cross-fades out, 120 ms, nothing of its dock takes a tap.)
        expect(byId('btn_approve').hitTestable(), findsNothing);
        expect(byId('btn_deny').hitTestable(), findsNothing);
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(VerifyView), findsNothing);
        expect(byId('btn_approve'), findsNothing);
        expect(byId('btn_deny'), findsNothing);

        // … and back, still inside it.
        await tapId(tester, 'tab_vault');
        expect(ui.nav.tab, HomeTab.requests);
        expect(ui.nav.top, const VerifyPage('b'));
        expect(find.byType(VerifyView), findsOneWidget);
        if (w == spread) {
          expect([
            for (final r
                in tester.widgetList<RequestRow>(find.byType(RequestRow)))
              r.selected
          ], [false, true]);
        }
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'bravo');
        expect(byId('btn_approve').hitTestable(), findsOneWidget);
        // The guard is still running: this tap is lost.
        await tapId(tester, 'btn_approve');
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        // Once it has run out, Approve asks and sends as usual.
        await tester.pump(const Duration(milliseconds: 600));
        await tapId(tester, 'btn_approve');
        expect(ui.bio.reasons, [en.approveBiometricReason]);
        expect(ui.spy.approved, ['b']);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: back from Settings the dock arms again before it takes a tap',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            requests: [pendingRequest('a'), pendingRequest('b')],
            words: {'a': 1, 'b': 2});
        await tapId(tester, 'request_row_1');
        await tester.pump(const Duration(milliseconds: 700));
        await tester.enterText(find.byType(TextField), 'bravo');
        await tester.pump(const Duration(milliseconds: 700));

        await tapId(tester, 'btn_open_settings');
        await tester.pump(const Duration(seconds: 2));
        // The dock comes back where Settings was a moment ago: a tap aimed
        // at Settings must not land on Approve or Deny (security rule 1).
        await tapId(tester, 'tab_vault');
        await tapId(tester, 'btn_approve');
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, isEmpty);
        await tester.pump(const Duration(milliseconds: 600));
        await tapId(tester, 'btn_approve');
        expect(ui.spy.approved, ['b']);
        await finish(tester, ui);
      });
    }

    // The tabs keep a stack each (§1.7): a page left open is there again.
    for (final w in [cover, spread, stand]) {
      testWidgets('$w: an open page is kept while another tab is shown',
          (tester) async {
        final ui = await pumpShell(tester,
            window: w,
            requests: _three(),
            nav: const HomeNav(
                tab: HomeTab.settings,
                settings: [SettingsRoot(), SettingsSubPage('language')]));
        expect(find.byType(SettingsDetailView), findsOneWidget);
        await tapId(tester, 'tab_vault');
        await _settle(tester);
        expect(ui.nav.tab, HomeTab.requests);
        expect(find.byType(SettingsDetailView), findsNothing);
        await tapId(tester, 'btn_open_settings');
        await _settle(tester);
        expect(ui.nav.top, const SettingsSubPage('language'));
        expect(byId('option_ru'), findsOneWidget);
        // The tab of the open section goes back to its root.
        await tapId(tester, 'btn_open_settings');
        await _settle(tester);
        expect(ui.nav.top, const SettingsRoot());
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  // ══════════ DEMO_TAB ══════════
  //
  // Old: duo_menus_test.dart › "DEMO_TAB (screenshot builds)".
  group('DEMO_TAB (screenshot builds)', () {
    test('only in a compile-time demo build, only known names', () {
      expect(demoStartTabFor('settings', demo: true), DemoStartTab.settings);
      expect(demoStartTabFor(' PIN ', demo: true), DemoStartTab.pin);
      expect(demoStartTabFor('history', demo: true), DemoStartTab.history);
      expect(demoStartTabFor('vault', demo: true), DemoStartTab.vault);
      expect(demoStartTabFor('Verify', demo: true), DemoStartTab.verify);
      expect(demoStartTabFor('', demo: true), isNull);
      expect(demoStartTabFor('nope', demo: true), isNull);
      // Security rule 9: a production build takes no demo flag.
      for (final tab in DemoStartTab.values) {
        expect(demoStartTabFor(tab.name, demo: false), isNull);
      }
      // This test run is no demo build.
      expect(demoStartTab, isNull);
    }, skip: isDemoMode ? 'run as a production build' : false);

    for (final w in [phone, cover, spread, stand]) {
      for (final tab in DemoStartTab.values) {
        testWidgets('$w: ${tab.name}', (tester) async {
          final ui = await pumpShell(tester,
              window: w,
              requests: _three(),
              history: [answered('h1')],
              overrides: [demoStartTabProvider.overrideWith((ref) => tab)]);
          await _settle(tester);
          final (home, top, tabId) = switch (tab) {
            DemoStartTab.vault => (
                HomeTab.requests,
                const RequestsRoot() as HomePage,
                'tab_vault'
              ),
            DemoStartTab.history => (
                HomeTab.requests,
                const HistoryPage() as HomePage,
                'tab_vault'
              ),
            DemoStartTab.pin => (
                HomeTab.pin,
                const PinRoot() as HomePage,
                'tab_pin'
              ),
            DemoStartTab.settings => (
                HomeTab.settings,
                const SettingsRoot() as HomePage,
                'btn_open_settings'
              ),
            // The store's request screen: Verify of the first waiting one.
            DemoStartTab.verify => (
                HomeTab.requests,
                VerifyPage(_three().first.id) as HomePage,
                'tab_vault'
              ),
          };
          expect(ui.nav.tab, home);
          expect(ui.nav.top, top);
          expect(find.byType(SettingsRootView),
              tab == DemoStartTab.settings ? findsOneWidget : findsNothing);
          expect(find.byType(HistoryList),
              tab == DemoStartTab.history ? findsOneWidget : findsNothing);
          expect(byId('pin_tool_shift'),
              tab == DemoStartTab.pin ? findsWidgets : findsNothing);
          // (Verify keeps the list beside it on the inner display.)
          if (tab != DemoStartTab.verify) {
            expect(byId('request_row_0'),
                tab == DemoStartTab.vault ? findsOneWidget : findsNothing);
          }
          expect(find.byType(VerifyView),
              tab == DemoStartTab.verify ? findsOneWidget : findsNothing);
          // (The iPhone hides its tab bar on the pushed History page.)
          if (byId(tabId).evaluate().isNotEmpty) {
            expect(_selected(tester, tabId), isTrue);
          }
          // Taken once: the next build of the shell goes nowhere by itself.
          expect(ui.c.read(demoStartTabProvider), isNull);
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }
  });

  // DEMO_VERIFY=typed (store captures): the word typed in, the masked word
  // shown, Approve live only after the guard; nothing is answered.
  group('DEMO_VERIFY', () {
    test('only in a compile-time demo build', () {
      expect(demoVerifyTypedFor('typed', demo: true), isTrue);
      expect(demoVerifyTypedFor(' TYPED ', demo: true), isTrue);
      expect(demoVerifyTypedFor('', demo: true), isFalse);
      expect(demoVerifyTypedFor('typed', demo: false), isFalse);
    });

    for (final w in [phone, spread]) {
      testWidgets('$w: Verify opens with its word typed, Approve waits for '
          'the guard', (tester) async {
        final requests = _three();
        final ui = await pumpShell(tester,
            window: w,
            requests: requests,
            words: {for (final r in requests) r.id: 3},
            overrides: [
              demoStartTabProvider.overrideWith((ref) => DemoStartTab.verify),
              demoVerifyTypedProvider.overrideWithValue(true),
            ]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(ui.nav.top, VerifyPage(requests.first.id));
        final word = phraseWords(requests.first.fingerprint)[2];
        expect(find.byKey(const ValueKey('masked_revealed')), findsOneWidget);
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            word);
        await tester.pump(const Duration(milliseconds: 700));
        expect(
            find.byWidgetPredicate(
                (x) => x.runtimeType.toString() == '_ArmingApprove'),
            findsNothing);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });
    }
  });

  // ══════════ DEMO_THEME ══════════
  //
  // Old: test/demo/demo_theme_test.dart (all five tests).
  group('DEMO_THEME', () {
    test('parses light/dark/system case-insensitively in a demo build', () {
      expect(demoThemeFor('light', demo: true), DemoTheme.light);
      expect(demoThemeFor(' Dark ', demo: true), DemoTheme.dark);
      expect(demoThemeFor('SYSTEM', demo: true), DemoTheme.system);
    });

    test('ignored outside a demo build and for empty/unknown values', () {
      expect(demoThemeFor('light', demo: false), isNull);
      expect(demoThemeFor('', demo: true), isNull);
      expect(demoThemeFor('sepia', demo: true), isNull);
    });

    test('maps to the ThemeMode the app starts in; none keeps the saved one',
        () {
      expect(themeModeForDemo(DemoTheme.light), ThemeMode.light);
      expect(themeModeForDemo(DemoTheme.dark), ThemeMode.dark);
      expect(themeModeForDemo(DemoTheme.system), ThemeMode.system);
      expect(themeModeForDemo(null), isNull);
    });

    test('a non-demo build has no DEMO_THEME', () {
      expect(demoTheme, isNull);
    }, skip: isDemoMode ? 'run as a demo build' : false);

    test('the define reaches demoTheme in a demo build', () {
      // flutter test --dart-define=DEMO_MODE=main --dart-define=DEMO_THEME=light
      expect(demoTheme, DemoTheme.light);
    }, skip: isDemoMode ? false : 'needs DEMO_MODE + DEMO_THEME=light');
  });

  // ══════════ The theme setting ══════════
  //
  // Old: test/theme/style_switch_test.dart › "the setting persists" and
  // "switching restyles in place", which were about the Style setting. The
  // Style setting is removed (§13 A1 #1); what stays is one look in Dark
  // (default), Light and System, saved and applied in place.
  group('the theme setting', () {
    test('Dark by default; a saved or an unknown name', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = SettingsService(prefs);
      expect(settings.themeMode, ThemeMode.dark);
      await settings.setThemeMode(ThemeMode.light);
      expect(settings.themeMode, ThemeMode.light);
      expect(prefs.getString('settings.theme_mode'), 'light');
      await settings.setThemeMode(ThemeMode.system);
      expect(settings.themeMode, ThemeMode.system);
      expect(prefs.getString('settings.theme_mode'), 'system');
      await settings.setThemeMode(ThemeMode.dark);
      expect(prefs.getString('settings.theme_mode'), 'dark');
      SharedPreferences.setMockInitialValues({'settings.theme_mode': 'neon'});
      final corrupt = SettingsService(await SharedPreferences.getInstance());
      expect(corrupt.themeMode, ThemeMode.dark);
    });

    test('the provider starts from the saved theme; a demo pin wins',
        () async {
      SharedPreferences.setMockInitialValues({'settings.theme_mode': 'light'});
      final settings = SettingsService(await SharedPreferences.getInstance());
      final saved = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(settings),
      ]);
      addTearDown(saved.dispose);
      expect(saved.read(themeModeProvider), ThemeMode.light);
      // This run is no demo build: nothing is pinned.
      expect(saved.read(demoAppearanceProvider).theme, isNull);

      final pinned = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(settings),
        demoAppearanceProvider.overrideWithValue((theme: ThemeMode.dark)),
      ]);
      addTearDown(pinned.dispose);
      expect(pinned.read(themeModeProvider), ThemeMode.dark);
    });

    for (final w in [phone, spread]) {
      testWidgets(
          '$w: the Theme page switches the theme in place, saves it and '
          'keeps the screen', (tester) async {
        final app = await _pumpApp(tester, window: w);
        final shell = tester.state(find.byType(HomeShell));
        expect(app.c.read(themeModeProvider), ThemeMode.dark);
        expect(_shown(tester), Brightness.dark);

        await tapId(tester, 'btn_open_settings');
        await _settle(tester);
        if (w == spread) await _tapRow(tester, 'setting_category_appearance');
        // The row names the theme plainly; the page marks the default.
        expect(_valueOf(tester, 'setting_theme'), en.setThemeDark);
        await _tapRow(tester, 'setting_theme');
        expect(app.nav.top, const SettingsSubPage('theme'));
        expect(_options(tester),
            [en.setThemeDarkDefault, en.setThemeLight, en.setThemeSystem]);
        expect(_options(tester), ['Dark — default', 'Light', 'System']);
        expect(_chosen(tester), [en.setThemeDarkDefault]);
        expect(app.prefs.getString('settings.theme_mode'), isNull);

        await tester.tap(_option(en.setThemeLight));
        await _settle(tester);
        expect(app.c.read(themeModeProvider), ThemeMode.light);
        expect(app.prefs.getString('settings.theme_mode'), 'light');
        // Restyled at once: the shell and the open page.
        expect(_shown(tester), Brightness.light);
        expect(Ds.of(tester.element(_option(en.setThemeLight))).brightness,
            Brightness.light);
        // Nothing restarted: the same shell, the Theme page still open.
        expect(tester.state(find.byType(HomeShell)), same(shell));
        expect(app.nav.tab, HomeTab.settings);
        expect(app.nav.top, const SettingsSubPage('theme'));
        expect(_chosen(tester), [en.setThemeLight]);

        await tester.tap(_option(en.setThemeDarkDefault));
        await _settle(tester);
        expect(app.prefs.getString('settings.theme_mode'), 'dark');
        expect(_shown(tester), Brightness.dark);
        expect(tester.state(find.byType(HomeShell)), same(shell));
        expect(_chosen(tester), [en.setThemeDarkDefault]);
        expect(tester.takeException(), isNull);
        await _finishApp(tester, app);
      });
    }

    testWidgets('System follows the device, Light and Dark do not',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final app = await _pumpApp(tester);
      // Dark is the default whatever the device says.
      expect(_shown(tester), Brightness.dark);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, 'setting_theme');
      await tester.tap(_option(en.setThemeSystem));
      await _settle(tester);
      expect(app.prefs.getString('settings.theme_mode'), 'system');
      expect(_shown(tester), Brightness.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await _settle(tester);
      expect(_shown(tester), Brightness.dark);
      await tester.tap(_option(en.setThemeLight));
      await _settle(tester);
      expect(_shown(tester), Brightness.light);
      // Back on the list the row names the choice.
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(_valueOf(tester, 'setting_theme'), en.setThemeLight);
      expect(tester.takeException(), isNull);
      await _finishApp(tester, app);
    });

    testWidgets('the saved theme is the one the app starts in',
        (tester) async {
      final app =
          await _pumpApp(tester, prefs: {'settings.theme_mode': 'light'});
      expect(_shown(tester), Brightness.light);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      expect(_valueOf(tester, 'setting_theme'), en.setThemeLight);
      await _tapRow(tester, 'setting_theme');
      expect(_chosen(tester), [en.setThemeLight]);
      await _finishApp(tester, app);
    });

    // FIN-S6: a screenshot build's DEMO_THEME shows for that run only.
    testWidgets('a demo-pinned theme is shown but never saved',
        (tester) async {
      final app = await _pumpApp(tester, prefs: {
        'settings.theme_mode': 'dark'
      }, overrides: [
        demoAppearanceProvider.overrideWithValue((theme: ThemeMode.light)),
      ]);
      expect(app.c.read(themeModeProvider), ThemeMode.light);
      expect(_shown(tester), Brightness.light);
      expect(app.prefs.getString('settings.theme_mode'), 'dark');
      // Settings shows what is on screen; looking at it and changing
      // another setting saves nothing about the theme.
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      expect(_valueOf(tester, 'setting_theme'), en.setThemeLight);
      await _tapRow(tester, 'setting_poll');
      await tester.tap(_option(en.setSeconds(30)));
      await _settle(tester);
      expect(app.prefs.getInt('settings.poll_interval'), 30);
      await tapId(tester, 'btn_back');
      await _settle(tester);
      await _tapRow(tester, 'setting_theme');
      expect(_chosen(tester), [en.setThemeLight]);
      await tester.tap(_option(en.setThemeLight));
      await _settle(tester);
      expect(app.prefs.getString('settings.theme_mode'), 'dark');
      expect(tester.takeException(), isNull);
      await _finishApp(tester, app);
    });
  });

  // ══════════ The Settings list (§5.16, B16, B37, B45) ══════════
  group('the list', () {
    testWidgets(
        'iPhone (B16): account, Security, Requests, Appearance, About, '
        'Log out, in boxes on ground', (tester) async {
      final ui =
          await _pumpSettings(tester, window: _tallPhone, liveActivity: true);
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      _expectInOrder(tester, [
        byId('text_server_info'),
        _header(en.setSecurity),
        byId('setting_approve_biometric'),
        byId('setting_auto_lock'),
        _footer(en.setApproveFooter),
        _header(en.setRequests),
        byId('setting_poll'),
        byId('setting_live_activity'),
        _footer(en.setLiveActivityFooter),
        _header(en.setAppearance),
        byId('setting_theme'),
        byId('setting_language'),
        find.widgetWithText(NavRow, en.setAbout),
        byId('btn_logout'),
      ]);
      expect(_footer(en.setApproveFooter), findsOneWidget);
      expect(en.setApproveFooter, 'Asked right before each approval.');
      expect(en.setLiveActivityFooter, 'Shows only the count and time left.');
      // The fold settings belong to the Duo.
      for (final id in [
        'setting_lock_on_fold',
        'setting_wipe_pin_on_fold',
        'setting_desk_awake',
      ]) {
        expect(byId(id), findsNothing, reason: id);
      }
      // No sync section until Firebase is ready (RD-62a).
      expect(_header(en.setSync), findsNothing);
      // Rows carry no glyph tiles; those are for the spread's categories.
      expect(find.byType(CategoryRow), findsNothing);
      // Box on ground (§5.15): `page` boxes on the `ground` screen.
      final boxes = find.descendant(
          of: find.byType(SettingsRootView), matching: find.byType(InsetBox));
      expect(boxes, findsWidgets);
      for (final e in boxes.evaluate()) {
        final fill = tester.widget<ColoredBox>(find
            .descendant(
                of: find.byWidget(e.widget), matching: find.byType(ColoredBox))
            .first);
        expect(fill.color, ds.colors.page);
        final clip = tester.widget<ClipRRect>(find
            .descendant(
                of: find.byWidget(e.widget), matching: find.byType(ClipRRect))
            .first);
        expect(clip.borderRadius, DsRadius.boxAll);
      }
      expect(
          tester
              .widget<ColoredBox>(find
                  .ancestor(
                      of: find.byType(SettingsRootView),
                      matching: find.byType(ColoredBox))
                  .first)
              .color,
          ds.colors.ground);
      // Log out sits in a box of its own.
      final logoutBox = find.ancestor(
          of: byId('btn_logout'), matching: find.byType(InsetBox));
      expect(
          find.descendant(of: logoutBox, matching: find.byType(DestructiveRow)),
          findsOneWidget);
      expect(tester.widget<InsetBox>(logoutBox).children, hasLength(1));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets(
        'iPhone: card 72 with a 44 avatar, rows 44, switch 51×31, section '
        'headers in caps', (tester) async {
      final ui =
          await _pumpSettings(tester, window: _tallPhone, liveActivity: true);
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      // Account card: the initial of the e-mail, the e-mail, host · state.
      final card = find.byType(AccountRow);
      expect(tester.getSize(card).height, 72);
      final account = tester.widget<AccountRow>(card);
      expect(account.initial, 'U');
      expect(account.email, 'user@example.com');
      expect(account.compact, isFalse);
      expect(account.subtitle, contains('vault.example.com'));
      final avatar = find.ancestor(
          of: find.descendant(of: card, matching: find.text('U')),
          matching: find.byType(Container));
      expect(tester.getSize(avatar.first), const Size(44, 44));
      // Rows whose labels fit one line (in the test font, too) are 44.
      for (final id in ['setting_theme', 'setting_language', 'btn_logout']) {
        expect(tester.getSize(byId(id)).height, 44, reason: id);
      }
      expect(tester.getSize(byId('setting_live_activity')).height, 44);
      expect(
          tester.getSize(find.descendant(
              of: byId('setting_live_activity'),
              matching: find.byType(DsSwitchVisual))),
          const Size(51, 31));
      // Section headers (§5.14): `caps`, `label2`, upper case, 16 in from
      // the box edge, 8 above it.
      final header = find.descendant(
          of: _header(en.setSecurity), matching: find.text('SECURITY'));
      final style = tester.widget<Text>(header).style!;
      expect(style.fontSize, ds.text.caps.fontSize);
      expect(style.fontWeight, ds.text.caps.fontWeight);
      expect(style.letterSpacing, ds.text.caps.letterSpacing);
      expect(style.color, ds.colors.label2);
      final box = tester.getRect(find.ancestor(
          of: byId('setting_approve_biometric'),
          matching: find.byType(InsetBox)));
      expect(tester.getRect(header).left, box.left + 16);
      expect(tester.getRect(header).bottom, box.top - 8);
      // Footers (§5.14): `footnote` `label2`, 8 below the box.
      final footer = find.descendant(
          of: _footer(en.setApproveFooter),
          matching: find.text(en.setApproveFooter));
      expect(tester.widget<Text>(footer).style!.color, ds.colors.label2);
      expect(tester.widget<Text>(footer).style!.fontSize,
          ds.text.footnote.fontSize);
      expect(tester.getRect(footer).top, box.bottom + 8);
      expect(tester.getRect(footer).left, box.left + 16);
      // Destructive row: centred, `danger`.
      final logout = find.descendant(
          of: byId('btn_logout'), matching: find.text(en.setLogout));
      expect(tester.widget<Text>(logout).style!.color, ds.colors.danger);
      expect(tester.getCenter(logout).dx,
          moreOrLessEquals(tester.getCenter(byId('btn_logout')).dx));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets(
        'Duo cover (B37): title, card 64 with a 36 avatar, and the fold '
        'settings under Security', (tester) async {
      final ui = await _pumpSettings(tester,
          window: _tallCover, hinge: true, liveActivity: true);
      final g = _geometry(tester);
      expect(g.frame, UiFrame.cover);
      // `title3` "Settings" at the content's top left (no nav row).
      final title = find.descendant(
          of: find.byType(HomeShell),
          matching: find.byWidgetPredicate((w) =>
              w is Text &&
              w.data == en.tabSettings &&
              w.style?.fontSize == 20));
      expect(title, findsOneWidget);
      expect(tester.getTopLeft(title), const Offset(16, 12));
      final card = find.byType(AccountRow);
      expect(tester.getSize(card).height, 64);
      expect(tester.widget<AccountRow>(card).compact, isTrue);
      final avatar = find.ancestor(
          of: find.descendant(of: card, matching: find.text('U')),
          matching: find.byType(Container));
      expect(tester.getSize(avatar.first), const Size(36, 36));
      _expectInOrder(tester, [
        title,
        byId('text_server_info'),
        _header(en.setSecurity),
        byId('setting_approve_biometric'),
        byId('setting_auto_lock'),
        byId('setting_lock_on_fold'),
        byId('setting_wipe_pin_on_fold'),
        byId('setting_desk_awake'),
        _footer(en.setApproveFooter),
        _header(en.setRequests),
        byId('setting_poll'),
        byId('setting_live_activity'),
        _footer(en.setLiveActivityFooter),
        _header(en.setAppearance),
        byId('setting_theme'),
        byId('setting_language'),
        byId('btn_logout'),
      ]);
      // One box holds the five Security rows.
      final security = find.ancestor(
          of: byId('setting_lock_on_fold'), matching: find.byType(InsetBox));
      for (final id in [
        'setting_approve_biometric',
        'setting_auto_lock',
        'setting_wipe_pin_on_fold',
        'setting_desk_awake',
      ]) {
        expect(find.descendant(of: security, matching: byId(id)),
            findsOneWidget,
            reason: id);
      }
      // §6: the copy of the fold settings; both off until the owner turns
      // them on (B37), and so is Desk keep-awake (§13 A1 #11).
      expect(
          find.descendant(
              of: byId('setting_lock_on_fold'),
              matching: find.text('Lock when phone is closed')),
          findsOneWidget);
      expect(
          find.descendant(
              of: byId('setting_wipe_pin_on_fold'),
              matching: find.text('Wipe PIN tools when closed')),
          findsOneWidget);
      for (final id in [
        'setting_lock_on_fold',
        'setting_wipe_pin_on_fold',
        'setting_desk_awake',
      ]) {
        expect(tester.widget<Semantics>(byId(id)).properties.toggled, isFalse,
            reason: id);
      }
      expect(
          tester
              .widget<Semantics>(byId('setting_approve_biometric'))
              .properties
              .toggled,
          isTrue);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets(
        'spread (B45): categories with glyph tiles | the page of the '
        'chosen one', (tester) async {
      final ui = await _pumpSettings(tester, window: spread, hinge: true);
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      final categories = tester
          .widgetList<CategoryRow>(find.byType(CategoryRow))
          .toList();
      expect([for (final c in categories) c.label], [
        en.setSecurity,
        en.setRequests,
        en.setAppearance,
        en.setPinTools,
        en.setAbout,
      ]);
      expect([for (final c in categories) c.glyph], [
        AppGlyph.lock,
        AppGlyph.tray,
        AppGlyph.eye,
        AppGlyph.keyHorizontal,
        AppGlyph.infoCircle,
      ]);
      // Security is shown, and marked, until another one is chosen.
      expect([for (final c in categories) c.selected],
          [true, false, false, false, false]);
      expect(tester.getSize(find.byType(CategoryRow).first).height, 44);
      // The compact groups are not repeated on the left page.
      final left = find.byType(SettingsRootView);
      for (final id in ['setting_approve_biometric', 'setting_theme']) {
        expect(find.descendant(of: left, matching: byId(id)), findsNothing);
      }
      expect(find.descendant(of: left, matching: find.byType(SectionHeader)),
          findsNothing);
      _expectInOrder(tester, [
        find.descendant(of: left, matching: find.text(en.tabSettings)),
        byId('text_server_info'),
        byId('setting_category_security'),
        byId('setting_category_requests'),
        byId('setting_category_appearance'),
        byId('setting_category_pinTools'),
        byId('setting_category_about'),
        byId('btn_logout'),
      ]);
      expect(tester.getSize(find.byType(AccountRow)).height, 64);
      // Left page on ground, right page (and the strip) on page (§4.3).
      final g = _geometry(tester);
      bool painted(Color color, Rect rect) => find
          .descendant(
              of: find.byType(HomeShell),
              matching: find.byWidgetPredicate(
                  (w) => w is ColoredBox && w.color == color))
          .evaluate()
          .any((e) => _rectOf(e) == rect);
      expect(
          painted(ds.colors.ground,
              Rect.fromLTRB(0, 0, g.left!.right, g.size.height)),
          isTrue);
      expect(painted(ds.colors.page, Offset.zero & g.size), isTrue);

      // The right page: its own `title3` header and the Security rows.
      final page = find.byType(SettingsDetailView);
      final title = find.descendant(
          of: page, matching: find.text(en.setSecurity));
      expect(title, findsOneWidget);
      expect(tester.widget<Text>(title).style!.fontSize,
          ds.text.title3.fontSize);
      expect(tester.getTopLeft(title).dx, moreOrLessEquals(511.5));
      expect(tester.getTopLeft(title).dy, 16);
      _expectInOrder(tester, [
        title,
        byId('setting_approve_biometric'),
        byId('setting_auto_lock'),
        byId('setting_lock_on_fold'),
        byId('setting_wipe_pin_on_fold'),
      ]);

      // Another category: its page replaces Security's, and it is marked.
      await _tapRow(tester, 'setting_category_appearance');
      expect(ui.nav.top, const SettingsSubPage('appearance'));
      expect(find.descendant(of: page, matching: byId('setting_theme')),
          findsOneWidget);
      expect(
          find.descendant(
              of: page, matching: byId('setting_approve_biometric')),
          findsNothing);
      expect(_selected(tester, 'setting_category_appearance'), isTrue);
      expect(_selected(tester, 'setting_category_security'), isFalse);
      await _tapRow(tester, 'setting_category_about');
      expect(ui.nav.top, const SettingsSubPage('about'));
      expect(ui.nav.settings, hasLength(2));
      // The strip: Settings selected, the badge on Requests.
      expect(_selected(tester, 'btn_open_settings'), isTrue);
      expect(
          find.descendant(of: byId('tab_vault'), matching: find.text('3')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    // The selected row stays marked (§0 rule 5: as a selected Category row,
    // selectWash + tint): the account card while Account & server fills
    // the right page.
    testWidgets(
        'spread: the account card is marked while Account fills the right '
        'page', (tester) async {
      final ui = await _pumpSettings(tester, window: spread);
      final c = Ds.of(tester.element(find.byType(SettingsRootView))).colors;
      final card = find.byType(AccountRow);
      bool washed() => find
          .descendant(
              of: card,
              matching: find.byWidgetPredicate((w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color == c.selectWash))
          .evaluate()
          .isNotEmpty;
      Color? emailColor() => tester
          .widget<MiddleEllipsisText>(
              find.descendant(of: card, matching: find.byType(MiddleEllipsisText)))
          .style
          .color;
      expect(_selected(tester, 'text_server_info'), isFalse);
      expect(_selected(tester, 'setting_category_security'), isTrue);
      expect(washed(), isFalse);
      expect(emailColor(), c.label);

      await _tapRow(tester, 'text_server_info');
      expect(ui.nav.top, const SettingsSubPage('account'));
      expect(_selected(tester, 'text_server_info'), isTrue);
      expect(_selected(tester, 'setting_category_security'), isFalse);
      expect(washed(), isTrue);
      expect(emailColor(), c.tint);

      // Another category takes the mark.
      await _tapRow(tester, 'setting_category_about');
      expect(_selected(tester, 'text_server_info'), isFalse);
      expect(_selected(tester, 'setting_category_about'), isTrue);
      expect(washed(), isFalse);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('compact: the account card opens a page; no selected state',
        (tester) async {
      final ui = await _pumpSettings(tester);
      expect(_selected(tester, 'text_server_info'), isNull);
      await finish(tester, ui);
    });

    // R12: Touch ID on the Duo, Face ID on the iPhone, a fingerprint on
    // Android — in the row and in the alert that turns it off.
    testWidgets('iPhone: "Face ID for every approval"', (tester) async {
      final ui = await _pumpSettings(tester,
          bio: UiBio(types: const [BiometricType.face]));
      await _settle(tester);
      expect(
          find.descendant(
              of: byId('setting_approve_biometric'),
              matching: find.text('Face ID for every approval')),
          findsOneWidget);
      expect(find.textContaining('Touch ID'), findsNothing);
      await _tapRow(tester, 'setting_approve_biometric');
      expect(find.text('Approve without Face ID?'), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iPhone Duo: "Touch ID for every approval", never Face ID',
        (tester) async {
      final ui = await _pumpSettings(tester,
          window: cover,
          hinge: true,
          bio: UiBio(types: const [BiometricType.face]));
      await _settle(tester);
      expect(
          find.descendant(
              of: byId('setting_approve_biometric'),
              matching: find.text('Touch ID for every approval')),
          findsOneWidget);
      expect(find.textContaining('Face ID'), findsNothing);
      await _tapRow(tester, 'setting_approve_biometric');
      expect(find.text('Approve without Touch ID?'), findsOneWidget);
      expect(find.textContaining('Face ID'), findsNothing);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Android: "Fingerprint for every approval"', (tester) async {
      final ui = await _pumpSettings(tester);
      expect(
          find.descendant(
              of: byId('setting_approve_biometric'),
              matching: find.text('Fingerprint for every approval')),
          findsOneWidget);
      await _tapRow(tester, 'setting_approve_biometric');
      expect(find.text('Approve without fingerprint?'), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('Live Activity: only where the device has it', (tester) async {
      var ui = await _pumpSettings(tester, window: _tallPhone);
      expect(byId('setting_live_activity'), findsNothing);
      expect(_footer(en.setLiveActivityFooter), findsNothing);
      expect(byId('setting_poll'), findsOneWidget);
      await finish(tester, ui);

      ui = await _pumpSettings(tester, window: _tallPhone, liveActivity: true);
      expect(
          tester
              .widget<Semantics>(byId('setting_live_activity'))
              .properties
              .toggled,
          isTrue);
      // One tap, no questions: it is not a protection.
      await _tapRow(tester, 'setting_live_activity');
      expect(ui.c.read(liveActivitiesEnabledProvider), isFalse);
      expect((await SharedPreferences.getInstance())
          .getBool('settings.live_activities'), isFalse);
      expect(
          tester
              .widget<Semantics>(byId('setting_live_activity'))
              .properties
              .toggled,
          isFalse);
      await _tapRow(tester, 'setting_live_activity');
      expect(ui.c.read(liveActivitiesEnabledProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      await finish(tester, ui);
    });

    testWidgets('the rows show what is set', (tester) async {
      final ui = await _pumpSettings(tester, window: _tallPhone, prefs: {
        'settings.lock_timeout': 300,
        'settings.poll_interval': 60,
        'settings.theme_mode': 'system',
        'settings.locale': 'ru',
      });
      expect(_valueOf(tester, 'setting_auto_lock'), '5 min');
      expect(_valueOf(tester, 'setting_poll'), 'Every 1 min');
      expect(_valueOf(tester, 'setting_theme'), 'System');
      expect(_valueOf(tester, 'setting_language'), 'Русский');
      await finish(tester, ui);
    });

    testWidgets('a fresh install: lock at once, check every 15 s, Dark, '
        'the system language', (tester) async {
      final ui = await _pumpSettings(tester, window: _tallPhone);
      expect(_valueOf(tester, 'setting_auto_lock'), en.timeoutImmediately);
      expect(_valueOf(tester, 'setting_poll'), 'Every 15 s');
      expect(_valueOf(tester, 'setting_theme'), 'Dark');
      expect(_valueOf(tester, 'setting_language'), 'System');
      // A stored lock timeout the app does not offer reads as "at once".
      await finish(tester, ui);
      final odd = await _pumpSettings(tester,
          window: _tallPhone, prefs: {'settings.lock_timeout': 42});
      expect(_valueOf(tester, 'setting_auto_lock'), en.timeoutImmediately);
      await finish(tester, odd);
    });

    // §5.16 "Weakened security": a caution triangle before the switch or
    // the value, and the footer says what it means.
    testWidgets('weakened security is marked: triangle, word and footer',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pumpSettings(tester, window: _tallPhone, prefs: {
        'settings.approve_biometric': false,
        'settings.lock_timeout': -1,
      });
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      final approve = byId('setting_approve_biometric');
      expect(tester.widget<Semantics>(approve).properties.toggled, isFalse);
      final mark = _weakenedMark(approve);
      expect(mark, findsOneWidget);
      expect(tester.widget<Glyph>(mark).size, 14);
      expect(tester.widget<Glyph>(mark).color, ds.colors.caution);
      expect(tester.getRect(mark).right,
          lessThan(tester.getRect(find.descendant(
              of: approve, matching: find.byType(DsSwitchVisual))).left));
      // R4: never the glyph alone — the footer and VoiceOver say it.
      expect(_footer('Approvals need only a tap while this is off.'),
          findsOneWidget);
      expect(_footer(en.setApproveFooter), findsNothing);
      expect(tester.getSemantics(approve).label, contains(en.setWeakened));
      // Auto-lock "Never": the same mark before the value.
      final autoLock = byId('setting_auto_lock');
      expect(_valueOf(tester, 'setting_auto_lock'), 'Never');
      expect(_weakenedMark(autoLock), findsOneWidget);
      expect(tester.widget<Glyph>(_weakenedMark(autoLock)).color,
          ds.colors.caution);
      handle.dispose();
      await finish(tester, ui);

      // Nothing is marked while the protections are on.
      final safe = await _pumpSettings(tester, window: _tallPhone);
      expect(_weakenedMark(find.byType(SettingsRootView)), findsNothing);
      expect(_footer(en.setApproveFooter), findsOneWidget);
      expect(_footer(en.setWeakened), findsNothing);
      await finish(tester, safe);
    });

    testWidgets('VoiceOver: rows read label and value, switches their state',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pumpSettings(tester,
          window: _tallPhone, liveActivity: true);
      expect(
          tester.getSemantics(byId('setting_theme')),
          isSemantics(
              label: 'Theme, Dark', isButton: true, hasTapAction: true));
      expect(
          tester.getSemantics(byId('setting_live_activity')),
          isSemantics(
              label: 'Live Activity',
              hasToggledState: true,
              isToggled: true,
              hasTapAction: true));
      expect(
          tester.getSemantics(byId('btn_logout')),
          isSemantics(label: 'Log out', isButton: true, hasTapAction: true));
      expect(tester.getSemantics(byId('text_server_info')),
          isSemantics(isButton: true, hasTapAction: true));
      expect(tester.getSemantics(byId('text_server_info')).label,
          contains('user@example.com'));
      expect(
          tester.getSemantics(find.descendant(
              of: _header(en.setSecurity), matching: find.text('SECURITY'))),
          isSemantics(isHeader: true));
      handle.dispose();
      await finish(tester, ui);
    });
  });

  // ══════════ Pickers (R13) ══════════
  //
  // Old: test/widgets/option_pills_test.dart. The pills are gone (R13: no
  // chips for enums, no On / Off pills); an enum is a pushed list with a
  // checkmark, a flag is a switch in a row.
  group('pickers are pushed checkmark lists', () {
    // Old: option pills, "one selected, tap fires even on the selected
    // one".
    for (final w in [phone, cover, stand]) {
      testWidgets('$w: Auto-lock — one chosen, a tap picks, Back returns',
          (tester) async {
        final handle = tester.ensureSemantics();
        final ui = await _pumpSettings(tester,
            window: w, prefs: {'settings.lock_timeout': 60});
        expect(_valueOf(tester, 'setting_auto_lock'), '1 min');
        await _tapRow(tester, 'setting_auto_lock');
        // Pushed inside the tab: a page of its stack, not a route (menu,
        // sheet, dialog) above the app.
        expect(ui.nav.settings,
            const [SettingsRoot(), SettingsSubPage('autoLock')]);
        expect(_navigator(tester).canPop(), isFalse);
        expect(find.byType(SettingsRootView), findsNothing);
        expect(find.byType(SettingsDetailView), findsOneWidget);
        expect(byId('btn_back').hitTestable(), findsOneWidget);

        // §8.3: Immediately · 15 s · 1 min ✓ · 5 min · 15 min · Never.
        expect(_options(tester),
            ['Immediately', '15 s', '1 min', '5 min', '15 min', 'Never']);
        expect(_chosen(tester), ['1 min']);
        final ds = Ds.of(tester.element(find.byType(SettingsDetailView)));
        for (final label in _options(tester)) {
          expect(tester.getSize(_option(label)).height, 44, reason: label);
          expect(
              tester.getSemantics(_option(label)),
              isSemantics(
                  label: label,
                  isButton: true,
                  hasTapAction: true,
                  hasSelectedState: true,
                  isSelected: label == '1 min'),
              reason: label);
        }
        // §5.16 option row: a `checkmark` 17 `tint` at the trailing end of
        // the chosen row, and nowhere else.
        final checks = find.descendant(
            of: find.byType(SettingsDetailView),
            matching: find.byWidgetPredicate(
                (w) => w is Glyph && w.glyph == AppGlyph.checkmark));
        expect(checks, findsOneWidget);
        expect(tester.widget<Glyph>(checks).size, 17);
        expect(tester.widget<Glyph>(checks).color, ds.colors.tint);
        expect(
            find.descendant(of: _option('1 min'), matching: checks),
            findsOneWidget);
        expect(tester.getCenter(checks).dx,
            greaterThan(tester.getCenter(_option('1 min')).dx));

        // A tap picks: the setting changes, the page stays.
        await tester.tap(_option('5 min'));
        await _settle(tester);
        expect(ui.c.read(lockTimeoutProvider), 300);
        expect(_chosen(tester), ['5 min']);
        expect(ui.nav.top, const SettingsSubPage('autoLock'));
        // A tap on the chosen row is taken too, and changes nothing.
        await tester.tap(_option('5 min'));
        await _settle(tester);
        expect(ui.c.read(lockTimeoutProvider), 300);
        expect(_chosen(tester), ['5 min']);
        await tester.tap(_option('Immediately'));
        await _settle(tester);
        expect(ui.c.read(lockTimeoutProvider), 0);

        // Back: the list again, with the new value.
        await tapId(tester, 'btn_back');
        await _settle(tester);
        expect(ui.nav.settings, const [SettingsRoot()]);
        expect(find.byType(SettingsDetailView), findsNothing);
        expect(_valueOf(tester, 'setting_auto_lock'), 'Immediately');
        expect(tester.takeException(), isNull);
        handle.dispose();
        await finish(tester, ui);
      });
    }

    testWidgets('the page is named: nav row (iPhone), page title (cover)',
        (tester) async {
      var ui = await _pumpSettings(tester, page: 'autoLock');
      // PH nav row 54–98: Back circle 44 at x 16–60, centred `headline`.
      final title = _pageTitle('Auto-lock');
      expect(title, findsOneWidget);
      expect(tester.widget<Text>(title).style!.fontSize, 17);
      expect(tester.getCenter(title).dx, moreOrLessEquals(201, epsilon: 0.5));
      expect(tester.getCenter(title).dy, moreOrLessEquals(76, epsilon: 0.5));
      expect(tester.getRect(byId('btn_back')),
          const Rect.fromLTWH(16, 54, 44, 44));
      // The tab bar is for the roots.
      expect(find.byType(PhoneTabBar), findsNothing);
      await finish(tester, ui);

      ui = await _pumpSettings(tester, window: cover, page: 'autoLock');
      final g = _geometry(tester);
      final coverTitle = _pageTitle('Auto-lock');
      expect(coverTitle, findsOneWidget);
      expect(tester.widget<Text>(coverTitle).style!.fontSize, 20);
      expect(tester.getTopLeft(coverTitle), const Offset(16, 12));
      // Strip: Back in the top lane; the tab capsule stays (a list push).
      expect(g.strip!.contains(tester.getCenter(byId('btn_back'))), isTrue);
      expect(tester.getSize(byId('btn_back')), const Size(52, 52));
      expect(find.byType(StripTabs), findsOneWidget);
      expect(_selected(tester, 'btn_open_settings'), isTrue);
      await finish(tester, ui);
    });

    for (final w in [stand, desk]) {
      testWidgets('$w: the top bar names the pushed page', (tester) async {
        final ui = await _pumpSettings(tester, window: w, page: 'autoLock');
        // §4.4: pushed — Back circle 40 at x 24–64, the page's `title3`
        // at x 76 (B52 does it for History); the tabs stay.
        final title = _pageTitle('Auto-lock');
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(title).dx, 76);
        expect(_pageTitle(en.tabSettings), findsNothing);
        expect(find.byType(StandTopTabs), findsOneWidget);
        await finish(tester, ui);
      });
    }

    testWidgets('the system back gesture closes the page, then nothing',
        (tester) async {
      final ui = await _pumpSettings(tester, page: 'language');
      expect(ui.nav.canPop, isTrue);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(ui.nav.settings, const [SettingsRoot()]);
      expect(find.byType(SettingsRootView), findsOneWidget);
      // On the root the shell holds nothing back.
      final scope = find.descendant(
          of: find.byType(HomeShell),
          matching: find.byWidgetPredicate((w) => w is PopScope));
      expect((tester.widget(scope.first) as PopScope).canPop, isTrue);
      await finish(tester, ui);
    });

    testWidgets('spread: a picker opens on the right page, beside the '
        'categories', (tester) async {
      final ui = await _pumpSettings(tester,
          window: spread, prefs: {'settings.lock_timeout': 60});
      final g = _geometry(tester);
      await _tapRow(tester, 'setting_auto_lock');
      expect(ui.nav.top, const SettingsSubPage('autoLock'));
      expect(find.byType(SettingsRootView), findsOneWidget);
      final page = find.byType(SettingsDetailView);
      expect(page, findsOneWidget);
      final title =
          find.descendant(of: page, matching: find.text('Auto-lock'));
      expect(title, findsOneWidget);
      // A pushed page's header (§4.3, B43): Back 44 at the content left,
      // the title 12 after it.
      expect(tester.getTopLeft(title).dx, moreOrLessEquals(511.5 + 44 + 12));
      expect(_chosen(tester), ['1 min']);
      for (final label in _options(tester)) {
        final r = tester.getRect(_option(label));
        expect(r.left, greaterThanOrEqualTo(g.fold!.right), reason: label);
        expect(r.right, lessThanOrEqualTo(g.strip!.left - 16), reason: label);
      }
      await tester.tap(_option('15 min'));
      await _settle(tester);
      expect(ui.c.read(lockTimeoutProvider), 900);
      // The system back gesture returns to Security, which shows it.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(ui.nav.settings, const [SettingsRoot()]);
      expect(_valueOf(tester, 'setting_auto_lock'), '15 min');
      expect(_selected(tester, 'setting_category_security'), isTrue);
      await finish(tester, ui);
    });

    testWidgets(
        'spread: a pushed picker has Back and keeps its category marked',
        (tester) async {
      final ui = await _pumpSettings(tester, window: spread);
      await _tapRow(tester, 'setting_auto_lock');
      // "Pushed" (R13): there is a way back on the page itself (§4.3: each
      // page has its own header; B43 puts the Back circle in it).
      final back = byId('btn_back');
      expect(back.hitTestable(), findsOneWidget);
      expect(_geometry(tester).right!.contains(tester.getCenter(back)), isTrue);
      // The picker belongs to Security: that row stays marked.
      expect(_selected(tester, 'setting_category_security'), isTrue);
      await tester.tap(back);
      await _settle(tester);
      expect(byId('setting_auto_lock'), findsOneWidget);
      expect(find.byType(OptionRow), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('Check for requests: 5 s · 15 s · 30 s · 1 min',
        (tester) async {
      final ui = await _pumpSettings(tester);
      await _tapRow(tester, 'setting_poll');
      expect(ui.nav.top, const SettingsSubPage('poll'));
      expect(_pageTitle('Check for requests'), findsOneWidget);
      expect(_options(tester), ['5 s', '15 s', '30 s', '1 min']);
      expect(_chosen(tester), ['15 s']);
      await tester.tap(_option('5 s'));
      await _settle(tester);
      expect(ui.c.read(pollIntervalProvider), 5);
      expect(_chosen(tester), ['5 s']);
      await tester.tap(_option('1 min'));
      await _settle(tester);
      expect(ui.c.read(pollIntervalProvider), 60);
      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(_valueOf(tester, 'setting_poll'), 'Every 1 min');
      await finish(tester, ui);
    });

    testWidgets('Language: System, then each language in its own name',
        (tester) async {
      final ui = await _pumpSettings(tester);
      await _tapRow(tester, 'setting_language');
      expect(ui.nav.top, const SettingsSubPage('language'));
      expect(_pageTitle('Language'), findsOneWidget);
      final options = _options(tester);
      expect(options.take(4), ['System', 'English', 'Русский', 'العربية']);
      expect(options, hasLength(5));
      expect(options.last, contains('中文'));
      expect(_chosen(tester), ['System']);
      expect(ui.c.read(localeProvider), isNull);
      await tester.tap(_option('Русский'));
      await _settle(tester);
      expect(ui.c.read(localeProvider), const Locale('ru'));
      expect(_chosen(tester), ['Русский']);
      await tester.tap(_option(options.last));
      await _settle(tester);
      expect(ui.c.read(localeProvider),
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'));
      await tester.tap(_option('System'));
      await _settle(tester);
      expect(ui.c.read(localeProvider), isNull);
      expect(_chosen(tester), ['System']);
      await finish(tester, ui);
    });

    testWidgets('Auto-lock "Never" says so under the list', (tester) async {
      final ui = await _pumpSettings(tester, page: 'autoLock');
      expect(find.byType(SectionFooter), findsNothing);
      await tester.tap(_option('Never'));
      await _settle(tester);
      expect(ui.c.read(lockTimeoutProvider), -1);
      expect(find.byType(SectionFooter), findsOneWidget);
      await tester.tap(_option('15 s'));
      await _settle(tester);
      expect(find.byType(SectionFooter), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('Auto-lock: "Never" carries the weakened-security mark',
        (tester) async {
      final ui = await _pumpSettings(tester,
          page: 'autoLock', prefs: {'settings.lock_timeout': 60});
      final ds = Ds.of(tester.element(find.byType(SettingsDetailView)));
      // The mark is there before it is chosen: it warns about the choice.
      final mark = _weakenedMark(_option('Never'));
      expect(mark, findsOneWidget);
      expect(tester.widget<Glyph>(mark).size, 14);
      expect(tester.widget<Glyph>(mark).color, ds.colors.caution);
      for (final label in ['Immediately', '15 s', '1 min', '5 min', '15 min']) {
        expect(_weakenedMark(_option(label)), findsNothing, reason: label);
      }
      await finish(tester, ui);
    });

    // Old: "selected pill is neutral, not the accent" (light / dark) is
    // replaced by R5 / §5.16: the chosen row has a `tint` checkmark; the
    // rows keep one look, and nothing in Settings wears the Approve fill.
    for (final brightness in Brightness.values) {
      testWidgets(
          'the chosen row: a tint checkmark, no fill, no Approve colour '
          '(${brightness.name})', (tester) async {
        final ui = await _pumpSettings(tester,
            page: 'theme', brightness: brightness);
        final ds = Ds.of(tester.element(find.byType(SettingsDetailView)));
        expect(ds.brightness, brightness);
        expect(_chosen(tester), [en.setThemeDarkDefault]);
        final styles = [
          for (final label in _options(tester))
            tester
                .widget<Text>(find.descendant(
                    of: _option(label), matching: find.text(label)))
                .style!
        ];
        for (final style in styles) {
          expect(style.color, ds.colors.label);
          expect(style.fontWeight, ds.text.body.fontWeight);
          expect(style.fontSize, ds.text.body.fontSize);
        }
        final check = find.byWidgetPredicate(
            (w) => w is Glyph && w.glyph == AppGlyph.checkmark);
        expect(tester.widget<Glyph>(check).color, ds.colors.tint);
        // The rows sit in one `page` box; the chosen one has no wash.
        final fills = _fills(tester, find.byType(SettingsDetailView));
        expect(fills, isNot(contains(ds.colors.selectWash)));
        expect(fills, isNot(contains(ds.colors.approve)));
        expect(fills, isNot(contains(ds.colors.tint)));
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // R1 / R5: the `approve` fill belongs to Approve; Settings has none.
    for (final w in [phone, spread]) {
      testWidgets('$w: no Approve fill and no Approve button in Settings',
          (tester) async {
        final ui = await _pumpSettings(tester,
            window: w, hinge: w == spread, liveActivity: true);
        final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
        for (final page in [
          null,
          'security',
          'account',
          'autoLock',
          'about',
        ]) {
          if (page != null) {
            ui.navigator.showDetail(SettingsSubPage(page));
            await _settle(tester);
          }
          expect(_fills(tester, _settingsViews),
              isNot(contains(ds.colors.approve)),
              reason: '$page');
          expect(byId('btn_approve'), findsNothing);
          expect(
              find.byWidgetPredicate((x) =>
                  x is DsButton &&
                  (x.kind == DsButtonKind.approve ||
                      x.kind == DsButtonKind.primary)),
              findsNothing,
              reason: '$page');
        }
        await finish(tester, ui);
      });
    }

    // R13 in every page: no chips, no pills, no segmented controls, no
    // menus; a switch only inside a row.
    for (final w in [phone, cover, spread, stand]) {
      testWidgets('$w: no chips, pills or segmented controls; switches '
          'only in rows', (tester) async {
        final ui = await _pumpSettings(tester,
            window: w, hinge: w.geometry != null, liveActivity: true);
        for (final page in [
          null,
          'security',
          'requests',
          'appearance',
          'account',
          'autoLock',
          'poll',
          'theme',
          'language',
          'about',
          'pinTools',
        ]) {
          if (page != null) {
            ui.navigator.showDetail(SettingsSubPage(page));
            await _settle(tester);
          }
          expect(find.descendant(of: _settingsViews, matching: find.byType(DsChip)),
              findsNothing,
              reason: '$page');
          expect(
              find.descendant(
                  of: _settingsViews,
                  matching: find.byWidgetPredicate((x) {
                    final type = x.runtimeType.toString();
                    return type.startsWith('DsSegmented') ||
                        type.startsWith('PopupMenuButton') ||
                        type.startsWith('DropdownButton');
                  })),
              findsNothing,
              reason: '$page');
          for (final e in find
              .descendant(
                  of: _settingsViews, matching: find.byType(DsSwitchVisual))
              .evaluate()) {
            expect(e.findAncestorWidgetOfExactType<SwitchRow>(), isNotNull,
                reason: '$page');
          }
          // The old On / Off pills of the Live Activity setting are gone.
          expect(byId('live_activity_on'), findsNothing);
          expect(byId('live_activity_off'), findsNothing);
          expect(tester.takeException(), isNull, reason: '$page');
        }
        await finish(tester, ui);
      });
    }

    // Old: multi-option pills, "toggles independently" — flags are switch
    // rows.
    testWidgets('switch rows toggle independently', (tester) async {
      final ui = await _pumpSettings(tester,
          window: cover, hinge: true, page: 'security');
      bool on(String id) =>
          tester.widget<Semantics>(byId(id)).properties.toggled!;
      expect(on('setting_wipe_pin_on_fold'), isFalse);
      expect(on('setting_desk_awake'), isFalse);
      await _tapRow(tester, 'setting_desk_awake');
      expect(on('setting_desk_awake'), isTrue);
      expect(on('setting_wipe_pin_on_fold'), isFalse);
      await _tapRow(tester, 'setting_wipe_pin_on_fold');
      await _tapRow(tester, 'setting_desk_awake');
      expect(on('setting_wipe_pin_on_fold'), isTrue);
      expect(on('setting_desk_awake'), isFalse);
      expect(ui.c.read(wipePinOnFoldProvider), isTrue);
      expect(ui.c.read(deskKeepAwakeProvider), isFalse);
      // Neither is a protection that needs the owner to turn off.
      await _tapRow(tester, 'setting_wipe_pin_on_fold');
      expect(on('setting_wipe_pin_on_fold'), isFalse);
      expect(ui.bio.ownerReasons, isEmpty);
      // The others did not move.
      expect(on('setting_approve_biometric'), isTrue);
      expect(on('setting_lock_on_fold'), isFalse);
      await finish(tester, ui);
    });
  });

  // ══════════ Pages (§8.3) ══════════
  group('pages', () {
    testWidgets(
        'Account & server: where the session signs in, the client '
        'certificate of that server, Log out', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pumpSettings(tester, window: _tallPhone);
      await _tapRow(tester, 'text_server_info');
      expect(ui.nav.settings,
          const [SettingsRoot(), SettingsSubPage('account')]);
      expect(_pageTitle('Account & server'), findsOneWidget);
      final ds = Ds.of(tester.element(find.byType(SettingsDetailView)));

      final server = find.widgetWithText(InfoRow, en.setServer);
      final account = find.widgetWithText(InfoRow, en.setAccount);
      expect(tester.widget<InfoRow>(server).value, 'vault.example.com');
      expect(tester.widget<InfoRow>(account).value, 'user@example.com');
      // Info rows (§5.16): `monoData` 15 `label2`, no chevron, not a button.
      for (final row in [server, account]) {
        expect(tester.getSize(row).height, 44);
        expect(find.descendant(of: row, matching: find.byType(RowChevron)),
            findsNothing);
        expect(tester.getSemantics(row),
            isSemantics(isButton: false, hasTapAction: false));
      }
      final value = tester.widget<Text>(find.descendant(
          of: server, matching: find.textContaining('vault.example.com')));
      expect(value.style!.fontFamily, kDsMono);
      expect(value.style!.fontSize, 15);
      expect(value.style!.color, ds.colors.label2);
      expect(tester.getSemantics(server).label,
          '${en.setServer}, vault.example.com');

      // The certificate page of this server (a self-hosted one), not the
      // Setup step's one-line row.
      final cert = find.byType(ClientCertificateSection);
      expect(cert, findsOneWidget);
      expect(tester.widget<ClientCertificateSection>(cert).serverUrl,
          'https://vault.example.com');
      expect(tester.widget<ClientCertificateSection>(cert).onOpen, isNull);
      _expectInOrder(tester, [
        server,
        account,
        _header(en.setClientCert),
        cert,
        byId('btn_logout'),
      ]);
      expect(tester.takeException(), isNull);
      handle.dispose();
      await finish(tester, ui);
    });

    testWidgets('Account & server on Bitwarden cloud: no client certificate',
        (tester) async {
      final ui = await _pumpSettings(tester,
          window: _tallPhone,
          session: testSession(
              serverUrl: 'https://vault.bitwarden.eu',
              email: 'alex@example.com'));
      final card = tester.widget<AccountRow>(find.byType(AccountRow));
      expect(card.email, 'alex@example.com');
      expect(card.initial, 'A');
      expect(card.subtitle, contains('vault.bitwarden.eu'));
      await _tapRow(tester, 'text_server_info');
      expect(
          tester
              .widget<InfoRow>(find.widgetWithText(InfoRow, en.setServer))
              .value,
          'vault.bitwarden.eu');
      expect(
          tester
              .widget<InfoRow>(find.widgetWithText(InfoRow, en.setAccount))
              .value,
          'alex@example.com');
      // mTLS is for one's own server.
      expect(find.byType(ClientCertificateSection), findsNothing);
      expect(_header(en.setClientCert), findsNothing);
      expect(byId('btn_logout'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('the account card tells the certificate\'s real state',
        (tester) async {
      // No certificate (and none possible on Bitwarden cloud): only the host.
      var ui = await _pumpSettings(tester, window: _tallPhone);
      var card = tester.widget<AccountRow>(find.byType(AccountRow));
      expect(card.subtitle, isNot(contains(en.setCertValid)));
      expect(card.subtitle, contains('vault.example.com'));
      await finish(tester, ui);

      ui = await _pumpSettings(tester,
          window: _tallPhone,
          session: testSession(serverUrl: 'https://vault.bitwarden.com'));
      card = tester.widget<AccountRow>(find.byType(AccountRow));
      expect(card.subtitle, isNot(contains(en.setCertValid)));
      await finish(tester, ui);

      // A valid one: "vault.example.com · Certificate valid" (B16).
      ui = await _pumpSettings(tester,
          window: _tallPhone,
          certificate: ClientCertificateInfo(
              commonName: 'alex',
              notAfter: DateTime.now().toUtc().add(const Duration(days: 300))));
      await _settle(tester);
      card = tester.widget<AccountRow>(find.byType(AccountRow));
      expect(card.subtitle, contains(en.setCertValid));
      await finish(tester, ui);

      // An expired one is not "valid".
      ui = await _pumpSettings(tester,
          window: _tallPhone,
          certificate: ClientCertificateInfo(
              commonName: 'alex',
              notAfter:
                  DateTime.now().toUtc().subtract(const Duration(days: 2))));
      await _settle(tester);
      card = tester.widget<AccountRow>(find.byType(AccountRow));
      expect(card.subtitle, isNot(contains(en.setCertValid)));
      await finish(tester, ui);
    });

    testWidgets('Account & server names a server on its own port in full',
        (tester) async {
      final ui = await _pumpSettings(tester,
          session: testSession(serverUrl: 'https://vault.example.com:2053'),
          page: 'account');
      final server =
          tester.widget<InfoRow>(find.widgetWithText(InfoRow, en.setServer));
      expect(server.value, contains('vault.example.com:2053'));
      await finish(tester, ui);
    });

    testWidgets('About: the version (a fact, not a button) and the licences',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pumpSettings(tester, window: _tallPhone);
      await tester.tap(find.widgetWithText(NavRow, en.setAbout));
      await _settle(tester);
      expect(ui.nav.top, const SettingsSubPage('about'));
      expect(_pageTitle('About'), findsOneWidget);
      final version = find.widgetWithText(InfoRow, en.setVersion);
      expect(tester.widget<InfoRow>(version).value, '1.2.0 (43)');
      expect(find.descendant(of: version, matching: find.byType(RowChevron)),
          findsNothing);
      expect(tester.getSemantics(version),
          isSemantics(label: 'Version, 1.2.0 (43)', isButton: false));
      final digits = tester.widget<Text>(find.descendant(
          of: version, matching: find.textContaining('1.2.0 (43)')));
      expect(digits.style!.fontFamily, kDsMono);
      // A navigation row leads to the licences.
      final licences = find.widgetWithText(NavRow, en.setLicenses);
      expect(licences, findsOneWidget);
      expect(find.descendant(of: licences, matching: find.byType(RowChevron)),
          findsOneWidget);
      handle.dispose();
      await finish(tester, ui);
    });

    testWidgets('About shows the app mark', (tester) async {
      final ui = await _pumpSettings(tester, page: 'about');
      await _settle(tester);
      final mark = find.descendant(
          of: find.byType(SettingsDetailView), matching: find.byType(AppMark));
      expect(mark, findsOneWidget);
      expect([28.0, 40.0, 48.0, 56.0],
          contains(tester.widget<AppMark>(mark).size));
      await finish(tester, ui);
    });

    testWidgets('PIN tools: a section with "Show legacy tools"',
        (tester) async {
      final ui = await _pumpSettings(tester, window: _tallPhone);
      // B16: a section of the list, after Appearance (and Sync).
      expect(_header(en.setPinTools), findsOneWidget);
      expect(tester.getRect(_header(en.setPinTools)).top,
          greaterThan(tester.getRect(byId('setting_language')).bottom));
      final legacy = find.widgetWithText(SwitchRow, en.pinShowLegacy);
      expect(legacy, findsOneWidget);
      expect(tester.widget<SwitchRow>(legacy).value, isFalse);
      await tester.tap(legacy);
      await _settle(tester);
      expect(tester.widget<SwitchRow>(legacy).value, isTrue);
      expect((await SharedPreferences.getInstance()).getBool('pin.show_legacy'),
          isTrue);
      // The PIN tab lists the Legacy mask tool from now on.
      await tapId(tester, 'tab_pin');
      await _settle(tester);
      expect(byId('pin_tool_legacy'), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('spread: the PIN tools category holds "Show legacy tools"',
        (tester) async {
      final ui = await _pumpSettings(tester, window: spread);
      await _tapRow(tester, 'setting_category_pinTools');
      expect(ui.nav.top, const SettingsSubPage('pinTools'));
      final legacy = find.descendant(
          of: find.byType(SettingsDetailView),
          matching: find.widgetWithText(SwitchRow, en.pinShowLegacy));
      expect(legacy, findsOneWidget);
      await tester.tap(legacy);
      await _settle(tester);
      expect(tester.widget<SwitchRow>(legacy).value, isTrue);
      await finish(tester, ui);
    });
  });

  // ══════════ Saved, and applied in place ══════════
  //
  // Old: style_switch_test.dart › "the setting persists" (the part that is
  // about persistence, not about the removed Style).
  group('what is chosen is saved', () {
    testWidgets('lock timeout, interval and the switches survive a restart',
        (tester) async {
      final app = await _pumpApp(tester, window: cover);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      expect(app.prefs.getKeys().where((k) => k.startsWith('settings.')),
          isEmpty);

      await _tapRow(tester, 'setting_auto_lock');
      await tester.tap(_option('5 min'));
      await _settle(tester);
      expect(app.prefs.getInt('settings.lock_timeout'), 300);
      await tester.tap(_option('Never'));
      await _settle(tester);
      expect(app.prefs.getInt('settings.lock_timeout'), -1);
      await tapId(tester, 'btn_back');
      await _settle(tester);

      await _tapRow(tester, 'setting_poll');
      await tester.tap(_option('30 s'));
      await _settle(tester);
      expect(app.prefs.getInt('settings.poll_interval'), 30);
      await tapId(tester, 'btn_back');
      await _settle(tester);

      // Turning a protection ON asks nobody.
      await _tapRow(tester, 'setting_lock_on_fold');
      expect(app.prefs.getBool('settings.lock_on_fold'), isTrue);
      await _tapRow(tester, 'setting_wipe_pin_on_fold');
      expect(app.prefs.getBool('settings.wipe_pin_on_fold'), isTrue);
      await _tapRow(tester, 'setting_desk_awake');
      expect(app.prefs.getBool('settings.desk_keep_awake'), isTrue);
      await _tapRow(tester, 'setting_wipe_pin_on_fold');
      expect(app.prefs.getBool('settings.wipe_pin_on_fold'), isFalse);
      expect(app.bio.ownerReasons, isEmpty);
      expect(find.text(en.setTurnOff), findsNothing);
      expect(tester.takeException(), isNull);
      await _finishApp(tester, app);

      // The next start reads them back.
      final settings = SettingsService(await SharedPreferences.getInstance());
      expect(settings.lockTimeout, -1);
      expect(settings.pollInterval, 30);
      expect(settings.lockOnFold, isTrue);
      expect(settings.wipePinOnFold, isFalse);
      expect(settings.deskKeepAwake, isTrue);
      expect(settings.approveBiometric, isTrue);
    });

    testWidgets('the saved values are what Settings opens with',
        (tester) async {
      final app = await _pumpApp(tester, window: cover, prefs: {
        'settings.lock_timeout': 900,
        'settings.poll_interval': 5,
        'settings.lock_on_fold': true,
        'settings.wipe_pin_on_fold': true,
        'settings.desk_keep_awake': true,
        'settings.approve_biometric': false,
        'settings.locale': 'en',
      });
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      bool on(String id) =>
          tester.widget<Semantics>(byId(id)).properties.toggled!;
      expect(on('setting_approve_biometric'), isFalse);
      expect(_valueOf(tester, 'setting_auto_lock'), '15 min');
      for (final id in [
        'setting_lock_on_fold',
        'setting_wipe_pin_on_fold',
        'setting_desk_awake',
      ]) {
        await _reveal(tester, id);
        expect(on(id), isTrue, reason: id);
      }
      await _reveal(tester, 'setting_poll');
      // B37: on the cover the value is "5 s"; the iPhone says "Every 5 s".
      expect(_valueOf(tester, 'setting_poll'), endsWith('5 s'));
      await _reveal(tester, 'setting_language');
      expect(_valueOf(tester, 'setting_language'), 'English');
      await _finishApp(tester, app);
    });

    // Old: duo_menus_test.dart › "switching to Arabic moves it to the
    // leading pane". The pages no longer mirror (§13 A1 #7): the app turns
    // right-to-left inside them, in place.
    testWidgets(
        'spread: Arabic turns the app right-to-left; the pages stay '
        'where they are', (tester) async {
      final app = await _pumpApp(tester, window: spread);
      final shell = tester.state(find.byType(HomeShell));
      final ar = lookupAppLocalizations(_ar);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, 'setting_category_appearance');
      await _tapRow(tester, 'setting_language');
      expect(Directionality.of(tester.element(find.byType(HomeShell))),
          TextDirection.ltr);
      await tester.tap(_option('العربية'));
      await _settle(tester);

      expect(app.c.read(localeProvider), _ar);
      expect(app.prefs.getString('settings.locale'), 'ar');
      expect(Directionality.of(tester.element(find.byType(HomeShell))),
          TextDirection.rtl);
      // Nothing restarted: the same shell, the Language page still open.
      expect(tester.state(find.byType(HomeShell)), same(shell));
      expect(app.nav.top, const SettingsSubPage('language'));
      expect(_chosen(tester), ['العربية']);
      final page = find.byType(SettingsDetailView);
      expect(find.descendant(of: page, matching: find.text(ar.setLanguage)),
          findsOneWidget);
      expect(_options(tester).first, ar.languageSystem);

      // Categories left of the fold, the picker right of it, the strip at
      // the hardware edge on the right.
      final g = _geometry(tester);
      final fold = g.fold!;
      final strip = g.strip!;
      expect(strip.left, greaterThan(fold.right));
      for (final r in _settingsRowRects(tester, find.byType(SettingsRootView))) {
        expect(r.right, lessThanOrEqualTo(fold.left), reason: '$r');
      }
      final rows = _settingsRowRects(tester, page);
      expect(rows, hasLength(5));
      for (final r in rows) {
        expect(r.left, greaterThanOrEqualTo(fold.right), reason: '$r');
        expect(r.right, lessThanOrEqualTo(strip.left), reason: '$r');
      }
      expect(strip.contains(tester.getCenter(byId('btn_open_settings'))),
          isTrue);
      expect(_textAndTapsIn(tester, fold), isEmpty);
      // Inside a row the text now starts at the right, the mark at the left.
      // On the right page rows are ruled at the content edge (B45, §5.15):
      // the text starts at the row's own edge.
      final english = _option('English');
      final label =
          find.descendant(of: english, matching: find.text('English'));
      expect(tester.getTopRight(label).dx,
          moreOrLessEquals(tester.getRect(english).right));
      final check = find.byWidgetPredicate(
          (w) => w is Glyph && w.glyph == AppGlyph.checkmark);
      expect(tester.getCenter(check).dx,
          lessThan(tester.getCenter(_option('العربية')).dx));

      // "System" forgets the choice: the device's language again.
      await tester.tap(_option(ar.languageSystem));
      await _settle(tester);
      expect(app.c.read(localeProvider), isNull);
      expect(app.prefs.containsKey('settings.locale'), isFalse);
      expect(Directionality.of(tester.element(find.byType(HomeShell))),
          TextDirection.ltr);
      expect(_options(tester).first, en.languageSystem);
      expect(tester.takeException(), isNull);
      await _finishApp(tester, app);
    });
  });

  // ══════════ Turning a protection off (security rule 8) ══════════
  //
  // §8.3: "Approve without Touch ID?" / "Anyone holding your unlocked phone
  // could approve sign-ins." (Cancel · Turn off, no default) → the device
  // owner's check. The same for "Lock when phone is closed" (RD-62a).
  group('turning a protection off', () {
    const approve = 'setting_approve_biometric';
    final title = en.setTurnOffTitle('fingerprint');

    // R8: the alert opens on the page of its switch on the spread (B45:
    // Security fills the right page), in the bottom half on Stand / Desk.
    testWidgets('spread: the alert opens on the right page, by its switch',
        (tester) async {
      final ui = await _pumpSettings(tester,
          window: spread,
          hinge: true,
          prefs: {'settings.lock_on_fold': true});
      final fold = _geometry(tester).fold!;
      for (final (id, shown) in [
        (approve, title),
        ('setting_lock_on_fold', en.setTurnOffLockTitle),
      ]) {
        expect(tester.getRect(byId(id)).left, greaterThanOrEqualTo(fold.right),
            reason: id);
        await _tapRow(tester, id);
        expect(find.text(shown), findsOneWidget, reason: id);
        final card = tester.getRect(_alertCard(shown));
        expect(card.left, greaterThanOrEqualTo(fold.right), reason: id);
        expect(card.right, lessThanOrEqualTo(_geometry(tester).strip!.left),
            reason: id);
        await tester.tap(_button('Cancel'));
        await _settle(tester);
      }
      expect(_isOn(tester, approve), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final w in [stand, desk]) {
      testWidgets('$w: the alert opens in the bottom half', (tester) async {
        final ui = await _pumpSettings(tester, window: w, hinge: true);
        final fold = _geometry(tester).fold!;
        await _tapRow(tester, approve);
        expect(find.text(title), findsOneWidget);
        final card = tester.getRect(_alertCard(title));
        expect(card.top, greaterThanOrEqualTo(fold.bottom));
        expect(card.bottom, lessThanOrEqualTo(w.size.height - w.padding.bottom));
        expect(_button('Cancel').hitTestable(), findsOneWidget);
        await tester.tap(_button('Cancel'));
        await _settle(tester);
        expect(_isOn(tester, approve), isTrue);
        await finish(tester, ui);
      });
    }

    testWidgets('the alert: what it asks, Cancel and Turn off, no default',
        (tester) async {
      final ui = await _pumpSettings(tester);
      expect(_isOn(tester, approve), isTrue);
      await _tapRow(tester, approve);

      expect(title, 'Approve without fingerprint?');
      expect(find.text(title), findsOneWidget);
      expect(
          find.text(
              'Anyone holding your unlocked phone could approve sign-ins.'),
          findsOneWidget);
      // Nothing happened yet: still on, nobody was asked.
      expect(_isOn(tester, approve), isTrue);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(ui.bio.reasons, isEmpty);

      // §5.19: 300 wide, two buttons that name what they do — never
      // OK / Yes / No; Turn off in `danger` on `page`, Cancel on `control`.
      final ds = Ds.of(tester.element(find.text(title)));
      expect(tester.getSize(_alertCard(title)).width, 300);
      final buttons = [
        for (final b in tester.widgetList<DsButton>(find.descendant(
            of: _alertCard(title), matching: find.byType(DsButton))))
          b.label
      ];
      expect(buttons.toSet(), {'Cancel', 'Turn off'});
      expect(tester.widget<DsButton>(_button('Turn off')).destructive, isTrue);
      expect(tester.widget<DsButton>(_button('Cancel')).destructive, isFalse);
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: _button('Turn off'), matching: find.text('Turn off')))
              .style!
              .color,
          ds.colors.danger);
      for (final b in ['Cancel', 'Turn off']) {
        expect(tester.getSize(_button(b)).height, 48, reason: b);
      }

      // No default: nothing in it holds the focus, Return and Space choose
      // nothing, a tap beside it changes nothing.
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<DsButton>(), isNull);
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter,
        LogicalKeyboardKey.space,
      ]) {
        await tester.sendKeyEvent(key);
        await _settle(tester);
      }
      await tester.tapAt(const Offset(8, 60));
      await _settle(tester);
      expect(find.text(title), findsOneWidget);
      expect(_isOn(tester, approve), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);

      // The system back gesture is the safe choice.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text(title), findsNothing);
      expect(_isOn(tester, approve), isTrue);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('Cancel keeps it on and asks nobody', (tester) async {
      final ui = await _pumpSettings(tester);
      await _tapRow(tester, approve);
      await tester.tap(_button('Cancel'));
      await _settle(tester);
      expect(find.text(title), findsNothing);
      expect(_isOn(tester, approve), isTrue);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(_weakenedMark(byId(approve)), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('Turn off, then the device owner: only then is it off',
        (tester) async {
      final owner = Completer<bool>();
      addTearDown(() => owner.isCompleted ? null : owner.complete(false));
      final ui =
          await _pumpSettings(tester, bio: UiBio(ownerAnswer: owner));
      await _tapRow(tester, approve);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      // The owner is being asked (biometrics or the passcode), with the
      // reason; until the answer the protection is still on.
      expect(ui.bio.ownerReasons, [en.securityTurnOffReason]);
      expect(en.securityTurnOffReason, 'Confirm to turn off this protection');
      expect(ui.bio.reasons, isEmpty);
      expect(find.text(title), findsNothing);
      expect(_isOn(tester, approve), isTrue);
      expect(ui.c.read(approveBiometricProvider), isTrue);

      owner.complete(true);
      await _settle(tester);
      expect(_isOn(tester, approve), isFalse);
      expect(ui.c.read(approveBiometricProvider), isFalse);
      // It shows as weakened at once: triangle before the switch, footer.
      expect(_weakenedMark(byId(approve)), findsOneWidget);
      expect(_footer(en.setWeakened), findsOneWidget);
      expect(_footer(en.setApproveFooter), findsNothing);

      // Turning it on again needs nobody's leave.
      await _tapRow(tester, approve);
      expect(find.text(title), findsNothing);
      expect(_isOn(tester, approve), isTrue);
      expect(ui.c.read(approveBiometricProvider), isTrue);
      expect(ui.bio.ownerReasons, hasLength(1));
      expect(_weakenedMark(byId(approve)), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final (name, answer) in <(String, Object)>[
      ('is refused or cancelled', false),
      ('fails with an error', Exception('LockedOut')),
    ]) {
      testWidgets('the owner check $name: it stays on', (tester) async {
        final ui =
            await _pumpSettings(tester, bio: UiBio(ownerAnswer: answer));
        await _tapRow(tester, approve);
        await tester.tap(_button('Turn off'));
        await _settle(tester);
        expect(ui.bio.ownerReasons, hasLength(1));
        expect(_isOn(tester, approve), isTrue);
        expect(ui.c.read(approveBiometricProvider), isTrue);
        expect(_weakenedMark(byId(approve)), findsNothing);
        // It can be tried again (the pending flag was cleared).
        await _tapRow(tester, approve);
        expect(find.text(title), findsOneWidget);
        await tester.tap(_button('Cancel'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'while the owner is asked, another protection cannot be switched '
        'off behind it', (tester) async {
      final owner = Completer<bool>();
      addTearDown(() => owner.isCompleted ? null : owner.complete(false));
      final ui = await _pumpSettings(tester,
          window: cover,
          hinge: true,
          page: 'security',
          prefs: {'settings.lock_on_fold': true},
          bio: UiBio(ownerAnswer: owner));
      expect(_isOn(tester, 'setting_lock_on_fold'), isTrue);
      await _tapRow(tester, approve);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, hasLength(1));
      // The prompt is up: a tap on the other switch is dropped.
      await _tapRow(tester, 'setting_lock_on_fold');
      expect(find.text(en.setTurnOffLockTitle), findsNothing);
      expect(_isOn(tester, 'setting_lock_on_fold'), isTrue);
      expect(ui.bio.ownerReasons, hasLength(1));
      owner.complete(false);
      await _settle(tester);
      expect(_isOn(tester, approve), isTrue);
      expect(_isOn(tester, 'setting_lock_on_fold'), isTrue);
      await finish(tester, ui);
    });

    testWidgets('"Lock when phone is closed" turns off the same way',
        (tester) async {
      final ui = await _pumpSettings(tester,
          window: cover,
          hinge: true,
          page: 'security',
          prefs: {'settings.lock_on_fold': true});
      const lock = 'setting_lock_on_fold';
      await _tapRow(tester, lock);
      expect(find.text(en.setTurnOffLockTitle), findsOneWidget);
      expect(find.text(en.setTurnOffLockBody), findsOneWidget);
      expect(_button('Cancel'), findsOneWidget);
      expect(_button('Turn off'), findsOneWidget);
      expect(tester.widget<DsButton>(_button('Turn off')).destructive, isTrue);
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<DsButton>(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(_isOn(tester, lock), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      // Cancel: on.
      await tester.tap(_button('Cancel'));
      await _settle(tester);
      expect(_isOn(tester, lock), isTrue);
      expect(ui.bio.ownerReasons, isEmpty);
      // Turn off with a refused owner check: on.
      ui.bio.ownerAnswer = false;
      await _tapRow(tester, lock);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, [en.securityTurnOffReason]);
      expect(_isOn(tester, lock), isTrue);
      expect(ui.c.read(lockOnFoldProvider), isTrue);
      // Turn off, and the owner agrees: off.
      ui.bio.ownerAnswer = true;
      await _tapRow(tester, lock);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, hasLength(2));
      expect(_isOn(tester, lock), isFalse);
      expect(ui.c.read(lockOnFoldProvider), isFalse);
      // The other protection was not touched; on again asks nobody.
      expect(_isOn(tester, approve), isTrue);
      await _tapRow(tester, lock);
      expect(_isOn(tester, lock), isTrue);
      expect(ui.bio.ownerReasons, hasLength(2));
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets(
        'a device with no passcode has no owner to ask: the alert alone',
        (tester) async {
      final ui = await _pumpSettings(tester,
          bio: UiBio(available: false, deviceSupported: false));
      await _tapRow(tester, approve);
      expect(find.text(title), findsOneWidget);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(_isOn(tester, approve), isFalse);
      await finish(tester, ui);
    });

    // Security rule 2 ("the demo never asks"): the alert stays, the prompt
    // does not come.
    testWidgets('the tester demo: the alert, then no prompt', (tester) async {
      final ui = await _pumpSettings(tester,
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await _tapRow(tester, approve);
      expect(find.text(title), findsOneWidget);
      expect(_isOn(tester, approve), isTrue);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      expect(_isOn(tester, approve), isFalse);
      await finish(tester, ui);
    });

    // R8: the alert opens in one half, never on the fold or the strip.
    for (final w in allWindows) {
      testWidgets('$w: the alert keeps to one half, off the fold and strip',
          (tester) async {
        final ui = await _pumpSettings(tester, window: w, requests: _three());
        final g = _geometry(tester);
        await _tapRow(tester, approve);
        final card = tester.getRect(_alertCard(title));
        expect(card.width, 300);
        final safe = w.padding.deflateRect(Offset.zero & w.size);
        expect(safe.contains(card.topLeft), isTrue, reason: '$card in $safe');
        expect(safe.contains(card.bottomRight), isTrue,
            reason: '$card in $safe');
        _expectInOneHalf(card, g);
        if (g.strip case final strip?) {
          expect(card.overlaps(strip), isFalse);
        }
        // Its buttons answer taps.
        expect(_button('Cancel').hitTestable(), findsOneWidget);
        expect(_button('Turn off').hitTestable(), findsOneWidget);
        await tester.tap(_button('Cancel'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    // The setting does what it says (security rule 2).
    testWidgets(
        'off: Approve sends without a prompt and shows no biometric glyph; '
        'on again: it asks', (tester) async {
      final ui = await pumpShell(tester,
          window: spread,
          requests: [
            pendingRequest('r1', ip: '192.0.2.50'),
          ],
          history: [answered('h1', ip: '192.0.2.50')],
          overrides: [clientCertServiceProvider.overrideWithValue(_Certs())]);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      Finder dockGlyph() => find.descendant(
          of: byId('btn_approve'), matching: find.byType(Glyph));
      expect(dockGlyph(), findsOneWidget);

      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, approve);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(ui.bio.ownerReasons, hasLength(1));
      expect(ui.c.read(approveBiometricProvider), isFalse);

      await tapId(tester, 'tab_vault');
      await tester.pump(const Duration(milliseconds: 700));
      expect(ui.nav.top, const VerifyPage('r1'));
      // RD-16: plain "Approve", no glyph.
      expect(dockGlyph(), findsNothing);
      expect(
          find.descendant(
              of: byId('btn_approve'), matching: find.text(en.dockApprove)),
          findsOneWidget);
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, ['r1']);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);

      // Saved off; turned on in Settings it asks before the next approval.
      final again = await pumpShell(tester,
          window: spread,
          prefs: {'settings.approve_biometric': false},
          requests: [pendingRequest('r2', ip: '192.0.2.50')],
          history: [answered('h1', ip: '192.0.2.50')],
          overrides: [clientCertServiceProvider.overrideWithValue(_Certs())]);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(dockGlyph(), findsNothing);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, approve);
      expect(again.c.read(approveBiometricProvider), isTrue);
      expect(again.bio.ownerReasons, isEmpty);
      await tapId(tester, 'tab_vault');
      await tester.pump(const Duration(milliseconds: 700));
      expect(dockGlyph(), findsOneWidget);
      again.bio.answer = false;
      await tapId(tester, 'btn_approve');
      expect(again.bio.reasons, [en.approveBiometricReason]);
      expect(again.spy.approved, isEmpty);
      await tester.pump(const Duration(milliseconds: 700));
      again.bio.answer = true;
      await tapId(tester, 'btn_approve');
      expect(again.bio.reasons, hasLength(2));
      expect(again.spy.approved, ['r2']);
      await finish(tester, again);
    });

    testWidgets('turned off it is saved off (and on, on)', (tester) async {
      final app = await _pumpApp(tester);
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, approve);
      await tester.tap(_button('Cancel'));
      await _settle(tester);
      expect(app.prefs.containsKey('settings.approve_biometric'), isFalse);
      await _tapRow(tester, approve);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      expect(app.bio.ownerReasons, hasLength(1));
      expect(app.prefs.getBool('settings.approve_biometric'), isFalse);
      await _tapRow(tester, approve);
      expect(app.prefs.getBool('settings.approve_biometric'), isTrue);
      await _finishApp(tester, app);
    });

    testWidgets('Duo: the Touch ID cue shows while the owner is asked',
        (tester) async {
      final owner = Completer<bool>();
      addTearDown(() => owner.isCompleted ? null : owner.complete(false));
      final ui = await _pumpSettings(tester,
          window: cover, hinge: true, bio: UiBio(ownerAnswer: owner));
      expect(find.byType(TouchIdCue), findsNothing);
      await _tapRow(tester, approve);
      expect(find.byType(TouchIdCue), findsNothing);
      await tester.tap(_button('Turn off'));
      await _settle(tester);
      // §5.24: shown while Touch ID is pending for "turning the setting
      // off": the capsule beside the side button and its label.
      expect(find.byType(TouchIdCue), findsOneWidget);
      expect(find.byType(TouchIdCueLabel), findsOneWidget);
      owner.complete(false);
      await _settle(tester);
      expect(find.byType(TouchIdCue), findsNothing);
      await finish(tester, ui);
    },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS)
        );
  });

  // ══════════ Log out (B23) ══════════
  group('Log out', () {
    testWidgets(
        'the action sheet: "Log out of vault.example.com?", Log out in '
        'danger, Cancel apart', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await _pumpSettings(tester);
      await _tapRow(tester, 'btn_logout');
      final ds = Ds.of(tester.element(byId('btn_logout_confirm')));

      // §6: the title names the server; the message says what it costs.
      final heading = find.textContaining('Log out of');
      expect(heading, findsOneWidget);
      final shown = tester.widget<Text>(heading).data!;
      expect(shown.replaceAll(RegExp('[\u2066-\u2069]'), ''),
          'Log out of vault.example.com?');
      expect(shown, en.setLogoutTitle('\u2066vault.example.com\u2069'));
      expect(find.text('You’ll need your master password to sign in again.'),
          findsOneWidget);
      expect(tester.getSemantics(heading),
          isSemantics(isHeader: true, namesRoute: true));
      expect(tester.widget<Text>(heading).style!.color, ds.colors.label2);

      // The row: "Log out", destructive (`danger`, 600), 56 tall.
      final confirm = byId('btn_logout_confirm');
      final label =
          find.descendant(of: confirm, matching: find.text('Log out'));
      expect(tester.widget<Text>(label).style!.color, ds.colors.danger);
      expect(tester.widget<Text>(label).style!.fontWeight, FontWeight.w600);
      expect(tester.getSize(confirm).height, 56);
      expect(
          tester.getSemantics(confirm),
          isSemantics(label: 'Log out', isButton: true, hasTapAction: true));

      // B23: the group x 8–394; Cancel in a group of its own 8 below, 56
      // tall, ending 8 above the home indicator (776–832).
      final sheet = _actionSheet(tester, 'btn_logout_confirm');
      expect(sheet.group.left, 8);
      expect(sheet.group.right, 394);
      expect(sheet.cancel, const Rect.fromLTRB(8, 776, 394, 832));
      expect(sheet.cancel.top - sheet.group.bottom, 8);
      final cancel = find.text('Cancel');
      expect(tester.widget<Text>(cancel).style!.color, ds.colors.label);
      expect(tester.widget<Text>(cancel).style!.fontWeight, FontWeight.w600);
      // Two actions that say what they do; never OK / Yes / No.
      expect(find.text(en.ok), findsNothing);

      // Nothing happened yet.
      expect(ui.c.read(sessionProvider).valueOrNull, isNotNull);
      expect(tester.takeException(), isNull);
      handle.dispose();
      await tester.tap(cancel);
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('Cancel, a tap beside it and Back all keep the session',
        (tester) async {
      final ui = await _pumpSettings(tester);
      Future<void> open() async {
        await _tapRow(tester, 'btn_logout');
        expect(byId('btn_logout_confirm'), findsOneWidget);
      }

      Future<void> expectStillIn() async {
        await _settle(tester);
        expect(byId('btn_logout_confirm'), findsNothing);
        expect(ui.c.read(sessionProvider).valueOrNull, isNotNull);
        expect((await ui.h.keychain()).keys,
            containsAll(['session', 'encrypted_user_key']));
        expect(find.byType(SettingsRootView), findsOneWidget);
      }

      await open();
      await tester.tap(find.text(en.cancel));
      await expectStillIn();
      await open();
      await tester.tapAt(const Offset(200, 120)); // the scrim
      await expectStillIn();
      await open();
      await tester.binding.handlePopRoute();
      await expectStillIn();
      // Return and Space choose nothing either.
      await open();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _settle(tester);
      expect(ui.c.read(sessionProvider).valueOrNull, isNotNull);
      await tester.tap(find.text(en.cancel));
      await expectStillIn();
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    for (final w in [phone, cover, spread, stand]) {
      testWidgets('$w: the sheet keeps to its column or half, off the fold',
          (tester) async {
        final ui = await _pumpSettings(tester, window: w);
        final g = _geometry(tester);
        await _tapRow(tester, 'btn_logout');
        final sheet = _actionSheet(tester, 'btn_logout_confirm');
        final all = sheet.group.expandToInclude(sheet.cancel);
        final safe = w.padding.deflateRect(Offset.zero & w.size);
        expect(safe.contains(all.topLeft), isTrue, reason: '$all in $safe');
        expect(safe.contains(all.bottomRight), isTrue, reason: '$all in $safe');
        expect(sheet.cancel.top - sheet.group.bottom, 8);
        switch (g.frame) {
          case UiFrame.phone:
            expect(all.left, 8);
            expect(all.right, w.size.width - 8);
          case UiFrame.cover:
            // §5.19: 8…367 on the cover — the content column, not the strip.
            expect(all.left, 8);
            expect(all.right, 367);
            expect(all.overlaps(g.strip!), isFalse);
          case UiFrame.spread:
          case UiFrame.stand:
          case UiFrame.desk:
            _expectInOneHalf(all, g);
            if (g.strip case final strip?) {
              expect(all.overlaps(strip), isFalse);
            }
        }
        expect(byId('btn_logout_confirm').hitTestable(), findsOneWidget);
        await tester.tap(find.text(en.cancel));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('desk: the sheet keeps clear of the Desk band (y 443–507)',
        (tester) async {
      final ui = await _pumpSettings(tester, window: desk);
      final g = _geometry(tester);
      expect(g.fold, const Rect.fromLTRB(0, 443.5, 669, 507.5));
      await _tapRow(tester, 'btn_logout');
      final sheet = _actionSheet(tester, 'btn_logout_confirm');
      _expectInOneHalf(sheet.group.expandToInclude(sheet.cancel), g);
      expect(_textAndTapsIn(tester, g.fold!), isEmpty);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);
    });

    // R8: Stand / Desk open it in the bottom half, where Log out is (the
    // list below the fold), never in the read zone.
    for (final w in [stand, desk]) {
      testWidgets('$w: the sheet opens in the bottom half', (tester) async {
        final ui = await _pumpSettings(tester, window: w);
        final fold = _geometry(tester).fold!;
        await _tapRow(tester, 'btn_logout');
        final sheet = _actionSheet(tester, 'btn_logout_confirm');
        expect(sheet.group.top, greaterThanOrEqualTo(fold.bottom));
        expect(tester.getRect(byId('btn_logout_confirm')).top,
            greaterThanOrEqualTo(fold.bottom));
        expect(byId('btn_logout_confirm').hitTestable(), findsOneWidget);
        await tester.tap(find.text(en.cancel));
        await _settle(tester);
        await finish(tester, ui);
      });
    }

    // R8 on the spread: the page of the Log out it came from, whatever the
    // text direction (the pages stay physical, §13 A1 #7).
    for (final locale in [_en, _ar]) {
      testWidgets(
          'spread ($locale): the sheet opens on the page of its Log out',
          (tester) async {
        final ui = await _pumpSettings(tester, window: spread, locale: locale);
        final l = lookupAppLocalizations(locale);
        final fold = _geometry(tester).fold!;
        Rect sheet() {
          Rect clip(Finder f) => tester.getRect(
              find.ancestor(of: f, matching: find.byType(ClipRRect)).first);
          return clip(byId('btn_logout_confirm'))
              .expandToInclude(clip(find.text(l.cancel)));
        }

        // The categories' Log out: the left page.
        await _tapRow(tester, 'btn_logout',
            within: find.byType(SettingsRootView));
        expect(sheet().right, lessThanOrEqualTo(fold.left));
        await tester.tap(find.text(l.cancel));
        await _settle(tester);
        // Account & server's: the right page.
        await _tapRow(tester, 'text_server_info');
        await _tapRow(tester, 'btn_logout',
            within: find.byType(SettingsDetailView));
        expect(sheet().left, greaterThanOrEqualTo(fold.right));
        expect(sheet().right, lessThanOrEqualTo(_geometry(tester).strip!.left));
        await tester.tap(find.text(l.cancel));
        await _settle(tester);
        expect(ui.c.read(sessionProvider).valueOrNull, isNotNull);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    testWidgets('it is in the list, on Account & server and on the spread',
        (tester) async {
      var ui = await _pumpSettings(tester, window: _tallPhone);
      expect(byId('btn_logout'), findsOneWidget);
      await _tapRow(tester, 'text_server_info');
      await _tapRow(tester, 'btn_logout');
      expect(byId('btn_logout_confirm'), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);

      // B45: its own box under the categories.
      ui = await _pumpSettings(tester, window: spread);
      final left = find.byType(SettingsRootView);
      final row = find.descendant(of: left, matching: byId('btn_logout'));
      expect(row, findsOneWidget);
      expect(tester.getRect(row).top,
          greaterThan(tester.getRect(byId('setting_category_about')).bottom));
      await tester.tap(row);
      await _settle(tester);
      expect(byId('btn_logout_confirm'), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await _settle(tester);
      await finish(tester, ui);
    });

    testWidgets('Log out ends the session and wipes it from the keychain',
        (tester) async {
      final ui = await _pumpSettings(tester);
      expect(
          (await ui.h.keychain()).keys,
          containsAll(
              ['session', 'encrypted_user_key', 'biometric_storage_key']));
      await _tapRow(tester, 'btn_logout');
      await tester.tap(byId('btn_logout_confirm'));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(ui.c.read(sessionProvider).valueOrNull, isNull);
      expect(ui.c.read(userKeyProvider), isNull);
      final left = (await ui.h.keychain()).keys;
      expect(left, isNot(contains('session')));
      expect(left, isNot(contains('encrypted_user_key')));
      expect(left, isNot(contains('biometric_storage_key')));
      // The device id and the server's client certificate stay (A13).
      expect(left, contains('device_id'));
      expect(left, contains('client_cert|https://vault.example.com'));
      // Nothing was sent to the server as an answer.
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    for (final fromAccountPage in [false, true]) {
      testWidgets(
          'logging out ${fromAccountPage ? 'from Account & server ' : ''}'
          'ends on Setup', (tester) async {
        final app = await _pumpApp(tester);
        await tapId(tester, 'btn_open_settings');
        await _settle(tester);
        if (fromAccountPage) await _tapRow(tester, 'text_server_info');
        await _tapRow(tester, 'btn_logout');
        await tester.tap(byId('btn_logout_confirm'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(SetupScreen), findsOneWidget);
        expect(find.byType(HomeShell), findsNothing);
        expect(_settingsViews, findsNothing);
        expect(byId('btn_logout_confirm'), findsNothing);
        expect(app.c.read(sessionProvider).valueOrNull, isNull);
        expect(app.c.read(userKeyProvider), isNull);
        // Back to the locked start, with nothing left above Setup.
        expect(app.c.read(isLockedProvider), isTrue);
        expect(_navigator(tester).canPop(), isFalse);
        // The next account starts on Requests, not in the old Settings.
        expect(app.nav.tab, HomeTab.requests);
        expect(app.nav.settings, const [SettingsRoot()]);
        await _finishApp(tester, app);
      });
    }
  });

  // ══════════ A lock closes Settings (security rule 6) ══════════
  group('a lock closes Settings', () {
    /// Leaves the app and comes back: with the default lock timeout ("at
    /// once") the key is gone and the lock screen asks for the owner. The
    /// unlock prompt waits on [gate], so the locked screen can be looked at.
    Future<void> lock(WidgetTester tester, _AppUi app, Completer<bool> gate) async {
      app.bio.answer = gate;
      setLifecycle(tester, AppLifecycleState.paused);
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(app.c.read(isLockedProvider), isTrue);
      expect(app.c.read(userKeyProvider), isNull);
      expect(byId('btn_unlock'), findsOneWidget);
    }

    Future<void> unlock(WidgetTester tester, Completer<bool> gate) async {
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the open page is gone; the next unlock starts on Requests',
        (tester) async {
      final app = await _pumpApp(tester);
      final gate = Completer<bool>();
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, 'setting_theme');
      expect(app.nav.top, const SettingsSubPage('theme'));

      await lock(tester, app, gate);
      expect(find.byType(HomeShell), findsNothing);
      expect(_settingsViews, findsNothing);
      // Nothing of the account or of Settings shows on the lock screen.
      expect(find.textContaining('user@example.com'), findsNothing);
      expect(find.textContaining('vault.example.com'), findsNothing);
      expect(find.byType(OptionRow), findsNothing);
      // The views are closed, not parked.
      expect(app.nav.tab, HomeTab.requests);
      expect(app.nav.settings, const [SettingsRoot()]);

      await unlock(tester, gate);
      expect(app.c.read(isLockedProvider), isFalse);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(app.nav.tab, HomeTab.requests);
      expect(_selected(tester, 'tab_vault'), isTrue);
      expect(_settingsViews, findsNothing);
      expect(tester.takeException(), isNull);
      await _finishApp(tester, app);
    });

    testWidgets('the Log out sheet does not outlive a lock; nobody is '
        'logged out', (tester) async {
      final app = await _pumpApp(tester);
      final gate = Completer<bool>();
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, 'btn_logout');
      expect(byId('btn_logout_confirm'), findsOneWidget);

      await lock(tester, app, gate);
      expect(byId('btn_logout_confirm'), findsNothing);
      expect(find.text(en.setLogoutBody), findsNothing);
      expect(_navigator(tester).canPop(), isFalse);
      expect(app.c.read(sessionProvider).valueOrNull, isNotNull);

      await unlock(tester, gate);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(byId('btn_logout_confirm'), findsNothing);
      expect(app.c.read(sessionProvider).valueOrNull, isNotNull);
      expect(find.byType(SetupScreen), findsNothing);
      expect((await app.h.keychain()).keys, contains('session'));
      await _finishApp(tester, app);
    });

    testWidgets('the turn-off alert does not outlive a lock; the '
        'protection stays on', (tester) async {
      final app = await _pumpApp(tester);
      final gate = Completer<bool>();
      final title = en.setTurnOffTitle('fingerprint');
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      await _tapRow(tester, 'setting_approve_biometric');
      expect(find.text(title), findsOneWidget);

      await lock(tester, app, gate);
      expect(find.text(title), findsNothing);
      expect(_button(en.setTurnOff), findsNothing);
      expect(_navigator(tester).canPop(), isFalse);
      expect(app.c.read(approveBiometricProvider), isTrue);
      expect(app.bio.ownerReasons, isEmpty);
      expect(app.prefs.containsKey('settings.approve_biometric'), isFalse);

      await unlock(tester, gate);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.text(title), findsNothing);
      expect(app.c.read(approveBiometricProvider), isTrue);
      expect(app.bio.ownerReasons, isEmpty);
      await _finishApp(tester, app);
    });
  });

  // ══════════ Settings sync (RD-62a) ══════════
  group('Settings sync', () {
    late _SyncAuth auth;

    setUp(() {
      auth = _SyncAuth();
      firebaseReady = true;
    });
    tearDown(() => firebaseReady = false);

    List<Override> sync({User? user}) => [
          authStateProvider.overrideWith((ref) => Stream.value(user)),
          authServiceProvider.overrideWithValue(auth),
        ];

    testWidgets('no row, no category and no page until Firebase is ready',
        (tester) async {
      firebaseReady = false;
      var ui = await _pumpSettings(tester, window: _tallPhone);
      expect(_header(en.setSync), findsNothing);
      expect(find.text(en.setSettingsSync), findsNothing);
      await finish(tester, ui);
      ui = await _pumpSettings(tester, window: spread);
      expect(byId('setting_category_sync'), findsNothing);
      expect(find.widgetWithText(CategoryRow, en.setSync), findsNothing);
      await finish(tester, ui);
    });

    testWidgets('signed out (B16): "Settings sync · Off" under Sync, '
        'between Appearance and the rest', (tester) async {
      final ui = await _pumpSettings(tester,
          window: _tallPhone, overrides: sync());
      await _settle(tester);
      final row = find.widgetWithText(ValueRow, en.setSettingsSync);
      expect(tester.widget<ValueRow>(row).value, 'Off');
      _expectInOrder(tester, [
        byId('setting_language'),
        _header(en.setSync),
        row,
        find.widgetWithText(NavRow, en.setAbout),
        byId('btn_logout'),
      ]);
      await tester.tap(row);
      await _settle(tester);
      expect(ui.nav.top, const SettingsSubPage('sync'));
      expect(_pageTitle(en.setSync), findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('spread (B45): Sync is a category between Appearance and '
        'PIN tools', (tester) async {
      final ui =
          await _pumpSettings(tester, window: spread, overrides: sync());
      await _settle(tester);
      final rows =
          tester.widgetList<CategoryRow>(find.byType(CategoryRow)).toList();
      expect([for (final r in rows) r.label], [
        en.setSecurity,
        en.setRequests,
        en.setAppearance,
        en.setSync,
        en.setPinTools,
        en.setAbout,
      ]);
      expect(rows[3].glyph, AppGlyph.server);
      await _tapRow(tester, 'setting_category_sync');
      expect(ui.nav.top, const SettingsSubPage('sync'));
      expect(_selected(tester, 'setting_category_sync'), isTrue);
      expect(
          find.descendant(
              of: find.byType(SettingsDetailView),
              matching: _button(en.cloudSyncContinueGoogle)),
          findsOneWidget);
      await finish(tester, ui);
    });

    testWidgets('signed out, Android: Google only; the result is a line '
        'on the page', (tester) async {
      final ui = await _pumpSettings(tester, page: 'sync', overrides: sync());
      await _settle(tester);
      expect(find.text(en.cloudSyncSignedOutHint), findsOneWidget);
      expect(_button(en.cloudSyncContinueGoogle), findsOneWidget);
      expect(_button(en.cloudSyncContinueApple), findsNothing);
      expect(_button(en.cloudSyncSignOut), findsNothing);
      expect(find.byType(CloudAccountDeleteButton), findsNothing);

      // Busy while it runs; a second tap starts nothing.
      auth.gate = Completer<void>();
      await tester.tap(_button(en.cloudSyncContinueGoogle));
      await tester.pump();
      expect(auth.calls, ['google']);
      expect(tester.widget<DsButton>(_button(en.cloudSyncContinueGoogle)).busy,
          isTrue);
      await tester.tap(_button(en.cloudSyncContinueGoogle));
      await tester.pump();
      expect(auth.calls, ['google']);
      auth.gate!.complete();
      await _settle(tester);
      // The outcome: a line, no dialog and no "OK" (RD-17).
      expect(find.text(en.cloudSyncSignInSuccessBody), findsOneWidget);
      expect(_navigator(tester).canPop(), isFalse);
      expect(find.text(en.ok), findsNothing);

      // A failure reads as a line too; a cancelled sign-in says nothing.
      auth
        ..gate = null
        ..error = AuthException(AuthFailure.notConfigured, provider: 'Google');
      await tester.tap(_button(en.cloudSyncContinueGoogle));
      await _settle(tester);
      expect(find.text(en.cloudSyncErrorNotConfigured), findsOneWidget);
      expect(find.text(en.cloudSyncSignInSuccessBody), findsNothing);
      auth.error = AuthException(AuthFailure.cancelled, provider: 'Google');
      await tester.tap(_button(en.cloudSyncContinueGoogle));
      await _settle(tester);
      expect(find.text(en.cloudSyncErrorNotConfigured), findsNothing);
      expect(find.text(en.cloudSyncSignInSuccessBody), findsNothing);
      expect(_navigator(tester).canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('signed out, iPhone: Google and Apple', (tester) async {
      final ui = await _pumpSettings(tester, page: 'sync', overrides: sync());
      await _settle(tester);
      expect(_button(en.cloudSyncContinueGoogle), findsOneWidget);
      expect(_button(en.cloudSyncContinueApple), findsOneWidget);
      await tester.tap(_button(en.cloudSyncContinueApple));
      await _settle(tester);
      expect(auth.calls, ['apple']);
      expect(find.text(en.cloudSyncSignInSuccessBody), findsOneWidget);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('signed in: the account, Sign out, Delete account; the '
        'list says On', (tester) async {
      var ui = await _pumpSettings(tester,
          window: _tallPhone, overrides: sync(user: _SyncUser()));
      await _settle(tester);
      expect(
          tester
              .widget<ValueRow>(
                  find.widgetWithText(ValueRow, en.setSettingsSync))
              .value,
          'On');
      await finish(tester, ui);

      ui = await _pumpSettings(tester,
          page: 'sync', overrides: sync(user: _SyncUser()));
      await _settle(tester);
      expect(
          tester
              .widget<InfoRow>(find.widgetWithText(InfoRow, en.setAccount))
              .value,
          'alex@gmail.example');
      expect(find.text(en.cloudSyncSignedInHint), findsOneWidget);
      expect(_button(en.cloudSyncContinueGoogle), findsNothing);
      // Android has no Sign in with Apple to connect.
      expect(_button(en.cloudSyncConnectApple), findsNothing);
      expect(find.byType(CloudAccountDeleteButton), findsOneWidget);
      await tester.tap(_button(en.cloudSyncSignOut));
      await _settle(tester);
      expect(auth.calls, ['signOut']);
      // Signing out of sync is not logging out of the vault.
      expect(ui.c.read(sessionProvider).valueOrNull, isNotNull);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });

    testWidgets('signed in, iPhone: Connect Apple until Apple is linked',
        (tester) async {
      var ui = await _pumpSettings(tester,
          page: 'sync', overrides: sync(user: _SyncUser()));
      await _settle(tester);
      expect(_button(en.cloudSyncConnectApple), findsOneWidget);
      await tester.tap(_button(en.cloudSyncConnectApple));
      await _settle(tester);
      expect(auth.calls, ['apple']);
      await finish(tester, ui);

      ui = await _pumpSettings(tester,
          page: 'sync',
          overrides: sync(
              user: _SyncUser(providers: const ['google.com', 'apple.com'])));
      await _settle(tester);
      expect(_button(en.cloudSyncConnectApple), findsNothing);
      expect(_button(en.cloudSyncSignOut), findsOneWidget);
      expect(find.byType(CloudAccountDeleteButton), findsOneWidget);
      await finish(tester, ui);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Delete account: the alert has no default; the outcome '
        'needs no "OK"', (tester) async {
      final coordinator = _SyncCoordinator();
      final ui = await _pumpSettings(tester, page: 'sync', overrides: [
        ...sync(user: _SyncUser()),
        settingsSyncCoordinatorProvider.overrideWithValue(coordinator),
      ]);
      await _settle(tester);
      await tester.tap(find.byType(CloudAccountDeleteButton));
      await _settle(tester);
      // §5.19: the app's alert — Cancel on `control`, the destructive
      // action named ("Delete account"), nothing focused.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(en.cloudSyncDeleteTitle), findsOneWidget);
      expect(_button(en.cancel), findsOneWidget);
      expect(_button(en.cloudSyncDeleteAccount), findsOneWidget);
      expect(
          tester.widget<DsButton>(_button(en.cloudSyncDeleteAccount)).destructive,
          isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(coordinator.deletes, 0);
      await tester.tap(_button(en.cloudSyncDeleteAccount));
      await _settle(tester);
      expect(coordinator.deletes, 1);
      // The outcome is said in place; nothing waits for an "OK".
      expect(find.textContaining(en.cloudSyncDeleteDoneTitle), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(en.ok), findsNothing);
      await finish(tester, ui);
    });

    // RD-62a: what this redesign added stays on the device.
    testWidgets('the security switches, Live Activity and Desk keep-awake '
        'are never synced', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsService(await SharedPreferences.getInstance());
      final store = _SyncStore();
      final c = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(settings),
        settingsSyncServiceProvider.overrideWithValue(store),
        authStateProvider.overrideWith((ref) => Stream.value(_SyncUser())),
      ]);
      addTearDown(c.dispose);
      c.read(settingsSyncCoordinatorProvider);
      await tester.pump();
      // The cloud holds what the device has: a baseline.
      store.remote.add(const SettingsSnapshot(
          themeMode: 'dark',
          locale: null,
          lockTimeout: 0,
          pollInterval: 15));
      await tester.pump();
      expect(store.pushes, isEmpty);

      c.read(deskKeepAwakeProvider.notifier).state = true;
      await settings.setDeskKeepAwake(true);
      c.read(approveBiometricProvider.notifier).state = false;
      c.read(lockOnFoldProvider.notifier).state = true;
      c.read(wipePinOnFoldProvider.notifier).state = true;
      c.read(liveActivitiesEnabledProvider.notifier).set(false);
      await tester.pump(const Duration(seconds: 2));
      expect(store.pushes, isEmpty);

      // A synced setting goes up — without any of those.
      c.read(pollIntervalProvider.notifier).state = 30;
      await tester.pump(const Duration(seconds: 2));
      expect(store.pushes, hasLength(1));
      expect(store.pushes.single['pollInterval'], 30);
      expect(
          store.pushes.single.keys.toSet().difference(
              {'themeMode', 'locale', 'lockTimeout', 'pollInterval', 'style'}),
          isEmpty);
      // And "Never" stays local as before (A15): it is not uploaded.
      c.read(lockTimeoutProvider.notifier).state = -1;
      await tester.pump(const Duration(seconds: 2));
      expect(store.pushes, hasLength(1));
      await store.remote.close();
    });
  });

  // ══════════ Every page lays out ══════════
  //
  // Old: style_switch_test.dart › "variants render" and "every screen,
  // every style, both brightnesses" (their Settings scene): each window at
  // text ×1.0 and ×2.0, English and Arabic, Dark and Light — without the
  // three styles (§13 A1 #1).
  group('every page lays out', () {
    for (final w in [phone, cover, spread, stand]) {
      for (final scale in const [1.0, 2.0]) {
        for (final locale in const [_en, _ar]) {
          for (final brightness in Brightness.values) {
            testWidgets(
                '$w ×$scale ${locale.languageCode} ${brightness.name}',
                (tester) async {
              final where = <String, List<String>>{};
              late Ui ui;
              Future<void> scene(
                  String name, Future<void> Function() body) async {
                final problems = await _overflowsDuring(body);
                final exception = tester.takeException();
                if (exception != null) problems.add('$exception');
                problems.addAll(_monoWeightMismatches(tester));
                if (problems.isNotEmpty) where[name] = problems;
              }

              await scene('list', () async {
                ui = await _pumpSettings(tester,
                    window: w,
                    hinge: w.geometry != null,
                    liveActivity: true,
                    locale: locale,
                    brightness: brightness,
                    textScale: scale);
                // To the end of the list and back.
                for (final dy in const [-600.0, -600.0, -600.0, 1800.0]) {
                  await tester.drag(
                      find.byType(SettingsRootView), Offset(0, dy));
                  await _settle(tester);
                }
              });
              expect(
                  Ds.of(tester.element(find.byType(SettingsRootView)))
                      .brightness,
                  brightness);
              for (final page in _pages.skip(1)) {
                await scene(page!, () async {
                  ui.navigator.showDetail(SettingsSubPage(page));
                  await _settle(tester);
                  await tester.drag(find.byType(SettingsDetailView),
                      const Offset(0, -400));
                  await _settle(tester);
                });
              }
              final l = lookupAppLocalizations(locale);
              final page = find.byType(SettingsDetailView);
              await scene('turn-off alert', () async {
                ui.navigator.popToRoot();
                ui.navigator.showDetail(const SettingsSubPage('security'));
                await _settle(tester);
                await _tapRow(tester, 'setting_approve_biometric',
                    within: page);
                // With large text the alert scrolls: both buttons can be
                // reached.
                for (final label in [l.setTurnOff, l.cancel]) {
                  await tester.ensureVisible(_button(label));
                  await tester.pump();
                  expect(_button(label).hitTestable(), findsOneWidget);
                }
                await tester.tap(_button(l.cancel));
                await _settle(tester);
                expect(_button(l.cancel), findsNothing);
              });
              await scene('log out sheet', () async {
                ui.navigator.showDetail(const SettingsSubPage('account'));
                await _settle(tester);
                await _tapRow(tester, 'btn_logout', within: page);
                expect(byId('btn_logout_confirm').hitTestable(),
                    findsOneWidget);
                final cancel = find.text(l.cancel).last;
                expect(cancel.hitTestable(), findsOneWidget);
                await tester.tap(cancel);
                await _settle(tester);
                expect(byId('btn_logout_confirm'), findsNothing);
              });
              expect(where, isEmpty);
              await finish(tester, ui);
            });
          }
        }
      }
    }
  });

  // ══════════ No Style setting (RD-63, §13 A1 #1) ══════════
  //
  // Old: style_switch_test.dart › "the Settings row switches the style …"
  // looked for the Style section and its three pills; there is none now.
  group('no Style setting', () {
    for (final w in [_tallPhone, _tallCover, spread, stand]) {
      testWidgets('$w: no Style row, section, option or page',
          (tester) async {
        final ui = await _pumpSettings(tester,
            window: w, hinge: w.geometry != null, liveActivity: true);
        for (final page in _pages) {
          if (page != null) {
            ui.navigator.showDetail(SettingsSubPage(page));
            await _settle(tester);
          }
          expect(
              find.byWidgetPredicate((x) =>
                  x is Semantics &&
                  (x.properties.identifier ?? '').startsWith('setting_style')),
              findsNothing,
              reason: '$page');
          for (final word in [
            'Style',
            'STYLE',
            'Night Glass',
            'Console',
            'Daylight',
          ]) {
            expect(find.text(word), findsNothing, reason: '$page: $word');
          }
        }
        // The three categories of Appearance are Theme and Language only.
        ui.navigator.showDetail(const SettingsSubPage('appearance'));
        await _settle(tester);
        expect(
            _settingsRowRects(tester, find.byType(SettingsDetailView)),
            hasLength(2));
        await finish(tester, ui);
      });
    }
  });

  // ══════════ The spread against its board (B45) ══════════
  group('spread against B45', () {
    testWidgets('the left page keeps 20 pt from the fold band (x 20–435)',
        (tester) async {
      final ui = await _pumpSettings(tester, window: spread);
      final g = _geometry(tester);
      final rows = _settingsRowRects(tester, find.byType(SettingsRootView));
      expect(rows, isNotEmpty);
      for (final r in rows) {
        expect(r.left, 20, reason: '$r');
        // §3.5 / §4: left page content x 20–435 (20 from the band 455–495).
        expect(r.right, moreOrLessEquals(g.fold!.left - 20, epsilon: 0.5),
            reason: '$r');
      }
      await finish(tester, ui);
    });

    testWidgets('the page of a category is ruled rows on page, from x 511',
        (tester) async {
      final ui = await _pumpSettings(tester, window: spread, hinge: true);
      final page = find.byType(SettingsDetailView);
      // "Box on ground, rule on page": no box on the right page.
      expect(find.descendant(of: page, matching: find.byType(InsetBox)),
          findsNothing);
      expect(find.descendant(of: page, matching: find.byType(RuledRows)),
          findsWidgets);
      // Rows and footer start at the content left, under the title, and
      // the rows run the content width (x 511–851).
      final left = tester
          .getTopLeft(
              find.descendant(of: page, matching: find.text(en.setSecurity)))
          .dx;
      expect(left, moreOrLessEquals(511.5));
      final label = find.descendant(
          of: byId('setting_auto_lock'), matching: find.text(en.setAutoLock));
      expect(tester.getTopLeft(label).dx, moreOrLessEquals(left));
      final row = tester.getRect(byId('setting_auto_lock'));
      expect(row.left, moreOrLessEquals(left));
      expect(row.right, moreOrLessEquals(851, epsilon: 0.5));
      final footer =
          find.descendant(of: page, matching: find.byType(SectionFooter));
      expect(
          tester
              .getTopLeft(
                  find.descendant(of: footer, matching: find.byType(Text)))
              .dx,
          moreOrLessEquals(left));
      await finish(tester, ui);
    });

    testWidgets('the Security footer names the method', (tester) async {
      final ui = await _pumpSettings(tester, window: spread, hinge: true);
      await _settle(tester);
      expect(
          find.descendant(
              of: find.byType(SettingsDetailView),
              matching:
                  find.text('Touch ID is asked right before each approval.')),
          findsOneWidget);
      await finish(tester, ui);
    },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS)
        );

    testWidgets('cover (B37): "Check for requests" reads "15 s"',
        (tester) async {
      var ui = await _pumpSettings(tester, window: _tallCover);
      expect(_valueOf(tester, 'setting_poll'), '15 s');
      await finish(tester, ui);
      ui = await _pumpSettings(tester, window: _tallPhone);
      expect(_valueOf(tester, 'setting_poll'), 'Every 15 s');
      await finish(tester, ui);
    });
  });

  // ══════════ Settings is opaque ══════════
  //
  // Old: duo_menus_test.dart › "Settings panel is opaque" (owner feedback:
  // the blue Approve read through the glass panel). Settings is a page on
  // ground / page now (R7: glass only on controls) and Approve is not
  // under it at all.
  group('Settings is opaque', () {
    for (final w in [spread, stand]) {
      for (final brightness in Brightness.values) {
        testWidgets(
            '$w, ${brightness.name}: rows on opaque ground / page, no '
            'glass, no Approve behind', (tester) async {
          final ui = await pumpShell(tester,
              window: w,
              brightness: brightness,
              requests: [pendingRequest('r1', ip: '192.0.2.50')],
              history: [answered('h1', ip: '192.0.2.50')],
              overrides: [clientCertServiceProvider.overrideWithValue(_Certs())]);
          await tapId(tester, 'request_row_0');
          await tester.pump(const Duration(milliseconds: 700));
          expect(byId('btn_approve'), findsOneWidget);
          await tapId(tester, 'btn_open_settings');
          await _settle(tester);
          // Not merely covered: the dock is out of the tree.
          expect(byId('btn_approve'), findsNothing);
          expect(find.byType(VerifyView), findsNothing);

          final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
          expect(ds.brightness, brightness);
          final opaque = {ds.colors.ground, ds.colors.page};
          final rows = find.descendant(
              of: _settingsViews,
              matching: find.byWidgetPredicate((x) =>
                  x is ValueRow ||
                  x is SwitchRow ||
                  x is AccountRow ||
                  x is CategoryRow ||
                  x is DestructiveRow ||
                  x is NavRow));
          expect(rows, findsWidgets);
          for (final row in rows.evaluate()) {
            // The fills behind a row, nearest first, up to the shell.
            final behind = <Color>[];
            var glass = false;
            row.visitAncestorElements((a) {
              final x = a.widget;
              if (x is HomeShell) return false;
              if (x is ColoredBox) behind.add(x.color);
              if (x is Glass || x is BackdropFilter) glass = true;
              return true;
            });
            expect(glass, isFalse, reason: '${row.widget}');
            expect(behind, isNotEmpty, reason: '${row.widget}');
            for (final color in behind) {
              expect(color.a, 1, reason: '${row.widget}: $color');
              expect(opaque, contains(color), reason: '${row.widget}');
            }
          }
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }

    // §4.4: on the inner portrait display Settings uses ground for the
    // whole board (no page half).
    testWidgets('Stand: ground for the whole board', (tester) async {
      final ui = await _pumpSettings(tester, window: stand);
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      final g = _geometry(tester);
      final surfaces = [
        for (final e in find
            .descendant(
                of: find.byType(HomeShell), matching: find.byType(ColoredBox))
            .evaluate())
          if (_rectOf(e).width == g.size.width) (e.widget as ColoredBox).color
      ];
      expect(surfaces, isNotEmpty);
      expect(surfaces.toSet(), {ds.colors.ground});
      await finish(tester, ui);
    });

    testWidgets('Reduce Transparency: the tab capsule turns solid',
        (tester) async {
      const solidCover = UiWindow(
        'cover, Reduce Transparency',
        Size(466, 678),
        EdgeInsets.only(right: 91, bottom: 21),
        DuoGeometry(
            verticalBarEdge: VerticalBarEdge.trailing,
            hinge: HingeStatus.closed,
            reduceTransparency: true),
      );
      final ui = await _pumpSettings(tester, window: solidCover);
      final ds = Ds.of(tester.element(find.byType(SettingsRootView)));
      final glass =
          find.descendant(of: find.byType(StripTabs), matching: find.byType(Glass));
      expect(glass, findsOneWidget);
      // §3.3: glass = `page` fill + 1 pt `separator`, no blur.
      expect(Glass.solidAt(tester.element(glass)), isTrue);
      expect(
          find.descendant(of: glass, matching: find.byType(BackdropFilter)),
          findsNothing);
      final fill = tester
          .widget<DecoratedBox>(find
              .descendant(of: glass, matching: find.byType(DecoratedBox))
              .first)
          .decoration as BoxDecoration;
      expect(fill.color, ds.colors.page);
      await finish(tester, ui);
    });
  });

  // ══════════ DEMO_TAB: what the new shell still lacks ══════════
  group('DEMO_TAB (gaps)', () {
    // B12 / §7: DEMO_TAB=pin + DEMO_PIN=fill opens PinToolPage(pinShift)
    // on the PIN tab with the demo result shown ("4819 0273"); closed
    // GAP-T6-18 (the result stayed hidden).
    for (final w in [cover, spread, stand]) {
      // Old: duo_menus_test.dart › "<scene>: pin + DEMO_PIN=fill".
      testWidgets('$w: pin + DEMO_PIN=fill opens the filled PIN Shift tool',
          (tester) async {
        final ui = await pumpShell(tester, window: w, overrides: [
          demoStartTabProvider.overrideWith((ref) => DemoStartTab.pin),
          pinDemoFillProvider.overrideWithValue(true),
        ]);
        await _settle(tester);
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
        expect(byId('pin_shift_view'), findsOneWidget);
        final digits = tester
            .widgetList<Text>(find.descendant(
                of: byId('pin_shift_output'), matching: find.byType(Text)))
            .map((t) => t.data ?? '')
            .join()
            .replaceAll(RegExp(r'[^0-9]'), '');
        expect(digits, shiftPin(kDemoShiftPin, kDemoShiftVector));
        expect(digits, '48190273');
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    test('"requests" names the Requests tab; "vault" stays a synonym', () {
      expect(demoStartTabFor('requests', demo: true), isNotNull);
      expect(demoStartTabFor('requests', demo: true),
          demoStartTabFor('vault', demo: true));
      expect(demoStartTabFor('Requests', demo: false), isNull);
    });
  });

  // ══════════ Tap targets and names (§13 A3, §10.9) ══════════
  group('tap targets', () {
    for (final w in [phone, cover, spread, stand]) {
      testWidgets('$w: every control of Settings is at least 44×44 and '
          'named', (tester) async {
        final handle = tester.ensureSemantics();
        final ui = await _pumpSettings(tester,
            window: w, hinge: w.geometry != null, liveActivity: true);
        for (final page in _pages) {
          if (page != null) {
            ui.navigator.showDetail(SettingsSubPage(page));
            await _settle(tester);
          }
          final controls = find.descendant(
              of: find.byType(HomeShell),
              matching: find
                  .byWidgetPredicate((x) => x is Pressable && x.onTap != null));
          expect(controls, findsWidgets);
          for (final e in controls.evaluate()) {
            final size = _rectOf(e).size;
            // (Layout in fractional window coordinates: 44 may come back
            // as 43.999….)
            expect(size.width, greaterThanOrEqualTo(44 - 1e-6),
                reason: '$page: ${_nameOf(e)} $size');
            expect(size.height, greaterThanOrEqualTo(44 - 1e-6),
                reason: '$page: ${_nameOf(e)} $size');
            // VoiceOver has something to say for each (icon-only ones too);
            // a control's node merges its parts, so read the merged data.
            final node = tester.getSemantics(find.byWidget(e.widget).first);
            expect(node.getSemanticsData().label.trim(), isNotEmpty,
                reason: '$page: $size');
          }
        }
        // Back is a symbol with a name (the spread's category pages have
        // none: only a pushed picker does, R13).
        if (byId('btn_back').evaluate().isNotEmpty || w != spread) {
          expect(
              tester.getSemantics(byId('btn_back')).getSemanticsData().label,
              en.stripBack);
        }
        handle.dispose();
        await finish(tester, ui);
      });
    }
  });

  // ══════════ The tester demo ══════════
  group('the tester demo', () {
    // Old Settings sheet (F7): the demo shows no certificate; nothing in
    // it may touch the real keychain.
    testWidgets('Account & server: no client certificate, no keychain read',
        (tester) async {
      demoRuntime.value = true;
      addTearDown(() => demoRuntime.value = false);
      final certs = _Certs(ClientCertificateInfo(
          commonName: 'real',
          notAfter: DateTime.now().toUtc().add(const Duration(days: 90))));
      final ui = await _pumpSettings(tester,
          page: 'account',
          certs: certs,
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await _settle(tester);
      expect(find.widgetWithText(InfoRow, en.setServer), findsOneWidget);
      expect(find.byType(ClientCertificateSection), findsNothing);
      expect(_header(en.setClientCert), findsNothing);
      expect(certs.reads, 0);
      expect(byId('btn_logout'), findsOneWidget);
      await finish(tester, ui);
    });
  });

  // ══════════ Lock screen: Unlock off the fold ══════════
  //
  // Old: duo_menus_test.dart › "lock screen: Unlock off the fold" (four
  // scenes × en / ar). New boards: B32 (cover), B47 (spread) — the button
  // is on the right page in every language (§13 A1 #7), the title on the
  // left one.
  group('lock screen: Unlock off the fold', () {
    for (final w in [cover, spread, stand, desk]) {
      for (final locale in const [_en, _ar]) {
        testWidgets('$w, ${locale.languageCode}', (tester) async {
          final h = await _pumpLock(tester, w, locale: locale);
          final l = lookupAppLocalizations(locale);
          final g = FrameGeometry.fromContext(
              tester.element(find.byType(UnlockShell)));
          final button = byId('btn_unlock');
          expect(button, findsOneWidget);
          final unlock = tester.getRect(button);
          final title = find.text(l.lockTitle);
          expect(title, findsOneWidget);
          // The title's own glyphs (its box may be wider than the text).
          final paragraph = tester.renderObject<RenderParagraph>(title);
          final text = MatrixUtils.transformRect(
              paragraph.getTransformTo(null),
              paragraph
                  .getBoxesForSelection(TextSelection(
                      baseOffset: 0, extentOffset: l.lockTitle.length))
                  .map((b) => b.toRect())
                  .reduce((a, b) => a.expandToInclude(b)));

          // Inside the safe area, and never under the strip.
          final safe = w.padding.deflateRect(Offset.zero & w.size);
          for (final r in [unlock, text]) {
            expect(safe.contains(r.topLeft), isTrue, reason: '$r in $safe');
            expect(safe.contains(r.bottomRight), isTrue,
                reason: '$r in $safe');
            if (g.strip case final strip?) {
              expect(r.overlaps(strip), isFalse, reason: '$r on the strip');
            }
          }
          switch (g.frame) {
            case UiFrame.phone:
            case UiFrame.cover:
              // B32: the button spans the content column (x 16–359).
              expect(unlock.left, g.content.left + 16);
              expect(unlock.right, g.content.right - 16);
            case UiFrame.spread:
            case UiFrame.stand:
            case UiFrame.desk:
              // Off the fold band; nothing tappable and no text on it.
              for (final r in [unlock, text]) {
                _expectInOneHalf(r, g);
              }
              expect(_textAndTapsIn(tester, g.fold!), isEmpty);
              // The decision side: the right page / the lower half, in
              // Arabic as well; the title reads on the other one.
              expect(g.right!.contains(unlock.center), isTrue,
                  reason: '$unlock in ${g.right}');
              expect(g.left!.contains(text.center), isTrue,
                  reason: '$text in ${g.left}');
          }
          expect(button.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
          h.dispose();
        });
      }
    }
  });

  // ══════════ Empty Requests on the spread ══════════
  //
  // Old: duo_menus_test.dart › "empty Vault side by side" put the two
  // placeholders on one centre line. Status faces are leading-aligned in
  // the upper third of their page now and never centred (§5.23, R8).
  group('empty Requests side by side', () {
    for (final locale in const [_en, _ar]) {
      testWidgets(
          'spread, ${locale.languageCode}: a face per page, leading-'
          'aligned, upper third, off the fold', (tester) async {
        final ui = await pumpShell(tester,
            window: spread, locale: locale, requests: const []);
        final g = _geometry(tester);
        final faces = find.byType(StatusFace);
        expect(faces, findsNWidgets(2));
        final rects = [
          for (final e in faces.evaluate()) _rectOf(e)
        ]..sort((a, b) => a.left.compareTo(b.left));
        // One on the left page, one on the right page.
        expect(g.left!.contains(rects[0].center), isTrue);
        expect(g.right!.contains(rects[1].center), isTrue);
        for (final r in rects) {
          _expectInOneHalf(r, g);
          // The upper third, not the middle of the page.
          expect(r.top, lessThan(g.size.height / 3), reason: '$r');
          expect(r.center.dy, lessThan(g.size.height / 2), reason: '$r');
        }
        // Nothing is centred on the whole inner display.
        for (final r in rects) {
          expect((r.center.dx - g.size.width / 2).abs(), greaterThan(40));
        }
        expect(_textAndTapsIn(tester, g.fold!), isEmpty);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  // ══════════ Verify on the spread ══════════
  //
  // Old: style_switch_test.dart › "Night Glass verify pane (STY-04)". The
  // style is gone (§13 A1 #1); its security assertions stay: Deny | Approve
  // at the page's foot with Approve on the trailing side (R2), nothing
  // tappable on the fold (R8), no prompt and no biometric wording where no
  // biometric check comes (the demo, the setting off).
  group('Verify on the spread', () {
    List<AuthRequest> known() => [pendingRequest('r1', ip: '192.0.2.50')];
    final approvedHere = [answered('h1', ip: '192.0.2.50')];

    for (final locale in const [_en, _ar]) {
      for (final brightness in Brightness.values) {
        testWidgets(
            '951×669 ${locale.languageCode} ${brightness.name}: Deny | '
            'Approve at the page\'s foot, Approve trailing, nothing '
            'tappable on the fold', (tester) async {
          final ui = await pumpShell(tester,
              window: spread,
              locale: locale,
              brightness: brightness,
              requests: known(),
              history: approvedHere);
          await tapId(tester, 'request_row_0');
          await tester.pump(const Duration(milliseconds: 700));
          final g = _geometry(tester);
          final rtl = locale == _ar;
          expect(byId('btn_approve'), findsOneWidget);
          final approve = tester.getRect(byId('btn_approve'));
          final deny = tester.getRect(byId('btn_deny'));
          // §5.8: two 50-tall capsules side by side, equal width, 12 apart.
          expect(approve.height, 50);
          expect(deny.height, 50);
          expect(approve.top, deny.top);
          expect(approve.width, moreOrLessEquals(deny.width, epsilon: 0.5));
          // R2: Approve trailing (right; left in Arabic), Deny leading.
          expect(rtl ? approve.right < deny.left : approve.left > deny.right,
              isTrue);
          expect((rtl ? deny.left - approve.right : approve.left - deny.right),
              moreOrLessEquals(12, epsilon: 0.5));
          // On the right page — it does not mirror — at its foot.
          final page = g.right!;
          expect(page.contains(approve.center) && page.contains(deny.center),
              isTrue);
          expect(approve.bottom, greaterThan(page.top + page.height * 0.7));
          expect(approve.right, lessThanOrEqualTo(g.strip!.left - 16));
          // Both clear of the fold band (the leading one decides).
          expect(approve.left < deny.left ? approve.left : deny.left,
              greaterThanOrEqualTo(g.fold!.right));
          // R8.
          expect(_textAndTapsIn(tester, g.fold!), isEmpty);
          // No card: nothing around Verify casts a shadow (§3.7).
          for (final e in find
              .descendant(
                  of: byId('verify_pane'), matching: find.byType(DecoratedBox))
              .evaluate()) {
            final d = (e.widget as DecoratedBox).decoration;
            if (d is BoxDecoration) {
              expect(d.boxShadow ?? const [], isEmpty);
            }
          }
          expect(tester.takeException(), isNull);
          await finish(tester, ui);
        });
      }
    }

    // Old: "the runtime demo never asks, so it says nothing (FIN-S7)".
    // DESIGN.md boards B04 / B26 / B41 / B49 are captured in the demo and
    // draw the biometric glyph: the dock's looks follow the setting (GAP-T1-12),
    // the demo still never asks.
    testWidgets('the tester demo never asks, yet the dock looks like the '
        'real one', (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await pumpShell(tester,
          window: spread,
          requests: known(),
          history: approvedHere,
          overrides: [runtimeDemoScopeProvider.overrideWithValue(true)]);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(byId('btn_approve'), findsOneWidget);
      expect(
          find.descendant(
              of: byId('btn_approve'), matching: find.byType(Glyph)),
          findsOneWidget);
      expect(tester.getSemantics(byId('btn_approve')).label,
          en.dockApproveWith(en.biometricFingerprint));
      await tapId(tester, 'btn_approve');
      expect(ui.bio.reasons, isEmpty);
      expect(ui.spy.approved, ['r1']);
      handle.dispose();
      await finish(tester, ui);
    });

    // Old: "no caption when the per-approval biometrics are off".
    testWidgets('no biometric wording when the per-approval check is off',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ui = await pumpShell(tester,
          window: spread,
          prefs: {'settings.approve_biometric': false},
          requests: known(),
          history: approvedHere);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(
          find.descendant(
              of: byId('btn_approve'), matching: find.byType(Glyph)),
          findsNothing);
      expect(tester.getSemantics(byId('btn_approve')).label, en.dockApprove);
      handle.dispose();
      await finish(tester, ui);

      // With it on, the button says what it will ask for.
      final handle2 = tester.ensureSemantics();
      final on = await pumpShell(tester,
          window: spread, requests: known(), history: approvedHere);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      expect(
          find.descendant(
              of: byId('btn_approve'), matching: find.byType(Glyph)),
          findsOneWidget);
      expect(tester.getSemantics(byId('btn_approve')).label,
          en.dockApproveWith('fingerprint'));
      handle2.dispose();
      await finish(tester, on);
    });

    // Old: "phones keep the card (compact baseline)" — there is no card
    // any more (§1.2): Verify is the page itself on the iPhone as well.
    testWidgets('iPhone: Verify is the page itself, not a card',
        (tester) async {
      final ui = await pumpShell(tester,
          requests: known(), history: approvedHere);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      final ds = Ds.of(tester.element(byId('verify_pane')));
      final pane = tester.getRect(byId('verify_pane'));
      expect(pane.left, 0);
      expect(pane.right, 402);
      expect(pane.bottom, 874);
      expect(
          find.descendant(
              of: byId('verify_pane'), matching: find.byType(InsetBox)),
          findsNothing);
      expect(
          tester
              .widget<ColoredBox>(find
                  .descendant(
                      of: byId('verify_pane'),
                      matching: find.byType(ColoredBox))
                  .first)
              .color,
          ds.colors.page);
      await finish(tester, ui);
    });
  });
}

// Kept until the groups below use them.
// ignore: unused_element
final _unused = [_reportWindow, RequestsList, AppMark];
