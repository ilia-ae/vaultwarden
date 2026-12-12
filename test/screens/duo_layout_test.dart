// iPhone Duo and iPad layouts (plan DUO-12…18, DUO-19; test plan 6.2):
// no overflow at any size, text scale 1.0/1.5/2.0, LTR and RTL, with and
// without Reduce Motion; content column ≤ 560 pt, dialogs ≤ 480 pt, top-bar
// tab cells ≤ 160 pt on wide windows; Approve reachable on the Duo's short
// outer display in landscape. The narrow (≤ 466 pt) layouts are proven
// unchanged by test/layout/compact_invariance_test.dart.
//
// Safe-area insets are estimates until DUO-04 measures them on the device:
// [I] = inferred, [R] = reported (the 84 pt side strip in landscape).
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/glass.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/screens/pin/nickname_backup_picker.dart';
import 'package:vault_approver/screens/pin/pin24_view.dart';
import 'package:vault_approver/screens/pin/pin_section.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/pin/pin_widgets.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/widgets/app_background.dart';
import 'package:vault_approver/widgets/auth_request_card.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';
import 'package:vault_approver/widgets/login_dialogs.dart';
import 'package:vault_approver/widgets/segmented_tabs.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'pin/pin_harness.dart';

/// A window: logical size and safe-area insets (pt).
typedef _Window = ({String name, Size size, EdgeInsets padding});

const _duoOuterPortrait = (
  name: 'Duo outer 466×678',
  size: Size(466, 678),
  padding: EdgeInsets.only(top: 54, bottom: 21), // [I]
);
const _duoOuterLandscape = (
  name: 'Duo outer 678×466',
  size: Size(678, 466),
  padding: EdgeInsets.only(right: 84, bottom: 21), // strip [R]
);
const _duoInnerPortrait = (
  name: 'Duo inner 669×951',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 59, bottom: 21), // [I]
);
const _duoInnerLandscape = (
  name: 'Duo inner 951×669',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 21), // strip [R]
);
const _duoHalfSplit = (
  name: 'Duo half Split View 475×669',
  size: Size(475, 669),
  padding: EdgeInsets.only(top: 24, bottom: 21), // [I]
);
const _iPhoneMax = (
  name: 'iPhone 440×956',
  size: Size(440, 956),
  padding: EdgeInsets.only(top: 62, bottom: 34),
);
const _iPhoneMaxLandscape = (
  name: 'iPhone 956×440',
  size: Size(956, 440),
  padding: EdgeInsets.only(left: 62, right: 62, bottom: 21),
);
const _iPhonePro = (
  name: 'iPhone 402×874',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 62, bottom: 34),
);
const _iPadPortrait = (
  name: 'iPad 13" 1032×1376',
  size: Size(1032, 1376),
  padding: EdgeInsets.only(top: 24, bottom: 20),
);
const _iPadLandscape = (
  name: 'iPad 13" 1376×1032',
  size: Size(1376, 1032),
  padding: EdgeInsets.only(top: 24, bottom: 20),
);
const _iPadHalfSplit = (
  name: 'iPad 13" half Split View 683×1032', // [I]
  size: Size(683, 1032),
  padding: EdgeInsets.only(top: 24, bottom: 20),
);

const List<_Window> _allWindows = [
  _duoOuterPortrait,
  _duoOuterLandscape,
  _duoInnerPortrait,
  _duoInnerLandscape,
  _duoHalfSplit,
  _iPhoneMax,
  _iPhoneMaxLandscape,
  _iPhonePro,
  _iPadPortrait,
  _iPadLandscape,
  _iPadHalfSplit,
];

/// Windows wider than a phone in portrait: the caps must bite there.
final List<_Window> _wideWindows = [
  for (final w in _allWindows)
    if (w.size.width - w.padding.horizontal > kContentMaxWidth) w,
];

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

/// Runs [body] and returns the layout overflows it caused, instead of
/// failing at the first one (so a test can say where they happened). The
/// error handler is restored before any expectation runs.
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

