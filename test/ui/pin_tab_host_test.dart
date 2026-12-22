// The PIN tab as the shell hosts it (DESIGN.md §1.7, §4.1–§4.4, §5.20–§5.22,
// §8.2, §8.3 "PIN" and "Arrival", §9 B11 / B36 / B44 / B53; plan RD-31…35,
// RD-49, RD-75): the three tabs of every frame, Android's FLAG_SECURE (the
// privacy channel's `setSecureScreen`) for exactly as long as a PIN page is
// on screen, and the wipe that leaving the tab, a lock, the background, 120 s
// without a touch and (with its setting) closing the phone bring.
//
// Ported from test/screens/requests_screen_pin_tab_test.dart, the hosting
// only:
//   "2nd tab: title, refresh, demo FAB and FLAG_SECURE by tab"
//       → "the three tabs", "FLAG_SECURE follows the PIN pages"
//   "leaving the PIN tab with a focused field wipes and disposes"
//       → "leaving the PIN tab"
//   "PIN Shift keeps its length across tab visits, not its values",
//   "leaving the tab with random YubiKey values says they are gone"
//       → "coming back"
//   "mid-swipe from Vault towards PIN: secure, then released"
//       → "FLAG_SECURE is on in every frame that shows a PIN page"; there
//         is no pager between the tabs any more ("a swipe does not page")
//   "the top tabs: text labels, the underline under the active one"
//       → "the three tabs" (order, RTL, the selected one)
// and extended with the statements of the sections above.
//
// The inside of the PIN tab belongs to the tests of the tools
// (test/screens/pin): nothing here looks at a PIN widget, its identifier or
// its text. What stands for "values in the tools" is a seed planted in the
// PIN session's cache (where PIN 24 keeps one) and whatever the first text
// field of a tool page holds.
//
// A `GAP-T9-<n>` comment marks a test of the correct behaviour that the new
// UI does not have yet (skipped until lib/ changes).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_section.dart' show pinTabVisible;
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/link_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/pin/pin_area.dart';
import 'package:vault_approver/utils/external_picker.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

// ───────────────────────────── helpers ─────────────────────────────

/// Requests · PIN · Settings, in the order of `HomeTab`.
const _tabIds = ['tab_vault', 'tab_pin', 'btn_open_settings'];

/// An iPhone on its side: still the phone frame (plan RD-30a).
const _phoneLandscape = UiWindow('phone landscape 874×402', Size(874, 402),
    EdgeInsets.only(left: 59, right: 59, bottom: 21));

/// The PIN page the shell hosts. Its type is all this file knows of it.
final Finder _pinPage = find.byType(PinArea);

/// The `enabled` argument of every `setSecureScreen` call so far. The calls
/// nest (the shell holds one, every PIN page another), so a `true` after a
/// release means "still held".
List<Object?> _secure(Ui ui) => [
      for (final c in ui.privacy.named('setSecureScreen'))
        (c.arguments as Map)['enabled'],
    ];

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  // A provider nobody listens to any more goes with the next frame.
  await tester.pump();
}

/// Taps a tab and waits for the page.
Future<void> _openTab(WidgetTester tester, String id) async {
  await tapId(tester, id);
  await _settle(tester);
}

/// Taps without running a frame: what follows is what the tap itself did.
Future<void> _tapOnly(WidgetTester tester, String id) =>
    tester.tap(byId(id).first, warnIfMissed: false);

bool? _selected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(byId(id)).properties.selected;

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));

Ds _ds(WidgetTester tester) => Ds.of(tester.element(find.byType(HomeShell)));

/// A tab item of each frame: §5.21 (iPhone tab bar), §4.2 / §5.20 (strip),
/// §5.22 with the 44 pt hit area of §13 A3 (Stand top bar).
Size _tabItemSize(UiFrame frame) => switch (frame) {
      UiFrame.phone => const Size(116, 54),
      UiFrame.cover || UiFrame.spread => const Size(44, 56),
      UiFrame.stand || UiFrame.desk => const Size(108, 44),
    };

/// Requests · PIN · Settings (§1.7) in the frame's reading order: across the
/// iPhone tab bar and the Stand capsule (mirrored in RTL), down the Duo
/// strip, which stays at the hardware edge on the right in every language.
void _expectTabOrder(WidgetTester tester, {required bool rtl}) {
  final g = _geometry(tester);
  final c = [for (final id in _tabIds) tester.getCenter(byId(id))];
  switch (g.frame) {
    case UiFrame.phone:
    case UiFrame.stand:
    case UiFrame.desk:
      expect({for (final p in c) p.dy}, hasLength(1), reason: 'one row');
      expect(c[0].dx < c[1].dx && c[1].dx < c[2].dx, !rtl,
          reason: 'left to right');
      expect(c[0].dx > c[1].dx && c[1].dx > c[2].dx, rtl,
          reason: 'right to left');
      final middle = g.size.width / 2;
      if (g.frame == UiFrame.phone) {
        expect(c[1].dx, moreOrLessEquals(middle),
            reason: 'the tab bar is centred');
      } else {
        // §4.4: the capsule ends the top bar.
        expect(c.every((p) => rtl ? p.dx < middle : p.dx > middle), isTrue,
            reason: 'on the trailing side of the top bar');
      }
    case UiFrame.cover:
    case UiFrame.spread:
      expect({for (final p in c) p.dx}, hasLength(1), reason: 'one column');
      expect(c[0].dy < c[1].dy && c[1].dy < c[2].dy, isTrue,
          reason: 'top to bottom');
      final strip = g.strip!;
      expect(strip.left, greaterThan(g.size.width / 2),
          reason: 'the strip is at the right edge');
      expect(c.every(strip.contains), isTrue, reason: 'inside the strip');
  }
}

/// The surface the shell draws the page on (its outermost fill).
Color _surface(WidgetTester tester) => tester
    .widget<ColoredBox>(find
        .descendant(
            of: find.byType(HomeShell), matching: find.byType(ColoredBox))
        .first)
    .color;

/// The fill painted over exactly [rect]; null when nothing has that box.
Color? _fillOf(WidgetTester tester, Rect rect) {
  Color? color;
  for (final e in find.byType(ColoredBox).evaluate()) {
    final box = e.renderObject! as RenderBox;
    if (!box.hasSize) continue;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if ((r.left - rect.left).abs() < 0.5 &&
        (r.top - rect.top).abs() < 0.5 &&
        (r.right - rect.right).abs() < 0.5 &&
        (r.bottom - rect.bottom).abs() < 0.5) {
      color = (e.widget as ColoredBox).color;
    }
  }
  return color;
}

/// Opens a tool page as the tool list does: by pushing it on the PIN tab.
Future<void> _openTool(WidgetTester tester, Ui ui,
    [PinTool tool = PinTool.pinShift]) async {
  expect(ui.nav.tab, HomeTab.pin);
  ui.navigator.push(PinToolPage(tool.name));
  await tester.pump();
  await _settle(tester);
  expect(ui.nav.top, PinToolPage(tool.name));
}

