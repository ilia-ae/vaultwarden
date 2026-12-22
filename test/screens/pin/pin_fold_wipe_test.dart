// Plan DUO-56 "Wipe PIN when the phone is closed" (off by default), with a
// mocked DuoChannel: closed + on wipes everything (PinWipeReason.folded,
// with its message); closed + off keeps the values; partiallyOpen and
// unknown do nothing.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/duo_geometry.dart';

import 'pin_harness.dart';

const _codec = StandardMethodCodec();
const _duo = MethodChannel(DuoGeometryService.channelName);
final _l = lookupAppLocalizations(const Locale('en'));

/// A Duo report pushed by the native side.
Future<void> _report(WidgetTester tester, String hinge, int seq) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    DuoGeometryService.channelName,
    _codec.encodeMethodCall(MethodCall('state', {
      'seq': seq,
      'hinge': hinge,
      'window': [466.0, 678.0],
    })),
    (_) {},
  );
  await tester.pump();
  await tester.pump();
}

Future<ProviderContainer> _pump(WidgetTester tester, {bool? wipe}) async {
  useTallSurface(tester);
  mockPrivacyChannel(tester);
  setPinPrefs();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    _duo,
    (call) async => call.method == 'start'
        ? {
            'seq': 1,
            'hinge': 'fullyOpen',
            'window': [466.0, 678.0]
          }
        : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(_duo, null));
  final container = await pumpPin(tester,
      tool: PinTool.pin24,
      // As the shell passes the setting (off unless turned on).
      child: wipe == null
          ? null
          : PinTestArea(initial: PinTool.pin24, wipeOnFold: () => wipe),
      overrides: [
        duoGeometryServiceProvider.overrideWith((ref) {
          final service = DuoGeometryService(supported: true);
          service.start();
          ref.onDispose(service.dispose);
          return service;
        }),
      ]);
  await enterPin24(tester, seed: abandon12, nickname: 'visa');
  expect(await revealedPin(tester), '0853');
  return container;
}

void main() {
  testWidgets('on: closing the phone wipes everything (folded)',
      (tester) async {
    final container = await _pump(tester, wipe: true);
    await _report(tester, 'closed', 2);
    expect(fieldText(tester, 'pin24_seed'), isEmpty);
    expect(fieldText(tester, 'pin24_nickname'), isEmpty);
    expect(container.read(pinSeedProvider).hasSeed, isFalse);
    final wipe = container.read(pinSessionProvider).wipes.value!;
    expect(wipe.reason, PinWipeReason.folded);
    expect(wipe.scope, PinWipeScope.all);
    expect(find.text(_l.pinWipedFolded), findsOneWidget);
    // The plate is hidden again (R11).
    expect(displayedPin(tester), isEmpty);
  });

  testWidgets('off (the default): closing keeps the values', (tester) async {
    // No `wipeOnFold`: the default is off.
    final container = await _pump(tester);
    await _report(tester, 'closed', 2);
    expect(fieldText(tester, 'pin24_seed'), abandon12);
    expect(container.read(pinSeedProvider).hasSeed, isTrue);
    expect(displayedPin(tester), '0853');
    expect(container.read(pinSessionProvider).wipes.value, isNull);
  });

  testWidgets('on: partiallyOpen and unknown do nothing', (tester) async {
    final container = await _pump(tester, wipe: true);
    await _report(tester, 'partiallyOpen', 2);
    await _report(tester, 'unknown', 3);
    await _report(tester, 'fullyOpen', 4);
    expect(fieldText(tester, 'pin24_seed'), abandon12);
    expect(container.read(pinSeedProvider).hasSeed, isTrue);
    expect(container.read(pinSessionProvider).wipes.value, isNull);
  });
}