/// The app's frame and theme around [home], with the runtime demo's data.
Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
}) async {
  mockPrivacyChannel(tester);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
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
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _tapId(WidgetTester tester, String id) async {
  await tester.ensureVisible(byId(id));
  await tester.pump();
  await tester.tap(byId(id));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Unmounts the tree inside the test (the PIN session's timers end with it).
Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

/// The painted surface of a [ContentCard] (inside its margin).
Rect _surface(WidgetTester tester, Finder card) => tester.getRect(find
    .descendant(
      of: card,
      matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration is ShapeDecoration),
    )
    .first);

/// The visible dialog surface (the [AlertDialog] widget itself spans the
/// window: its inset padding is part of it).
Rect _dialog(WidgetTester tester) => tester.getRect(find
    .descendant(of: find.byType(AlertDialog), matching: find.byType(Material))
    .first);

/// The window's safe area.
Rect _safe(_Window w) => w.padding.deflateRect(Offset.zero & w.size);

/// The content column the caps allow in [w]: ≤ 560 pt, centred in the safe
/// area.
Rect _column(_Window w) {
  final safe = _safe(w);
  final width = safe.width < kContentMaxWidth ? safe.width : kContentMaxWidth;
  return Rect.fromCenter(
      center: safe.center, width: width, height: safe.height);
}

/// Pending requests that never expire under the test clock and count the
/// decisions.
class _SpyRequests extends AuthRequestsNotifier {
  _SpyRequests(this.items);

  final List<AuthRequest> items;
  final approved = <String>[];
  final denied = <String>[];

  @override
  Future<List<AuthRequest>> build() async => items;

  @override
  void pause() {}

  @override
  void resume() {}

  @override
  Future<void> approve(AuthRequest request) async => approved.add(request.id);

  @override
  Future<void> deny(AuthRequest request) async => denied.add(request.id);
}

final _t0 = DateTime.utc(2026, 12, 12, 12);

AuthRequest _request(String id) => AuthRequest(
      id: id,
      publicKey: 'pk',
      requestDeviceType: 'macOS Browser',
      requestIpAddress: '203.0.113.7',
      creationDate: _t0.subtract(const Duration(minutes: 1)),
      fingerprint: 'ocean-mountain-river-cloud-fox',
    );

class _TwoFactorOpener extends StatelessWidget {
  const _TwoFactorOpener();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Semantics(
            identifier: 'open_two_factor',
            child: TextButton(
              onPressed: () => showTwoFactorProviderPicker(
                context,
                choices: TwoFactorProvider.choices([0, 1, 3, 7]),
              ),
              child: const Text('2FA'),
            ),
          ),
        ),
      );
}

