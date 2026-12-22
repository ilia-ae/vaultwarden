// EXPLORATION (temporary).
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/ui/home/home_state.dart';

import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/theme/ds.dart';

import 'package:vault_approver/ui/kit/surface.dart';
import 'package:vault_approver/layout/adaptive.dart';

import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/requests/requests_list.dart';

import 'package:vault_approver/ui/kit/overlays.dart';

import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';

import 'package:flutter/services.dart';

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';
import 'package:vault_approver/ui/kit/nav.dart';

import 'ui_harness.dart';

final DateTime kNow = DateTime(2026, 12, 18, 9, 41);

Rect globalRect(SemanticsNode node) {
  var r = node.rect;
  SemanticsNode? n = node;
  while (n != null) {
    final t = n.transform;
    if (t != null) r = MatrixUtils.transformRect(t, r);
    n = n.parent;
  }
  return Rect.fromLTRB(r.left / 3, r.top / 3, r.right / 3, r.bottom / 3);
}

void dump(WidgetTester tester, String title) {
  // ignore: avoid_print
  print('==== $title');
  for (final n in tester.semantics.simulatedAccessibilityTraversal()) {
    final d = n.getSemanticsData();
    final r = globalRect(n);
    final acts = [
      if (d.hasAction(SemanticsAction.tap)) 'tap',
      if (d.flagsCollection.isButton) 'btn',
      if (d.flagsCollection.isHeader) 'hdr',
      if (d.flagsCollection.isTextField) 'field',
      if (d.flagsCollection.isHidden) 'hidden',
    ].join(',');
    // ignore: avoid_print
    print('  [${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)} '
        '${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}] '
        'id=${d.identifier} label="${d.label.replaceAll('\n', '⏎')}" value="${d.value}" hint="${d.hint}" <$acts>');
  }
}


List<dynamic> reqs() => [
      pendingRequest('a', ip: '203.0.113.42', device: 'Chrome macOS', left: const Duration(minutes: 4, seconds: 32), now: kNow, fingerprint: 'lantern-tundra-unwrapped-quartz-meadow'),
      pendingRequest('b', ip: '192.0.2.50', device: 'Safari macOS', left: const Duration(minutes: 3, seconds: 5), now: kNow),
      pendingRequest('c', ip: '198.51.100.18', device: 'Firefox Windows', left: const Duration(seconds: 48), now: kNow),
    ];







String hex(Color? c) => c == null ? 'null' : '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

Future<Ui> shell(WidgetTester tester, UiWindow w, {bool reduce = false, List<dynamic>? requests, List<HistoryEntry> history = const [], Locale locale = const Locale('en'), HomeNav? nav}) =>
    pumpShell(tester, window: w, reduceMotion: reduce, locale: locale, nav: nav,
        requests: (requests ?? reqs()).cast(), history: history, words: {'a': 3, 'b': 2, 'c': 4},
        overrides: [requestClockProvider.overrideWithValue(() => kNow)]);

double? sweep(WidgetTester tester) {
  final f = find.descendant(of: byId('btn_approve'), matching: find.byType(FractionallySizedBox));
  if (f.evaluate().isEmpty) return null;
  return tester.widget<FractionallySizedBox>(f.first).widthFactor;
}



Finder byTypeName(String n) => find.byWidgetPredicate((w) => w.runtimeType.toString() == n || w.runtimeType.toString().startsWith('$n<'));

Future<void> popTop(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).first).pop();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}


List<String> smallTargets(WidgetTester tester) {
  final out = <String>[];
  final root = tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!;
  bool touches(Rect c, Rect p) => !(c.left - p.left > 0.001 && p.right - c.right > 0.001 && c.top - p.top > 0.001 && p.bottom - c.bottom > 0.001);
  void visit(SemanticsNode node) {
    node.visitChildren((c) { visit(c); return true; });
    if (node.isMergedIntoParent) return;
    final d = node.getSemanticsData();
    if (!d.hasAction(SemanticsAction.tap) && !d.hasAction(SemanticsAction.longPress)) return;
    if (d.flagsCollection.isHidden) return;
    var r = node.rect;
    var cur = node;
    while (true) {
      final t = cur.transform;
      if (t != null) r = MatrixUtils.transformRect(t, r);
      final p = cur.parent;
      if (p == null) break;
      if (p.flagsCollection.hasImplicitScrolling && touches(r, p.rect)) return;
      cur = p;
    }
    final size = r.size / 3;
    final labelled = d.label.isNotEmpty || d.value.isNotEmpty || d.hint.isNotEmpty || d.tooltip.isNotEmpty;
    if (size.width < 44 - 0.01 || size.height < 44 - 0.01 || !labelled) {
      out.add('id=${d.identifier} "${d.label}" ${size.width.toStringAsFixed(1)}x${size.height.toStringAsFixed(1)} labelled=$labelled field=${d.flagsCollection.isTextField}');
    }
  }
  visit(root);
  return out;
}


