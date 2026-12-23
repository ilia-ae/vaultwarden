// The screens the app shows instead of the signed-in shell (the lock, the
// loading skeleton and the storage error, DESIGN.md §5.25, §8.6) lay out in
// every frame (§4) at 1× and 2× text: nothing overflows, Unlock is inside
// the window, Retry and "Log out…" can be reached, and "Log out…" asks
// first with the app's alert (R14: no default action).
//
// Widget tests draw every glyph 1 em wide (the test font), so copy is about
// twice as wide as on a device: the tests assert structure and reachability,
// not where a line of text ends.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/ui/kit/faces.dart' as faces;
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

/// The cover turned to landscape: the vertical bar on the trailing edge.
const _coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// The iPhone turned to landscape: the island's inset on both sides.
const _phoneLandscape = UiWindow('iPhone landscape 956×440', Size(956, 440),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

const _windows = [
  phone,
  cover,
  _coverLandscape,
  spread,
  stand,
  desk,
  ipadLandscape,
  _phoneLandscape,
];

/// Swaps the app's home for [home], in the same container and frame as the
/// shell [ui] was pumped in.
Future<void> _home(WidgetTester tester, Ui ui, Widget home) async {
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
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

Rect _windowRect(WidgetTester tester) =>
    Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);

void _expectInside(WidgetTester tester, Finder f, String what) {
  final window = _windowRect(tester).inflate(0.5);
  final rect = tester.getRect(f.first);
  expect(window.contains(rect.topLeft) && window.contains(rect.bottomRight),
      isTrue,
      reason: '$what $rect is inside the window ${_windowRect(tester)}');
}

/// R8: nothing tappable inside the fold band.
void _expectOffFold(Finder f, UiWindow w, WidgetTester tester, String what) {
  final fold = w.geometry?.fold;
  if (fold == null) return;
  final rect = tester.getRect(f.first);
  expect(rect.overlaps(fold.deflate(0.5)), isFalse,
      reason: '$what $rect keeps off the fold band $fold (R8)');
}

void main() {
  for (final w in _windows) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$w ×$scale: lock, loading and storage error lay out',
          (tester) async {
        final ui = await pumpShell(tester, window: w, textScale: scale);

        // The lock: the title and Unlock, nothing cut.
        await _home(
            tester, ui, const UnlockShell(locked: true, child: LockSkeleton()));
        expect(tester.takeException(), isNull);
        expect(find.byType(faces.LockSkeleton), findsWidgets,
            reason: 'the data-free skeleton is under the veil');
        expect(find.text(en.lockTitle), findsOneWidget);
        // At large text a short window scrolls the lock (cover landscape).
        await tester.ensureVisible(byId('btn_unlock').first);
        await tester.pump();
        _expectInside(tester, byId('btn_unlock'), 'Unlock');
        _expectOffFold(byId('btn_unlock'), w, tester, 'Unlock');

        // The loading skeleton: data-free, no overflow.
        await _home(tester, ui, const AppLoadingScreen());
        expect(tester.takeException(), isNull);

        // The storage error: Retry and "Log out…" reachable; "Log out…"
        // asks first and Cancel logs nobody out.
        var retries = 0;
        var logouts = 0;
        await _home(
            tester,
            ui,
            StorageErrorScreen(
                onRetry: () => retries++, onLogout: () async => logouts++));
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(byId('btn_storage_retry').first);
        await tester.pump();
        _expectInside(tester, byId('btn_storage_retry'), 'Retry');
        _expectOffFold(byId('btn_storage_retry'), w, tester, 'Retry');
        await tapId(tester, 'btn_storage_retry');
        expect(retries, 1);

        await tester.ensureVisible(byId('btn_storage_logout').first);
        await tester.pump();
        _expectInside(tester, byId('btn_storage_logout'), 'Log out…');
        _expectOffFold(byId('btn_storage_logout'), w, tester, 'Log out…');
        await tapId(tester, 'btn_storage_logout');
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text(en.logoutTitle), findsOneWidget);
        expect(logouts, 0, reason: 'nothing happens before the answer');
        // With the test font the alert's copy is taller than half a Stand:
        // the alert scrolls inside its half (it never crosses the fold).
        await tester.ensureVisible(find.text(en.cancel).last);
        await tester.pump();
        _expectInside(tester, find.text(en.cancel).last, 'Cancel');
        _expectOffFold(find.text(en.cancel).last, w, tester, 'Cancel');
        await tester.tap(find.text(en.cancel).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text(en.logoutTitle), findsNothing);
        expect(logouts, 0);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  }

  // G11 (device-only: the half-open division width is unmeasured, §11): a
  // division wider than the 40 pt band moves Unlock with it, 16 from its
  // edge (x 511 at the 40 pt band, §3.5).
  testWidgets('spread, a 100 pt division: Unlock keeps 16 from it',
      (tester) async {
    const wide = UiWindow(
      'spread 951×669, 100 pt division',
      Size(951, 669),
      EdgeInsets.only(right: 84, bottom: 20),
      DuoGeometry(
        fold: Rect.fromLTRB(425.5, 0, 525.5, 669),
        verticalBarEdge: VerticalBarEdge.trailing,
        hinge: HingeStatus.halfOpen,
      ),
    );
    for (final (w, left) in [(spread, 511.5), (wide, 541.5)]) {
      final ui = await pumpShell(tester, window: w);
      await _home(
          tester, ui, const UnlockShell(locked: true, child: LockSkeleton()));
      final unlock = tester.getRect(byId('btn_unlock').first);
      expect(unlock.left, moreOrLessEquals(left, epsilon: 0.01), reason: '$w');
      _expectOffFold(byId('btn_unlock'), w, tester, 'Unlock');
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    }
  });
}