/// The system's Back (Android button or gesture): the shell answers it.
Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  await _settle(tester);
}

bool _focusInField() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>() !=
    null;

/// The text of every text field in the tree, offstage ones included.
List<String> _fieldTexts(WidgetTester tester) => [
      for (final e in tester.widgetList<EditableText>(
          find.byType(EditableText, skipOffstage: false)))
        e.controller.text,
    ];

/// Types into the first text field of the page, whatever it is, and leaves
/// it focused.
Future<void> _typeInFirstField(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText).first, text);
  await tester.pump();
  expect(_focusInField(), isTrue, reason: 'the field has focus');
  expect(_fieldTexts(tester), contains(text));
}

/// Stands for "values in the PIN tools" without touching their widgets: a
/// derived seed in the session's cache, where PIN 24 leaves one. [bytes] is
/// the very buffer the cache owns, so a wipe shows in it.
class _Planted {
  _Planted(this.session, this.bytes) {
    session.wipes.addListener(_onWipe);
  }

  final PinSession session;
  final Uint8List bytes;
  final List<PinWipeEvent> wipes = [];

  void _onWipe() {
    final event = session.wipes.value;
    if (event != null) wipes.add(event);
  }

  bool get zeroed => bytes.every((b) => b == 0);
  List<PinWipeReason> get reasons => [for (final w in wipes) w.reason];
}

Future<_Planted> _plant(WidgetTester tester, Ui ui) async {
  expect(ui.c.exists(pinSessionProvider), isTrue,
      reason: 'a PIN page is on screen');
  final session = ui.c.read(pinSessionProvider);
  final bytes = Uint8List.fromList(List.filled(64, 0xA5));
  session.seed
      .store(Uint8List.fromList(List.filled(32, 1)), bytes, wordCount: 12);
  await tester.pump();
  expect(session.seed.hasSeed, isTrue);
  return _Planted(session, bytes);
}

/// Every haptic the app asks for from here on.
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

const _codec = StandardMethodCodec();

/// A hinge report pushed by the Duo bridge's native side (see [duoBridge]).
Future<void> _hinge(WidgetTester tester, String status, int seq) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    DuoGeometryService.channelName,
    _codec.encodeMethodCall(MethodCall('state', {
      'seq': seq,
      'hinge': status,
      'window': const [466.0, 678.0],
    })),
    (_) {},
  );
  await tester.pump();
}

/// An entry from outside (widget, Live Activity, control), as the native
/// side reports it.
Future<void> _enterFromOutside(WidgetTester tester) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      LinkService.channelName,
      _codec.encodeMethodCall(const MethodCall(
          'entry', {'seq': 101, 'url': 'vaultapprover://pending'})),
      (_) {},
    );

Future<R> _inline<R>(FutureOr<R> Function() computation) async =>
    await computation();

/// Pumps the real [App] (lock, lifecycle, outside entries) on an iPhone,
/// signed in and unlocked, with the fakes of [pumpShell].
Future<Ui> _pumpApp(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  List<AuthRequest> requests = const [],
  UiBio? bio,
}) async {
  tester.view.physicalSize = phone.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
      top: phone.padding.top * 3, bottom: phone.padding.bottom * 3);
  addTearDown(tester.view.reset);
  addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));
  // On screen, as on a device (the automatic unlock prompt waits for it).
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.2.0',
    buildNumber: '43',
    buildSignature: '',
  );
  final privacy = mockPrivacyChannel(tester);
  final messenger = tester.binding.defaultBinaryMessenger;
  const link = MethodChannel(LinkService.channelName);
  messenger.setMockMethodCallHandler(link, (call) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(link, null));

  final spy = SpyRequests(requests);
  final b = bio ?? UiBio();
  final h = await Harness.create(prefs: prefs, overrides: [
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(const [])),
    biometricServiceProvider.overrideWithValue(b),
    pinComputeRunnerProvider.overrideWithValue(_inline),
    linkServiceProvider.overrideWith((ref) {
      final service = LinkService(supported: true);
      service.start();
      ref.onDispose(service.dispose);
      return service;
    }),
  ]);
  await h.signIn();
  final geometry = ValueNotifier<DuoGeometry?>(null);
  addTearDown(geometry.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: h.container, child: const App()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  expect(find.byType(HomeShell), findsOneWidget);
  return Ui(h, spy, b, geometry, privacy);
}