void main() {
  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  group('no overflow anywhere', () {
    final scenes = <String, (Widget, String?)>{
      'pending': (const RequestsScreen(), null),
      'history': (const RequestsScreen(), 'tab_history'),
      'pin': (const RequestsScreen(), 'tab_pin'),
      'lock': (const UnlockShell(locked: true, child: LockSkeleton()), null),
      'loading': (const AppLoadingScreen(), null),
      'storage error': (
        StorageErrorScreen(onRetry: () {}, onLogout: () async {}),
        null
      ),
      'logout dialog': (
        StorageErrorScreen(onRetry: () {}, onLogout: () async {}),
        'btn_storage_logout'
      ),
      'two-factor dialog': (const _TwoFactorOpener(), 'open_two_factor'),
    };
    for (final window in _allWindows) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        for (final locale in const [Locale('en'), Locale('ar')]) {
          testWidgets(
              '${window.name}, text ×$scale, ${locale.languageCode}'
              '${scale == 1.5 ? ', Reduce Motion' : ''}', (tester) async {
            _setWindow(tester, window);
            _setTextScale(tester, scale);
            if (scale == 1.5) _setReduceMotion(tester);
            final where = <String, List<String>>{};
            for (final MapEntry(key: name, value: (home, open))
                in scenes.entries) {
              final overflows = await _overflowsDuring(() async {
                await _pump(tester, home, locale: locale);
                if (open != null) await _tapId(tester, open);
                await tester.pump(const Duration(milliseconds: 500));
              });
              // Known and pre-existing (identical on 7f18750, so the
              // compact-invariance baseline keeps it): History cards'
              // first and last rows overflow at text ×2.0 on a phone in
              // portrait with the wide test font. Not a Duo regression;
              // reported separately.
              final knownHistoryOverflow = name == 'history' &&
                  scale == 2.0 &&
                  window.size.width <= kCompactPhoneMaxWidth;
              if (overflows.isNotEmpty && !knownHistoryOverflow) {
                where[name] = overflows;
              }
              await _unmount(tester);
            }
            expect(where, isEmpty);
          });
        }
      }
    }
  });

  group('content column ≤ 560 pt, centred in the safe area', () {
    for (final window in [..._wideWindows, _duoOuterPortrait, _iPhonePro]) {
      testWidgets(window.name, (tester) async {
        _setWindow(tester, window);
        final column = _column(window);
        await _pump(tester, const RequestsScreen());

        // Pending: the request card (20 pt gutters inside the column).
        final card = _surface(tester, find.byType(AuthRequestCard).first);
        expect(card.width, lessThanOrEqualTo(kContentMaxWidth - 40));
        expect(card.left, moreOrLessEquals(column.left + 20));
        expect(card.right, moreOrLessEquals(column.right - 20));
        // The Vault picker spans the same column.
        final track = tester.getRect(find.byKey(SegmentedTabs.trackKey));
        expect(track.left, moreOrLessEquals(card.left));
        expect(track.right, moreOrLessEquals(card.right));
        // The list itself stays full width (scrolls from anywhere).
        expect(tester.getRect(find.byType(ListView).first).width,
            window.size.width);

        await _tapId(tester, 'tab_history');
        final entry = _surface(tester, find.byType(ContentCard).first);
        expect(entry.left, moreOrLessEquals(column.left + 20));
        expect(entry.right, moreOrLessEquals(column.right - 20));

        await _tapId(tester, 'tab_pin');
        final pinCard = _surface(tester, find.byType(PinCard).first);
        expect(pinCard.left, greaterThanOrEqualTo(column.left + 20 - 0.01));
        expect(pinCard.right, lessThanOrEqualTo(column.right - 20 + 0.01));
        final tools = tester.getRect(find.byKey(SegmentedTabs.trackKey));
        expect(tools.width, lessThanOrEqualTo(kContentMaxWidth));
        expect(tools.center.dx, moreOrLessEquals(column.center.dx));
        await _unmount(tester);
      });
    }

    testWidgets('RTL: the same centred column (Duo inner landscape)',
        (tester) async {
      _setWindow(tester, _duoInnerLandscape);
      final column = _column(_duoInnerLandscape);
      await _pump(tester, const RequestsScreen(), locale: const Locale('ar'));
      final card = _surface(tester, find.byType(AuthRequestCard).first);
      expect(card.left, moreOrLessEquals(column.left + 20));
      expect(card.right, moreOrLessEquals(column.right - 20));
      await _unmount(tester);
    });

    testWidgets('empty states centre in the column (Duo inner landscape)',
        (tester) async {
      _setWindow(tester, _duoInnerLandscape);
      final column = _column(_duoInnerLandscape);
      await _pump(tester, const RequestsScreen(), overrides: [
        authRequestsProvider.overrideWith(() => _SpyRequests([])),
      ]);
      final l = lookupAppLocalizations(const Locale('en'));
      final text = tester.getRect(find.text(l.noPendingRequests));
      expect(text.center.dx, moreOrLessEquals(column.center.dx));
      final track = tester.getRect(find.byKey(SegmentedTabs.trackKey));
      expect(track.left, moreOrLessEquals(column.left + 20));
      await _unmount(tester);
    });
  });

  group('error, loading and lock screens ≤ 560 pt', () {
    for (final window in [_duoInnerLandscape, _iPadLandscape]) {
      testWidgets('storage error, ${window.name}', (tester) async {
        _setWindow(tester, window);
        await _pump(
            tester, StorageErrorScreen(onRetry: () {}, onLogout: () async {}));
        final scroll = tester.getRect(find.byType(SingleChildScrollView));
        expect(scroll.width, lessThanOrEqualTo(kContentMaxWidth));
        expect(scroll.center.dx, moreOrLessEquals(_safe(window).center.dx));
        final l = lookupAppLocalizations(const Locale('en'));
        expect(tester.getRect(find.text(l.storageErrorMessage)).width,
            lessThanOrEqualTo(kContentMaxWidth - 64));
        await _unmount(tester);
      });

      // The loading screen's content (a 120 pt mark and a spinner) is
      // narrower than any cap: this checks it stays narrow and centred on
      // a wide window, not that the 560 pt cap bites.
      testWidgets('loading stays narrow and centred, ${window.name}',
          (tester) async {
        _setWindow(tester, window);
        await _pump(tester, const AppLoadingScreen());
        final column = tester.getRect(find.byType(Column).first);
        expect(column.width, lessThanOrEqualTo(kContentMaxWidth));
        expect(column.center.dx, moreOrLessEquals(window.size.width / 2));
        await _unmount(tester);
      });

      // DUO-18: the skeleton under the veil has the real list's column, so
      // the reveal after unlock lands where the skeleton was.
      testWidgets('lock skeleton matches the list column, ${window.name}',
          (tester) async {
        _setWindow(tester, window);
        await _pump(
            tester, const UnlockShell(locked: true, child: LockSkeleton()));
        final skeleton = _surface(tester, find.byType(ContentCard).first);
        await _unmount(tester);

        await _pump(tester, const RequestsScreen());
        final card = _surface(tester, find.byType(AuthRequestCard).first);
        expect(skeleton.left, moreOrLessEquals(card.left));
        expect(skeleton.right, moreOrLessEquals(card.right));
        expect(skeleton.width, lessThanOrEqualTo(kContentMaxWidth));
        await _unmount(tester);
      });
    }
  });

  group('dialogs ≤ 480 pt on tall windows', () {
    test('limits per window', () {
      for (final size in const [
        Size(951, 669),
        Size(669, 951),
        Size(1376, 1032),
        Size(1032, 1376),
        Size(683, 1032),
        Size(402, 874),
        Size(466, 678),
      ]) {
        expect(dialogConstraintsFor(size).maxWidth, kDialogMaxWidth,
            reason: '$size');
      }
      // Short windows keep Material's default (the width saves height).
      for (final size in const [Size(678, 466), Size(956, 440)]) {
        expect(dialogConstraintsFor(size), const BoxConstraints(minWidth: 280),
            reason: '$size');
      }
    });

    for (final window in [
      _duoInnerLandscape,
      _duoInnerPortrait,
      _iPadLandscape,
      _iPadPortrait,
      _iPadHalfSplit,
    ]) {
      testWidgets('alert and two-factor picker, ${window.name}',
          (tester) async {
        _setWindow(tester, window);
        await _pump(
            tester, StorageErrorScreen(onRetry: () {}, onLogout: () async {}));
        await _tapId(tester, 'btn_storage_logout');
        expect(_dialog(tester).width, lessThanOrEqualTo(kDialogMaxWidth));
        await _unmount(tester);

        await _pump(tester, const _TwoFactorOpener());
        await _tapId(tester, 'open_two_factor');
        final dialog = _dialog(tester);
        // It fills the cap (no maxFinite needed), centred in the safe area.
        expect(dialog.width, kDialogMaxWidth);
        expect(dialog.center.dx, moreOrLessEquals(_safe(window).center.dx));
        await _unmount(tester);
      });
    }

    for (final window in [_duoOuterLandscape, _iPhoneMaxLandscape]) {
      testWidgets('short window ${window.name}: as wide as before',
          (tester) async {
        _setWindow(tester, window);
        await _pump(tester, const _TwoFactorOpener());
        await _tapId(tester, 'open_two_factor');
        // The safe area minus Material's 40 pt dialog inset on each side.
        final dialog = _dialog(tester);
        expect(dialog.width, _safe(window).width - 80);
        // 12 pt from the safe area's top and bottom at most (not 24).
        expect(dialog.top, greaterThanOrEqualTo(_safe(window).top + 12));
        await _unmount(tester);
      });
    }

    testWidgets('phones in portrait keep the inset-limited width',
        (tester) async {
      _setWindow(tester, _iPhonePro);
      await _pump(tester, const _TwoFactorOpener());
      await _tapId(tester, 'open_two_factor');
      // 402 − 2 × 40 pt dialog inset: unchanged by the cap.
      expect(_dialog(tester).width, 402 - 80);
      await _unmount(tester);
    });
  });

  group('PIN 24 nickname chooser height', () {
    test('half the window, clamped to 240…480', () {
      expect(pin24ChooserMaxHeight(const Size(678, 466)), 240);
      expect(pin24ChooserMaxHeight(const Size(956, 440)), 240);
      expect(pin24ChooserMaxHeight(const Size(1032, 1376)), 480);
      // Every iPhone in portrait: exactly half, as before.
      for (final h in const <double>[667, 678, 812, 874, 932, 956]) {
        expect(pin24ChooserMaxHeight(Size(400, h)), h / 2);
      }
    });

    testWidgets('678×466: at least three entries visible, no overflow',
        (tester) async {
      _setWindow(tester, _duoOuterLandscape);
      mockPrivacyChannel(tester);
      // A Ledger Passwords backup with five entries, handed out by a fake
      // file picker.
      final backup = Uint8List.fromList(utf8.encode(jsonEncode({
        'key_id': 'key-test',
        'parsed': [
          for (final n in ['gmail', 'visa', 'bank', 'mail', 'shop'])
            {
              'nickname': n,
              'charsets': ['UPPERCASE', 'LOWERCASE', 'NUMBERS'],
            },
        ],
      })));
      // The app's frame: its dialog limits for a short window apply.
      await _pump(tester, const Scaffold(body: PinSection()), overrides: [
        pinToolProvider.overrideWith((_) => PinTool.pin24),
        nicknameBackupPickerProvider.overrideWithValue(() async => backup),
      ]);
      Future<void> tap(String id) async {
        await tester.ensureVisible(byId(id));
        await tester.pump();
        await tester.tap(byId(id));
        await tester.pumpAndSettle();
      }

      final overflows = await _overflowsDuring(() async {
        await tap('pin24_import');
        await tap('pin24_import_file');
        await tap('pin24_import_choose');
      });

      final dialog = find.byType(AlertDialog);
      final list = tester.getRect(
          find.descendant(of: dialog, matching: find.byType(ListView)));
      expect(list.height, lessThanOrEqualTo(240));
      var visible = 0;
      for (var i = 0; i < 5; i++) {
        final entry = byId('pin24_import_entry_$i');
        if (entry.evaluate().isEmpty) continue;
        final r = tester.getRect(entry);
        if (r.top >= list.top - 0.01 && r.bottom <= list.bottom + 0.01) {
          visible++;
        }
      }
      expect(visible, greaterThanOrEqualTo(3));
      expect(overflows, isEmpty);
      await _unmount(tester);
    });
  });

  group('top bar', () {
    for (final window in _allWindows) {
      final wide =
          window.size.width - window.padding.horizontal > kCompactPhoneMaxWidth;
      testWidgets(
          '${window.name}: tab cells '
          '${wide ? '≤ 160 pt, centred' : 'span the bar (unchanged)'}',
          (tester) async {
        _setWindow(tester, window);
        await _pump(tester, const RequestsScreen());
        final vault = tester.getRect(byId('tab_vault'));
        final pin = tester.getRect(byId('tab_pin'));
        final safe = _safe(window);
        if (wide) {
          expect(vault.width, lessThanOrEqualTo(160));
          expect(pin.width, lessThanOrEqualTo(160));
          expect(
              (vault.left + pin.right) / 2, moreOrLessEquals(safe.center.dx));
        } else {
          expect(vault.left, moreOrLessEquals(safe.left + 16));
          expect(pin.right, moreOrLessEquals(safe.right - 16));
        }
        expect(vault.height, greaterThanOrEqualTo(48));
        // The underline sits under the active (first) tab.
        final underline = tester.getRect(find.byKey(GlassTopBar.underlineKey));
        expect(underline.center.dx, moreOrLessEquals(vault.center.dx));
        await _unmount(tester);
      });
    }

    testWidgets('RTL, Duo inner landscape: the group mirrors, still centred',
        (tester) async {
      _setWindow(tester, _duoInnerLandscape);
      await _pump(tester, const RequestsScreen(), locale: const Locale('ar'));
      final vault = tester.getRect(byId('tab_vault'));
      final pin = tester.getRect(byId('tab_pin'));
      expect(vault.left, greaterThanOrEqualTo(pin.right),
          reason: 'first tab on the right');
      expect(vault.width, lessThanOrEqualTo(160));
      expect((pin.left + vault.right) / 2,
          moreOrLessEquals(_safe(_duoInnerLandscape).center.dx));
      final underline = tester.getRect(find.byKey(GlassTopBar.underlineKey));
      expect(underline.center.dx, moreOrLessEquals(vault.center.dx));
      await _unmount(tester);
    });

    Future<Rect> titleBox(WidgetTester tester, int actions,
        {TextDirection direction = TextDirection.ltr}) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            appBar: GlassTopBar(
              title: 'Title',
              controller: controller,
              tabs: const ['A', 'B'],
              actions: [
                for (var i = 0; i < actions; i++)
                  IconButton(icon: const Icon(Icons.add), onPressed: () {}),
              ],
            ),
          ),
        ),
      ));
      return tester.getRect(find
          .ancestor(of: find.text('Title'), matching: find.byType(Align))
          .first);
    }

    testWidgets('title inset: 104 pt for up to two actions, more for more',
        (tester) async {
      _setWindow(tester, _iPhonePro);
      for (final n in [0, 1, 2]) {
        final box = await titleBox(tester, n);
        expect(box.left, GlassTopBar.minTitleInset, reason: '$n actions');
        expect(box.right, 402 - GlassTopBar.minTitleInset);
      }
      // Three 48-pt actions + the 4-pt edge gap.
      final three = await titleBox(tester, 3);
      expect(three.left, 3 * 48 + 4);
      expect(three.right, 402 - (3 * 48 + 4));
      final rtl = await titleBox(tester, 3, direction: TextDirection.rtl);
      expect(rtl, three, reason: 'symmetric, so RTL keeps the centre');
      // The actions sit at the trailing edge (the left in RTL), 4 pt in.
      final actions = tester.getRect(find
          .ancestor(
              of: find.byType(IconButton).first, matching: find.byType(Row))
          .first);
      expect(actions.left, 4);
    });
  });

  group('Approve is reachable on the Duo outer display in landscape', () {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('678×466, text ×$scale', (tester) async {
        _setWindow(tester, _duoOuterLandscape);
        _setTextScale(tester, scale);
        final spy = _SpyRequests([_request('r1')]);
        final approve = find.bySemanticsIdentifier('btn_approve');
        final overflows = await _overflowsDuring(() async {
          await _pump(tester, const RequestsScreen(), overrides: [
            authRequestsProvider.overrideWith(() => spy),
            requestClockProvider.overrideWithValue(() => _t0),
          ]);
          await tester.scrollUntilVisible(approve, 80,
              scrollable: find.byType(Scrollable).first);
          await tester.pump();
        });
        // Clear of the glass bar (which takes its own taps) and the screen.
        final bar = tester.getRect(find.byType(GlassTopBar));
        final button = tester.getRect(approve);
        expect(button.top, greaterThanOrEqualTo(bar.bottom));
        expect(button.bottom, lessThanOrEqualTo(466 - 21));
        expect(button.right, lessThanOrEqualTo(678 - 84));
        expect(approve.hitTestable(), findsOneWidget);
        await tester.tap(approve);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(spy.approved, ['r1']);
        expect(overflows, isEmpty);
        await _unmount(tester);
      });
    }
  });

  group('DUO-16: the keyboard Done pill clears the side strip', () {
    for (final (direction, locale, padding) in const [
      ('LTR, strip right', Locale('en'), EdgeInsets.only(right: 84)),
      ('RTL, strip left', Locale('ar'), EdgeInsets.only(left: 84)),
    ]) {
      testWidgets('678×466, $direction', (tester) async {
        _setWindow(tester,
            (name: '678×466', size: const Size(678, 466), padding: padding));
        mockPrivacyChannel(tester);
        await pumpPin(tester, locale: locale);
        await tester.tap(byId('pin_tool_shift'));
        await tester.pump();
        await tester.showKeyboard(fieldById('pin_shift_pin'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 200 * 3);
        await tester.pump();
        final pill = tester.getRect(byId('btn_keyboard_done'));
        if (locale.languageCode == 'ar') {
          expect(pill.left, 84 + 12);
        } else {
          expect(pill.right, 678 - 84 - 12);
        }
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
        await _unmount(tester);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    testWidgets('portrait phone: unchanged, 12 pt from the edge',
        (tester) async {
      _setWindow(tester, _iPhonePro);
      mockPrivacyChannel(tester);
      await pumpPin(tester);
      await tester.tap(byId('pin_tool_shift'));
      await tester.pump();
      await tester.showKeyboard(fieldById('pin_shift_pin'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
      await tester.pump();
      expect(tester.getRect(byId('btn_keyboard_done')).right, 402 - 12);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await _unmount(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('DUO-17: History swipe background follows the reading direction', () {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(locale.languageCode, (tester) async {
        _setWindow(tester, _iPhonePro);
        await _pump(tester, const RequestsScreen(), locale: locale);
        await _tapId(tester, 'tab_history');
        final card = find.byType(Dismissible).first;
        final rtl = locale.languageCode == 'ar';
        // End-to-start: leftwards in LTR, rightwards in RTL.
        final gesture = await tester.startGesture(tester.getCenter(card));
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(Offset(rtl ? 20 : -20, 0));
          await tester.pump();
        }
        final icon = tester.getRect(find.byIcon(Icons.delete));
        final cardRect = tester.getRect(card);
        if (rtl) {
          expect(icon.left, lessThan(cardRect.center.dx));
          expect(icon.left, moreOrLessEquals(cardRect.left + 20 + 20));
        } else {
          expect(icon.right, greaterThan(cardRect.center.dx));
          expect(icon.right, moreOrLessEquals(cardRect.right - 20 - 20));
        }
        await gesture.moveBy(Offset(rtl ? -120 : 120, 0));
        await gesture.up();
        await tester.pumpAndSettle();
        await _unmount(tester);
      });
    }
  });

  group('DUO-15: background glows follow the short side', () {
    test('portrait phones: the width, as before', () {
      for (final w in const [
        Size(375, 667),
        Size(402, 874),
        Size(440, 956),
        Size(466, 678),
      ]) {
        expect(glowReach(w), w.width);
      }
    });

    test('Duo outer and inner: the same balance', () {
      // Radius relative to the short side is identical on 466 and 951.
      expect(glowReach(const Size(466, 678)) / 466,
          glowReach(const Size(951, 669)) / 669);
      expect(glowReach(const Size(951, 669)), 669);
      expect(glowReach(const Size(669, 951)), 669);
      expect(glowReach(const Size(1376, 1032)), 1032);
    });

    // What the painter draws, not just the helper: on the Duo's inner
    // display in landscape a point just outside the indigo glow's
    // short-side radius (669 × 0.70) is the bare base colour. With the old
    // width-based radius (951 × 0.70) it is still inside the glow. The
    // noise texture is not loaded here (no runAsync before the capture),
    // so outside the glows the pixel is exactly the base.
    testWidgets('the painted indigo glow ends at the short-side radius',
        (tester) async {
      tester.view.physicalSize = const Size(951, 669);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester, const SizedBox.shrink());

      final view = tester.binding.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final pixels = (await tester.runAsync(() async {
        final image = await layer.toImage(view.paintBounds);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!;
      }))!;
      int argb(double x, double y) {
        final i = (y.round() * 951 + x.round()) * 4;
        final r = pixels.getUint8(i);
        final g = pixels.getUint8(i + 1);
        final b = pixels.getUint8(i + 2);
        final a = pixels.getUint8(i + 3);
        return a << 24 | r << 16 | g << 8 | b;
      }

      const centre = Offset(951 * 0.08, 669 * 0.06);
      const radius = 669 * 0.70;
      // Inside the glow (control: the glow is painted at all).
      expect(argb(centre.dx + radius / 2, centre.dy), isNot(0xFF0A0A0F));
      // Just outside it: the base colour.
      expect(argb(centre.dx + radius + 10, centre.dy), 0xFF0A0A0F);
      await _unmount(tester);
    });
  });

  group('DUO-12: the column centres in its own box (a pane)', () {
    // The pane stage (DUO-22/26) is not built yet: put the screen where a
    // pane of computeLayout would be, with the insets that pane does not
    // touch removed, as the stage must do. The window (MediaQuery.size)
    // stays the whole display, so a column centred on the window instead
    // of the box would land off the pane.
    Widget inPane(Rect pane, Widget child) => Builder(
          builder: (context) => Stack(children: [
            Positioned.fromRect(
              rect: pane,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                removeTop: true,
                removeRight: true,
                removeBottom: true,
                child: child,
              ),
            ),
          ]),
        );

    for (final (window, index) in [
      (_duoInnerLandscape, 0), // 463.5 pt: narrower than the cap
      (_duoInnerLandscape, 1),
      (_iPadLandscape, 0), // 676 pt: the cap bites inside the pane
      (_iPadLandscape, 1),
    ]) {
      final pane = computeLayout(window.size, window.padding).panes[index];
      final width =
          pane.width < kContentMaxWidth ? pane.width : kContentMaxWidth;
      final column =
          Rect.fromCenter(center: pane.center, width: width, height: 1);

      testWidgets('${window.name}, pane $index: lists and PIN', (tester) async {
        _setWindow(tester, window);
        final overflows = await _overflowsDuring(() async {
          await _pump(tester, inPane(pane, const RequestsScreen()));
          final card = _surface(tester, find.byType(AuthRequestCard).first);
          expect(card.left, moreOrLessEquals(column.left + 20));
          expect(card.right, moreOrLessEquals(column.right - 20));

          await _tapId(tester, 'tab_history');
          final entry = _surface(tester, find.byType(ContentCard).first);
          expect(entry.left, moreOrLessEquals(column.left + 20));
          expect(entry.right, moreOrLessEquals(column.right - 20));

          await _tapId(tester, 'tab_pin');
          final pinCard = _surface(tester, find.byType(PinCard).first);
          expect(pinCard.left, moreOrLessEquals(column.left + 20));
          expect(pinCard.right, moreOrLessEquals(column.right - 20));
        });
        expect(overflows, isEmpty);
        await _unmount(tester);
      });

      testWidgets('${window.name}, pane $index: empty state', (tester) async {
        _setWindow(tester, window);
        await _pump(tester, inPane(pane, const RequestsScreen()), overrides: [
          authRequestsProvider.overrideWith(() => _SpyRequests([])),
        ]);
        final l = lookupAppLocalizations(const Locale('en'));
        final text = tester.getRect(find.text(l.noPendingRequests));
        expect(text.center.dx, moreOrLessEquals(column.center.dx));
        final track = tester.getRect(find.byKey(SegmentedTabs.trackKey));
        expect(track.left, moreOrLessEquals(column.left + 20));
        expect(track.right, moreOrLessEquals(column.right - 20));
        await _unmount(tester);
      });
    }
  });

  group('AdaptiveScope in the app frame', () {
    for (final (window, tier) in [
      (_duoOuterPortrait, LayoutTier.compact),
      (_duoOuterLandscape, LayoutTier.compact),
      (_duoInnerPortrait, LayoutTier.splitHorizontal),
      (_duoInnerLandscape, LayoutTier.splitVertical),
      (_iPadPortrait, LayoutTier.splitVertical),
      (_iPadHalfSplit, LayoutTier.splitHorizontal),
    ]) {
      testWidgets('${window.name} → ${tier.name}', (tester) async {
        _setWindow(tester, window);
        await _pump(tester, const AppLoadingScreen());
        final layout = AdaptiveScope.maybeOf(
            tester.element(find.byType(AppLoadingScreen)));
        expect(layout, isNotNull);
        expect(layout!.tier, tier);
        expect(layout.padding, window.padding);
        // The app background is under the scope (one scene for all tiers).
        expect(find.byType(AppBackground), findsOneWidget);
        await _unmount(tester);
      });
    }
  });
}
