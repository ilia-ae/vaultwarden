// EXPLORATION DRAFT 3 (will be replaced).
// ignore_for_file: avoid_print
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/ui/kit/overlays.dart';
import 'package:vault_approver/ui/kit/surface.dart';
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/faces.dart' show StatusFace;

import 'ui_harness.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';
import 'package:vault_approver/ui/kit/faces.dart' as faces;
// ignore: unused_import
import 'package:vault_approver/ui/kit/overlays.dart' as ov;

const coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);
const phoneLandscape = UiWindow('iPhone landscape 956×440', Size(956, 440),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

final t0 = DateTime(2026, 12, 18, 9, 41);

List<AuthRequest> three() => [
      pendingRequest('a',
          ip: '203.0.113.42',
          device: 'Chrome',
          left: const Duration(minutes: 4, seconds: 32),
          fingerprint: 'lantern-tundra-unwrapped-quartz-meadow',
          now: t0),
      pendingRequest('b',
          ip: '192.0.2.50',
          device: 'Safari',
          left: const Duration(minutes: 3, seconds: 5),
          fingerprint: 'saffron-raven-willow-anchor-pebble',
          now: t0),
      pendingRequest('c',
          ip: '198.51.100.18',
          device: 'Firefox',
          left: const Duration(seconds: 48),
          fingerprint: 'marble-ember-violet-candle-harbor',
          now: t0),
    ];

List<HistoryEntry> history() => [
      answered('h1',
          ip: '198.51.100.18',
          device: 'Edge',
          approved: false,
          ago: const Duration(minutes: 1),
          signal: 'newIp',
          answerTime: const Duration(seconds: 4),
          fingerprint: 'copper-lagoon-thistle-orbit-velvet',
          now: t0),
      answered('h2',
          ip: '192.0.2.50',
          device: 'Safari',
          ago: const Duration(minutes: 39),
          signal: 'seenBefore',
          now: t0),
      answered('h3',
          ip: '192.0.2.15',
          device: 'iPhone',
          ago: const Duration(hours: 15, minutes: 20),
          answerTime: const Duration(seconds: 2),
          now: t0),
      answered('h4',
          ip: '203.0.113.9',
          device: 'Chrome',
          expired: true,
          ago: const Duration(days: 4),
          now: t0),
    ];

Future<Ui> pump(WidgetTester tester, UiWindow w,
        {List<AuthRequest>? requests,
        HomeNav? nav,
        Locale locale = const Locale('en'),
        double scale = 1,
        bool hc = false,
        Brightness brightness = Brightness.dark}) =>
    pumpShell(tester,
        window: w,
        requests: requests ?? three(),
        history: history(),
        words: const {'a': 3, 'b': 2, 'c': 4},
        locale: locale,
        textScale: scale,
        highContrast: hc,
        brightness: brightness,
        nav: nav,
        overrides: [requestClockProvider.overrideWithValue(() => t0)]);

Rect r(WidgetTester t, Finder f) => t.getRect(f.first);

Future<ui.Image> shot(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() => layer.toImage(view.paintBounds)))!;
}

Future<int Function(double x, double y)> pixels(WidgetTester tester) async {
  final image = await shot(tester);
  final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
  final w = image.width;
  final dpr = tester.view.devicePixelRatio;
  image.dispose();
  return (double x, double y) {
    final i = ((y * dpr).round() * w + (x * dpr).round()) * 4;
    return data.getUint8(i + 3) << 24 |
        data.getUint8(i) << 16 |
        data.getUint8(i + 1) << 8 |
        data.getUint8(i + 2);
  };
}

String hex(int argb) => argb.toRadixString(16).padLeft(8, '0');

void main() {



  testWidgets('lock etc', (tester) async {
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => print('  !! ${d.exceptionAsString().split('\n').take(3).join(' | ')}');
    addTearDown(() => FlutterError.onError = previous);
    for (final w in [phone, cover, coverLandscape, spread, stand, desk, ipadLandscape, phoneLandscape]) {
      for (final scale in [1.0, 2.0]) {
        final ui = await pump(tester, w, scale: scale);
        // Swap the home for the lock screen, same container and frame.
        Future<void> home(Widget h) async {
          await tester.pumpWidget(UncontrolledProviderScope(
            container: ui.c,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              themeMode: ThemeMode.dark,
              theme: appTheme(Brightness.light),
              darkTheme: appTheme(Brightness.dark),
              builder: (context, child) =>
                  AppFrame(duoGeometry: ui.geometry, child: child!),
              home: h,
            ),
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
        }

        await home(const UnlockShell(locked: true, child: LockSkeleton()));
        final unlock = byId('btn_unlock');
        print('$w ×$scale lock: unlock ${unlock.evaluate().isEmpty ? null : r(tester, unlock)} title ${find.text(en.lockTitle).evaluate().isEmpty ? null : r(tester, find.text(en.lockTitle))} bars ${find.byType(faces.LockSkeleton).evaluate().length}');
        await home(const AppLoadingScreen());
        print('$w ×$scale loading ok');
        await home(StorageErrorScreen(onRetry: () {}, onLogout: () async {}));
        print('$w ×$scale storage: retry ${r(tester, byId('btn_storage_retry'))}');
        await tapId(tester, 'btn_storage_logout');
        await tester.pump(const Duration(milliseconds: 500));
        print('   logout dialog: ${find.byType(AlertDialog).evaluate().length}');
        await finish(tester, ui);
      }
    }
  });
}