/// The app goes to the background and comes back at once.
Future<void> _backgroundAndBack(WidgetTester tester) async {
  setLifecycle(tester, AppLifecycleState.paused);
  await tester.pump();
  setLifecycle(tester, AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// The PIN tools read their preferences before they draw anything; the tabs
/// (the way out) must not depend on that. Shared by the frames that have it
/// and the ones that do not (GAP-T9-1).
Future<void> _tabsWhateverThePrefs(
    WidgetTester tester, UiWindow window, Override prefs) async {
  final ui = await pumpShell(tester, window: window, overrides: [prefs]);
  await _tapOnly(tester, 'tab_pin');
  await tester.pump();
  for (final id in _tabIds) {
    expect(byId(id), findsOneWidget, reason: '$id in the first PIN frame');
  }
  await _settle(tester);
  expect(ui.nav.tab, HomeTab.pin);
  for (final id in _tabIds) {
    expect(byId(id), findsOneWidget, reason: id);
  }
  expect(_selected(tester, 'tab_pin'), isTrue);
  expect(_secure(ui).last, isTrue, reason: 'a PIN page all the same');

  // … and they work: the user can leave.
  await _openTab(tester, 'tab_vault');
  expect(ui.nav.tab, HomeTab.requests);
  expect(pinTabVisible.value, isFalse);
  expect(_secure(ui).last, isFalse);
  await finish(tester, ui);
}

final _prefsStates = <(String, Override)>[
  (
    'are still loading',
    pinPrefsProvider.overrideWith((ref) => Completer<PinPrefs>().future),
  ),
  (
    'cannot be read',
    pinPrefsProvider
        .overrideWith((ref) async => throw StateError('no preferences')),
  ),
];

void main() {
  // The shell drives a global: no test inherits another one's tab.
  setUp(() => pinTabVisible.value = false);

  // ───────────────────────────── the tabs ─────────────────────────────

  group('the three tabs', () {
    for (final w in [...allWindows, ipadLandscape, _phoneLandscape]) {
      testWidgets(
          '$w: tab_vault, tab_pin and btn_open_settings on every root; the '
          'selected one follows the tab', (tester) async {
        final ui = await pumpShell(tester, window: w);
        final g = _geometry(tester);
        final itemSize = _tabItemSize(g.frame);

        Map<String, Rect> tabs(HomeTab tab, HomePage root) {
          expect(ui.nav.tab, tab);
          expect(ui.nav.top, root);
          final rects = <String, Rect>{};
          for (final (i, id) in _tabIds.indexed) {
            expect(byId(id), findsOneWidget, reason: '$id on ${tab.name}');
            expect(_selected(tester, id), i == tab.index,
                reason: '$id on ${tab.name}');
            final rect = tester.getRect(byId(id));
            expect(rect.size, itemSize, reason: id);
            // R8: nothing tappable in the fold band.
            expect(g.fold?.overlaps(rect) ?? false, isFalse, reason: id);
            rects[id] = rect;
          }
          _expectTabOrder(tester, rtl: false);
          expect(tester.takeException(), isNull);
          return rects;
        }

        final home = tabs(HomeTab.requests, const RequestsRoot());
        // §6: Requests · PIN · Settings.
        for (final (id, label) in [
          ('tab_vault', en.tabRequests),
          ('tab_pin', en.tabPin),
          ('btn_open_settings', en.tabSettings),
        ]) {
          expect(find.descendant(of: byId(id), matching: find.text(label)),
              findsOneWidget,
              reason: id);
        }

        await _openTab(tester, 'tab_pin');
        expect(tabs(HomeTab.pin, const PinRoot()), home,
            reason: 'the tabs do not move');
        await _openTab(tester, 'btn_open_settings');
        expect(tabs(HomeTab.settings, const SettingsRoot()), home);
        await _openTab(tester, 'tab_pin');
        expect(tabs(HomeTab.pin, const PinRoot()), home);
        await _openTab(tester, 'tab_vault');
        expect(tabs(HomeTab.requests, const RequestsRoot()), home);
        await finish(tester, ui);
      });
    }

    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets(
          '$w, Arabic: Requests · PIN · Settings in reading order, on '
          'Requests and on PIN; the Duo strip stays on the right',
          (tester) async {
        final ui =
            await pumpShell(tester, window: w, locale: const Locale('ar'));
        Map<String, Rect> rects() =>
            {for (final id in _tabIds) id: tester.getRect(byId(id))};

        _expectTabOrder(tester, rtl: true);
        expect(_selected(tester, 'tab_vault'), isTrue);
        final home = rects();

        await _openTab(tester, 'tab_pin');
        expect(ui.nav.top, const PinRoot());
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: id);
        }
        _expectTabOrder(tester, rtl: true);
        expect(rects(), home);
        expect(_selected(tester, 'tab_pin'), isTrue);
        expect(_selected(tester, 'tab_vault'), isFalse);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  // ─────────────────────── PIN pages and the chrome ───────────────────────

  group('the tabs on PIN pages', () {
    for (final w in [phone, _phoneLandscape]) {
      testWidgets(
          '$w: the tab bar is on the tool list only (§4.1); Back from a tool '
          'leads to it', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        final planted = await _plant(tester, ui);
        final ground = _ds(tester).colors.ground;
        expect(_surface(tester), ground, reason: 'B11: on ground');

        await _openTool(tester, ui);
        for (final id in _tabIds) {
          expect(byId(id), findsNothing, reason: '$id on a tool page');
        }
        expect(_pinPage, findsOneWidget);
        expect(_surface(tester), ground, reason: 'B12: on ground');

        await _systemBack(tester);
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.top, const PinRoot());
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: id);
        }
        expect(_selected(tester, 'tab_pin'), isTrue);

        // Moving inside the tab is not leaving it.
        expect(planted.wipes, isEmpty);
        expect(planted.zeroed, isFalse);
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue);
        expect(pinTabVisible.value, isTrue);
        expect(_secure(ui), everyElement(isTrue));
        await finish(tester, ui);
      });
    }

    testWidgets(
        'cover: a tool page hides the tabs; its strip holds Back, then the '
        'page action (§4.2, B36)', (tester) async {
      final ui = await pumpShell(tester, window: cover);
      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);
      final g = _geometry(tester);
      final strip = g.strip!;
      final ground = _ds(tester).colors.ground;
      // §4.2: the strip has the fill of the surface it serves.
      expect(_fillOf(tester, strip) ?? _surface(tester), ground);
      expect(find.byType(StripItem), findsNothing,
          reason: 'a root has neither Back nor a page action');
      final tabLaneTop = tester.getRect(byId('tab_vault')).top;

      await _openTool(tester, ui);
      for (final id in _tabIds) {
        expect(byId(id), findsNothing, reason: '$id on a tool page');
      }
      expect(_fillOf(tester, strip) ?? _surface(tester), ground);
      final items =
          tester.widgetList<StripItem>(find.byType(StripItem)).toList();
      expect(items, isNotEmpty);
      expect(items.length, lessThanOrEqualTo(2),
          reason: 'up to two capsules in the top lane');
      expect(items.first.identifier, 'btn_back', reason: 'Back comes first');
      final rects = [
        for (var i = 0; i < items.length; i++)
          tester.getRect(find.byType(StripItem).at(i)),
      ];
      for (final (i, r) in rects.indexed) {
        expect(r.size, const Size(52, 60), reason: 'capsule $i');
        expect(r.center.dx, moreOrLessEquals(strip.center.dx),
            reason: 'capsule $i in the app column');
        expect(r.top, greaterThanOrEqualTo(112),
            reason: 'capsule $i under the system zone');
        expect(r.bottom, lessThan(tabLaneTop),
            reason: 'capsule $i above the tab lane');
        if (i > 0) {
          expect(r.top, moreOrLessEquals(rects[i - 1].bottom + 8),
              reason: 'stacked 8 apart');
        }
      }

      await tapId(tester, 'btn_back');
      await _settle(tester);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, const PinRoot());
      for (final id in _tabIds) {
        expect(byId(id), findsOneWidget, reason: id);
      }
      expect(find.byType(StripItem), findsNothing,
          reason: 'no action of the page that is gone');

      expect(planted.wipes, isEmpty);
      expect(identical(ui.c.read(pinSessionProvider), planted.session), isTrue);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));
      await finish(tester, ui);
    });

    for (final w in [spread, ipadLandscape]) {
      testWidgets(
          '$w: the tab capsule stays on a tool page, PIN selected (§4.3, '
          'B44)', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        final planted = await _plant(tester, ui);
        final home = {for (final id in _tabIds) id: tester.getRect(byId(id))};
        expect(_surface(tester), _ds(tester).colors.ground,
            reason: 'the left page is ground');

        await _openTool(tester, ui);
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: id);
          expect(tester.getRect(byId(id)), home[id], reason: id);
        }
        expect(_selected(tester, 'tab_pin'), isTrue);
        expect(find.byType(StripItem), findsNothing,
            reason: 'B44: the strip holds the tab capsule only');

        await _systemBack(tester);
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.top, const PinRoot());
        expect(planted.wipes, isEmpty);
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue);
        expect(pinTabVisible.value, isTrue);
        expect(_secure(ui), everyElement(isTrue));
        await finish(tester, ui);
      });
    }

    for (final w in [stand, desk]) {
      testWidgets(
          '$w: a tool page hides the tab capsule (§4.4, B53); Back brings it '
          'back', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        final planted = await _plant(tester, ui);

        await _openTool(tester, ui);
        for (final id in _tabIds) {
          expect(byId(id), findsNothing, reason: '$id on a tool page');
        }
        expect(_pinPage, findsOneWidget);

        await _systemBack(tester);
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.top, const PinRoot());
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: id);
        }
        expect(_selected(tester, 'tab_pin'), isTrue);
        expect(planted.wipes, isEmpty);
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue);
        expect(pinTabVisible.value, isTrue);
        expect(_secure(ui), everyElement(isTrue));
        await finish(tester, ui);
      });
    }

    // §8.3: tool list → tool; the title menu switches the tool. Driven
    // through what the shell hands the page it hosts.
    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets(
          '$w: a tool opens over the list, another one replaces it, Back is '
          'the list; one session all along', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        final planted = await _plant(tester, ui);
        PinArea page() => tester.widget<PinArea>(_pinPage);
        Future<void> after(void Function() act) async {
          act();
          await tester.pump();
          await _settle(tester);
        }

        expect(page().tool, isNull);
        expect(page().frame, _geometry(tester).frame);

        await after(() => page().onOpenTool(PinTool.pinShift.name));
        expect(ui.nav.pin,
            [const PinRoot(), PinToolPage(PinTool.pinShift.name)]);
        expect(page().tool, PinTool.pinShift.name);

        // Replaced, not stacked: Back never leads to the tool before.
        await after(() => page().onOpenTool(PinTool.pin24.name));
        expect(ui.nav.pin, [const PinRoot(), PinToolPage(PinTool.pin24.name)]);
        expect(page().tool, PinTool.pin24.name);

        await after(() => page().onBack());
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.pin, [const PinRoot()]);
        expect(page().tool, isNull);

        // The shell wipes nothing inside the tab (the tools ask before a
        // switch themselves) and never lets go of FLAG_SECURE.
        expect(planted.wipes, isEmpty);
        expect(planted.zeroed, isFalse);
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue);
        expect(pinTabVisible.value, isTrue);
        expect(_secure(ui), everyElement(isTrue));

        // "Wipe PIN tools when closed" reaches the page as the setting is.
        expect(page().wipeOnFold?.call(), isFalse);
        ui.c.read(wipePinOnFoldProvider.notifier).state = true;
        expect(page().wipeOnFold?.call(), isTrue);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }

    for (final (state, prefs) in _prefsStates) {
      for (final w in [phone, cover, spread, ipadLandscape]) {
        testWidgets(
            '$w: the tabs are there and work while the PIN preferences '
            '$state', (tester) => _tabsWhateverThePrefs(tester, w, prefs));
      }

      for (final w in [stand, desk]) {
        // GAP-T9-1: Stand / Desk hand the top-bar tab capsule to the PIN page, which draws nothing until its preferences are read: no tabs in the first PIN frame, none at all when they cannot be read (a dead end).
        testWidgets(
            '$w: the tabs are there and work while the PIN preferences '
            '$state', (tester) => _tabsWhateverThePrefs(tester, w, prefs),
            skip: true);
      }
    }
  });

  // ───────────────────────────── FLAG_SECURE ─────────────────────────────

  group('FLAG_SECURE follows the PIN pages', () {
    testWidgets(
        'phone: on with the PIN tab, off without it; the PIN session lives '
        'as long; Requests keeps its own chrome', (tester) async {
      final ui = await pumpShell(tester);
      // Requests: "Check now" and the rows are its own; nothing of PIN yet.
      expect(byId('btn_refresh'), findsOneWidget);
      expect(byId('request_row_0'), findsOneWidget);
      expect(_pinPage, findsNothing);
      expect(_secure(ui), isEmpty);
      expect(pinTabVisible.value, isFalse);
      expect(ui.c.exists(pinSessionProvider), isFalse);

      await _openTab(tester, 'tab_pin');
      expect(ui.nav.top, const PinRoot(),
          reason: 'B11: the tab opens on the tool list');
      expect(_pinPage, findsOneWidget);
      expect(byId('btn_refresh'), findsNothing);
      expect(byId('request_row_0'), findsNothing);
      expect(pinTabVisible.value, isTrue);
      // The shell (by tab) and the PIN page (while it exists) both hold
      // FLAG_SECURE; the calls nest.
      expect(_secure(ui), [true, true]);
      expect(ui.c.exists(pinSessionProvider), isTrue);

      // Settings is another tab like Requests: leaving for it releases.
      await _openTab(tester, 'btn_open_settings');
      expect(_pinPage, findsNothing);
      expect(pinTabVisible.value, isFalse);
      // Still on while the old page existed, off once it was gone.
      expect(_secure(ui), [true, true, true, false]);
      expect(ui.c.exists(pinSessionProvider), isFalse);

      await _openTab(tester, 'tab_vault');
      expect(byId('btn_refresh'), findsOneWidget);
      expect(byId('request_row_0'), findsOneWidget);
      expect(_secure(ui), [true, true, true, false]);
      expect(pinTabVisible.value, isFalse);

      // Unmounting while on the PIN tab releases FLAG_SECURE.
      await _openTab(tester, 'tab_pin');
      expect(_secure(ui).last, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(_secure(ui).last, isFalse);
      expect(pinTabVisible.value, isFalse);
      await tester.pump(const Duration(seconds: 1));
      ui.h.dispose();
    });

    // What the old "mid-swipe" test guarded: no frame may show any part of
    // a PIN page with FLAG_SECURE off. The transitions are now the tab
    // change itself and the 120 ms cross-fade of the compact frames.
    for (final (w, reduce) in [
      for (final w in [...allWindows, ipadLandscape]) (w, false),
      (phone, true),
      (cover, true),
    ]) {
      testWidgets(
          '$w${reduce ? ', Reduce Motion' : ''}: FLAG_SECURE is on in every '
          'frame that shows a PIN page', (tester) async {
        final ui = await pumpShell(tester, window: w, reduceMotion: reduce);
        var shown = 0;
        Future<void> watch() async {
          for (var i = 0; i < 24; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            if (_pinPage.evaluate().isEmpty) continue;
            shown++;
            expect(_secure(ui), isNotEmpty, reason: 'frame $i');
            expect(_secure(ui).last, isTrue,
                reason: 'frame $i shows a PIN page');
          }
        }

        await _tapOnly(tester, 'tab_pin');
        await watch();
        expect(_pinPage, findsOneWidget);
        expect(shown, greaterThan(0));
        expect(pinTabVisible.value, isTrue);

        await _tapOnly(tester, 'tab_vault');
        // The wipe does not wait for a frame; the release does, because
        // the page is still on screen.
        expect(pinTabVisible.value, isFalse);
        expect(_secure(ui).last, isTrue);
        await watch();
        expect(_pinPage, findsNothing);
        expect(_secure(ui).last, isFalse);
        expect(_secure(ui).where((on) => on != true), hasLength(1),
            reason: 'off once: when the last PIN page was gone');
        await finish(tester, ui);
      });
    }

    testWidgets(
        'phone: there and back within one cross-fade never drops '
        'FLAG_SECURE; the leaving in between still wiped', (tester) async {
      final ui = await pumpShell(tester);
      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);

      await _tapOnly(tester, 'tab_vault');
      await tester.pump(const Duration(milliseconds: 48));
      expect(_pinPage, findsOneWidget, reason: 'still fading out');
      expect(planted.reasons, [PinWipeReason.left]);
      expect(planted.zeroed, isTrue);

      await _tapOnly(tester, 'tab_pin');
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(_pinPage, findsWidgets, reason: 'frame $i');
        expect(_secure(ui).last, isTrue, reason: 'frame $i');
      }
      expect(ui.nav.tab, HomeTab.pin);
      expect(_pinPage, findsOneWidget);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue), reason: 'never released');
      expect(ui.c.read(pinSeedProvider).hasSeed, isFalse);
      await finish(tester, ui);
    });

    testWidgets(
        'phone: a swipe does not page between the tabs (they are a tab bar, '
        '§5.21)', (tester) async {
      final ui = await pumpShell(tester);
      await tester.drag(find.byType(HomeShell), const Offset(-300, 0));
      await _settle(tester);
      expect(ui.nav.tab, HomeTab.requests);
      expect(_pinPage, findsNothing);
      expect(_secure(ui), isEmpty);
      expect(pinTabVisible.value, isFalse);

      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);
      await tester.drag(find.byType(HomeShell), const Offset(300, 0));
      await _settle(tester);
      expect(ui.nav.tab, HomeTab.pin);
      expect(_pinPage, findsOneWidget);
      expect(planted.wipes, isEmpty);
      expect(_secure(ui), everyElement(isTrue));
      expect(pinTabVisible.value, isTrue);
      await finish(tester, ui);
    });

    for (final w in [cover, spread, stand]) {
      testWidgets(
          '$w: History needs no FLAG_SECURE, and is there again after a PIN '
          'visit', (tester) async {
        final ui =
            await pumpShell(tester, window: w, history: [answered('h1')]);
        ui.navigator.push(const HistoryPage());
        await tester.pump();
        await _settle(tester);
        // §4.2: the tabs stay on list pushes such as History.
        expect(byId('tab_pin'), findsOneWidget);
        expect(_secure(ui), isEmpty);
        expect(pinTabVisible.value, isFalse);

        await _openTab(tester, 'tab_pin');
        expect(ui.nav.top, const PinRoot());
        expect(ui.nav.requests, [const RequestsRoot(), const HistoryPage()]);
        expect(_secure(ui), [true, true]);

        await _openTab(tester, 'tab_vault');
        expect(ui.nav.top, const HistoryPage(),
            reason: 'back on the page it was left on');
        expect(_secure(ui), [true, true, true, false]);
        expect(pinTabVisible.value, isFalse);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'a demo build that opens on the PIN tab (DEMO_TAB=pin) holds '
        'FLAG_SECURE like any visit', (tester) async {
      final ui = await pumpShell(tester, overrides: [
        demoStartTabProvider.overrideWith((ref) => DemoStartTab.pin),
      ]);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, const PinRoot());
      expect(_pinPage, findsOneWidget);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), [true, true]);
      expect(ui.c.read(demoStartTabProvider), isNull, reason: 'taken once');

      await _openTab(tester, 'tab_vault');
      expect(pinTabVisible.value, isFalse);
      expect(_secure(ui), [true, true, true, false]);
      await finish(tester, ui);
    });
  });

  // ─────────────────────── leaving and coming back ───────────────────────

  group('leaving the PIN tab', () {
    // Security: nothing of the tools may stay alive, focused or on screen
    // once the tab is left, whatever keeps a page alive.
    for (final w in [spread, ipadLandscape]) {
      testWidgets(
          '$w: a tab tap on a tool page with a focused field wipes, '
          'unfocuses and disposes', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        await _openTool(tester, ui);
        final planted = await _plant(tester, ui);
        await _typeInFirstField(tester, '1234');

        await _tapOnly(tester, 'tab_vault');
        // Before another frame is drawn:
        expect(pinTabVisible.value, isFalse);
        expect(planted.reasons, [PinWipeReason.left]);
        expect(planted.wipes.single.scope, PinWipeScope.all);
        expect(planted.zeroed, isTrue, reason: 'zeroed when the tab was left');
        expect(planted.session.seed.hasSeed, isFalse);
        expect(_focusInField(), isFalse);
        expect(_secure(ui).last, isTrue, reason: 'the page is still on screen');

        await tester.pump();
        await _settle(tester);
        expect(ui.nav.tab, HomeTab.requests);
        expect(_pinPage, findsNothing);
        expect(find.byType(EditableText, skipOffstage: false), findsNothing);
        expect(_focusInField(), isFalse);
        expect(ui.c.exists(pinSessionProvider), isFalse);
        expect(_secure(ui).last, isFalse);
        await finish(tester, ui);
      });
    }

    // Where a tool page has no tabs, the tab can still change under it
    // (an open event, an account change): the same must hold.
    for (final w in [phone, cover, stand, desk]) {
      testWidgets(
          '$w: the tab changing under a tool page with a focused field '
          'wipes, unfocuses and disposes', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        await _openTool(tester, ui);
        final planted = await _plant(tester, ui);
        await _typeInFirstField(tester, '1234');

        ui.navigator.selectTab(HomeTab.requests);
        // At once, before another frame is drawn:
        expect(pinTabVisible.value, isFalse);
        expect(planted.reasons, [PinWipeReason.left]);
        expect(planted.wipes.single.scope, PinWipeScope.all);
        expect(planted.zeroed, isTrue);
        expect(_secure(ui).last, isTrue, reason: 'the page is still on screen');
        // (the focus moves in a microtask, still before the frame)
        await tester.idle();
        expect(_pinPage, findsOneWidget);
        expect(_focusInField(), isFalse);

        await tester.pump();
        await _settle(tester);
        expect(_pinPage, findsNothing);
        expect(find.byType(EditableText, skipOffstage: false), findsNothing);
        expect(_focusInField(), isFalse);
        expect(ui.c.exists(pinSessionProvider), isFalse);
        expect(_secure(ui).last, isFalse);
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: '$id on Requests');
        }
        await finish(tester, ui);
      });
    }
  });

  group('coming back', () {
    for (final w in [...allWindows, ipadLandscape]) {
      testWidgets(
          '$w: the tool list again, on a new session, told about the wipe; '
          'the values are gone, the preferences are not', (tester) async {
        final ui = await pumpShell(tester,
            window: w, prefs: {PinPrefs.kShiftLength: 6});
        await _openTab(tester, 'tab_pin');
        final planted = await _plant(tester, ui);
        await _openTool(tester, ui);
        await _typeInFirstField(tester, '1234');
        await _systemBack(tester);
        expect(ui.nav.top, const PinRoot());
        expect(planted.wipes, isEmpty, reason: 'still inside the tab');

        await _openTab(tester, 'tab_vault');
        expect(planted.reasons, [PinWipeReason.left]);
        expect(planted.zeroed, isTrue);
        expect(ui.c.exists(pinSessionProvider), isFalse);
        // §8.3: wiped on leave → an info banner on the next visit.
        expect(ui.c.read(pinMessagesProvider)?.kind, PinMessageKind.info);

        await _openTab(tester, 'tab_pin');
        expect(ui.nav.tab, HomeTab.pin);
        expect(ui.nav.top, const PinRoot());
        expect(_pinPage, findsOneWidget);
        expect(pinTabVisible.value, isTrue);
        expect(_secure(ui).last, isTrue);
        expect(ui.c.read(pinMessagesProvider)?.kind, PinMessageKind.info,
            reason: 'still there for this visit');
        final fresh = ui.c.read(pinSessionProvider);
        expect(identical(fresh, planted.session), isFalse);
        expect(fresh.hasContent, isFalse);

        // The tool the value was typed into opens empty.
        await _openTool(tester, ui);
        expect(_fieldTexts(tester), isNotEmpty);
        expect(_fieldTexts(tester), everyElement(isEmpty));
        expect(fresh.toolsHaveContent, isFalse);

        // What was chosen for the tools (never a secret) is not a value.
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt(PinPrefs.kShiftLength), 6);
        await finish(tester, ui);
      });
    }

    for (final w in [spread, ipadLandscape]) {
      testWidgets(
          '$w: left by the tab from a tool page, nothing typed is there on '
          'the next visit', (tester) async {
        final ui = await pumpShell(tester, window: w);
        await _openTab(tester, 'tab_pin');
        await _openTool(tester, ui);
        final planted = await _plant(tester, ui);
        await _typeInFirstField(tester, '1234');

        await _openTab(tester, 'tab_vault');
        await _openTab(tester, 'tab_pin');
        expect(ui.nav.tab, HomeTab.pin);
        expect(_pinPage, findsOneWidget);
        expect(_fieldTexts(tester), everyElement(isEmpty));
        expect(_focusInField(), isFalse);
        final fresh = ui.c.read(pinSessionProvider);
        expect(identical(fresh, planted.session), isFalse);
        expect(fresh.hasContent, isFalse);
        expect(_secure(ui).last, isTrue);
        await finish(tester, ui);
      });
    }

    testWidgets('a visit that left nothing behind leaves no message',
        (tester) async {
      final ui = await pumpShell(tester);
      await _openTab(tester, 'tab_pin');
      await _openTab(tester, 'tab_vault');
      expect(ui.c.read(pinMessagesProvider), isNull);
      await finish(tester, ui);
    });
  });

  // ───────────────────────── while the tab is open ─────────────────────────

  group('while the PIN tab is open', () {
    testWidgets(
        'a request arrives: the badge says so; no navigation, no wipe, no '
        'haptic (§8.3)', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await pumpShell(tester, requests: []);
      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);
      expect(tester.getSemantics(byId('tab_vault')).label, en.tabRequests);
      haptics.clear();

      ui.spy.setItems([pendingRequest('n1')]);
      await tester.pump();
      await _settle(tester);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, const PinRoot());
      expect(_selected(tester, 'tab_pin'), isTrue);
      // §13 A4: the count is in the tab's label and in its badge.
      expect(tester.getSemantics(byId('tab_vault')).label,
          en.tabRequestsWaiting(1));
      expect(find.descendant(of: byId('tab_vault'), matching: find.text('1')),
          findsOneWidget);

      ui.spy.setItems([pendingRequest('n1'), pendingRequest('n2')]);
      await tester.pump();
      await _settle(tester);
      expect(tester.getSemantics(byId('tab_vault')).label,
          en.tabRequestsWaiting(2));

      // On a tool page (no tabs on the phone) nothing moves either.
      await _openTool(tester, ui);
      ui.spy.setItems([
        pendingRequest('n1'),
        pendingRequest('n2'),
        pendingRequest('n3'),
      ]);
      await tester.pump();
      await _settle(tester);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      // §1.1: the PIN tab never carries Approve.
      expect(byId('btn_approve'), findsNothing);
      expect(byId('btn_deny'), findsNothing);

      expect(planted.wipes, isEmpty);
      expect(planted.zeroed, isFalse);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));
      expect(haptics, isEmpty);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets(
        '120 s without a touch wipe the tools (§8.3); the tab and '
        'FLAG_SECURE stay', (tester) async {
      final ui = await pumpShell(tester);
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');

      await tester.pump(const Duration(seconds: 119));
      expect(planted.wipes, isEmpty);
      expect(_fieldTexts(tester), contains('1234'));

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(planted.reasons, [PinWipeReason.inactivity]);
      expect(planted.wipes.single.scope, PinWipeScope.all);
      expect(planted.zeroed, isTrue);
      expect(_fieldTexts(tester), everyElement(isEmpty));
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));
      await finish(tester, ui);
    });

    for (final w in [spread, stand, desk, ipadLandscape]) {
      testWidgets(
          '$w: a Verify left open on Requests is there after a PIN visit; '
          'nothing was sent; PIN shows no Approve and no Deny',
          (tester) async {
        // The same IP was approved before: nothing to type, Approve is live.
        final ui =
            await pumpShell(tester, window: w, history: [answered('h1')]);
        await tapId(tester, 'request_row_0');
        await _settle(tester);
        expect(ui.nav.top, const VerifyPage('r1'));
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('tab_pin'), findsOneWidget,
            reason: 'the tabs stay beside Verify here');

        await _openTab(tester, 'tab_pin');
        expect(ui.nav.top, const PinRoot());
        expect(byId('btn_approve'), findsNothing);
        expect(byId('btn_deny'), findsNothing);
        expect(ui.nav.requests, [const RequestsRoot(), const VerifyPage('r1')]);

        await _openTab(tester, 'tab_vault');
        expect(ui.nav.top, const VerifyPage('r1'));
        expect(byId('btn_approve'), findsOneWidget);
        expect(byId('btn_deny'), findsOneWidget);
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        expect(ui.spy.denied, isEmpty);
        await finish(tester, ui);
      });

      // GAP-T9-2: a tab change does not restart the 500 ms decision guard: back from the PIN tab, Approve and Deny act in the very frame the dock reappears.
      testWidgets(
          '$w: back from the PIN tab to an open Verify, Approve and Deny '
          'wait out the guard again', (tester) async {
        final ui =
            await pumpShell(tester, window: w, history: [answered('h1')]);
        await tapId(tester, 'request_row_0');
        await _settle(tester);
        expect(ui.nav.top, const VerifyPage('r1'));
        await _openTab(tester, 'tab_pin');

        // The dock comes back where a PIN page was a moment ago: a tap
        // aimed at that page must not land on Approve or Deny.
        await _tapOnly(tester, 'tab_vault');
        await tester.pump();
        expect(ui.nav.top, const VerifyPage('r1'));
        await tapId(tester, 'btn_approve');
        expect(ui.bio.reasons, isEmpty);
        expect(ui.spy.approved, isEmpty);
        await tapId(tester, 'btn_deny');
        expect(ui.spy.denied, isEmpty);

        await tester.pump(const Duration(milliseconds: 600));
        await tapId(tester, 'btn_approve');
        expect(ui.bio.reasons, [en.approveBiometricReason]);
        expect(ui.spy.approved, ['r1']);
        await finish(tester, ui);
      }, skip: true);
    }
  });

  // ─────────────────────── fold, unfold, rotate (§8.2) ───────────────────────

  group('fold, unfold and rotate on the PIN tab', () {
    const chain = [spread, stand, desk, stand, spread, cover];

    testWidgets(
        'a tool page keeps its values, the focus, its session and '
        'FLAG_SECURE through every frame', (tester) async {
      final ui = await pumpShell(tester, window: cover);
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');

      void same(String when) {
        expect(ui.nav.tab, HomeTab.pin, reason: when);
        expect(ui.nav.top, PinToolPage(PinTool.pinShift.name), reason: when);
        expect(_pinPage, findsOneWidget, reason: when);
        expect(_fieldTexts(tester), contains('1234'), reason: when);
        expect(_focusInField(), isTrue, reason: when);
        expect(planted.wipes, isEmpty, reason: when);
        expect(planted.zeroed, isFalse, reason: when);
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue,
            reason: when);
        expect(pinTabVisible.value, isTrue, reason: when);
        expect(_secure(ui), everyElement(isTrue), reason: when);
        expect(tester.takeException(), isNull, reason: when);
      }

      for (final w in chain) {
        await setWindow(tester, ui, w);
        same('$w, first frame');
        await _settle(tester);
        same('$w, settled');
      }
      await finish(tester, ui);
    });

    testWidgets('the tool list keeps its session, its tabs and FLAG_SECURE',
        (tester) async {
      final ui = await pumpShell(tester, window: cover);
      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);

      for (final w in chain) {
        await setWindow(tester, ui, w);
        await _settle(tester);
        expect(ui.nav.tab, HomeTab.pin, reason: '$w');
        expect(ui.nav.top, const PinRoot(), reason: '$w');
        expect(_pinPage, findsOneWidget, reason: '$w');
        for (final id in _tabIds) {
          expect(byId(id), findsOneWidget, reason: '$id, $w');
        }
        expect(_selected(tester, 'tab_pin'), isTrue, reason: '$w');
        expect(planted.wipes, isEmpty, reason: '$w');
        expect(identical(ui.c.read(pinSessionProvider), planted.session),
            isTrue,
            reason: '$w');
        expect(pinTabVisible.value, isTrue, reason: '$w');
        expect(_secure(ui), everyElement(isTrue), reason: '$w');
        expect(tester.takeException(), isNull, reason: '$w');
      }
      await finish(tester, ui);
    });

    /// Opens PIN Shift on the spread with a value typed and a seed planted.
    Future<(Ui, _Planted)> onTheSpread(WidgetTester tester,
        {Map<String, Object> prefs = const {}}) async {
      final ui = await pumpShell(tester,
          window: spread, prefs: prefs, overrides: [duoBridge(tester)]);
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');
      return (ui, planted);
    }

    /// The Duo is closed: the hinge says so and the window is the cover.
    Future<void> close(WidgetTester tester, Ui ui) async {
      await _hinge(tester, 'closed', 2);
      await setWindow(tester, ui, cover);
      await _settle(tester);
    }

    void expectWipedByTheFold(WidgetTester tester, Ui ui, _Planted planted) {
      expect(planted.reasons, [PinWipeReason.folded]);
      expect(planted.wipes.single.scope, PinWipeScope.all);
      expect(planted.zeroed, isTrue);
      expect(_fieldTexts(tester), isNotEmpty);
      expect(_fieldTexts(tester), everyElement(isEmpty));
      // Wiped, not left: the page, its session and FLAG_SECURE stay.
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      expect(_pinPage, findsOneWidget);
      expect(identical(ui.c.read(pinSessionProvider), planted.session), isTrue);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));
    }

    testWidgets(
        '"Wipe PIN tools when closed" on: closing the phone wipes them; the '
        'page and FLAG_SECURE stay', (tester) async {
      final (ui, planted) = await onTheSpread(tester,
          prefs: {'settings.wipe_pin_on_fold': true});
      expect(ui.c.read(wipePinOnFoldProvider), isTrue);
      await close(tester, ui);
      expectWipedByTheFold(tester, ui, planted);
      await finish(tester, ui);
    });

    testWidgets('the setting is read when the phone closes, not before',
        (tester) async {
      final (ui, planted) = await onTheSpread(tester);
      // Switched on (Settings › Security) while the tool is open.
      ui.c.read(wipePinOnFoldProvider.notifier).state = true;
      await tester.pump();
      expect(planted.wipes, isEmpty);
      await close(tester, ui);
      expectWipedByTheFold(tester, ui, planted);
      await finish(tester, ui);
    });

    testWidgets('off (the default): closing the phone keeps the values',
        (tester) async {
      final (ui, planted) = await onTheSpread(tester);
      expect(ui.c.read(wipePinOnFoldProvider), isFalse);
      await close(tester, ui);
      expect(planted.wipes, isEmpty);
      expect(planted.zeroed, isFalse);
      expect(_fieldTexts(tester), contains('1234'));
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      expect(_secure(ui), everyElement(isTrue));
      await finish(tester, ui);
    });
  });

  // ───────────────────────────── the real App ─────────────────────────────

  group('with the app around the shell', () {
    testWidgets(
        'a lock from a tool page takes the page, its session and '
        'FLAG_SECURE; the unlock opens Requests, PIN starts over',
        (tester) async {
      // Auto-lock "Immediately"; the unlock prompt fails until told.
      final ui = await _pumpApp(tester,
          prefs: {'settings.lock_timeout': 0}, bio: UiBio(answer: false));
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');

      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      // The veil is up before the system takes its snapshot.
      expect(ui.c.read(isLockedProvider), isTrue);
      expect(find.byType(HomeShell), findsNothing);
      expect(_pinPage, findsNothing);
      expect(find.byType(EditableText, skipOffstage: false), findsNothing);
      expect(_focusInField(), isFalse);
      expect(planted.zeroed, isTrue);
      expect(pinTabVisible.value, isFalse);
      expect(_secure(ui).last, isFalse);

      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(ui.c.read(isLockedProvider), isTrue);
      expect(ui.c.read(userKeyProvider), isNull,
          reason: 'the key left memory');
      expect(find.byType(LockSkeleton), findsOneWidget);
      expect(_pinPage, findsNothing);
      expect(find.byType(EditableText, skipOffstage: false), findsNothing);
      expect(ui.c.exists(pinSessionProvider), isFalse);
      expect(_secure(ui).last, isFalse);

      ui.bio.answer = true;
      await tapId(tester, 'btn_unlock');
      await tester.pump(const Duration(seconds: 2));
      expect(ui.c.read(isLockedProvider), isFalse);
      expect(find.byType(HomeShell), findsOneWidget);
      // A lock closes the views: Requests, and the PIN tab from its start.
      expect(ui.nav.tab, HomeTab.requests);
      expect(ui.nav.pin, [const PinRoot()]);
      expect(_pinPage, findsNothing);
      expect(pinTabVisible.value, isFalse);
      expect(_secure(ui).last, isFalse);

      await _openTab(tester, 'tab_pin');
      expect(ui.nav.top, const PinRoot());
      expect(_pinPage, findsOneWidget);
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui).last, isTrue);
      final fresh = ui.c.read(pinSessionProvider);
      expect(identical(fresh, planted.session), isFalse);
      expect(fresh.hasContent, isFalse);
      await finish(tester, ui);
    });

    testWidgets(
        'back within the auto-lock time: no prompt, but Requests, and the '
        'PIN tools wiped', (tester) async {
      final ui = await _pumpApp(tester, prefs: {'settings.lock_timeout': 60});
      await _openTab(tester, 'tab_pin');
      final planted = await _plant(tester, ui);

      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      expect(find.byType(HomeShell), findsNothing);
      expect(_pinPage, findsNothing);
      expect(_secure(ui).last, isFalse);

      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(ui.c.read(isLockedProvider), isFalse);
      expect(ui.bio.reasons, isEmpty);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(ui.nav.tab, HomeTab.requests);
      expect(_pinPage, findsNothing);
      expect(planted.zeroed, isTrue);
      expect(ui.c.exists(pinSessionProvider), isFalse);
      expect(pinTabVisible.value, isFalse);
      expect(_secure(ui).last, isFalse);
      await finish(tester, ui);
    });

    testWidgets(
        'auto-lock "Never": the background wipes the tools and keeps the '
        'tab; an entry from outside locks them away', (tester) async {
      final ui = await _pumpApp(tester,
          prefs: {'settings.lock_timeout': -1}, bio: UiBio(answer: false));
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');

      await _backgroundAndBack(tester);
      expect(ui.c.read(isLockedProvider), isFalse);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      // The PIN tab's own rule, whatever the lock timeout.
      expect(planted.reasons, isNotEmpty);
      expect(planted.reasons, everyElement(PinWipeReason.background));
      expect(planted.zeroed, isTrue);
      expect(_fieldTexts(tester), everyElement(isEmpty));
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));

      // The same trip, but the app is opened by its widget.
      setLifecycle(tester, AppLifecycleState.paused);
      await tester.pump();
      await _enterFromOutside(tester);
      expect(ui.c.read(isLockedProvider), isTrue);
      expect(ui.c.read(userKeyProvider), isNull);
      setLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(LockSkeleton), findsOneWidget);
      expect(_pinPage, findsNothing);
      expect(find.byType(EditableText, skipOffstage: false), findsNothing);
      expect(ui.c.exists(pinSessionProvider), isFalse);
      expect(pinTabVisible.value, isFalse);
      expect(_secure(ui).last, isFalse);

      ui.bio.answer = true;
      await tapId(tester, 'btn_unlock');
      await tester.pump(const Duration(seconds: 2));
      expect(ui.c.read(isLockedProvider), isFalse);
      expect(ui.nav.tab, HomeTab.requests);
      expect(ui.nav.pin, [const PinRoot()]);
      expect(_pinPage, findsNothing);
      expect(_secure(ui).last, isFalse);
      expect(ui.spy.approved, isEmpty);
      expect(ui.spy.denied, isEmpty);
      await finish(tester, ui);
    });

    testWidgets(
        'a system file picker opened from a tool: no lock, no wipe, no '
        'navigation, though one request waits (RD-49)', (tester) async {
      final ui = await _pumpApp(tester,
          prefs: {'settings.lock_timeout': 0},
          requests: [pendingRequest('r1')]);
      await _openTab(tester, 'tab_pin');
      await _openTool(tester, ui);
      final planted = await _plant(tester, ui);
      await _typeInFirstField(tester, '1234');

      await runExternalPicker(() => _backgroundAndBack(tester));
      expect(ui.c.read(isLockedProvider), isFalse);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(ui.nav.tab, HomeTab.pin);
      expect(ui.nav.top, PinToolPage(PinTool.pinShift.name));
      expect(planted.wipes, isEmpty);
      expect(planted.zeroed, isFalse);
      expect(_fieldTexts(tester), contains('1234'));
      expect(pinTabVisible.value, isTrue);
      expect(_secure(ui), everyElement(isTrue));
      expect(ui.bio.reasons, isEmpty);
      await finish(tester, ui);
    });
  });

  // ───────────────────────────── more gaps ─────────────────────────────

  // GAP-T9-3: the demo's "+ Add demo request" (btn_add_demo, plan RD-29a) is not in the new Requests root.
  testWidgets(
      'demo: "Add demo request" is on the Requests root only, never on the '
      'PIN tab or in History', (tester) async {
    demoRuntime.value = true;
    addTearDown(() => demoRuntime.value = false);
    final ui = await pumpShell(tester, window: cover);
    expect(byId('btn_add_demo'), findsOneWidget);

    await _openTab(tester, 'tab_pin');
    expect(byId('btn_add_demo'), findsNothing);

    await _openTab(tester, 'tab_vault');
    expect(byId('btn_add_demo'), findsOneWidget);
    ui.navigator.push(const HistoryPage());
    await tester.pump();
    await _settle(tester);
    expect(byId('btn_add_demo'), findsNothing);
    await finish(tester, ui);
  }, skip: true);

  for (final w in [phone, cover, stand]) {
    // GAP-T9-4: a tab change gives two selection haptics, the tab control's own and HomeShell._selectTab's; §3.8 gives one.
    testWidgets(
        '$w: choosing the PIN tab gives one selection haptic, choosing it '
        'again none', (tester) async {
      final haptics = _recordHaptics(tester);
      final ui = await pumpShell(tester, window: w);
      haptics.clear();
      await _openTab(tester, 'tab_pin');
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      haptics.clear();
      await _openTab(tester, 'tab_pin');
      expect(ui.nav.top, const PinRoot());
      expect(haptics, isEmpty);
      await finish(tester, ui);
    }, skip: true);
  }

  for (final w in [spread, ipadLandscape]) {
    // GAP-T9-5: on the PIN tab the spread's strip is painted `ground`; §4.3 and B44 make it `page`, like the right page it ends.
    testWidgets('$w: the strip keeps the page fill on the PIN tab',
        (tester) async {
      final ui = await pumpShell(tester, window: w);
      final strip = _geometry(tester).strip!;
      final page = _ds(tester).colors.page;
      expect(_fillOf(tester, strip), page, reason: 'on Requests');

      await _openTab(tester, 'tab_pin');
      expect(_fillOf(tester, strip), page, reason: 'on the tool list');
      await _openTool(tester, ui);
      expect(_fillOf(tester, strip), page, reason: 'on a tool page (B44)');
      await finish(tester, ui);
    }, skip: true);
  }
}
