import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/services/auth_service.dart';
import 'package:vault_approver/services/settings_sync.dart';
import 'package:vault_approver/utils/external_picker.dart';
import 'package:vault_approver/widgets/cloud_account_delete_button.dart';

import '../screens/screen_harness.dart';

class _FakeCoordinator extends Fake implements SettingsSyncCoordinator {
  int calls = 0;
  bool pickerGuardSeen = false;
  Completer<void>? gate;
  Object? error;

  @override
  Future<void> deleteAccount() async {
    calls++;
    pickerGuardSeen = externalPickerActive;
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
  }

  @override
  void dispose() {}
}

/// Pumps the row; [results] collects what it reports through `onResult`
/// (the Settings sync page shows that line in place, RD-17).
Future<_FakeCoordinator> _pump(WidgetTester tester, List<String> results) async {
  // An iPhone (402×874): the app's alert is laid out for a phone's window.
  tester.view.physicalSize = const Size(402, 874) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final coordinator = _FakeCoordinator();
  final container = ProviderContainer(overrides: [
    settingsSyncCoordinatorProvider.overrideWithValue(coordinator),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(testApp(
    container,
    Scaffold(
        body: Center(child: CloudAccountDeleteButton(onResult: results.add))),
  ));
  return coordinator;
}

Future<void> _openConfirm(WidgetTester tester) async {
  await tester.tap(find.byType(CloudAccountDeleteButton));
  await tester.pumpAndSettle();
  expect(find.text(en().cloudSyncDeleteTitle), findsOneWidget);
  expect(find.text(en().cloudSyncDeleteBody), findsOneWidget);
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.bySemanticsIdentifier('btn_confirm_delete_account'));
  await tester.pump();
}

void main() {
  testWidgets('cancel in the confirmation deletes nothing', (tester) async {
    final results = <String>[];
    final coordinator = await _pump(tester, results);
    await _openConfirm(tester);
    await tester.tap(find.text(en().cancel));
    await tester.pumpAndSettle();
    expect(coordinator.calls, 0);
    expect(find.text(en().cloudSyncDeleteTitle), findsNothing);
    expect(results, isEmpty);
  });

  testWidgets('confirmed: busy while running, then "Account deleted"',
      (tester) async {
    final results = <String>[];
    final coordinator = await _pump(tester, results)
      ..gate = Completer<void>();
    await _openConfirm(tester);
    await _confirm(tester);
    await tester.pump();
    expect(coordinator.calls, 1);
    expect(coordinator.pickerGuardSeen, isTrue,
        reason: 'auto-lock must not close the page under the Apple/Google UI');
    expect(find.text(en().cloudSyncDeleting), findsOneWidget);
    // Busy: the row takes no second tap.
    await tester.tap(find.byType(CloudAccountDeleteButton));
    await tester.pumpAndSettle();
    expect(find.text(en().cloudSyncDeleteTitle), findsNothing);
    expect(coordinator.calls, 1);

    coordinator.gate!.complete();
    await tester.pumpAndSettle();
    expect(results,
        ['${en().cloudSyncDeleteDoneTitle}. ${en().cloudSyncDeleteDoneBody}']);
    expect(find.text(en().cloudSyncDeleteAccount), findsOneWidget);
    expect(externalPickerActive, isFalse);
  });

  testWidgets('cancelled confirming sign-in: nothing to say', (tester) async {
    final results = <String>[];
    final coordinator = await _pump(tester, results)
      ..error = AuthException(AuthFailure.cancelled, provider: 'Apple');
    await _openConfirm(tester);
    await _confirm(tester);
    await tester.pumpAndSettle();
    expect(coordinator.calls, 1);
    expect(results, isEmpty);
    expect(find.text(en().cloudSyncDeleteTitle), findsNothing);
    expect(find.text(en().cloudSyncDeleteAccount), findsOneWidget);
  });

  testWidgets('another account picked: explained', (tester) async {
    final results = <String>[];
    (await _pump(tester, results)).error =
        AuthException(AuthFailure.wrongAccount, provider: 'Apple');
    await _openConfirm(tester);
    await _confirm(tester);
    await tester.pumpAndSettle();
    expect(results, [
      '${en().cloudSyncDeleteFailedTitle}. '
          '${en().cloudSyncErrorWrongAccount('Apple')}'
    ]);
  });

  testWidgets('offline: timeout message', (tester) async {
    final results = <String>[];
    (await _pump(tester, results)).error = TimeoutException('offline');
    await _openConfirm(tester);
    await _confirm(tester);
    await tester.pumpAndSettle();
    expect(results, [
      '${en().cloudSyncDeleteFailedTitle}. ${en().cloudSyncDeleteErrorTimeout}'
    ]);
  });

  testWidgets('deletion refused: code shown', (tester) async {
    final results = <String>[];
    (await _pump(tester, results)).error = AuthException(
        AuthFailure.deleteFailed,
        provider: 'Apple',
        detail: 'permission-denied');
    await _openConfirm(tester);
    await _confirm(tester);
    await tester.pumpAndSettle();
    expect(results, [
      '${en().cloudSyncDeleteFailedTitle}. '
          '${en().cloudSyncDeleteErrorFailed('permission-denied')}'
    ]);
  });
}