Future<(Harness, ValueNotifier<bool>)> pumpLock(WidgetTester tester, UiWindow w, {bool reduce = false}) async {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(left: w.padding.left * 3, top: w.padding.top * 3, right: w.padding.right * 3, bottom: w.padding.bottom * 3);
  addTearDown(tester.view.reset);
  if (reduce) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  mockPrivacyChannel(tester);
  final spy = SpyRequests(reqs().cast());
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
      builder: (context, child) => AppFrame(duoGeometry: geometry, child: child!),
      home: ValueListenableBuilder<bool>(
        valueListenable: locked,
        builder: (context, l, _) => UnlockShell(locked: l, child: l ? const LockSkeleton() : const ColoredBox(color: Color(0xFF123456), child: SizedBox.expand())),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return (h, locked);
}

void main() {
  for (final reduce in [false, true]) {
    testWidgets('lock reveal reduce=$reduce', (tester) async {
      final (h, locked) = await pumpLock(tester, phone, reduce: reduce);
      print('locked: backdrop=${find.byType(BackdropFilter).evaluate().length} texts=${[for (final e in find.byType(Text).evaluate()) (e.widget as Text).data]} exc=${tester.takeException()}');
      locked.value = false;
      await tester.pump();
      for (final t in [0, 16, 100, 100, 150, 150, 100, 100, 100, 100, 100, 100, 200]) {
        await tester.pump(Duration(milliseconds: t));
        final b = find.byType(BackdropFilter);
        String sig = 'none';
        if (b.evaluate().isNotEmpty) {
          final f = tester.widget<BackdropFilter>(b.first).filter;
          sig = f.toString();
        }
        final op = find.descendant(of: find.byType(UnlockShell), matching: find.byType(Opacity));
        print('  +$t backdrop=${b.evaluate().length} $sig opacity=${op.evaluate().isEmpty ? null : tester.widget<Opacity>(op.first).opacity.toStringAsFixed(3)}');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      h.dispose();
    });

    testWidgets('cue cover reduce=$reduce', (tester) async {
      final gate = Completer<bool>();
      final bio = UiBio(answer: gate);
      final ui = await pumpShell(tester, window: cover, reduceMotion: reduce, bio: bio,
          requests: [reqs()[1]].cast(), history: [answered('h2', ip: '192.0.2.50', now: kNow)],
          overrides: [requestClockProvider.overrideWithValue(() => kNow)]);
      await tapId(tester, 'request_row_0');
      await tester.pump(const Duration(milliseconds: 700));
      print(' before: cue=${find.byType(TouchIdCue).evaluate().length}');
      await tapId(tester, 'btn_approve');
      for (final t in [0, 300, 300, 300, 300]) {
        await tester.pump(Duration(milliseconds: t));
        final cue = find.byType(TouchIdCue);
        final op = find.descendant(of: cue, matching: find.byType(Opacity));
        print('  +$t cue=${cue.evaluate().length} rect=${cue.evaluate().isEmpty ? null : tester.getRect(cue)} opacity=${op.evaluate().isEmpty ? null : tester.widget<Opacity>(op.first).opacity.toStringAsFixed(3)} label=${find.byType(TouchIdCueLabel).evaluate().isEmpty ? null : tester.getRect(find.byType(TouchIdCueLabel))} approveText=${[for (final e in find.descendant(of: byId('btn_approve'), matching: find.byType(Text)).evaluate()) (e.widget as Text).data]}');
      }
      gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      print(' after: cue=${find.byType(TouchIdCue).evaluate().length} approved=${ui.spy.approved}');
      await finish(tester, ui);
    });
  }
}
