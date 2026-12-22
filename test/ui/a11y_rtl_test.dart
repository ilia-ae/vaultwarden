// Motion and accessibility around the lock and the Touch ID cue
// (DESIGN.md §5.24, §5.25, §8.6, §10):
// - the unlock reveal clears the veil's blur and fades it out in one
//   continuous motion and then leaves no blur behind; with Reduce Motion
//   the veil goes in the first frame;
// - the Touch ID cue is a Touch ID thing only: a fingerprint sensor on the
//   cover gets no cue while Approve waits, with or without Reduce Motion,
//   and the approval still needs the check (R2).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/ui/kit/nav.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import 'ui_harness.dart';

final DateTime _now = DateTime(2026, 12, 18, 9, 41);

AuthRequest _request() => pendingRequest('b',
    ip: '192.0.2.50',
    device: 'Safari macOS',
    left: const Duration(minutes: 3, seconds: 5),
    now: _now);

/// The lock over a stand-in screen in [w]; flip the notifier to unlock.
Future<(Harness, ValueNotifier<bool>)> _pumpLock(WidgetTester tester,
    {UiWindow w = phone, bool reduce = false}) async {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
      left: w.padding.left * 3,
      top: w.padding.top * 3,
      right: w.padding.right * 3,
      bottom: w.padding.bottom * 3);
  addTearDown(tester.view.reset);
  if (reduce) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  mockPrivacyChannel(tester);
  final spy = SpyRequests([_request()]);
  final h = await Harness.create(overrides: [
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(const [])),
    biometricServiceProvider.overrideWithValue(UiBio()),
  ]);
  await h.signIn();
  final locked = ValueNotifier(true);
  addTearDown(locked.dispose);
  final geometry = ValueNotifier<DuoGeometry?>(w.geometry);
  addTearDown(geometry.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      themeMode: ThemeMode.dark,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) =>
          AppFrame(duoGeometry: geometry, child: child!),
      home: ValueListenableBuilder<bool>(
        valueListenable: locked,
        builder: (context, l, _) => UnlockShell(
            locked: l,
            child: l ? const LockSkeleton() : const SizedBox.expand()),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return (h, locked);
}

Finder _blur() => find.descendant(
    of: find.byType(UnlockShell), matching: find.byType(BackdropFilter));

/// The veil's blur sigma, from the filter's description; null = no veil.
double? _sigma(WidgetTester tester) {
  if (_blur().evaluate().isEmpty) return null;
  final text = tester.widget<BackdropFilter>(_blur().first).filter.toString();
  final match = RegExp(r'blur\(([0-9.]+)').firstMatch(text);
  return match == null ? null : double.parse(match.group(1)!);
}

/// The veil's opacity; null = no fade on the veil.
double? _opacity(WidgetTester tester) {
  final f = find.descendant(
      of: find.byType(UnlockShell), matching: find.byType(Opacity));
  return f.evaluate().isEmpty ? null : tester.widget<Opacity>(f.first).opacity;
}

void main() {
  testWidgets(
      'the unlock reveal clears the blur and fades the veil without a step '
      'back, then leaves no blur', (tester) async {
    final (h, locked) = await _pumpLock(tester);
    expect(_blur(), findsOneWidget, reason: 'the veil blurs while locked');
    expect(find.text(en.lockTitle), findsOneWidget);
    final full = _sigma(tester)!;
    expect(full, greaterThan(0));

    locked.value = false;
    await tester.pump();
    var sigma = full;
    var opacity = 1.0;
    var steps = 0;
    for (var t = 0; t < 30 && _blur().evaluate().isNotEmpty; t++) {
      await tester.pump(const Duration(milliseconds: 50));
      final s = _sigma(tester);
      final o = _opacity(tester);
      if (s == null) break;
      expect(s, lessThanOrEqualTo(sigma + 1e-9),
          reason: 'the blur only clears');
      if (o != null) {
        expect(o, lessThanOrEqualTo(opacity + 1e-9),
            reason: 'the veil only fades');
        opacity = o;
      }
      sigma = s;
      steps++;
    }
    expect(steps, greaterThan(3), reason: 'a motion, not a cut');
    await tester.pump(const Duration(milliseconds: 500));
    expect(_blur(), findsNothing, reason: 'no blur is left behind');
    expect(find.text(en.lockTitle), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  });

  testWidgets('Reduce Motion: the veil goes in the first frame',
      (tester) async {
    final (h, locked) = await _pumpLock(tester, reduce: true);
    expect(_blur(), findsOneWidget);
    locked.value = false;
    await tester.pump();
    expect(_blur(), findsNothing);
    expect(find.text(en.lockTitle), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  });

  for (final reduce in [false, true]) {
    testWidgets(
        'cover, Reduce Motion $reduce: a fingerprint sensor gets no Touch ID '
        'cue while Approve waits; the approval still needs the check',
        (tester) async {
      final gate = Completer<bool>();
      final ui = await pumpShell(tester,
          window: cover,
          reduceMotion: reduce,
          bio: UiBio(answer: gate),
          requests: [_request()],
          // Seen before: no word to type, Approve is ready after the guard.
          history: [answered('h2', ip: '192.0.2.50', now: _now)],
          overrides: [requestClockProvider.overrideWithValue(() => _now)]);
      if (byId('btn_approve').evaluate().isEmpty) {
        await tapId(tester, 'request_row_0');
      }
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(TouchIdCue), findsNothing);
      await tapId(tester, 'btn_approve');
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(TouchIdCue), findsNothing);
        expect(find.byType(TouchIdCueLabel), findsNothing);
      }
      expect(ui.bio.reasons, hasLength(1), reason: 'the check is asked');
      expect(ui.spy.approved, isEmpty, reason: 'nothing before the check');
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TouchIdCue), findsNothing);
      expect(ui.spy.approved, ['b']);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  }
}
