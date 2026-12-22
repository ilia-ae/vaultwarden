// The narrow screens — every iPhone in portrait and the iPhone Duo's cover —
// must not move by a single pixel unless a change means to. This test
// guards the "Cover & Signal" screens (DESIGN.md) against a recorded
// baseline:
//
// * a layout signature: the global rect of every painting render object
//   (text with its string, decorations, clips, images, custom paint,
//   backdrop filters) in paint order — wrapper widgets that do not paint do
//   not count — plus the number of overflows;
// * a pixel hash of the whole screen.
//
// Every scene runs on a pinned clock (`requestClockProvider`) with fixed
// requests, history and words to type, so countdowns, "Today 09:40" and
// the date groups are the same on every run.
//
// Regenerate the baseline ONLY on purpose (a deliberate visual change on
// narrow screens, or a Flutter upgrade that changes rendering):
//   UPDATE_COMPACT_BASELINE=1 flutter test test/layout/compact_invariance_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/settings/settings_views.dart'
    show SettingsRootView;
import 'package:vault_approver/widgets/login_dialogs.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../ui/ui_harness.dart';

const _baselinePath = 'test/layout/compact_baseline.json';

/// The narrow screens: logical size, safe-area insets (pt) and, for the
/// Duo's cover, what its bridge reports.
const List<UiWindow> _screens = [
  // iPhone 18 Pro Max / Pro (Dynamic Island), iPhone SE (home button).
  UiWindow('440x956', Size(440, 956), EdgeInsets.only(top: 62, bottom: 34)),
  UiWindow('402x874', Size(402, 874), EdgeInsets.only(top: 62, bottom: 34)),
  UiWindow('375x667', Size(375, 667), EdgeInsets.only(top: 20)),
  // iPhone Duo cover: the 91 pt vertical system bar on the right.
  UiWindow(
    '466x678',
    Size(466, 678),
    EdgeInsets.only(right: 91, bottom: 21),
    DuoGeometry(
        verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
  ),
];

/// Locale, text scale and theme of a run.
typedef _Variant = ({
  String name,
  Locale locale,
  double textScale,
  Brightness brightness,
});

const List<_Variant> _variants = [
  (
    name: 'en-1.0-dark',
    locale: Locale('en'),
    textScale: 1.0,
    brightness: Brightness.dark
  ),
  (
    name: 'en-2.0-dark',
    locale: Locale('en'),
    textScale: 2.0,
    brightness: Brightness.dark
  ),
  (
    name: 'ar-1.0-dark',
    locale: Locale('ar'),
    textScale: 1.0,
    brightness: Brightness.dark
  ),
  (
    name: 'en-1.0-light',
    locale: Locale('en'),
    textScale: 1.0,
    brightness: Brightness.light
  ),
];

/// The pinned "now" of every scene (DESIGN.md §7: 9:41).
final DateTime _now = DateTime(2026, 3, 14, 9, 41);

/// Three waiting requests, as on the boards: a new IP, one seen before and
/// one about to expire.
List<AuthRequest> _requests() => [
      pendingRequest('r1',
          ip: '198.51.100.24',
          device: 'Firefox',
          left: const Duration(minutes: 4, seconds: 32),
          now: _now),
      pendingRequest('r2',
          left: const Duration(minutes: 3, seconds: 5), now: _now),
      pendingRequest('r3',
          ip: '192.0.2.50',
          device: 'Safari',
          left: const Duration(seconds: 48),
          now: _now),
    ];

/// Answered today, yesterday and last week; one denial, one expiry.
List<HistoryEntry> _history() => [
      answered('h1', ago: const Duration(minutes: 1), approved: false, now: _now),
      answered('h2',
          ip: '192.0.2.50',
          device: 'Safari',
          ago: const Duration(hours: 2),
          now: _now),
      answered('h3', ago: const Duration(days: 1, hours: 3), now: _now),
      answered('h4',
          device: 'Chrome Linux',
          ago: const Duration(days: 5),
          expired: true,
          now: _now),
    ];

/// A screen state to record: [home] replaces the shell (null = the shell),
/// [open] then drives it there, and [shows] proves it got there (in the
/// run's language).
typedef _Scene = ({
  String name,
  Widget? home,
  Future<void> Function(WidgetTester tester, Ui ui)? open,
  Finder Function(AppLocalizations l) shows,
});

final List<_Scene> _scenes = [
  (
    name: 'requests',
    home: null,
    open: null,
    shows: (_) => byId('request_row_2'),
  ),
  (
    name: 'history',
    home: null,
    open: (tester, ui) async {
      ui.navigator.push(const HistoryPage());
      await _settle(tester);
    },
    shows: (l) => find.text(l.histTitle),
  ),
  (
    name: 'pin',
    home: null,
    open: (tester, ui) async {
      await tapId(tester, 'tab_pin');
      await _settle(tester);
    },
    shows: (_) => byId('pin_tool_shift'),
  ),
  (
    name: 'lock',
    home: const UnlockShell(locked: true, child: LockSkeleton()),
    open: null,
    shows: (_) => byId('btn_unlock'),
  ),
  (
    name: 'loading',
    home: const AppLoadingScreen(),
    open: null,
    shows: (_) => find.byType(LockSkeleton),
  ),
  (
    name: 'storage-error',
    home: StorageErrorScreen(onRetry: () {}, onLogout: () async {}),
    open: null,
    shows: (_) => byId('btn_storage_retry'),
  ),
  (
    name: 'logout-sheet',
    home: null,
    open: (tester, ui) async {
      await tapId(tester, 'btn_open_settings');
      await _settle(tester);
      final list = find
          .descendant(
              of: find.byType(SettingsRootView),
              matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(byId('btn_logout'), 240,
          scrollable: list);
      await tester.pump(const Duration(milliseconds: 300));
      await tapId(tester, 'btn_logout');
      await _settle(tester);
    },
    shows: (_) => byId('btn_logout_confirm'),
  ),
  (
    name: 'two-step',
    home: const _TwoStepOpener(),
    open: null,
    shows: (_) => byId('twofactor_provider_0'),
  ),
];

/// Pushes the two-step method page the way Setup's login flow does.
class _TwoStepOpener extends StatefulWidget {
  const _TwoStepOpener();

  @override
  State<_TwoStepOpener> createState() => _TwoStepOpenerState();
}

class _TwoStepOpenerState extends State<_TwoStepOpener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showTwoFactorProviderPicker(
        context,
        choices: TwoFactorProvider.choices([0, 1, 3, 7]),
        obscuredEmail: 'd***@example.com',
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Pumps [scene] the way the app shows it: the signed-in shell (or the
/// scene's own home) in the app's theme and frame ([AppFrame]).
Future<Ui> _pumpScene(
    WidgetTester tester, UiWindow screen, _Scene scene, _Variant v) async {
  final ui = await pumpShell(
    tester,
    window: screen,
    requests: _requests(),
    history: _history(),
    words: const {'r1': 2, 'r2': 3, 'r3': 1},
    locale: v.locale,
    brightness: v.brightness,
    textScale: v.textScale,
    overrides: [requestClockProvider.overrideWithValue(() => _now)],
  );
  final home = scene.home;
  if (home != null) {
    await tester.pumpWidget(UncontrolledProviderScope(
      container: ui.c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: v.locale,
        themeMode:
            v.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (context, child) =>
            AppFrame(duoGeometry: ui.geometry, child: child!),
        home: home,
      ),
    ));
    await _settle(tester);
  }
  if (scene.open != null) await scene.open!(tester, ui);
  await tester.pump(const Duration(milliseconds: 500));
  return ui;
}

/// Render objects whose rect decides what is painted.
bool _paints(RenderObject o) =>
    o is RenderParagraph ||
    o is RenderDecoratedBox ||
    o is RenderPhysicalModel ||
    o is RenderPhysicalShape ||
    o is RenderCustomPaint ||
    o is RenderImage ||
    o is RenderEditable ||
    o is RenderClipRect ||
    o is RenderClipRRect ||
    o is RenderClipPath ||
    o is RenderBackdropFilter ||
    o is RenderOpacity;

String _fmt(double v) => v.toStringAsFixed(2);

/// The layout signature of everything on screen (see the file comment).
String _layoutSignature(WidgetTester tester) {
  final lines = <String>[];
  void visit(RenderObject o) {
    if (o is RenderBox && o.hasSize && _paints(o)) {
      final topLeft = o.localToGlobal(Offset.zero);
      final bottomRight = o.localToGlobal(o.size.bottomRight(Offset.zero));
      final text = o is RenderParagraph ? ' "${o.text.toPlainText()}"' : '';
      final type = o.runtimeType.toString().replaceAll(RegExp(r'<.*>'), '');
      lines.add('$type ${_fmt(topLeft.dx)},${_fmt(topLeft.dy)} '
          '${_fmt(bottomRight.dx)},${_fmt(bottomRight.dy)}$text');
    }
    o.visitChildren(visit);
  }

  for (final view in tester.binding.renderViews) {
    visit(view);
  }
  return lines.join('\n');
}

/// FNV-1a 64-bit, as hex: stable across runs, no package needed.
String _fnv(List<int> bytes) {
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  // Fold 8 bytes at a time into a 64-bit lane first: hashing a full-screen
  // RGBA buffer byte by byte in BigInt would take seconds.
  var lane = 0;
  final lanes = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    lane = (lane * 31 + bytes[i]) & 0x3fffffffffffff;
    if (i % 4096 == 4095) {
      lanes.add(lane);
      lane = 0;
    }
  }
  lanes.add(lane);
  for (final l in lanes) {
    hash = ((hash ^ BigInt.from(l)) * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

Future<String> _pixelHash(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return '${view.paintBounds.width.round()}x'
      '${view.paintBounds.height.round()}:${_fnv(bytes!)}';
}

void main() {
  final update = Platform.environment['UPDATE_COMPACT_BASELINE'] == '1';
  final file = File(_baselinePath);
  final Map<String, dynamic> baseline = update || !file.existsSync()
      ? <String, dynamic>{}
      : jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final recorded = <String, Map<String, String>>{};

  tearDownAll(() {
    if (!update) return;
    final sorted = Map.fromEntries(
        recorded.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
    file.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(sorted)}\n');
  });

  test('a baseline exists', () {
    expect(update || file.existsSync(), isTrue,
        reason: 'run once with UPDATE_COMPACT_BASELINE=1');
  });

  test('the baseline has exactly the recorded scenes', () {
    if (update) return;
    final keys = {
      for (final screen in _screens)
        for (final variant in _variants)
          for (final scene in _scenes)
            '${screen.name}/${variant.name}/${scene.name}',
    };
    expect(baseline.keys.toSet(), keys);
  });

  for (final screen in _screens) {
    for (final variant in _variants) {
      for (final scene in _scenes) {
        final key = '${screen.name}/${variant.name}/${scene.name}';
        testWidgets('unchanged on a narrow screen: $key', (tester) async {
          // An overflow is part of the recorded state, not a failure here:
          // its count is in the signature (none when this was recorded).
          final overflows = <String>[];
          final reportError = FlutterError.onError;
          FlutterError.onError = (details) {
            if (details.exceptionAsString().contains('overflowed')) {
              overflows.add(details.exceptionAsString().split('\n').first);
            } else {
              reportError!(details);
            }
          };
          late final Ui ui;
          late final String layout;
          try {
            ui = await _pumpScene(tester, screen, scene, variant);
            layout = '${_layoutSignature(tester)}\n'
                'overflows: ${overflows.length}';
          } finally {
            FlutterError.onError = reportError;
          }
          expect(tester.takeException(), isNull);
          expect(scene.shows(lookupAppLocalizations(variant.locale)),
              findsWidgets,
              reason: '$key does not show its scene');
          final entry = <String, String>{
            'layout': _fnv(utf8.encode(layout)),
            'pixels': await _pixelHash(tester),
          };
          // Unmount inside the test: the shell's timers end with it.
          await finish(tester, ui);
          if (update) {
            recorded[key] = entry;
            return;
          }
          final expected = baseline[key] as Map<String, dynamic>?;
          expect(expected, isNotNull, reason: 'no baseline for $key');
          expect(entry['layout'], expected!['layout'],
              reason: 'layout changed on $key:\n$layout');
          expect(entry['pixels'], expected['pixels'],
              reason: 'pixels changed on $key');
        });
      }
    }
  }
}
