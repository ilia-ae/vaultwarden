// The runtime tester demo and the app's start states, at the App level:
//
// * the demo runs in its own container, marks itself with the DEMO pill in
//   the Requests status header (DESIGN.md §5.13; no notice bar, plan RD-17),
//   answers requests locally, never reaches the server or the keychain, and
//   is left through Settings › Log out (RD-29a);
// * a keychain read error shows the retry screen, never the setup screen
//   (R4); Retry reads again, Log out asks first;
// * §8.3 "Shell": the storage error is a status face, the launch a skeleton
//   of the first screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/controls.dart';
import 'package:vault_approver/ui/kit/faces.dart' as kit;
import 'package:vault_approver/ui/kit/rows.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/verify_view.dart';
import 'package:vault_approver/ui/settings/settings_views.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../ui/ui_harness.dart';

/// Fails to read the session while [fail]; then reads the keychain.
class _FlakySessionStorage extends SecureStorageService {
  bool fail = true;
  int reads = 0;

  @override
  Future<UserSession?> loadSession() async {
    reads++;
    if (fail) throw const SecureStorageReadException('keychain locked');
    return super.loadSession();
  }
}

/// The session read never answers (the app is still launching).
class _SlowSessionStorage extends SecureStorageService {
  final gate = Completer<UserSession?>();

