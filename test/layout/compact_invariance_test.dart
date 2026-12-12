// The iPhone Duo work (plan DUO-11…18) adds width caps and a layout tier
// for wide screens. Hard invariant: on screens up to 466 pt wide — every
// iPhone in portrait and the Duo's outer display — nothing moves by a single
// pixel. This test proves it against a baseline recorded on the code BEFORE
// those changes (7f18750):
//
// * a layout signature: the global rect of every painting render object
//   (text with its string, decorations, clips, images, custom paint, glass)
//   in paint order — wrapper widgets that do not paint do not count;
// * a pixel hash of the whole screen, where the screen does not depend on
//   the wall clock (the pending card's countdown ring does).
//
// Regenerate the baseline ONLY on purpose (a deliberate visual change on
// narrow screens):
//   UPDATE_COMPACT_BASELINE=1 flutter test test/layout/compact_invariance_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/screens/requests_screen.dart';
import 'package:vault_approver/widgets/login_dialogs.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../screens/pin/pin_harness.dart';

const _baselinePath = 'test/layout/compact_baseline.json';

/// A narrow screen: logical size and safe-area insets (pt).
typedef _Screen = ({String name, Size size, EdgeInsets padding});

const List<_Screen> _screens = [
  // iPhone 18 Pro Max / Pro (Dynamic Island), iPhone SE (home button).
  (
    name: '440x956',
    size: Size(440, 956),
    padding: EdgeInsets.only(top: 62, bottom: 34)
  ),
  (
    name: '402x874',
    size: Size(402, 874),
    padding: EdgeInsets.only(top: 62, bottom: 34)
  ),
  (
    name: '375x667',
    size: Size(375, 667),
    padding: EdgeInsets.only(top: 20),
  ),
  // iPhone Duo outer display, portrait (insets [I] until DUO-04 measures).
  (
    name: '466x678',
    size: Size(466, 678),
    padding: EdgeInsets.only(top: 54, bottom: 21)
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

/// A screen state to record; [clockFree] = its pixels do not depend on the
/// wall clock, so they are hashed too.
typedef _Scene = ({
  String name,
  bool clockFree,
  Widget home,
  Future<void> Function(WidgetTester tester)? open,
});

final List<_Scene> _scenes = [
  (name: 'pending', clockFree: false, home: const RequestsScreen(), open: null),
  (
    name: 'history',
    clockFree: true,
    home: const RequestsScreen(),
    open: (tester) => _tapId(tester, 'tab_history'),
  ),
  (
    name: 'pin',
    clockFree: true,
    home: const RequestsScreen(),
    open: (tester) => _tapId(tester, 'tab_pin'),
  ),
  (
    name: 'lock',
    clockFree: true,
    home: const UnlockShell(locked: true, child: LockSkeleton()),
    open: null,
  ),
  (
    name: 'loading',
    clockFree: true,
    home: const AppLoadingScreen(),
    open: null
  ),
  (
    name: 'storage-error',
    clockFree: true,
    home: StorageErrorScreen(onRetry: () {}, onLogout: () async {}),
    open: null,
  ),
  (
    name: 'logout-dialog',
    clockFree: true,
    home: StorageErrorScreen(onRetry: () {}, onLogout: () async {}),
    open: (tester) => _tapId(tester, 'btn_storage_logout'),
  ),
  (
    name: 'two-factor-dialog',
    clockFree: true,
    home: const _TwoFactorOpener(),
    open: (tester) => _tapId(tester, 'open_two_factor'),
  ),
];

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
                obscuredEmail: 'd***@example.com',
              ),
              child: const Text('2FA'),
            ),
          ),
        ),
      );
}

Future<void> _tapId(WidgetTester tester, String id) async {
  await tester.tap(byId(id));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Pumps [scene] the way the app shows it: the app's theme and frame
/// ([AppFrame]: status bar style, scene background) around the route.
Future<void> _pumpScene(WidgetTester tester, _Scene scene, _Variant v) async {
  mockPrivacyChannel(tester);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: v.locale,
      themeMode:
          v.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) => AppFrame(child: child!),
      home: scene.home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  // The background's noise texture decodes on a real event loop.
  await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 50),
      ));
  await tester.pump();
  if (scene.open != null) await scene.open!(tester);
  await tester.pump(const Duration(milliseconds: 500));
}

/// Render objects whose rect decides what is painted.
bool _paints(RenderObject o) {
  final type = o.runtimeType.toString();
  return o is RenderParagraph ||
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
      o is RenderOpacity ||
      type.contains('Glass') ||
      type.contains('Liquid');
}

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

  setUp(() {
    setPinPrefs();
    demoRuntime.value = true;
  });
  tearDown(() => demoRuntime.value = false);

  tearDownAll(() {
    if (!update) return;
    final sorted = Map.fromEntries(
        recorded.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
    file.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(sorted)}\n');
  });

  test('a baseline exists', () {
    expect(update || file.existsSync(), isTrue,
        reason: 'run once with UPDATE_COMPACT_BASELINE=1 on the old code');
  });

  for (final screen in _screens) {
    for (final variant in _variants) {
      for (final scene in _scenes) {
        final key = '${screen.name}/${variant.name}/${scene.name}';
        testWidgets('unchanged on a narrow screen: $key', (tester) async {
          tester.view.physicalSize = screen.size * 3;
          tester.view.devicePixelRatio = 3;
          tester.view.padding = FakeViewPadding(
            left: screen.padding.left * 3,
            top: screen.padding.top * 3,
            right: screen.padding.right * 3,
            bottom: screen.padding.bottom * 3,
          );
          tester.platformDispatcher.textScaleFactorTestValue =
              variant.textScale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          // Pre-existing overflows (History cards at text scale 2.0 with
          // the wide test font) are part of the recorded state, not a
          // failure here: their count is in the signature.
          final overflows = <String>[];
          final reportError = FlutterError.onError;
          FlutterError.onError = (details) {
            if (details.exceptionAsString().contains('overflowed')) {
              overflows.add(details.exceptionAsString().split('\n').first);
            } else {
              reportError!(details);
            }
          };
          late final String layout;
          try {
            await _pumpScene(tester, scene, variant);
            layout = '${_layoutSignature(tester)}\n'
                'overflows: ${overflows.length}';
          } finally {
            FlutterError.onError = reportError;
          }
          final entry = <String, String>{
            'layout': _fnv(utf8.encode(layout)),
            if (scene.clockFree) 'pixels': await _pixelHash(tester),
          };
          // Unmount inside the test: the PIN session's timers end with it.
          await tester.pumpWidget(const SizedBox());
          if (update) {
            recorded[key] = entry;
            return;
          }
          final expected = baseline[key] as Map<String, dynamic>?;
          expect(expected, isNotNull, reason: 'no baseline for $key');
          expect(entry['layout'], expected!['layout'],
              reason: 'layout changed on $key:\n$layout');
          if (scene.clockFree) {
            expect(entry['pixels'], expected['pixels'],
                reason: 'pixels changed on $key');
          }
        });
      }
    }
  }
}
