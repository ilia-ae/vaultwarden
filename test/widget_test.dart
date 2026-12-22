// PROBE (temporary)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';

import 'ui/ui_harness.dart';

String texts(WidgetTester tester) => [
      for (final e in find.byType(RichText).evaluate())
        (e.widget as RichText).text.toPlainText()
    ].join(' | ');

void applyView(WidgetTester tester, UiWindow w) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
}

void main() {
  testWidgets('probe soft lock then navigate', (tester) async {
    applyView(tester, phone);
    addTearDown(tester.view.reset);
    addTearDown(() => setLifecycle(tester, AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    PackageInfo.setMockInitialValues(
        appName: 'Vault Approver',
        packageName: 'com.vaultapprover.app',
        version: '1.2.0',
        buildNumber: '43',
        buildSignature: '');
    mockPrivacyChannel(tester);
    final spy = SpyRequests([pendingRequest('r1')]);
    final h = await Harness.create(prefs: {
      'settings.lock_timeout': 60
    }, overrides: [
      biometricServiceProvider.overrideWithValue(UiBio()),
      authRequestsProvider.overrideWith(() => spy),
    ]);
    await h.signIn();
    await tester.pumpWidget(
        UncontrolledProviderScope(container: h.container, child: const App()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final before = tester.element(find.byType(HomeShell));
    // A soft lock and the resume inside the timeout, with no frame between.
    h.container.read(isLockedProvider.notifier).state = true;
    h.container.read(isLockedProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final after = tester.element(find.byType(HomeShell));
    debugPrint('resumed: locked=${h.container.read(isLockedProvider)} sameElement=${identical(before, after)} ex=${tester.takeException()}');
    await tester.tap(byId('btn_open_settings'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    debugPrint('after tab tap: nav=${h.container.read(homeNavProvider).tab} ex=${tester.takeException()} texts=${texts(tester)}');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  });
}