  @override
  Future<UserSession?> loadSession() => gate.future;
}

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = phone.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
      top: phone.padding.top * 3, bottom: phone.padding.bottom * 3);
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.2.0',
      buildNumber: '43',
      buildSignature: '',
    );
  });

  tearDown(() => demoRuntime.value = false);

  testWidgets('runtime demo runs in its own container and leaves no trace',
      (tester) async {
    _phoneView(tester);
    mockPrivacyChannel(tester);
    final h = await Harness.create();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: const App(),
    ));
    await _settle(tester);
    expect(find.byType(SetupScreen), findsOneWidget);
    final before = await h.keychain();

    h.container.read(sessionProvider.notifier).enterRuntimeDemo();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.byType(HomeShell), findsOneWidget);

    // §5.13: the demo is marked by the DEMO pill after the account in the
    // Requests status header. R9: its word and the window title come from
    // the ARB files.
    final header = find.byType(StatusHeader);
    expect(header, findsOneWidget);
    expect(tester.widget<StatusHeader>(header).email, 'alex@example.com');
    final pill = find.descendant(
        of: header, matching: find.text(en.reqDemoPill.toUpperCase()));
    expect(pill, findsOneWidget);
    final email = find.descendant(
        of: header, matching: find.byType(MiddleEllipsisText));
    expect(tester.getRect(pill).left,
        greaterThanOrEqualTo(tester.getRect(email).right));
    expect(tester.getRect(pill).center.dy,
        closeTo(tester.getRect(email).center.dy, 6));
    expect(tester.widget<Title>(find.byType(Title).first).title, en.appTitle);
    // Not a notice bar (RD-17).
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(en.demoModeNotice), findsNothing);
    // While the old corner ribbon is still drawn, its word is the ARB's too.
    for (final ribbon in tester.widgetList<Banner>(find.byType(Banner))) {
      expect(ribbon.message, en.demoRibbon);
    }

    // The real container never saw the demo.
    expect(h.container.read(sessionProvider).value, isNull);
    expect(h.container.read(historyProvider), isEmpty);
    final demo =
        ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
    expect(identical(demo, h.container), isFalse);
    // §7: three requests wait in the demo.
    expect(demo.read(authRequestsProvider).value, hasLength(3));
    final answered = demo.read(historyProvider).length;

    // A decision in the demo is answered locally: no server, no biometrics.
    await tester.tap(byId('request_row_0'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(VerifyView), findsOneWidget);
    await tester.tap(byId('btn_deny'));
    await _settle(tester);
    expect(demo.read(authRequestsProvider).value, hasLength(2));
    expect(demo.read(historyProvider), hasLength(answered + 1));
    expect(demo.read(historyProvider).first.approved, isFalse);
    expect(h.api.serverCalls, isEmpty);
    expect(h.container.read(historyProvider), isEmpty);
    await tester.tap(byId('btn_deny_follow_no'));
    await _settle(tester);

    // Log out of the demo from inside it: Settings › Log out.
    demo.read(homeNavProvider.notifier).popToRoot();
    await _settle(tester);
    await tester.tap(byId('btn_open_settings'));
    await _settle(tester);
    await tester.scrollUntilVisible(byId('btn_logout'), 200,
        scrollable: find.descendant(
            of: find.byType(SettingsRootView),
            matching: find.byType(Scrollable)));
    await tester.pump();
    await tester.tap(byId('btn_logout'));
    await _settle(tester);
    await tester.tap(byId('btn_logout_confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);
    expect(find.text(en.reqDemoPill.toUpperCase()), findsNothing);
    expect(demoRuntime.value, isFalse);
    expect(h.api.serverCalls, isEmpty);
    expect(h.hub.connects, isEmpty);
    expect(await h.keychain(), before);
    expect(h.container.read(sessionProvider).value, isNull);
    expect(h.container.read(historyProvider), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  });

  testWidgets('a keychain read error shows the retry screen (R4)',
      (tester) async {
    final h = await Harness.create(storage: ThrowingSessionStorage());
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: const App(),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(StorageErrorScreen), findsOneWidget);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.text(en.storageErrorTitle), findsOneWidget);
    expect(byId('btn_storage_retry'), findsOneWidget);
    expect(byId('btn_storage_logout'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    h.dispose();
  });

  testWidgets(
      'storage error: Retry reads the keychain again; Log out asks first '
      'and Cancel keeps everything', (tester) async {
    _phoneView(tester);
    mockPrivacyChannel(tester);
    final storage = _FlakySessionStorage();
    final h = await Harness.create(storage: storage);
    await h.seedAccount();
    final before = await h.keychain();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: const App(),
    ));
    await _settle(tester);
    expect(find.byType(StorageErrorScreen), findsOneWidget);
    expect(find.byType(SetupScreen), findsNothing);
    final reads = storage.reads;

    // Log out asks first; Cancel deletes nothing.
    await tester.tap(byId('btn_storage_logout'));
    await _settle(tester);
    expect(await h.keychain(), before, reason: 'nothing before the answer');
    await tester.tap(find.text(en.cancel));
    await _settle(tester);
    expect(find.byType(StorageErrorScreen), findsOneWidget);
    expect(await h.keychain(), before);

    // Still unreadable: Retry asks again and stays.
    await tester.tap(byId('btn_storage_retry'));
    await _settle(tester);
    expect(storage.reads, greaterThan(reads));
    expect(find.byType(StorageErrorScreen), findsOneWidget);

    // Readable again: the account is there, locked — never the setup screen.
    storage.fail = false;
    await tester.tap(byId('btn_storage_retry'));
    await _settle(tester);
    expect(find.byType(StorageErrorScreen), findsNothing);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.byType(LockSkeleton), findsOneWidget);
    expect(h.container.read(sessionProvider).value, isNotNull);
    expect(h.container.read(isLockedProvider), isTrue);
    expect(await h.keychain(), before);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  });

  // GAP-T7-10: StorageErrorScreen (lib/app.dart) is still the old Material screen: a centred Icon, FilledButton.icon "Retry", TextButton "Log out", and an AlertDialog whose FilledButton "Log out" is the default.
  testWidgets(
      'storage error is a status face: danger lock tile, Retry the one '
      'primary, "Log out…" in danger text; the confirmation has no default '
      '(§8.3, R1, §5.19)', (tester) async {
    _phoneView(tester);
    final h = await Harness.create(storage: ThrowingSessionStorage());
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: const App(),
    ));
    await _settle(tester);
    expect(tester.takeException(), isNull);

    // Tile 48 `danger` with `lock` · title · body, leading-aligned (§5.23).
    final face = find.byType(kit.StatusFace);
    expect(face, findsOneWidget);
    expect(
        find.descendant(
            of: face,
            matching: find.byWidgetPredicate((w) =>
                w is SignalTile &&
                w.kind == SignalKind.danger &&
                w.glyph == AppGlyph.lock &&
                w.size == 48)),
        findsOneWidget);
    final title = find.text(en.storageErrorTitle);
    expect(title, findsOneWidget);
    expect(tester.getRect(title).left, 16);

    // R1: Retry is the step's one primary; "Log out…" is danger text.
    final buttons = tester.widgetList<DsButton>(find.byType(DsButton));
    expect(
        buttons
            .where((b) =>
                b.kind == DsButtonKind.primary ||
                b.kind == DsButtonKind.approve)
            .map((b) => b.label),
        [en.retry]);
    final logout = tester.widget<DsButton>(find.ancestor(
        of: byId('btn_storage_logout'), matching: find.byType(DsButton)));
    expect(logout.kind, DsButtonKind.text);
    expect(logout.destructive, isTrue);
    expect(logout.label, endsWith('…'));
    // Nothing of the old Material screen.
    for (final type in [FilledButton, TextButton, Icon, Scaffold]) {
      expect(find.byType(type), findsNothing, reason: '$type');
    }

    // §5.19: the confirmation names the action and has no default.
    await tester.tap(byId('btn_storage_logout'));
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text(en.cancel), findsOneWidget);
    expect(
        tester
            .widgetList<DsButton>(find.byType(DsButton))
            .where((b) =>
                b.kind == DsButtonKind.primary ||
                b.kind == DsButtonKind.approve)
            .map((b) => b.label),
        [en.retry],
        reason: 'Log out is never the filled one');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  }, skip: true);

  // GAP-T7-11: AppLoadingScreen (lib/app.dart) shows the brand mark (120) and a centred CircularProgressIndicator while the session is read.
  testWidgets(
      'launch shows a skeleton of the first screen: no logo, no centred '
      'spinner, no text (§8.3)', (tester) async {
    _phoneView(tester);
    final storage = _SlowSessionStorage();
    final h = await Harness.create(storage: storage);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: const App(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.byType(HomeShell), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(DsSpinner), findsNothing);
    expect(find.byType(kit.AppMark), findsNothing);
    expect(
        find.byWidgetPredicate((w) => '${w.runtimeType}' == 'BrandMark'),
        findsNothing);
    expect(find.byType(RichText), findsNothing);
    // The data-free bars of the Requests screen (§5.25's skeleton).
    expect(find.byType(kit.LockSkeleton), findsWidgets);

    storage.gate.complete(null);
    await _settle(tester);
    expect(find.byType(SetupScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    h.dispose();
  }, skip: true);
}
