// Desk keep-awake (§13 A1 #11, RD-18/RD-34): a Settings switch, default
// off. While it is on, the screen stays on in the Desk frame only — unlocked
// (the shell exists only then), in the foreground — and goes back to the
// system's sleep on lock, in the background and on leaving Desk.
//
// The native side is the privacy channel's `setKeepAwake {enabled}`
// (iOS isIdleTimerDisabled, Android FLAG_KEEP_SCREEN_ON).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';

import '../screens/pin/pin_harness.dart' show PrivacyChannelLog;
import 'ui_harness.dart';

const _pref = 'settings.desk_keep_awake';

/// Every `setKeepAwake` value sent so far, in order.
List<bool> _sent(PrivacyChannelLog log) => [
      for (final c in log.named('setKeepAwake'))
        (c.arguments as Map)['enabled'] as bool,
    ];

Future<void> _life(WidgetTester tester, AppLifecycleState state) async {
  tester.binding.handleAppLifecycleStateChanged(state);
  await tester.pump();
}

void main() {
  testWidgets('off by default: Desk never keeps the screen on',
      (tester) async {
    final ui = await pumpShell(tester, window: desk);
    expect(ui.c.read(deskKeepAwakeProvider), isFalse);
    expect(_sent(ui.privacy), isNot(contains(true)));
    await setWindow(tester, ui, stand);
    await setWindow(tester, ui, desk);
    expect(_sent(ui.privacy), isNot(contains(true)));
    await finish(tester, ui);
  });

  testWidgets('on: kept on in Desk, released in Stand, again in Desk',
      (tester) async {
    final ui = await pumpShell(tester, window: desk, prefs: {_pref: true});
    expect(_sent(ui.privacy).last, isTrue);

    await setWindow(tester, ui, stand);
    expect(_sent(ui.privacy).last, isFalse, reason: 'left Desk');

    await setWindow(tester, ui, desk);
    expect(_sent(ui.privacy).last, isTrue);

    await setWindow(tester, ui, cover);
    expect(_sent(ui.privacy).last, isFalse, reason: 'folded');
    await finish(tester, ui);
  });

  testWidgets('on: never in the other frames', (tester) async {
    for (final w in [phone, cover, spread, stand]) {
      final ui = await pumpShell(tester, window: w, prefs: {_pref: true});
      expect(_sent(ui.privacy), isNot(contains(true)), reason: w.name);
      await finish(tester, ui);
    }
  });

  testWidgets('the switch acts at once while in Desk', (tester) async {
    final ui = await pumpShell(tester, window: desk);
    ui.c.read(deskKeepAwakeProvider.notifier).state = true;
    await tester.pump();
    expect(_sent(ui.privacy).last, isTrue);
    ui.c.read(deskKeepAwakeProvider.notifier).state = false;
    await tester.pump();
    expect(_sent(ui.privacy).last, isFalse);
    await finish(tester, ui);
  });

  testWidgets('background releases it; back in front keeps it on again',
      (tester) async {
    final ui = await pumpShell(tester, window: desk, prefs: {_pref: true});
    expect(_sent(ui.privacy).last, isTrue);

    // A Control Center pull (inactive) is not the background.
    await _life(tester, AppLifecycleState.inactive);
    expect(_sent(ui.privacy).last, isTrue);

    await _life(tester, AppLifecycleState.hidden);
    expect(_sent(ui.privacy).last, isFalse);
    await _life(tester, AppLifecycleState.paused);
    expect(_sent(ui.privacy).last, isFalse);

    await _life(tester, AppLifecycleState.resumed);
    expect(_sent(ui.privacy).last, isTrue);
    await finish(tester, ui);
  });

  testWidgets('lock (the shell goes away) releases it', (tester) async {
    final ui = await pumpShell(tester, window: desk, prefs: {_pref: true});
    expect(_sent(ui.privacy).last, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(_sent(ui.privacy).last, isFalse);
    await tester.pump(const Duration(seconds: 1));
    ui.h.dispose();
  });

  testWidgets('repeated values are not re-sent', (tester) async {
    final ui = await pumpShell(tester, window: desk, prefs: {_pref: true});
    final before = _sent(ui.privacy).length;
    // Rebuilds that keep the frame (theme, text size) change nothing.
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    expect(_sent(ui.privacy).length, before);
    await finish(tester, ui);
  });

  test('the channel method exists on both platforms', () {
    // The native handlers answer `setKeepAwake`; a rename on one side would
    // make the switch silently do nothing there.
    expect(
        File('ios/VaultApprover/AppDelegate.swift').readAsStringSync(),
        allOf(contains('case "setKeepAwake":'),
            contains('isIdleTimerDisabled')));
    expect(
        File('android/app/src/main/kotlin/com/vaultapprover/app/'
                'MainActivity.kt')
            .readAsStringSync(),
        allOf(contains('"setKeepAwake" ->'),
            contains('FLAG_KEEP_SCREEN_ON')));
  });
}
